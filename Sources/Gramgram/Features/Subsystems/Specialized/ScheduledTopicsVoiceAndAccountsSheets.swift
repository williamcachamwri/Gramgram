import AppKit
import Observation
import SwiftUI

// MARK: - 1. Multi-Account Session Manager (Up to 4 Independent TDLib Accounts — P2.9)

public struct AccountSlotSummary: Identifiable, Codable, Equatable, Sendable {
    public var slot: Int
    public var userId: Int64
    public var fullName: String
    public var username: String
    public var phoneNumber: String

    public var id: Int { slot }

    public var displayTitle: String {
        if !fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fullName
        }
        if !username.isEmpty {
            return "@\(username)"
        }
        if !phoneNumber.isEmpty {
            return "+\(phoneNumber)"
        }
        return "Account \(slot + 1)"
    }
}

@MainActor
@Observable
public final class AccountSessionManager {
    public static let shared = AccountSessionManager()
    public static let maxAccounts = 4
    private static let activeSlotKey = "gramgram.activeAccountSlot"
    private static let accountsRegistryKey = "gramgram.accountsRegistry.v1"

    public private(set) var activeSlot: Int
    public private(set) var knownAccounts: [AccountSlotSummary] = []
    public var activeStore: GramgramStore

    private init() {
        let defaults = UserDefaults.standard
        let savedSlot = max(0, min(Self.maxAccounts - 1, defaults.integer(forKey: Self.activeSlotKey)))
        self.activeSlot = savedSlot
        if let raw = defaults.data(forKey: Self.accountsRegistryKey),
           let decoded = try? JSONDecoder().decode([AccountSlotSummary].self, from: raw)
        {
            self.knownAccounts = decoded
        }
        let initialStore = GramgramStore(accountSlot: savedSlot)
        self.activeStore = initialStore
        MacNotificationManager.shared.configure(with: initialStore)
        syncCurrentUserIntoRegistry(from: initialStore)
    }

    public func syncCurrentUserIntoRegistry(from store: GramgramStore) {
        guard store.accountSlot == activeSlot, let me = store.currentUser else { return }
        let entry = AccountSlotSummary(
            slot: activeSlot,
            userId: me.id,
            fullName: me.fullName,
            username: me.username,
            phoneNumber: me.phoneNumber
        )
        if let idx = knownAccounts.firstIndex(where: { $0.slot == activeSlot }) {
            if knownAccounts[idx] != entry {
                knownAccounts[idx] = entry
                persistRegistry()
            }
        } else {
            knownAccounts.append(entry)
            knownAccounts.sort { $0.slot < $1.slot }
            persistRegistry()
        }
    }

    public var nextAvailableEmptySlot: Int? {
        let usedSlots = Set(knownAccounts.map(\.slot)).union([activeSlot])
        for candidate in 0..<Self.maxAccounts where !usedSlots.contains(candidate) {
            return candidate
        }
        for candidate in 0..<Self.maxAccounts where candidate != activeSlot {
            let root = GramgramStore.tdlibDirectory(forAccountSlot: candidate)
            let sqlitePath = root.appendingPathComponent("database/db.sqlite").path
            if !FileManager.default.fileExists(atPath: sqlitePath) {
                return candidate
            }
        }
        return nil
    }

    public func switchToAccount(slot targetSlot: Int) {
        let clamped = max(0, min(Self.maxAccounts - 1, targetSlot))
        guard clamped != activeSlot else { return }

        syncCurrentUserIntoRegistry(from: activeStore)
        let previousStore = activeStore
        previousStore.flushDiskCacheSynchronously()

        activeSlot = clamped
        UserDefaults.standard.set(clamped, forKey: Self.activeSlotKey)

        let nextStore = GramgramStore(accountSlot: clamped)
        activeStore = nextStore
        MacNotificationManager.shared.configure(with: nextStore)

        Task { @MainActor in
            await previousStore.shutdown()
        }
    }

    public func addNewAccountSlot() {
        guard let slot = nextAvailableEmptySlot else { return }
        switchToAccount(slot: slot)
    }

    private func persistRegistry() {
        if let encoded = try? JSONEncoder().encode(knownAccounts) {
            UserDefaults.standard.set(encoded, forKey: Self.accountsRegistryKey)
        }
    }
}

// MARK: - 2. GramgramStore Extensions for Forum Topic CRUD (P1.6), Prefetcher (P1.8), Voice Chat & Secret Chats (P2.10)

public struct GroupCallParticipantItem: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let displayName: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isMuted: Bool
    public let isSpeaking: Bool
    public let isCurrentUser: Bool
}

public struct ActiveGroupCallSnapshot: Equatable, Sendable {
    public var groupCallId: Int32
    public var title: String
    public var participantCount: Int
    public var isJoined: Bool
    public var isMuted: Bool
    public var canBeManaged: Bool
    public var inviteLink: String
    public var participants: [GroupCallParticipantItem]
}

extension GramgramStore {
    public static func tdlibDirectory(forAccountSlot slot: Int) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folderName = (slot <= 0) ? "Gramgram/tdlib" : "Gramgram/tdlib-slot-\(slot)"
        let dir = appSupport.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: P1.8 Viewport Media Thumbnail Prefetcher

    internal func prefetchViewportMediaThumbnails(for messages: ArraySlice<ChatMessage>) {
        for msg in messages {
            guard msg.selfDestructSeconds == nil else { continue }
            switch msg.content {
            case .photo(let photo, _):
                if let prev = photo.previewVariant, localFileURLs[prev.fileId] == nil {
                    downloadFile(fileId: prev.fileId, priority: 14)
                }
            case .video(let video, _):
                if let tid = video.thumbnailFileId, localFileURLs[tid] == nil {
                    downloadFile(fileId: tid, priority: 14)
                }
            case .animation(let anim, _):
                if let tid = anim.thumbnailFileId, localFileURLs[tid] == nil {
                    downloadFile(fileId: tid, priority: 12)
                }
            case .sticker(let st), .animatedEmoji(let st, _):
                if let tid = st.thumbnailFileId, localFileURLs[tid] == nil {
                    downloadFile(fileId: tid, priority: 14)
                } else if st.format == .webp, localFileURLs[st.fileId] == nil {
                    downloadFile(fileId: st.fileId, priority: 14)
                }
            default:
                break
            }
        }
    }

    // MARK: P1.6 Forum Topic CRUD (`createForumTopic`, `editForumTopic`, `toggleForumTopicIsClosed`, `toggleForumTopicIsPinned`, `deleteForumTopic`)

    public func createNewForumTopic(
        chatId: Int64,
        name: String,
        iconColorRGB: Int32,
        customEmojiId: Int64 = 0
    ) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let iconSpec: TDJSON = [
            "@type": "forumTopicIcon",
            "color": .int(Int64(iconColorRGB)),
            "custom_emoji_id": .int(customEmojiId)
        ]
        let created = try await engine.send([
            "@type": "createForumTopic",
            "chat_id": .int(chatId),
            "name": .string(trimmed),
            "is_name_implicit": false,
            "icon": iconSpec
        ])
        loadedForumTopicChatIds.remove(chatId)
        await loadForumTopics(for: chatId)
        if let newTopicId = created["forum_topic_id"].int64Value ?? created["message_thread_id"].int64Value, newTopicId != 0 {
            selectForumTopic(newTopicId)
        }
    }

    public func editExistingForumTopic(
        chatId: Int64,
        topicId: Int64,
        name: String,
        editIconCustomEmoji: Bool = false,
        customEmojiId: Int64 = 0
    ) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = try await engine.send([
            "@type": "editForumTopic",
            "chat_id": .int(chatId),
            "forum_topic_id": .int(topicId),
            "name": .string(trimmed),
            "edit_icon_custom_emoji": .bool(editIconCustomEmoji),
            "icon_custom_emoji_id": .int(customEmojiId)
        ])
        loadedForumTopicChatIds.remove(chatId)
        await loadForumTopics(for: chatId)
    }

    public func toggleForumTopicClosedState(chatId: Int64, topic: ForumTopicSummary) async {
        _ = try? await engine.send([
            "@type": "toggleForumTopicIsClosed",
            "chat_id": .int(chatId),
            "forum_topic_id": .int(topic.id),
            "is_closed": .bool(!topic.isClosed)
        ])
        loadedForumTopicChatIds.remove(chatId)
        await loadForumTopics(for: chatId)
    }

    public func toggleForumTopicPinnedState(chatId: Int64, topic: ForumTopicSummary) async {
        _ = try? await engine.send([
            "@type": "toggleForumTopicIsPinned",
            "chat_id": .int(chatId),
            "forum_topic_id": .int(topic.id),
            "is_pinned": .bool(!topic.isPinned)
        ])
        loadedForumTopicChatIds.remove(chatId)
        await loadForumTopics(for: chatId)
    }

    public func deleteForumTopic(chatId: Int64, topicId: Int64) async {
        _ = try? await engine.send([
            "@type": "deleteForumTopic",
            "chat_id": .int(chatId),
            "forum_topic_id": .int(topicId)
        ])
        if selectedForumTopicId == topicId {
            selectForumTopic(nil)
        }
        loadedForumTopicChatIds.remove(chatId)
        await loadForumTopics(for: chatId)
    }

    // MARK: P2.10 Secret Chats (`createNewSecretChat`, `createSecretChat`, `closeSecretChat`, Handshake Queue & Key Fingerprint)

    internal static func parseSecretChatLifecycleState(_ stateNode: TDJSON) -> SecretChatLifecycleState {
        switch stateNode.typeName {
        case "secretChatStatePending": .pending
        case "secretChatStateClosed": .closed
        default: .ready
        }
    }

    internal func materializeSecretChatIfNeeded(secretChatId: Int32) async {
        guard secretChatId != 0 else { return }
        if dialogsById.values.contains(where: { $0.secretChatId == secretChatId }) {
            return
        }
        if let chatJson = try? await engine.send([
            "@type": "createSecretChat",
            "secret_chat_id": .int(Int64(secretChatId))
        ]) {
            ingestChat(chatJson)
            rebuildFilteredDialogs()
        }
    }

    public func refreshSecretChatState(secretChatId: Int32, chatId: Int64? = nil) async {
        guard secretChatId != 0,
              let sc = try? await engine.send([
                  "@type": "getSecretChat",
                  "secret_chat_id": .int(Int64(secretChatId))
              ])
        else { return }
        secretChatsById[secretChatId] = sc
        let nextState = Self.parseSecretChatLifecycleState(sc["state"])
        let nextCanSend = (nextState != .closed)
        var didMutate = false
        for (cid, var d) in dialogsById where d.secretChatId == secretChatId || cid == chatId {
            guard d.kind == .secretChat else { continue }
            if d.secretChatState != nextState || d.canSendMessages != nextCanSend {
                d.secretChatState = nextState
                d.canSendMessages = nextCanSend
                dialogsById[cid] = d
                if selectedChatId == cid { selectedDialog = d }
                didMutate = true
            }
            if nextState == .ready, !(pendingSecretChatOutboxByChatId[cid] ?? []).isEmpty {
                await flushPendingSecretChatOutbox(for: cid)
            }
        }
        if didMutate {
            rebuildFilteredDialogs()
        }
    }

    internal func flushPendingSecretChatOutbox(for chatId: Int64) async {
        guard let queued = pendingSecretChatOutboxByChatId.removeValue(forKey: chatId),
              !queued.isEmpty
        else { return }

        for item in queued {
            switch item {
            case .text(let tempId, let text, let replyId, let quoteText):
                await dispatchPreparedTextRPC(
                    trimmed: text,
                    targetChatId: chatId,
                    replyToMessageId: replyId,
                    replyQuoteText: quoteText,
                    tempId: tempId
                )
            case .sticker(let tempId, let sticker, let replyId):
                await sendSticker(
                    stickerFileId: sticker.fileId,
                    thumbnailFileId: sticker.thumbnailFileId,
                    width: sticker.width,
                    height: sticker.height,
                    emoji: sticker.emoji,
                    chatId: chatId,
                    explicitReplyToMessageId: replyId,
                    replacingTempId: tempId
                )
            }
        }
    }

    public func startSecretChat(withUserId userId: Int64, forceCreateNew: Bool = false) async {
        guard userId != 0 else { return }
        // Reuse an already active `.ready` (or `.pending`) Secret Chat with this user unless explicitly creating a new one
        if !forceCreateNew {
            if let existingReady = dialogsById.values.first(where: {
                $0.kind == .secretChat && $0.peerId == userId && $0.secretChatState == .ready
            }) ?? dialogsById.values.first(where: {
                $0.kind == .secretChat && $0.peerId == userId && $0.secretChatState == .pending
            }) {
                withAnimation(.spring(duration: 0.28, bounce: 0.0)) {
                    selectedChatId = existingReady.id
                }
                return
            }
        }

        do {
            let chatJson = try await engine.send([
                "@type": "createNewSecretChat",
                "user_id": .int(userId)
            ])
            ingestChat(chatJson)
            if let scId = chatJson["type"]["secret_chat_id"].int32Value,
               let cid = chatJson["id"].int64Value,
               scId != 0, cid != 0
            {
                await refreshSecretChatState(secretChatId: scId, chatId: cid)
            }
            rebuildFilteredDialogs()
            if let cid = chatJson["id"].int64Value, cid != 0 {
                withAnimation(.spring(duration: 0.28, bounce: 0.0)) {
                    selectedChatId = cid
                }
            }
        } catch {
            presentNativeAlert(title: "Secret Chat", message: error.message)
        }
    }

    public func closeActiveSecretChat(chatId: Int64) async {
        guard let scId = dialogsById[chatId]?.secretChatId, scId != 0 else { return }
        _ = try? await engine.send([
            "@type": "closeSecretChat",
            "secret_chat_id": .int(Int64(scId))
        ])
        await refreshSecretChatState(secretChatId: scId, chatId: chatId)
        showTransientStatus("Secret chat closed")
    }

    public func fetchSecretChatKeyHashHex(secretChatId: Int32) async -> String? {
        guard secretChatId != 0,
              let sc = try? await engine.send([
                  "@type": "getSecretChat",
                  "secret_chat_id": .int(Int64(secretChatId))
              ])
        else {
            return nil
        }
        if let b64 = sc["key_hash"].stringValue, !b64.isEmpty, let data = Data(base64Encoded: b64), !data.isEmpty {
            return data.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
        }
        let stateName = sc["state"].typeName ?? "secretChatStateReady"
        return stateName == "secretChatStatePending" ? "Waiting for peer to come online…" : "End-to-End Encrypted"
    }

    // MARK: P2.10 Group Voice Chat / Live Stream (`createVideoChat`, `getGroupCall`, `leaveGroupCall`, `endGroupCall`)

    public func loadOrStartGroupCallSnapshot(chatId: Int64, createIfMissing: Bool = false) async -> ActiveGroupCallSnapshot? {
        var callId = dialogsById[chatId]?.activeGroupCallId ?? 0
        if callId == 0,
           let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)])
        {
            ingestChat(chatJson)
            callId = chatJson["video_chat"]["group_call_id"].int32Value ?? 0
        }
        if callId == 0 && createIfMissing {
            if let created = try? await engine.send([
                "@type": "createVideoChat",
                "chat_id": .int(chatId),
                "title": .string(dialogsById[chatId]?.title ?? "Voice Chat"),
                "start_date": 0,
                "is_rtmp_stream": false
            ]) {
                callId = created["group_call_id"].int32Value ?? Int32(created["id"].int64Value ?? 0)
                if var d = dialogsById[chatId], callId != 0 {
                    d.activeGroupCallId = callId
                    dialogsById[chatId] = d
                    if selectedChatId == chatId { selectedDialog = d }
                }
            }
        }
        guard callId != 0,
              let gc = try? await engine.send([
                  "@type": "getGroupCall",
                  "group_call_id": .int(Int64(callId))
              ])
        else {
            return nil
        }

        _ = try? await engine.send([
            "@type": "loadGroupCallParticipants",
            "group_call_id": .int(Int64(callId)),
            "limit": 30
        ])

        let updatedGc = (try? await engine.send([
            "@type": "getGroupCall",
            "group_call_id": .int(Int64(callId))
        ])) ?? gc

        var inviteURL = ""
        if let linkResp = try? await engine.send([
            "@type": "getVideoChatInviteLink",
            "group_call_id": .int(Int64(callId)),
            "can_self_unmute": true
        ]) {
            inviteURL = linkResp["url"].stringValue ?? ""
        }

        var participants: [GroupCallParticipantItem] = []
        for sp in (updatedGc["recent_speakers"].arrayValue ?? []) {
            let pid = sp["participant_id"]["user_id"].int64Value ?? sp["participant_id"]["chat_id"].int64Value ?? 0
            guard pid != 0 else { continue }
            let u = usersById[pid]
            let c = dialogsById[pid]
            participants.append(
                GroupCallParticipantItem(
                    id: pid,
                    displayName: u?.fullName ?? c?.title ?? "Participant",
                    avatarFileId: u?.avatarFileId ?? c?.avatarFileId,
                    colorSlot: u?.colorSlot ?? c?.colorSlot ?? .from(peerId: pid),
                    isMuted: false,
                    isSpeaking: sp["is_speaking"].boolValue ?? false,
                    isCurrentUser: pid == currentUser?.id
                )
            )
        }
        if participants.isEmpty, let me = currentUser {
            participants.append(
                GroupCallParticipantItem(
                    id: me.id,
                    displayName: me.fullName,
                    avatarFileId: me.avatarFileId,
                    colorSlot: me.colorSlot,
                    isMuted: false,
                    isSpeaking: false,
                    isCurrentUser: true
                )
            )
        }

        return ActiveGroupCallSnapshot(
            groupCallId: callId,
            title: updatedGc["title"].stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? (dialogsById[chatId]?.title ?? "Voice Chat"),
            participantCount: max(participants.count, updatedGc["participant_count"].intValue ?? 1),
            isJoined: updatedGc["is_joined"].boolValue ?? true,
            isMuted: false,
            canBeManaged: updatedGc["can_be_managed"].boolValue ?? effectivePermissions(for: chatId).canManageVideoChats,
            inviteLink: inviteURL,
            participants: participants
        )
    }

    public func toggleGroupCallMicMuted(groupCallId: Int32, isMuted: Bool) async {
        guard groupCallId != 0, let myId = currentUser?.id else { return }
        _ = try? await engine.send([
            "@type": "toggleGroupCallParticipantIsMuted",
            "group_call_id": .int(Int64(groupCallId)),
            "participant_id": [
                "@type": "messageSenderUser",
                "user_id": .int(myId)
            ],
            "is_muted": .bool(isMuted)
        ])
    }

    public func endOrLeaveGroupCall(groupCallId: Int32, endForEveryone: Bool, chatId: Int64) async {
        if endForEveryone {
            _ = try? await engine.send([
                "@type": "endGroupCall",
                "group_call_id": .int(Int64(groupCallId))
            ])
            if var d = dialogsById[chatId] {
                d.activeGroupCallId = nil
                dialogsById[chatId] = d
                if selectedChatId == chatId { selectedDialog = d }
            }
        } else {
            _ = try? await engine.send([
                "@type": "leaveGroupCall",
                "group_call_id": .int(Int64(groupCallId))
            ])
        }
    }
}

// MARK: - 3. Scheduled Messages Queue Sheet (`P1.7`)

public struct ScheduledMessagesSheetView: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64

    @State private var messages: [ChatMessage] = []
    @State private var isLoading = true
    @State private var reschedulingMessage: ChatMessage?
    @State private var rescheduleDate: Date = Date().addingTimeInterval(3600)

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(store: GramgramStore, chatId: Int64) {
        self.store = store
        self.chatId = chatId
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Scheduled Messages", systemImage: "calendar.badge.clock")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider().opacity(0.4)

            if isLoading {
                VStack {
                    Spacer()
                    ProgressView("Loading scheduled messages…")
                    Spacer()
                }
            } else if messages.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("No Scheduled Messages")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Text("Use the + button → Send Later in the composer to schedule messages.")
                        .font(.system(size: 12))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(messages) { msg in
                            scheduledRow(msg)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 460, height: 480)
        .task {
            await reloadQueue()
        }
        .popover(item: $reschedulingMessage) { target in
            VStack(alignment: .leading, spacing: 10) {
                Text("Reschedule Message")
                    .font(.system(size: 13, weight: .semibold))
                DatePicker(
                    "New Time",
                    selection: $rescheduleDate,
                    in: Date().addingTimeInterval(60)...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                HStack {
                    Button("Cancel") { reschedulingMessage = nil }
                        .buttonStyle(.glass)
                    Spacer()
                    Button("Save") {
                        let newDate = rescheduleDate
                        reschedulingMessage = nil
                        Task {
                            await store.rescheduleMessage(chatId: chatId, messageId: target.id, newDate: newDate)
                            await reloadQueue()
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(GramgramPalette.iMessageBlue)
                }
            }
            .padding(14)
            .frame(width: 250)
        }
    }

    private func scheduledRow(_ msg: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    msg.timestamp.formatted(date: .abbreviated, time: .shortened),
                    systemImage: "clock.fill"
                )
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)

                Spacer()

                Button("Send Now") {
                    Task {
                        await store.sendScheduledMessageNow(chatId: chatId, messageId: msg.id)
                        await reloadQueue()
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .controlSize(.small)

                Button {
                    rescheduleDate = max(Date().addingTimeInterval(300), msg.timestamp)
                    reschedulingMessage = msg
                } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Reschedule…")

                Button(role: .destructive) {
                    Task {
                        await store.deleteMessages(chatId: chatId, messageIds: [msg.id], revoke: true)
                        await reloadQueue()
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GramgramPalette.destructive)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Delete Scheduled Message")
            }

            Text(msg.text.isEmpty ? (msg.content.sidebarMediaBadge ?? "Attachment") : msg.text)
                .font(.system(size: 13))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04))
        )
    }

    private func reloadQueue() async {
        isLoading = true
        messages = await store.fetchScheduledMessages(for: chatId)
        isLoading = false
        if messages.isEmpty, var d = store.dialogsById[chatId] {
            d.hasScheduledMessages = false
            store.dialogsById[chatId] = d
            if store.selectedChatId == chatId { store.selectedDialog = d }
        }
    }
}

// MARK: - 4. Forum Topic Create / Edit Sheet (`P1.6`)

public struct ForumTopicEditorSheetView: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64
    public let editingTopic: ForumTopicSummary?

    private static let iconColors: [Int32] = [
        0x6FB9F0, 0xFFD67E, 0xCB86DB, 0x8EEE98, 0xFF93B2, 0xFB6F5F
    ]

    @State private var topicName: String = ""
    @State private var selectedColorRGB: Int32 = 0x6FB9F0
    @State private var isSaving = false
    @State private var errorMessage: String?

    @Environment(\.dismiss) private var dismiss

    public init(store: GramgramStore, chatId: Int64, editingTopic: ForumTopicSummary? = nil) {
        self.store = store
        self.chatId = chatId
        self.editingTopic = editingTopic
        self._topicName = State(initialValue: editingTopic?.name ?? "")
        self._selectedColorRGB = State(initialValue: editingTopic?.iconColorRGB ?? 0x6FB9F0)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(editingTopic == nil ? "New Forum Topic" : "Edit Topic")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                Circle()
                    .fill(ForumTopicsFloatingBar.topicTintColor(rgb: selectedColorRGB).opacity(0.20))
                    .frame(width: 44, height: 44)
                    .overlay {
                        Text(String(topicName.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased().isEmpty ? "#" : String(topicName.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(ForumTopicsFloatingBar.topicTintColor(rgb: selectedColorRGB))
                    }

                TextField("Topic name…", text: $topicName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13.5))
            }

            if editingTopic == nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Icon Color")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                    HStack(spacing: 10) {
                        ForEach(Self.iconColors, id: \.self) { rgb in
                            let tint = ForumTopicsFloatingBar.topicTintColor(rgb: rgb)
                            Button {
                                selectedColorRGB = rgb
                            } label: {
                                Circle()
                                    .fill(tint)
                                    .frame(width: 26, height: 26)
                                    .overlay {
                                        if selectedColorRGB == rgb {
                                            Circle().strokeBorder(.white, lineWidth: 2.2)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.destructive)
            }

            Spacer(minLength: 0)

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass)
                Spacer()
                Button(editingTopic == nil ? "Create Topic" : "Save") {
                    saveTopic()
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .disabled(topicName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
            }
        }
        .padding(20)
        .frame(width: 380, height: editingTopic == nil ? 250 : 196)
    }

    private func saveTopic() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                if let topic = editingTopic {
                    try await store.editExistingForumTopic(
                        chatId: chatId,
                        topicId: topic.id,
                        name: topicName
                    )
                } else {
                    try await store.createNewForumTopic(
                        chatId: chatId,
                        name: topicName,
                        iconColorRGB: selectedColorRGB
                    )
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

// MARK: - 5. Group Voice Chat / Live Stream Sheet (`P2.10`)

public struct GroupVoiceChatSheetView: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64

    @State private var snapshot: ActiveGroupCallSnapshot?
    @State private var isLoading = true
    @State private var isLocalMicMuted = true
    @State private var isInvitePopoverPresented = false
    @State private var inviteSearchQuery = ""
    @State private var selectedInviteIds: Set<Int64> = []

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(store: GramgramStore, chatId: Int64) {
        self.store = store
        self.chatId = chatId
    }

    public var body: some View {
        let canStart = store.effectivePermissions(for: chatId).canManageVideoChats

        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 9, height: 9)
                    Text(snapshot?.title ?? (store.dialogsById[chatId]?.title ?? "Voice Chat"))
                        .font(.system(size: 16, weight: .bold))
                }
                Spacer()
                if let snap = snapshot {
                    Button {
                        if store.contacts.isEmpty {
                            Task { await store.loadContacts() }
                        }
                        inviteSearchQuery = ""
                        selectedInviteIds.removeAll()
                        isInvitePopoverPresented.toggle()
                    } label: {
                        Label("Add People", systemImage: "person.badge.plus")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .popover(isPresented: $isInvitePopoverPresented, arrowEdge: .bottom) {
                        groupCallInvitePopover(snap: snap)
                    }
                }
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider().opacity(0.4)

            if isLoading {
                VStack {
                    Spacer()
                    ProgressView("Connecting to Voice Chat…")
                    Spacer()
                }
            } else if let snap = snapshot {
                ScrollView {
                    VStack(spacing: 10) {
                        Text("\(snap.participantCount) listening")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .padding(.top, 6)

                        ForEach(snap.participants) { p in
                            HStack(spacing: 10) {
                                PeerAvatarView(
                                    peerID: p.id,
                                    title: p.displayName,
                                    avatarURL: store.fileURL(for: p.avatarFileId),
                                    size: 36,
                                    overridePalette: TelegramPeerColor(slot: p.colorSlot),
                                    isDecorative: true
                                )
                                .overlay {
                                    if p.isSpeaking {
                                        Circle().strokeBorder(Color.green, lineWidth: 2)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.displayName)
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text(p.isSpeaking ? "Speaking" : "Listening")
                                        .font(.system(size: 11))
                                        .foregroundStyle(p.isSpeaking ? Color.green : GramgramPalette.secondaryLabel)
                                }

                                Spacer()

                                Image(systemName: (p.isCurrentUser ? isLocalMicMuted : p.isMuted) ? "mic.slash.fill" : "waveform")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle((p.isCurrentUser ? isLocalMicMuted : p.isMuted) ? GramgramPalette.secondaryLabel : Color.green)
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04))
                            )
                        }
                    }
                    .padding(16)
                }

                Divider().opacity(0.4)

                HStack(spacing: 14) {
                    if !snap.inviteLink.isEmpty {
                        Button {
                            store.copyToPasteboard(snap.inviteLink)
                        } label: {
                            Label("Copy Invite Link", systemImage: "link")
                        }
                        .buttonStyle(.glass)
                    }

                    Spacer()

                    Button {
                        let nextMuted = !isLocalMicMuted
                        isLocalMicMuted = nextMuted
                        Task {
                            await store.toggleGroupCallMicMuted(groupCallId: snap.groupCallId, isMuted: nextMuted)
                        }
                    } label: {
                        Label(isLocalMicMuted ? "Unmute" : "Mute", systemImage: isLocalMicMuted ? "mic.slash.fill" : "mic.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(isLocalMicMuted ? .gray : Color.green)

                    if snap.canBeManaged {
                        Menu("Leave") {
                            Button("Leave Voice Chat") {
                                Task {
                                    await store.endOrLeaveGroupCall(groupCallId: snap.groupCallId, endForEveryone: false, chatId: chatId)
                                    dismiss()
                                }
                            }
                            Button("End Voice Chat for Everyone", role: .destructive) {
                                Task {
                                    await store.endOrLeaveGroupCall(groupCallId: snap.groupCallId, endForEveryone: true, chatId: chatId)
                                    dismiss()
                                }
                            }
                        }
                        .menuStyle(.button)
                        .buttonStyle(.glass)
                        .tint(GramgramPalette.destructive)
                    } else {
                        Button("Leave", role: .destructive) {
                            Task {
                                await store.endOrLeaveGroupCall(groupCallId: snap.groupCallId, endForEveryone: false, chatId: chatId)
                                dismiss()
                            }
                        }
                        .buttonStyle(.glass)
                        .tint(GramgramPalette.destructive)
                    }
                }
                .padding(16)
            } else {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                    Text("No Active Voice Chat")
                        .font(.system(size: 15, weight: .semibold))
                    if canStart {
                        Button("Start Voice Chat") {
                            isLoading = true
                            Task {
                                snapshot = await store.loadOrStartGroupCallSnapshot(chatId: chatId, createIfMissing: true)
                                isLoading = false
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .tint(GramgramPalette.iMessageBlue)
                    } else {
                        Text("Only group or channel administrators with Manage Voice Chats permission can start one.")
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                    }
                    Spacer()
                }
            }
        }
        .frame(width: 420, height: 440)
        .task {
            let hasActive = (store.dialogsById[chatId]?.activeGroupCallId ?? 0) != 0
            snapshot = await store.loadOrStartGroupCallSnapshot(
                chatId: chatId,
                createIfMissing: !hasActive && canStart
            )
            if snapshot != nil {
                TelegramCallSoundPlayer.shared.playOneShot("group_call_start")
            }
            isLoading = false
        }
    }

    private func groupCallInvitePopover(snap: ActiveGroupCallSnapshot) -> some View {
        let alreadyInCall = Set(snap.participants.map(\.id))
        let q = inviteSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let pool = store.contacts.filter { !$0.isBot && !alreadyInCall.contains($0.id) }
        let filtered = q.isEmpty ? pool : pool.filter {
            $0.fullName.localizedCaseInsensitiveContains(q) || $0.username.localizedCaseInsensitiveContains(q)
        }

        return VStack(alignment: .leading, spacing: 10) {
            Text("Invite to Voice Chat")
                .font(.system(size: 13.5, weight: .semibold))

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Search contacts…", text: $inviteSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.primary.opacity(0.08), in: Capsule())

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filtered.prefix(40)) { person in
                        let chosen = selectedInviteIds.contains(person.id)
                        Button {
                            if chosen {
                                selectedInviteIds.remove(person.id)
                            } else {
                                selectedInviteIds.insert(person.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                PeerAvatarView(
                                    peerID: person.id,
                                    title: person.fullName,
                                    avatarURL: store.fileURL(for: person.avatarFileId),
                                    size: 28,
                                    overridePalette: TelegramPeerColor(slot: person.colorSlot),
                                    isDecorative: true
                                )
                                Text(person.fullName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(chosen ? GramgramPalette.iMessageBlue : GramgramPalette.tertiaryLabel)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 180)

            HStack {
                Spacer()
                Button("Invite") {
                    let ids = Array(selectedInviteIds)
                    isInvitePopoverPresented = false
                    Task {
                        await store.inviteParticipantsToGroupCall(groupCallId: snap.groupCallId, userIds: ids)
                        snapshot = await store.loadOrStartGroupCallSnapshot(chatId: chatId, createIfMissing: false)
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .controlSize(.small)
                .disabled(selectedInviteIds.isEmpty)
            }
        }
        .padding(12)
        .frame(width: 264)
    }
}
