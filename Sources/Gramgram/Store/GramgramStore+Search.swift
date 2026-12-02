import Foundation
import SwiftUI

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
    public let prebuiltNormalSnippet: AttributedString
    public let prebuiltSelectedSnippet: AttributedString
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

    internal func scheduleNewMessageRecipientLookup(for query: String) {
        newMessageLookupTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, authState.isReady else {
            if !newMessageRemoteCandidates.isEmpty {
                newMessageRemoteCandidates = []
            }
            return
        }
        newMessageLookupTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, let self else { return }
            await self.performNewMessageRemoteLookup(trimmed)
        }
    }

    private func performNewMessageRemoteLookup(_ query: String) async {
        let clean = query.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard !clean.isEmpty else { return }

        async let chatsResp = try? engine.send([
            "@type": "searchChatsOnServer",
            "query": .string(clean),
            "limit": 15
        ])
        async let publicResp = try? engine.send([
            "@type": "searchPublicChats",
            "query": .string(clean)
        ])
        async let contactsResp = try? engine.send([
            "@type": "searchContacts",
            "query": .string(clean),
            "limit": 15
        ])

        let (serverChats, pubChats, foundContacts) = await (chatsResp, publicResp, contactsResp)
        guard !Task.isCancelled else { return }

        var remoteItems: [NewMessageRecipientCandidate] = []
        var seenChatIds: Set<Int64> = []
        var seenUserIds: Set<Int64> = []

        for uid in (foundContacts?["user_ids"].arrayValue?.compactMap(\.int64Value) ?? []) where seenUserIds.insert(uid).inserted {
            if let userJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
               let profile = TDLibMapper.parseUser(userJson)
            {
                usersById[uid] = profile
                let sub = !profile.username.isEmpty
                    ? "@\(profile.username)"
                    : (!profile.phoneNumber.isEmpty ? "+\(profile.phoneNumber)" : profile.presence.subtitle)
                remoteItems.append(
                    NewMessageRecipientCandidate(
                        id: "remote-user:\(uid)",
                        chatId: nil,
                        userId: uid,
                        title: profile.fullName,
                        subtitle: sub,
                        avatarPeerId: uid,
                        avatarFileId: profile.avatarFileId,
                        colorSlot: profile.colorSlot,
                        isOnline: profile.presence.isOnlineIndicatorVisible
                    )
                )
            }
        }

        let allChatIds = (serverChats?["chat_ids"].arrayValue?.compactMap(\.int64Value) ?? [])
            + (pubChats?["chat_ids"].arrayValue?.compactMap(\.int64Value) ?? [])

        var didIngestAny = false
        for cid in allChatIds where seenChatIds.insert(cid).inserted {
            if dialogsById[cid] == nil {
                if let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)]) {
                    ingestChatWithoutRebuild(chatJson)
                    didIngestAny = true
                }
            }
            if let summary = dialogsById[cid] {
                if summary.kind == .direct && seenUserIds.contains(summary.peerId) { continue }
                remoteItems.append(
                    NewMessageRecipientCandidate(
                        id: "remote-chat:\(cid)",
                        chatId: cid,
                        userId: summary.kind == .direct ? summary.peerId : nil,
                        title: summary.title,
                        subtitle: summary.handle.isEmpty ? summary.presence.subtitle : summary.handle,
                        avatarPeerId: summary.peerId != 0 ? summary.peerId : cid,
                        avatarFileId: summary.avatarFileId,
                        colorSlot: summary.colorSlot,
                        isOnline: summary.presence == .online,
                        isVerified: summary.isVerified
                    )
                )
            }
        }
        if didIngestAny {
            rebuildFilteredDialogs()
        }

        guard !Task.isCancelled else { return }
        newMessageRemoteCandidates = remoteItems
    }

    /// Resolves a candidate from the `"To:"` field into a live TDLib `chatId` and transitions into the conversation.
    @discardableResult
    public func activateNewMessageRecipient(
        _ candidate: NewMessageRecipientCandidate,
        openInspector: Bool = false
    ) async -> Int64? {
        var resolvedChatId: Int64? = candidate.chatId

        if resolvedChatId == nil, let uid = candidate.userId {
            resolvedChatId = await openPrivateChat(userId: uid)
        } else if candidate.isRawLookup {
            let raw = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanHandle = raw.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            let digitsOnly = raw.filter { $0.isNumber || $0 == "+" }

            if digitsOnly.count >= 7 && raw.allSatisfy({ $0.isNumber || $0 == "+" || $0 == " " || $0 == "-" }) {
                if let imported = try? await engine.send([
                    "@type": "importContacts",
                    "contacts": .array([
                        [
                            "@type": "contact",
                            "phone_number": .string(digitsOnly),
                            "first_name": .string(digitsOnly),
                            "last_name": "",
                            "vcard": "",
                            "user_id": 0
                        ]
                    ])
                ]),
                   let uid = imported["user_ids"].arrayValue?.first?.int64Value,
                   uid != 0
                {
                    resolvedChatId = await openPrivateChat(userId: uid)
                }
            }

            if resolvedChatId == nil, !cleanHandle.isEmpty {
                if let pub = try? await engine.send([
                    "@type": "searchPublicChat",
                    "username": .string(cleanHandle)
                ]),
                   let cid = pub["id"].int64Value,
                   cid != 0
                {
                    ingestChatWithoutRebuild(pub)
                    rebuildFilteredDialogs()
                    resolvedChatId = cid
                }
            }
        }

        guard let targetChatId = resolvedChatId else {
            presentNativeAlert(title: "Recipient Not Found", message: "Could not find \"\(candidate.title)\" on Telegram.")
            return nil
        }

        isComposingNewMessage = false
        newMessageRecipientQuery = ""
        newMessageLockedRecipient = nil
        newMessageRemoteCandidates = []
        selectedChatId = targetChatId
        if openInspector {
            isInspectorVisible = true
        }
        return targetChatId
    }

    // MARK: - C++ `tdesktop` Ultra-Fast Scoped & Global Message Search Engine

    /// Triggered by `⌘F`, header `magnifyingglass`, Inspector `"Search"`, or `#hashtag` click:
    /// opens Sidebar search scoped to `chatId` (`"This Group"` / `"This Chat"`), matching Images 4–6.
    public func activateScopedSearchInChat(_ chatId: Int64, initialQuery: String = "") {
        isComposingNewMessage = false
        isInChatSearchVisible = false
        sidebarSearchSenderFilter = nil
        sidebarSearchScope = .chat(chatId)
        if !initialQuery.isEmpty {
            searchQuery = initialQuery
        } else {
            scheduleUnifiedSidebarSearch(for: searchQuery, immediate: true)
        }
        sidebarSearchFocusTrigger &+= 1
        Task { await loadSearchableSenders(for: chatId) }
    }

    public func clearSidebarSearchAndScope() {
        sidebarMessageSearchTask?.cancel()
        sidebarMessageSearchTask = nil
        sidebarSearchGeneration &+= 1
        sidebarSearchSenderFilter = nil
        sidebarSearchScope = .allConversations
        selectedSidebarSearchResultID = nil
        if !searchQuery.isEmpty {
            searchQuery = ""
        } else {
            sidebarMessageSearchResults = []
            sidebarMessageSearchTotalCount = 0
            hasMoreSidebarSearchMessages = false
            isSidebarSearchingMessages = false
        }
    }

    internal func handleSidebarSearchScopeChanged() {
        selectedSidebarSearchResultID = nil
        switch sidebarSearchScope {
        case .chat(let cid):
            Task { await loadSearchableSenders(for: cid) }
        case .myMessages(let inChatId):
            sidebarSearchSenderFilter = nil
            if let cid = inChatId {
                Task { await loadSearchableSenders(for: cid) }
            }
        case .allConversations:
            sidebarSearchSenderFilter = nil
            sidebarSearchAvailableSenders = []
        }
        scheduleUnifiedSidebarSearch(for: searchQuery, immediate: true)
    }

    internal func scheduleUnifiedSidebarSearch(for rawQuery: String, immediate: Bool = false) {
        sidebarMessageSearchTask?.cancel()
        scheduleGlobalSearch(for: rawQuery)

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSenderFilter = (sidebarSearchSenderFilter != nil)
        let isMyMessagesInChat: Bool = {
            if case .myMessages(let cid) = sidebarSearchScope, cid != nil { return true }
            return false
        }()

        // Allow empty query ONLY when filtering by sender or "My Messages" inside a specific chat (just like tdesktop!)
        guard !trimmed.isEmpty || hasSenderFilter || isMyMessagesInChat else {
            sidebarSearchGeneration &+= 1
            sidebarMessageSearchResults = []
            sidebarMessageSearchTotalCount = 0
            hasMoreSidebarSearchMessages = false
            isSidebarSearchingMessages = false
            return
        }

        guard authState.isReady else { return }

        // Tier 1: C++ tdesktop `_cacheOfStartByToken` 0ms replay if we already fetched this exact (scope, sender, query)
        let token = makeSidebarSearchCacheToken(query: trimmed)
        if let cached = sidebarSearchStartCache[token] {
            sidebarMessageSearchResults = cached.items
            sidebarMessageSearchTotalCount = cached.totalCount
            sidebarSearchNextFromMessageId = cached.nextFromMessageId
            sidebarSearchNextGlobalOffset = cached.nextGlobalOffset
            hasMoreSidebarSearchMessages = cached.hasMore
            isSidebarSearchingMessages = false
            return
        }

        // Tier 0: 0ms synchronous local RAM scan so hits appear on Frame 0 before TDLib responds
        let instantLocalHits = scanLocalMemoryMessagesForSearch(query: trimmed)
        if !instantLocalHits.isEmpty {
            sidebarMessageSearchResults = instantLocalHits
            sidebarMessageSearchTotalCount = max(sidebarMessageSearchTotalCount, instantLocalHits.count)
        }

        // Tier 2: Cancellable 120ms debounced TDLib FTS5 + Server `searchChatMessages` / `searchMessages` (`kSearchPerPage = 50`)
        sidebarSearchGeneration &+= 1
        let expectedGen = sidebarSearchGeneration
        isSidebarSearchingMessages = true

        sidebarMessageSearchTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard !Task.isCancelled, let self, self.sidebarSearchGeneration == expectedGen else { return }
            await self.executeSidebarMessageSearch(
                trimmedQuery: trimmed,
                cacheToken: token,
                expectedGeneration: expectedGen,
                isLoadMore: false
            )
        }
    }

    public func loadMoreSidebarSearchMessages() async {
        guard !isSidebarSearchingMessages,
              !isLoadingMoreSidebarSearchMessages,
              hasMoreSidebarSearchMessages
        else { return }

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = makeSidebarSearchCacheToken(query: trimmed)
        let expectedGen = sidebarSearchGeneration
        isLoadingMoreSidebarSearchMessages = true
        defer { isLoadingMoreSidebarSearchMessages = false }

        await executeSidebarMessageSearch(
            trimmedQuery: trimmed,
            cacheToken: token,
            expectedGeneration: expectedGen,
            isLoadMore: true
        )
    }

    /// Steps to next/previous message in `sidebarMessageSearchResults` (`⌘G` / `⇧⌘G`).
    public func stepSidebarMessageSearchSelection(forward: Bool) {
        let items = sidebarMessageSearchResults
        guard !items.isEmpty else {
            if forward { selectNextSearchMatch() } else { selectPreviousSearchMatch() }
            return
        }
        let currentIdx = items.firstIndex(where: { $0.id == selectedSidebarSearchResultID }) ?? -1
        let nextIdx: Int = if forward {
            (currentIdx + 1) % items.count
        } else {
            (currentIdx - 1 + items.count) % items.count
        }
        let target = items[nextIdx]
        selectedSidebarSearchResultID = target.id
        Task { await jumpToMessage(target.messageId, in: target.chatId) }
    }

    private func makeSidebarSearchCacheToken(query: String) -> String {
        let scopePart: String = switch sidebarSearchScope {
        case .allConversations:
            "all:\(selectedChatList.id)"
        case .chat(let cid):
            "chat:\(cid):topic:\(selectedChatId == cid ? (selectedForumTopicId ?? 0) : 0)"
        case .myMessages(let cid):
            "my:\(cid ?? 0)"
        }
        let senderPart = sidebarSearchSenderFilter.map { "from:\($0.id)" } ?? "from:0"
        return "\(scopePart)|\(senderPart)|\(query.lowercased())"
    }

    private func scanLocalMemoryMessagesForSearch(query: String) -> [SidebarSearchedMessageItem] {
        let tokens = Self.prepareFoldedSearchTokens(query)
        let requiredSenderId: Int64? = {
            if let explicit = sidebarSearchSenderFilter { return explicit.id }
            if case .myMessages = sidebarSearchScope { return currentUser?.id }
            return nil
        }()

        let targetChatIds: [Int64] = switch sidebarSearchScope {
        case .chat(let cid):
            [cid]
        case .myMessages(let cid):
            if let cid { [cid] } else { Array(messagesByChatId.keys) }
        case .allConversations:
            Array(messagesByChatId.keys)
        }

        var matches: [ChatMessage] = []
        for cid in targetChatIds {
            guard let list = messagesByChatId[cid] else { continue }
            for msg in list.reversed() {
                if let requiredSenderId, msg.senderUserId != requiredSenderId { continue }
                let searchable = msg.text.isEmpty ? (msg.content.sidebarMediaBadge ?? "") : msg.text
                guard !searchable.isEmpty else { continue }
                if tokens.isEmpty || Self.matchesAllFoldedTokens(in: searchable, tokens: tokens) {
                    matches.append(msg)
                    if matches.count >= 40 { break }
                }
            }
            if matches.count >= 40 { break }
        }

        matches.sort { $0.timestamp > $1.timestamp }
        let scopedSingleChat: Bool = {
            switch sidebarSearchScope {
            case .chat: return true
            case .myMessages(let cid): return cid != nil
            case .allConversations: return false
            }
        }()
        return matches.prefix(30).map { makeSearchedMessageItem(from: $0, query: query, isSingleChatScope: scopedSingleChat) }
    }

    private func executeSidebarMessageSearch(
        trimmedQuery: String,
        cacheToken: String,
        expectedGeneration: UInt64,
        isLoadMore: Bool
    ) async {
        defer {
            if !isLoadMore && sidebarSearchGeneration == expectedGeneration {
                isSidebarSearchingMessages = false
            }
        }

        switch sidebarSearchScope {
        case .chat(let chatId):
            await executeScopedChatSearch(
                chatId: chatId,
                senderUserId: sidebarSearchSenderFilter?.id,
                trimmedQuery: trimmedQuery,
                cacheToken: cacheToken,
                expectedGeneration: expectedGeneration,
                isLoadMore: isLoadMore
            )

        case .myMessages(let optionalChatId):
            if let chatId = optionalChatId {
                await executeScopedChatSearch(
                    chatId: chatId,
                    senderUserId: currentUser?.id,
                    trimmedQuery: trimmedQuery,
                    cacheToken: cacheToken,
                    expectedGeneration: expectedGeneration,
                    isLoadMore: isLoadMore
                )
            } else if let meId = currentUser?.id, let savedChatId = await openPrivateChat(userId: meId) {
                await executeScopedChatSearch(
                    chatId: savedChatId,
                    senderUserId: nil,
                    trimmedQuery: trimmedQuery,
                    cacheToken: cacheToken,
                    expectedGeneration: expectedGeneration,
                    isLoadMore: isLoadMore
                )
            }

        case .allConversations:
            await executeGlobalMessagesSearch(
                trimmedQuery: trimmedQuery,
                cacheToken: cacheToken,
                expectedGeneration: expectedGeneration,
                isLoadMore: isLoadMore
            )
        }
    }

    private func executeScopedChatSearch(
        chatId: Int64,
        senderUserId: Int64?,
        trimmedQuery: String,
        cacheToken: String,
        expectedGeneration: UInt64,
        isLoadMore: Bool
    ) async {
        var req: [String: TDJSON] = [
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "query": .string(trimmedQuery),
            "from_message_id": .int(isLoadMore ? sidebarSearchNextFromMessageId : 0),
            "offset": 0,
            "limit": 50,
            "filter": ["@type": "searchMessagesFilterEmpty"]
        ]
        if let senderUserId, senderUserId != 0 {
            req["sender_id"] = [
                "@type": "messageSenderUser",
                "user_id": .int(senderUserId)
            ]
        }
        if selectedChatId == chatId, dialogsById[chatId]?.isForum == true, let topicId = selectedForumTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(topicId)
            ]
        }

        guard let resp = try? await engine.send(req),
              !Task.isCancelled,
              sidebarSearchGeneration == expectedGeneration
        else { return }

        let rawMessages = resp["messages"].arrayValue ?? []
        let parsedMessages = rawMessages.compactMap { parseMessage($0) }
        let totalCount = resp["total_count"].intValue ?? parsedMessages.count
        let nextFromId = resp["next_from_message_id"].int64Value ?? 0
        let mapped = parsedMessages.map {
            makeSearchedMessageItem(from: $0, query: trimmedQuery, isSingleChatScope: true)
        }

        applyFetchedSearchPage(
            mapped: mapped,
            totalCount: totalCount,
            nextFromMessageId: nextFromId,
            nextGlobalOffset: "",
            hasMore: nextFromId != 0 && !mapped.isEmpty,
            cacheToken: cacheToken,
            isLoadMore: isLoadMore
        )
    }

    private func executeGlobalMessagesSearch(
        trimmedQuery: String,
        cacheToken: String,
        expectedGeneration: UInt64,
        isLoadMore: Bool
    ) async {
        guard !trimmedQuery.isEmpty else { return }

        let chatListSpec: TDJSON = switch selectedChatList {
        case .main:
            ["@type": "chatListMain"]
        case .archive:
            ["@type": "chatListArchive"]
        case .folder(let fid):
            ["@type": "chatListFolder", "chat_folder_id": .int(Int64(fid))]
        }

        let req: [String: TDJSON] = [
            "@type": "searchMessages",
            "chat_list": chatListSpec,
            "query": .string(trimmedQuery),
            "offset": .string(isLoadMore ? sidebarSearchNextGlobalOffset : ""),
            "limit": 50,
            "filter": ["@type": "searchMessagesFilterEmpty"]
        ]

        guard let resp = try? await engine.send(req),
              !Task.isCancelled,
              sidebarSearchGeneration == expectedGeneration
        else { return }

        let rawMessages = resp["messages"].arrayValue ?? []
        var missingChatIds: Set<Int64> = []
        for raw in rawMessages {
            if let cid = raw["chat_id"].int64Value, dialogsById[cid] == nil {
                missingChatIds.insert(cid)
            }
        }
        var didIngestMissing = false
        for cid in missingChatIds {
            if let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)]) {
                ingestChatWithoutRebuild(chatJson)
                didIngestMissing = true
            }
        }
        if didIngestMissing {
            rebuildFilteredDialogs()
        }

        guard !Task.isCancelled, sidebarSearchGeneration == expectedGeneration else { return }

        let parsedMessages = rawMessages.compactMap { parseMessage($0) }
        let totalCount = resp["total_count"].intValue ?? parsedMessages.count
        let nextOffset = resp["next_offset"].stringValue ?? ""
        let mapped = parsedMessages.map {
            makeSearchedMessageItem(from: $0, query: trimmedQuery, isSingleChatScope: false)
        }

        applyFetchedSearchPage(
            mapped: mapped,
            totalCount: totalCount,
            nextFromMessageId: 0,
            nextGlobalOffset: nextOffset,
            hasMore: !nextOffset.isEmpty && !mapped.isEmpty,
            cacheToken: cacheToken,
            isLoadMore: isLoadMore
        )
    }

    private func applyFetchedSearchPage(
        mapped: [SidebarSearchedMessageItem],
        totalCount: Int,
        nextFromMessageId: Int64,
        nextGlobalOffset: String,
        hasMore: Bool,
        cacheToken: String,
        isLoadMore: Bool
    ) {
        sidebarSearchNextFromMessageId = nextFromMessageId
        sidebarSearchNextGlobalOffset = nextGlobalOffset
        hasMoreSidebarSearchMessages = hasMore

        if isLoadMore {
            var existingIds = Set(sidebarMessageSearchResults.map(\.id))
            var combined = sidebarMessageSearchResults
            for item in mapped where existingIds.insert(item.id).inserted {
                combined.append(item)
            }
            sidebarMessageSearchResults = combined
            sidebarMessageSearchTotalCount = max(totalCount, combined.count)
        } else {
            sidebarMessageSearchResults = mapped
            sidebarMessageSearchTotalCount = max(totalCount, mapped.count)

            let page = CachedMessageSearchPage(
                items: mapped,
                totalCount: max(totalCount, mapped.count),
                nextFromMessageId: nextFromMessageId,
                nextGlobalOffset: nextGlobalOffset,
                hasMore: hasMore
            )
            sidebarSearchStartCache[cacheToken] = page
            sidebarSearchStartCacheOrder.removeAll { $0 == cacheToken }
            sidebarSearchStartCacheOrder.append(cacheToken)
            if sidebarSearchStartCacheOrder.count > 48, let oldest = sidebarSearchStartCacheOrder.first {
                sidebarSearchStartCacheOrder.removeFirst()
                sidebarSearchStartCache.removeValue(forKey: oldest)
            }
        }
    }

    private func makeSearchedMessageItem(
        from msg: ChatMessage,
        query: String,
        isSingleChatScope: Bool
    ) -> SidebarSearchedMessageItem {
        let dialog = dialogsById[msg.chatId]
        let rawBody = (msg.text.isEmpty ? (msg.content.sidebarMediaBadge ?? "Media") : msg.text)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let windowedSnippet = Self.makeWindowedSnippet(from: rawBody, query: query, maxChars: 96)

        if isSingleChatScope {
            // Exact match to Telegram Desktop Images 4–6: show Sender Avatar + Sender Name + Timestamp + Snippet!
            let senderTitle = msg.senderName.isEmpty ? (dialog?.title ?? "Telegram") : msg.senderName
            let peerId = msg.senderUserId ?? dialog?.peerId ?? msg.chatId
            return SidebarSearchedMessageItem(
                id: "\(msg.chatId)_\(msg.id)",
                chatId: msg.chatId,
                messageId: msg.id,
                title: senderTitle,
                senderPrefix: nil,
                snippet: windowedSnippet,
                prebuiltNormalSnippet: Self.buildHighlightedSearchSnippet(
                    prefix: nil,
                    snippet: windowedSnippet,
                    query: query,
                    isSelected: false
                ),
                prebuiltSelectedSnippet: Self.buildHighlightedSearchSnippet(
                    prefix: nil,
                    snippet: windowedSnippet,
                    query: query,
                    isSelected: true
                ),
                formattedTime: Self.searchResultTimestampString(for: msg.timestamp),
                timestamp: msg.timestamp,
                avatarPeerId: peerId,
                avatarTitle: senderTitle,
                avatarFileId: msg.senderAvatarFileId ?? dialog?.avatarFileId,
                colorSlot: msg.senderColorSlot
            )
        } else {
            let chatTitle = dialog?.title ?? msg.senderName
            let prefix: String? = if let dialog, dialog.kind.isGroupOrChannel, !msg.senderName.isEmpty, msg.senderName != chatTitle {
                msg.senderName
            } else if msg.isOutgoing {
                "You"
            } else {
                nil
            }
            return SidebarSearchedMessageItem(
                id: "\(msg.chatId)_\(msg.id)",
                chatId: msg.chatId,
                messageId: msg.id,
                title: chatTitle,
                senderPrefix: prefix,
                snippet: windowedSnippet,
                prebuiltNormalSnippet: Self.buildHighlightedSearchSnippet(
                    prefix: prefix,
                    snippet: windowedSnippet,
                    query: query,
                    isSelected: false
                ),
                prebuiltSelectedSnippet: Self.buildHighlightedSearchSnippet(
                    prefix: prefix,
                    snippet: windowedSnippet,
                    query: query,
                    isSelected: true
                ),
                formattedTime: Self.searchResultTimestampString(for: msg.timestamp),
                timestamp: msg.timestamp,
                avatarPeerId: dialog?.peerId ?? msg.chatId,
                avatarTitle: chatTitle,
                avatarFileId: dialog?.avatarFileId ?? msg.senderAvatarFileId,
                colorSlot: dialog?.colorSlot ?? msg.senderColorSlot
            )
        }
    }

    /// Populates searchable senders for the `👤` filter button inside a scoped chat (`My Messages` + members/authors).
    public func loadSearchableSenders(for chatId: Int64) async {
        var options: [MessageSearchSenderOption] = []
        var seenIds: Set<Int64> = []

        if let me = currentUser {
            seenIds.insert(me.id)
            options.append(
                MessageSearchSenderOption(
                    id: me.id,
                    title: me.fullName.isEmpty ? "My Messages" : "\(me.fullName) (Me)",
                    subtitle: me.username.isEmpty ? "My Messages" : "@\(me.username)",
                    avatarFileId: me.avatarFileId,
                    colorSlot: me.colorSlot,
                    isCurrentUser: true
                )
            )
        }

        // Fast-path: authors already in memory for `chatId`
        if let msgs = messagesByChatId[chatId] {
            for msg in msgs.reversed() {
                guard let uid = msg.senderUserId, uid != 0, seenIds.insert(uid).inserted else { continue }
                let cachedProfile = usersById[uid]
                let username = cachedProfile?.username ?? ""
                options.append(
                    MessageSearchSenderOption(
                        id: uid,
                        title: msg.senderName,
                        subtitle: username.isEmpty ? "Member" : "@\(username)",
                        avatarFileId: msg.senderAvatarFileId ?? cachedProfile?.avatarFileId,
                        colorSlot: msg.senderColorSlot
                    )
                )
                if options.count >= 25 { break }
            }
        }

        // Supergroup member fetch if group
        if let dialog = dialogsById[chatId], let sgId = dialog.supergroupId, dialog.kind != .channel {
            if let resp = try? await engine.send([
                "@type": "getSupergroupMembers",
                "supergroup_id": .int(sgId),
                "filter": ["@type": "supergroupMembersFilterRecent"],
                "offset": 0,
                "limit": 35
            ]) {
                for member in resp["members"].arrayValue ?? [] {
                    guard let uid = member["member_id"]["user_id"].int64Value,
                          uid != 0,
                          seenIds.insert(uid).inserted
                    else { continue }
                    if usersById[uid] == nil,
                       let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                       let parsed = TDLibMapper.parseUser(uJson)
                    {
                        usersById[uid] = parsed
                    }
                    if let parsed = usersById[uid] {
                        options.append(
                            MessageSearchSenderOption(
                                id: uid,
                                title: parsed.fullName,
                                subtitle: parsed.username.isEmpty ? parsed.presence.subtitle : "@\(parsed.username)",
                                avatarFileId: parsed.avatarFileId,
                                colorSlot: parsed.colorSlot
                            )
                        )
                    }
                    if options.count >= 45 { break }
                }
            }
        }

        sidebarSearchAvailableSenders = options
    }

    // MARK: - Fast Token Folding & Snippet Windowing (`TextUtilities::PrepareSearchWords` equivalent)

    nonisolated public static func prepareFoldedSearchTokens(_ query: String) -> [String] {
        query
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    nonisolated internal static func matchesAllFoldedTokens(in text: String, tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return true }
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return tokens.allSatisfy { folded.contains($0) }
    }

    nonisolated internal static func makeWindowedSnippet(from text: String, query: String, maxChars: Int) -> String {
        guard !text.isEmpty else { return "Media message" }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty, text.count > maxChars else {
            return text
        }

        let firstWord = String(trimmedQuery.split(whereSeparator: \.isWhitespace).first ?? Substring(trimmedQuery))
        if let matchRange = text.range(of: firstWord, options: [.caseInsensitive, .diacriticInsensitive]) {
            let matchOffset = text.distance(from: text.startIndex, to: matchRange.lowerBound)
            if matchOffset > 28 {
                let startOffset = max(0, matchOffset - 22)
                let startIdx = text.index(text.startIndex, offsetBy: startOffset)
                let tail = String(text[startIdx...])
                return "…" + String(tail.prefix(maxChars))
            }
        }
        return String(text.prefix(maxChars))
    }

    private static let searchWeekdayFormatStyle = Date.FormatStyle().weekday(.abbreviated)
    private static let searchShortDateFormatStyle = Date.FormatStyle().day(.twoDigits).month(.twoDigits).year(.twoDigits)

    private static func searchResultTimestampString(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return FastTimeFormatter.shortTime(for: date)
        }
        if cal.isDate(date, equalTo: .now, toGranularity: .weekOfYear) {
            return date.formatted(searchWeekdayFormatStyle)
        }
        return date.formatted(searchShortDateFormatStyle)
    }

    private static func buildHighlightedSearchSnippet(
        prefix: String?,
        snippet: String,
        query: String,
        isSelected: Bool
    ) -> AttributedString {
        let baseColor: Color = isSelected ? .white.opacity(0.86) : GramgramPalette.secondaryLabel
        let matchColor: Color = isSelected ? .white : GramgramPalette.iMessageBlue

        let fullString: String = if let prefix, !prefix.isEmpty {
            "\(prefix): \(snippet)"
        } else {
            snippet
        }

        var attr = AttributedString(fullString)
        attr.font = .system(size: 12.5, weight: .regular)
        attr.foregroundColor = baseColor

        if let prefix, !prefix.isEmpty {
            let prefixLabel = "\(prefix):"
            if let r = attr.range(of: prefixLabel) {
                attr[r].font = .system(size: 12.5, weight: .medium)
                attr[r].foregroundColor = isSelected ? .white.opacity(0.95) : GramgramPalette.primaryLabel.opacity(0.82)
            }
        }

        let rawTokens = query
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }

        for token in rawTokens {
            var searchRange = fullString.startIndex..<fullString.endIndex
            while let found = fullString.range(
                of: token,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: searchRange
            ) {
                if let attrLower = AttributedString.Index(found.lowerBound, within: attr),
                   let attrUpper = AttributedString.Index(found.upperBound, within: attr)
                {
                    attr[attrLower..<attrUpper].foregroundColor = matchColor
                    attr[attrLower..<attrUpper].font = .system(size: 12.5, weight: .semibold)
                }
                searchRange = found.upperBound..<fullString.endIndex
            }
        }

        return attr
    }
}
