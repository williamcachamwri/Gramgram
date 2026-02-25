import Foundation

// MARK: - 1. Inline Apple Messages "New Message" ("To:") Models

public struct NewMessageRecipientCandidate: Identifiable, Equatable, Sendable {
    public let id: String
    public let chatId: Int64?
    public let userId: Int64?
    public let title: String
    public let subtitle: String
    public let avatarPeerId: Int64
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isOnline: Bool
    public let isVerified: Bool
    public let isRawLookup: Bool

    public init(
        id: String,
        chatId: Int64?,
        userId: Int64?,
        title: String,
        subtitle: String,
        avatarPeerId: Int64,
        avatarFileId: Int32?,
        colorSlot: PeerColorSlot = .blue,
        isOnline: Bool = false,
        isVerified: Bool = false,
        isRawLookup: Bool = false
    ) {
        self.id = id
        self.chatId = chatId
        self.userId = userId
        self.title = title
        self.subtitle = subtitle
        self.avatarPeerId = avatarPeerId
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot
        self.isOnline = isOnline
        self.isVerified = isVerified
        self.isRawLookup = isRawLookup
    }
}

// MARK: - 2. C++ `tdesktop` Scoped & Global Message Search Models

public enum SidebarMessageSearchScope: Equatable, Hashable, Sendable {
    case allConversations
    case chat(Int64)
    case myMessages(inChatId: Int64?)
}

public struct MessageSearchSenderOption: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let title: String
    public let subtitle: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isCurrentUser: Bool

    public init(
        id: Int64,
        title: String,
        subtitle: String,
        avatarFileId: Int32?,
        colorSlot: PeerColorSlot = .blue,
        isCurrentUser: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot
        self.isCurrentUser = isCurrentUser
    }
}

public struct SidebarSearchedMessageItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let chatId: Int64
    public let messageId: Int64
    public let title: String
    public let senderPrefix: String?
    public let snippet: String
    public let formattedTime: String
    public let timestamp: Date
    public let avatarPeerId: Int64
    public let avatarTitle: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
}

internal struct CachedMessageSearchPage {
    let items: [SidebarSearchedMessageItem]
    let totalCount: Int
    let nextFromMessageId: Int64
    let nextGlobalOffset: String
    let hasMore: Bool
}

// MARK: - 3. GramgramStore Search & Inline New Message Engine

extension GramgramStore {

    // MARK: Inline Apple Messages "New Message" ("To:") Actions

    public func beginComposingNewMessage() {
        isComposingNewMessage = true
        newMessageRecipientQuery = ""
        newMessageLockedRecipient = nil
        newMessageRemoteCandidates = []
        if contacts.isEmpty && authState.isReady {
            Task { await loadContacts() }
        }
    }

    public func cancelComposingNewMessage() {
        newMessageLookupTask?.cancel()
        newMessageLookupTask = nil
        isComposingNewMessage = false
        newMessageRecipientQuery = ""
        newMessageLockedRecipient = nil
        newMessageRemoteCandidates = []
    }

    /// Computes instantaneous (`0ms`) local + remote merged candidates for the `"To:"` autocomplete popover.
    public func resolvedNewMessageCandidates(for rawQuery: String) -> [NewMessageRecipientCandidate] {
        let needle = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHandle = needle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))

        var seenPeerIds: Set<Int64> = []
        var seenChatIds: Set<Int64> = []
        var items: [NewMessageRecipientCandidate] = []

        if needle.isEmpty {
            // Top recent direct/group conversations + online contacts
            for dialog in dialogs.prefix(18) where dialog.kind != .savedMessages {
                seenChatIds.insert(dialog.id)
                if dialog.peerId != 0 { seenPeerIds.insert(dialog.peerId) }
                items.append(
                    NewMessageRecipientCandidate(
                        id: "chat:\(dialog.id)",
                        chatId: dialog.id,
                        userId: dialog.kind == .direct ? dialog.peerId : nil,
                        title: dialog.title,
                        subtitle: dialog.handle.isEmpty ? dialog.presence.subtitle : dialog.handle,
                        avatarPeerId: dialog.peerId != 0 ? dialog.peerId : dialog.id,
                        avatarFileId: dialog.avatarFileId,
                        colorSlot: dialog.colorSlot,
                        isOnline: dialog.presence == .online,
                        isVerified: dialog.isVerified
                    )
                )
            }
            for contact in contacts where !seenPeerIds.contains(contact.id) {
                seenPeerIds.insert(contact.id)
                let sub = !contact.phoneNumber.isEmpty
                    ? (contact.phoneNumber.hasPrefix("+") ? contact.phoneNumber : "+\(contact.phoneNumber)")
                    : (!contact.username.isEmpty ? "@\(contact.username)" : contact.presence.subtitle)
                items.append(
                    NewMessageRecipientCandidate(
                        id: "user:\(contact.id)",
                        chatId: nil,
                        userId: contact.id,
                        title: contact.fullName,
                        subtitle: sub,
                        avatarPeerId: contact.id,
                        avatarFileId: contact.avatarFileId,
                        colorSlot: contact.colorSlot,
                        isOnline: contact.presence.isOnlineIndicatorVisible
                    )
                )
                if items.count >= 30 { break }
            }
            return items
        }

        // 1. Contacts matching name, @username, or phone digits
        for contact in contacts {
            let matches = contact.fullName.localizedStandardContains(needle)
                || (!cleanHandle.isEmpty && contact.username.localizedStandardContains(cleanHandle))
                || contact.phoneNumber.localizedStandardContains(needle)
            guard matches else { continue }
            seenPeerIds.insert(contact.id)
            let existingChat = dialogs.first(where: { $0.kind == .direct && $0.peerId == contact.id })
            if let cid = existingChat?.id { seenChatIds.insert(cid) }
            let sub = !contact.phoneNumber.isEmpty
                ? (contact.phoneNumber.hasPrefix("+") ? contact.phoneNumber : "+\(contact.phoneNumber)")
                : (!contact.username.isEmpty ? "@\(contact.username)" : contact.presence.subtitle)
            items.append(
                NewMessageRecipientCandidate(
                    id: "user:\(contact.id)",
                    chatId: existingChat?.id,
                    userId: contact.id,
                    title: contact.fullName,
                    subtitle: sub,
                    avatarPeerId: contact.id,
                    avatarFileId: contact.avatarFileId ?? existingChat?.avatarFileId,
                    colorSlot: contact.colorSlot,
                    isOnline: contact.presence.isOnlineIndicatorVisible,
                    isVerified: existingChat?.isVerified ?? false
                )
            )
        }

        // 2. Existing dialogs (DMs, Bots, Groups) matching title or handle
        for dialog in dialogs where !seenChatIds.contains(dialog.id) {
            if dialog.kind == .direct && seenPeerIds.contains(dialog.peerId) { continue }
            let matches = dialog.title.localizedStandardContains(needle)
                || (!cleanHandle.isEmpty && dialog.handle.localizedStandardContains(cleanHandle))
            guard matches else { continue }
            seenChatIds.insert(dialog.id)
            if dialog.peerId != 0 { seenPeerIds.insert(dialog.peerId) }
            items.append(
                NewMessageRecipientCandidate(
                    id: "chat:\(dialog.id)",
                    chatId: dialog.id,
                    userId: dialog.kind == .direct ? dialog.peerId : nil,
                    title: dialog.title,
                    subtitle: dialog.handle.isEmpty ? dialog.presence.subtitle : dialog.handle,
                    avatarPeerId: dialog.peerId != 0 ? dialog.peerId : dialog.id,
                    avatarFileId: dialog.avatarFileId,
                    colorSlot: dialog.colorSlot,
                    isOnline: dialog.presence == .online,
                    isVerified: dialog.isVerified
                )
            )
        }

        // 3. Remote TDLib public / server candidates
        for remote in newMessageRemoteCandidates {
            if let cid = remote.chatId, seenChatIds.contains(cid) { continue }
            if let uid = remote.userId, seenPeerIds.contains(uid) { continue }
            if let cid = remote.chatId { seenChatIds.insert(cid) }
            if let uid = remote.userId { seenPeerIds.insert(uid) }
            items.append(remote)
        }

        // 4. Direct raw lookup row at the bottom (exact match to Apple Messages Image 3 `[👤] 090` / `@handle`)
        if cleanHandle.count >= 3 {
            let exactAlreadyPresent = items.contains {
                $0.subtitle.caseInsensitiveCompare("@\(cleanHandle)") == .orderedSame
                    || $0.subtitle.replacingOccurrences(of: " ", with: "") == needle.replacingOccurrences(of: " ", with: "")
            }
            if !exactAlreadyPresent {
                items.append(
                    NewMessageRecipientCandidate(
                        id: "raw:\(needle)",
                        chatId: nil,
                        userId: nil,
                        title: needle,
                        subtitle: needle.hasPrefix("@") || needle.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" })
                            ? "Open Telegram @\(cleanHandle)"
                            : "Look up on Telegram",
                        avatarPeerId: 0,
                        avatarFileId: nil,
                        colorSlot: .blue,
                        isRawLookup: true
                    )
                )
            }
        }

        return Array(items.prefix(35))
    }


}
