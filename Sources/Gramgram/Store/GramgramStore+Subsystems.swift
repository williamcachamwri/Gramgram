import AVFoundation
import Foundation

/// `tdesktop` VoIP & Group Call sound player (`calls_instance.cpp:132`, `calls_call.cpp:759`) playing and
/// `call_incoming.mp3`, `call_outgoing.mp3`, `call_connect.mp3`, `call_busy.mp3`, `call_end.mp3`, `group_call_start.mp3`.
@MainActor
public final class TelegramCallSoundPlayer {
    public static let shared = TelegramCallSoundPlayer()

    private var loopingRingtonePlayer: AVAudioPlayer?
    private var activeLoopingName: String?
    private var oneShotPlayer: AVAudioPlayer?

    private init() {}

    private func resolveSoundURL(named baseName: String) -> URL? {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Sounds/\(baseName).mp3"),
           FileManager.default.fileExists(atPath: bundled.path)
        {
            return bundled
        }
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/Sounds/\(baseName).mp3")
        if FileManager.default.fileExists(atPath: cwdURL.path) {
            return cwdURL
        }
        return nil
    }

    public func startLoopingRingtone(isOutgoing: Bool) {
        guard !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled else { return }
        let targetName = isOutgoing ? "call_outgoing" : "call_incoming"
        if activeLoopingName == targetName, loopingRingtonePlayer?.isPlaying == true {
            return
        }
        stopLoopingRingtone()
        guard let url = resolveSoundURL(named: targetName),
              let player = try? AVAudioPlayer(contentsOf: url)
        else { return }
        player.numberOfLoops = -1
        player.volume = isOutgoing ? 0.65 : 0.85
        player.prepareToPlay()
        player.play()
        loopingRingtonePlayer = player
        activeLoopingName = targetName
    }

    public func stopLoopingRingtone() {
        loopingRingtonePlayer?.stop()
        loopingRingtonePlayer = nil
        activeLoopingName = nil
    }

    public func playOneShot(_ soundName: String, volume: Float = 0.72) {
        guard !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled else { return }
        guard let url = resolveSoundURL(named: soundName),
              let player = try? AVAudioPlayer(contentsOf: url)
        else { return }
        player.numberOfLoops = 0
        player.volume = volume
        player.prepareToPlay()
        player.play()
        oneShotPlayer = player
    }
}

extension GramgramStore {
    // MARK: - Contacts & Group / Channel Creation

    /// Loads the user's real Telegram contacts (`getContacts`).
    public func loadContacts() async {
        guard authState.isReady,
              let resp = try? await engine.send(["@type": "getContacts"])
        else {
            return
        }
        let ids = resp["user_ids"].arrayValue?.compactMap(\.int64Value) ?? []
        var resolved: [TelegramUserProfile] = []
        for uid in ids {
            if let existing = usersById[uid] {
                resolved.append(existing)
            } else if let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                      let parsed = TDLibMapper.parseUser(uJson) {
                usersById[uid] = parsed
                resolved.append(parsed)
            }
        }
        contacts = resolved.sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
    }

    /// Imports / adds a contact by phone number (`importContacts`).
    public func addContact(phoneNumber: String, firstName: String, lastName: String = "") async throws {
        _ = try await engine.send([
            "@type": "importContacts",
            "contacts": .array([
                [
                    "@type": "contact",
                    "phone_number": .string(phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "first_name": .string(firstName.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "last_name": .string(lastName.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "vcard": "",
                    "user_id": 0
                ]
            ])
        ])
        await loadContacts()
    }

    /// Removes contacts (`removeContacts`).
    public func removeContacts(userIds: [Int64]) async {
        guard userIds.isEmpty == false else { return }
        _ = try? await engine.send([
            "@type": "removeContacts",
            "user_ids": .array(userIds.map { .int($0) })
        ])
        let removedSet = Set(userIds)
        contacts.removeAll { removedSet.contains($0.id) }
    }

    /// Opens or creates a private conversation with `userId` (`createPrivateChat`) and selects it.
    @discardableResult
    public func openPrivateChat(userId: Int64) async -> Int64? {
        guard let chatJson = try? await engine.send([
            "@type": "createPrivateChat",
            "user_id": .int(userId),
            "force": false
        ]),
        let chatId = chatJson["id"].int64Value
        else {
            return nil
        }
        ingestChat(chatJson)
        selectedChatId = chatId
        return chatId
    }

    /// Creates a new basic group chat (`createNewBasicGroupChat`) and selects it.
    @discardableResult
    public func createBasicGroup(title: String, userIds: [Int64]) async throws -> Int64 {
        let resp = try await engine.send([
            "@type": "createNewBasicGroupChat",
            "user_ids": .array(userIds.map { .int($0) }),
            "title": .string(title.trimmingCharacters(in: .whitespacesAndNewlines)),
            "message_auto_delete_time": 0
        ])
        let chatId = resp["chat_id"].int64Value ?? resp["id"].int64Value ?? 0
        if chatId != 0, let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
            ingestChat(chatJson)
            selectedChatId = chatId
        }
        return chatId
    }

    /// Creates a new supergroup or broadcast channel (`createNewSupergroupChat`) and optionally invites
    /// `memberUserIds`.
    @discardableResult
    public func createSupergroupOrChannel(
        title: String,
        description: String,
        isChannel: Bool,
        isForum: Bool = false,
        memberUserIds: [Int64] = []
    ) async throws -> Int64 {
        let chatJson = try await engine.send([
            "@type": "createNewSupergroupChat",
            "title": .string(title.trimmingCharacters(in: .whitespacesAndNewlines)),
            "is_forum": .bool(isForum),
            "is_channel": .bool(isChannel),
            "description": .string(description.trimmingCharacters(in: .whitespacesAndNewlines)),
            "message_auto_delete_time": 0,
            "for_import": false
        ])
        let chatId = chatJson["id"].int64Value ?? 0
        if chatId != 0 {
            ingestChat(chatJson)
            if memberUserIds.isEmpty == false {
                _ = try? await engine.send([
                    "@type": "addChatMembers",
                    "chat_id": .int(chatId),
                    "user_ids": .array(memberUserIds.map { .int($0) })
                ])
            }
            selectedChatId = chatId
        }
        return chatId
    }

    // MARK: - Chat Folder Editor (`getChatFolder` / `createChatFolder` / `editChatFolder` / `deleteChatFolder`)

    /// Fetches detailed criteria for `folderId` (`getChatFolder`).
    public func fetchChatFolderDetail(folderId: Int32) async -> ChatFolderDetail? {
        guard let resp = try? await engine.send([
            "@type": "getChatFolder",
            "chat_folder_id": .int(Int64(folderId))
        ]) else {
            return nil
        }
        let title = resp["name"]["text"]["text"].stringValue ?? resp["title"].stringValue ?? "Folder"
        let icon = resp["icon"]["name"].stringValue ?? "Custom"
        return ChatFolderDetail(
            id: folderId,
            title: title,
            iconName: icon,
            pinnedChatIds: resp["pinned_chat_ids"].arrayValue?.compactMap(\.int64Value) ?? [],
            includedChatIds: resp["included_chat_ids"].arrayValue?.compactMap(\.int64Value) ?? [],
            excludedChatIds: resp["excluded_chat_ids"].arrayValue?.compactMap(\.int64Value) ?? [],
            excludeMuted: resp["exclude_muted"].boolValue ?? false,
            excludeRead: resp["exclude_read"].boolValue ?? false,
            excludeArchived: resp["exclude_archived"].boolValue ?? true,
            includeContacts: resp["include_contacts"].boolValue ?? false,
            includeNonContacts: resp["include_non_contacts"].boolValue ?? false,
            includeBots: resp["include_bots"].boolValue ?? false,
            includeGroups: resp["include_groups"].boolValue ?? false,
            includeChannels: resp["include_channels"].boolValue ?? false
        )
    }

    private func serializeChatFolder(_ detail: ChatFolderDetail) -> TDJSON {
        [
            "@type": "chatFolder",
            "name": [
                "@type": "chatFolderName",
                "text": [
                    "@type": "formattedText",
                    "text": .string(detail.title.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "entities": .array([])
                ],
                "animate_custom_emoji": true
            ],
            "title": .string(detail.title.trimmingCharacters(in: .whitespacesAndNewlines)),
            "icon": [
                "@type": "chatFolderIcon",
                "name": .string(detail.iconName)
            ],
            "color_id": -1,
            "is_shareable": false,
            "pinned_chat_ids": .array(detail.pinnedChatIds.map { .int($0) }),
            "included_chat_ids": .array(detail.includedChatIds.map { .int($0) }),
            "excluded_chat_ids": .array(detail.excludedChatIds.map { .int($0) }),
            "exclude_muted": .bool(detail.excludeMuted),
            "exclude_read": .bool(detail.excludeRead),
            "exclude_archived": .bool(detail.excludeArchived),
            "include_contacts": .bool(detail.includeContacts),
            "include_non_contacts": .bool(detail.includeNonContacts),
            "include_bots": .bool(detail.includeBots),
            "include_groups": .bool(detail.includeGroups),
            "include_channels": .bool(detail.includeChannels)
        ]
    }

    /// Creates a new chat folder (`createChatFolder`).
    public func createChatFolder(_ detail: ChatFolderDetail) async throws {
        _ = try await engine.send([
            "@type": "createChatFolder",
            "folder": serializeChatFolder(detail)
        ])
    }

    /// Updates an existing chat folder (`editChatFolder`).
    public func editChatFolder(folderId: Int32, _ detail: ChatFolderDetail) async throws {
        _ = try await engine.send([
            "@type": "editChatFolder",
            "chat_folder_id": .int(Int64(folderId)),
            "folder": serializeChatFolder(detail)
        ])
    }

    /// Deletes a chat folder (`deleteChatFolder`).
    public func deleteChatFolder(folderId: Int32) async throws {
        _ = try await engine.send([
            "@type": "deleteChatFolder",
            "chat_folder_id": .int(Int64(folderId)),
            "leave_chat_ids": .array([])
        ])
        if selectedChatList == .folder(id: folderId) {
            selectedChatList = .main
        }
    }

    // MARK: - Forwarding & Polls

    /// Forwards messages (`forwardMessages`) to `toChatId`, with optional comment, copy/caption controls, and
    /// custom caption override.
    public func forwardMessages(
        fromChatId: Int64,
        toChatId: Int64,
        messageIds: [Int64],
        sendCopy: Bool = false,
        removeCaption: Bool = false,
        customCaption: String? = nil,
        comment: String? = nil
    ) async throws {
        guard messageIds.isEmpty == false else { return }
        if let comment, comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            await sendText(comment, chatId: toChatId)
        }
        let resp = try await engine.send([
            "@type": "forwardMessages",
            "chat_id": .int(toChatId),
            "message_thread_id": 0,
            "from_chat_id": .int(fromChatId),
            "message_ids": .array(messageIds.map { .int($0) }),
            "send_copy": .bool(sendCopy),
            "remove_caption": .bool(removeCaption)
        ])
        let forwardedList = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        for msg in forwardedList {
            upsertMessage(msg)
        }
        if let customCaption, !customCaption.isEmpty, let firstForwarded = forwardedList.first {
            await editMessage(chatId: toChatId, messageId: firstForwarded.id, newText: customCaption)
        }
        forwardingMessages = []
        isForwardSheetPresented = false
        showTransientStatus("Forwarded to \(dialogsById[toChatId]?.title ?? "conversation")")
    }

    /// Sends an interactive regular, multiple-answer, or quiz poll (`inputMessagePoll` in TDLib 1.8.71).
    public func sendPoll(
        chatId: Int64,
        question: String,
        options: [String],
        isAnonymous: Bool = true,
        allowMultipleAnswers: Bool = false,
        isQuiz: Bool = false,
        correctOptionIndex: Int? = nil,
        quizExplanation: String? = nil,
        openPeriodSeconds: Int = 0
    ) async throws {
        let cleanOptions = options
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
        guard cleanOptions.count >= 2 else {
            throw TDLibError(code: 400, message: "A poll requires at least 2 options.")
        }

        let pollType: TDJSON = if isQuiz {
            [
                "@type": "inputPollTypeQuiz",
                "correct_option_ids": .array([.int(Int64(correctOptionIndex ?? 0))]),
                "explanation": [
                    "@type": "formattedText",
                    "text": .string(quizExplanation ?? ""),
                    "entities": .array([])
                ]
            ]
        } else {
            [
                "@type": "inputPollTypeRegular",
                "allow_adding_options": false
            ]
        }

        let formattedOptions: [TDJSON] = cleanOptions.map { opt in
            [
                "@type": "inputPollOption",
                "text": [
                    "@type": "formattedText",
                    "text": .string(opt),
                    "entities": .array([])
                ]
            ]
        }

        let sent = try await engine.send([
            "@type": "sendMessage",
            "chat_id": .int(chatId),
            "input_message_content": [
                "@type": "inputMessagePoll",
                "question": [
                    "@type": "formattedText",
                    "text": .string(question.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "entities": .array([])
                ],
                "options": .array(formattedOptions),
                "is_anonymous": .bool(isAnonymous),
                "allows_multiple_answers": .bool(!isQuiz && allowMultipleAnswers),
                "allows_revoting": .bool(!isQuiz),
                "type": pollType,
                "open_period": .int(Int64(max(0, min(openPeriodSeconds, 600)))),
                "close_date": 0,
                "is_closed": false
            ]
        ])
        if let parsed = parseMessage(sent) {
            if chatId == selectedChatId {
                recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
            }
            upsertMessage(parsed)
            if chatId == selectedChatId {
                outgoingSendScrollTrigger &+= 1
            }
        }
    }

    // MARK: - Block List, Privacy Rules & Session Call Toggle

    /// Loads blocked users and chats (`getBlockedMessageSenders`).
    public func loadBlockedSenders() async {
        guard let resp = try? await engine.send([
            "@type": "getBlockedMessageSenders",
            "block_list": ["@type": "blockListMain"],
            "offset": 0,
            "limit": 100
        ]) else {
            return
        }

        var entries: [BlockedSenderEntry] = []
        for item in resp["senders"].arrayValue ?? [] {
            let sender = item["sender_id"] != .null ? item["sender_id"] : item
            if sender.typeName == "messageSenderUser", let uid = sender["user_id"].int64Value {
                let user = usersById[uid]
                entries.append(
                    BlockedSenderEntry(
                        peerId: uid,
                        isChat: false,
                        title: user?.fullName ?? "User \(uid)",
                        handle: user.map { $0.username.isEmpty ? "" : "@\($0.username)" } ?? "",
                        avatarFileId: user?.avatarFileId,
                        colorSlot: .from(peerId: uid)
                    )
                )
            } else if sender.typeName == "messageSenderChat", let cid = sender["chat_id"].int64Value {
                let dialog = dialogsById[cid]
                entries.append(
                    BlockedSenderEntry(
                        peerId: cid,
                        isChat: true,
                        title: dialog?.title ?? "Chat \(cid)",
                        handle: dialog?.handle ?? "",
                        avatarFileId: dialog?.avatarFileId,
                        colorSlot: .from(peerId: cid)
                    )
                )
            }
        }
        blockedSenders = entries
    }

    /// Blocks or unblocks a user or chat (`setMessageSenderBlockList`).
    public func setSenderBlocked(id: Int64, isChat: Bool, isBlocked: Bool) async throws {
        let senderId: TDJSON = isChat
            ? ["@type": "messageSenderChat", "chat_id": .int(id)]
            : ["@type": "messageSenderUser", "user_id": .int(id)]
        let blockList: TDJSON = isBlocked ? ["@type": "blockListMain"] : .null

        _ = try await engine.send([
            "@type": "setMessageSenderBlockList",
            "sender_id": senderId,
            "block_list": blockList
        ])
        await loadBlockedSenders()
        if let activeChatId = selectedChatId {
            await loadActivePeerFullInfo(for: activeChatId)
        }
    }

    private func resolvePrivacySettingType(_ key: String) -> String {
        switch key {
        case "status", "userPrivacySettingShowStatus":
            "userPrivacySettingShowStatus"
        case "phone", "userPrivacySettingShowPhoneNumber":
            "userPrivacySettingShowPhoneNumber"
        case "photo", "profilePhoto", "userPrivacySettingShowProfilePhoto":
            "userPrivacySettingShowProfilePhoto"
        case "calls", "userPrivacySettingAllowCalls":
            "userPrivacySettingAllowCalls"
        case "forwards", "userPrivacySettingShowLinkInForwardedMessages":
            "userPrivacySettingShowLinkInForwardedMessages"
        case "invites", "userPrivacySettingAllowChatInvites":
            "userPrivacySettingAllowChatInvites"
        default:
            key.hasPrefix("userPrivacySetting") ? key : "userPrivacySettingShowStatus"
        }
    }

    /// Queries the current privacy rule for `settingKey` (`getUserPrivacySettingRules`).
    public func fetchPrivacyRule(settingKey: String) async -> PrivacyRuleSummary {
        let tdSetting = resolvePrivacySettingType(settingKey)
        guard let resp = try? await engine.send([
            "@type": "getUserPrivacySettingRules",
            "setting": ["@type": .string(tdSetting)]
        ]) else {
            return PrivacyRuleSummary(settingKey: settingKey, mode: .allowContacts)
        }

        let rules = resp["rules"].arrayValue ?? []
        var mode: PrivacyRuleMode = .disallowAll
        var allowedUsers = 0
        var restrictedUsers = 0

        for rule in rules {
            switch rule.typeName {
            case "userPrivacySettingRuleAllowAll":
                mode = .allowAll
            case "userPrivacySettingRuleAllowContacts":
                if mode != .allowAll { mode = .allowContacts }
            case "userPrivacySettingRuleAllowUsers":
                allowedUsers += rule["user_ids"].arrayValue?.count ?? 0
            case "userPrivacySettingRuleRestrictUsers":
                restrictedUsers += rule["user_ids"].arrayValue?.count ?? 0
            default:
                break
            }
        }
        return PrivacyRuleSummary(
            settingKey: settingKey,
            mode: mode,
            allowedUsersCount: allowedUsers,
            restrictedUsersCount: restrictedUsers
        )
    }

    /// Updates a privacy setting rule (`setUserPrivacySettingRules`).
    public func updatePrivacyRule(settingKey: String, mode: PrivacyRuleMode) async throws {
        let tdSetting = resolvePrivacySettingType(settingKey)
        let ruleType: String = switch mode {
        case .allowAll: "userPrivacySettingRuleAllowAll"
        case .allowContacts: "userPrivacySettingRuleAllowContacts"
        case .disallowAll: "userPrivacySettingRuleRestrictAll"
        }

        _ = try await engine.send([
            "@type": "setUserPrivacySettingRules",
            "setting": ["@type": .string(tdSetting)],
            "rules": [
                "@type": "userPrivacySettingRules",
                "rules": .array([["@type": .string(ruleType)]])
            ]
        ])
    }

    /// Toggles whether `sessionId` can receive incoming VoIP calls (`toggleSessionCanAcceptCalls`).
    public func toggleSessionCanAcceptCalls(sessionId: Int64, canAcceptCalls: Bool) async throws {
        _ = try await engine.send([
            "@type": "toggleSessionCanAcceptCalls",
            "session_id": .int(sessionId),
            "can_accept_calls": .bool(canAcceptCalls)
        ])
        if let idx = activeSessions.firstIndex(where: { $0.id == sessionId }) {
            activeSessions[idx].canAcceptCalls = canAcceptCalls
        }
    }

    // MARK: - Calls (`searchCallMessages`, `createCall`, `acceptCall`, `discardCall`, `updateCall`)

    /// Loads real call history messages (`searchCallMessages`).
    public func loadCallHistory(onlyMissed: Bool = false) async {
        guard authState.isReady,
              let resp = try? await engine.send([
                  "@type": "searchCallMessages",
                  "offset": "",
                  "limit": 60,
                  "only_missed": .bool(onlyMissed)
              ])
        else {
            return
        }

        var entries: [CallHistoryEntry] = []
        for rawMsg in resp["messages"].arrayValue ?? [] {
            guard let msgId = rawMsg["id"].int64Value,
                  let chatId = rawMsg["chat_id"].int64Value
            else {
                continue
            }
            let content = rawMsg["content"]
            let isOut = rawMsg["is_outgoing"].boolValue ?? false
            let isVideo = content["is_video"].boolValue ?? false
            let duration = content["duration"].intValue ?? 0
            let reasonType = content["discard_reason"]["@type"].stringValue
            let isMissed = (isOut == false) && (reasonType == "callDiscardReasonMissed" || reasonType == "callDiscardReasonDeclined")
            let dialog = dialogsById[chatId]
            let peerId = dialog?.peerId ?? chatId
            let title = dialog?.title ?? usersById[peerId]?.fullName ?? "Telegram Call"

            entries.append(
                CallHistoryEntry(
                    id: msgId,
                    chatId: chatId,
                    peerId: peerId,
                    peerTitle: title,
                    avatarFileId: dialog?.avatarFileId ?? usersById[peerId]?.avatarFileId,
                    colorSlot: .from(peerId: peerId),
                    isOutgoing: isOut,
                    isVideo: isVideo,
                    isMissed: isMissed,
                    discardReason: TDLibMapper.describeCallDiscardReason(reasonType),
                    durationSeconds: duration,
                    timestamp: Date(timeIntervalSince1970: TimeInterval(rawMsg["date"].int64Value ?? 0))
                )
            )
        }
        callHistory = entries
    }

    internal func handleCallUpdate(_ callJson: TDJSON) {
        guard let callId = callJson["id"].int32Value,
              let userId = callJson["user_id"].int64Value
        else {
            return
        }
        let stateObj = callJson["state"]
        let stateType = stateObj.typeName

        // Ignore trailing TDLib updates for a call the user already dismissed/hung up
        if dismissedCallIds.contains(callId) {
            if stateType == "callStateDiscarded" || stateType == "callStateError" {
                Task { await self.loadCallHistory() }
            }
            return
        }

        let user = usersById[userId]
        let isOut = callJson["is_outgoing"].boolValue ?? false
        let isVideo = callJson["is_video"].boolValue ?? false
        var emojis: [String] = activeCall?.emojis ?? []
        var startedAt: Date? = activeCall?.startedAt

        let phase: CallLifecyclePhase
        switch stateType {
        case "callStatePending":
            phase = .pending(
                isCreated: stateObj["is_created"].boolValue ?? false,
                isReceived: stateObj["is_received"].boolValue ?? false
            )
        case "callStateExchangingKeys":
            phase = .exchangingKeys
        case "callStateReady":
            phase = .ready
            emojis = stateObj["emojis"].arrayValue?.compactMap(\.stringValue) ?? []
            if startedAt == nil { startedAt = .now }
        case "callStateHangingUp":
            phase = .hangingUp
        case "callStateDiscarded":
            let reason = TDLibMapper.describeCallDiscardReason(stateObj["reason"]["@type"].stringValue)
            phase = .discarded(reason: reason)
        case "callStateError":
            phase = .error(message: stateObj["error"]["message"].stringValue ?? "Call failed")
        default:
            phase = .pending(isCreated: false, isReceived: false)
        }

        let prevPhase = activeCall?.state
        let session = ActiveCallSession(
            id: callId,
            userId: userId,
            peerTitle: user?.fullName ?? "Call",
            avatarFileId: user?.avatarFileId,
            colorSlot: .from(peerId: userId),
            isOutgoing: isOut,
            isVideo: isVideo,
            state: phase,
            emojis: emojis,
            isMuted: activeCall?.isMuted ?? false,
            startedAt: startedAt
        )
        activeCall = session
        switch phase {
        case .ready:
            if CallMediaEngine.isAvailable, CallMediaController.shared.activeCallId != callId {
                let startVideo = isVideo || CallLocalMedia.shared.isCameraOn
                let initialMuted = session.isMuted
                CallLocalMedia.shared.stop()
                let engine = self.engine
                CallMediaController.shared.startDirectCall(
                    callId: callId,
                    isOutgoing: isOut,
                    startWithVideo: startVideo,
                    isMuted: initialMuted,
                    stateReadyJson: stateObj,
                    sendSignaling: { id, bytes in
                        let encoded = bytes.base64EncodedString()
                        Task {
                            await engine.sendFireAndForget([
                                "@type": "sendCallSignalingData",
                                "call_id": .int(Int64(id)),
                                "data": .string(encoded)
                            ])
                        }
                    },
                    onFatalFailure: { [weak self] failedId in
                        Task { @MainActor [weak self] in
                            guard let self, self.activeCall?.id == failedId else { return }
                            await self.discardCall(callId: failedId, isDisconnected: true)
                        }
                    }
                )
            }
        case .discarded, .error, .hangingUp:
            CallLocalMedia.shared.stop()
            if CallMediaController.shared.activeCallId == callId {
                CallMediaController.shared.stopDirectCall()
            }
        default:
            break
        }

        // Drive `tdesktop` call ringtones (`call_incoming.mp3`, `call_outgoing.mp3`, `call_connect.mp3`, `call_busy.mp3`.
        switch phase {
        case .pending:
            TelegramCallSoundPlayer.shared.startLoopingRingtone(isOutgoing: isOut)
        case .exchangingKeys:
            if isOut {
                TelegramCallSoundPlayer.shared.startLoopingRingtone(isOutgoing: true)
            } else {
                TelegramCallSoundPlayer.shared.stopLoopingRingtone()
                TelegramCallSoundPlayer.shared.playOneShot("call_connect")
            }
        case .ready:
            TelegramCallSoundPlayer.shared.stopLoopingRingtone()
            if case .ready = prevPhase {} else {
                TelegramCallSoundPlayer.shared.playOneShot("call_connect")
            }
        case .hangingUp:
            TelegramCallSoundPlayer.shared.stopLoopingRingtone()
        case .discarded(let reason):
            TelegramCallSoundPlayer.shared.stopLoopingRingtone()
            let lowered = reason.lowercased()
            if lowered.contains("busy") || lowered.contains("declined") {
                TelegramCallSoundPlayer.shared.playOneShot("call_busy")
            } else {
                TelegramCallSoundPlayer.shared.playOneShot("call_end")
            }
            callAutoDismissTask?.cancel()
            callAutoDismissTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard Task.isCancelled == false, let self else { return }
                if self.activeCall?.id == callId {
                    self.dismissedCallIds.insert(callId)
                    self.activeCall = nil
                }
                await self.loadCallHistory()
            }
        case .error:
            TelegramCallSoundPlayer.shared.stopLoopingRingtone()
            TelegramCallSoundPlayer.shared.playOneShot("call_end")
            callAutoDismissTask?.cancel()
            callAutoDismissTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard Task.isCancelled == false, let self else { return }
                if self.activeCall?.id == callId {
                    self.dismissedCallIds.insert(callId)
                    self.activeCall = nil
                }
                await self.loadCallHistory()
            }
        }
    }

    /// Starts an outgoing VoIP or video call (`createCall`).
    internal func placeCallRPC(userId: Int64, isVideo: Bool) async throws {
        TelegramCallSoundPlayer.shared.startLoopingRingtone(isOutgoing: true)
        let versions = CallMediaController.libraryVersions.map { TDJSON.string($0) }
        let maxLayer = Int64(CallMediaController.maxProtocolLayer)
        do {
            _ = try await engine.send([
                "@type": "createCall",
                "user_id": .int(userId),
                "protocol": [
                    "@type": "callProtocol",
                    "udp_p2p": true,
                    "udp_reflector": true,
                    "min_layer": 65,
                    "max_layer": .int(maxLayer),
                    "library_versions": .array(versions)
                ],
                "is_video": .bool(isVideo)
            ])
        } catch {
            TelegramCallSoundPlayer.shared.stopLoopingRingtone()
            throw error
        }
    }

    /// Accepts an incoming call (`acceptCall`).
    internal func acceptCallRPC(callId: Int32) async throws {
        TelegramCallSoundPlayer.shared.stopLoopingRingtone()
        let versions = CallMediaController.libraryVersions.map { TDJSON.string($0) }
        let maxLayer = Int64(CallMediaController.maxProtocolLayer)
        _ = try await engine.send([
            "@type": "acceptCall",
            "call_id": .int(Int64(callId)),
            "protocol": [
                "@type": "callProtocol",
                "udp_p2p": true,
                "udp_reflector": true,
                "min_layer": 65,
                "max_layer": .int(maxLayer),
                "library_versions": .array(versions)
            ]
        ])
    }

    /// Ends or dismisses a call (`discardCall`), clearing `activeCall` synchronously on `@MainActor` so / / on
    /// immediately `.error` timed-out `.discarded` call overlays never remain stuck screen.
    public func discardCall(callId: Int32, isDisconnected: Bool = false) async {
        TelegramCallSoundPlayer.shared.stopLoopingRingtone()
        CallLocalMedia.shared.stop()
        CallMediaController.shared.stopDirectCall()
        TelegramCallSoundPlayer.shared.playOneShot("call_end")
        let wasVideo = activeCall?.isVideo ?? false
        let duration = activeCall?.startedAt.map { Int(Date.now.timeIntervalSince($0)) } ?? 0
        callAutoDismissTask?.cancel()
        callAutoDismissTask = nil
        dismissedCallIds.insert(callId)
        if activeCall?.id == callId || activeCall != nil {
            activeCall = nil
        }

        _ = try? await engine.send([
            "@type": "discardCall",
            "call_id": .int(Int64(callId)),
            "is_disconnected": .bool(isDisconnected),
            "duration": .int(Int64(max(duration, 0))),
            "is_video": .bool(wasVideo),
            "connection_id": 0
        ])
        await loadCallHistory()
    }

    /// Adds additional participants (`userIds`) to an ongoing VoIP call (`Unigram` / `tdesktop` conference a +
    /// upgrade): seamlessly creates/opens group call containing `[call.userId] userIds`.
    public func addParticipantsToOngoingCall(call: ActiveCallSession, additionalUserIds: [Int64]) async {
        let uniqueUserIds = Array(Set([call.userId] + additionalUserIds)).filter { $0 != 0 && $0 != currentUser?.id }
        guard !uniqueUserIds.isEmpty else { return }

        let peerNames = uniqueUserIds.compactMap { usersById[$0]?.firstName }.filter { !$0.isEmpty }
        let groupTitle = peerNames.isEmpty ? "\(call.peerTitle) & Others" : peerNames.prefix(3).joined(separator: ", ")

        do {
            let newGroupChatId = try await createBasicGroup(title: groupTitle, userIds: uniqueUserIds)
            guard newGroupChatId != 0 else { return }

            var groupCallId: Int32 = dialogsById[newGroupChatId]?.activeGroupCallId ?? 0
            if groupCallId == 0,
               let vcResp = try? await engine.send([
                   "@type": "createVideoChat",
                   "chat_id": .int(newGroupChatId),
                   "title": .string(groupTitle),
                   "start_date": 0,
                   "is_rtmp_stream": false
               ])
            {
                groupCallId = vcResp["group_call_id"].int32Value ?? 0
            }

            if groupCallId != 0 {
                await inviteParticipantsToGroupCall(groupCallId: groupCallId, userIds: uniqueUserIds, isVideo: call.isVideo)
            }

            await discardCall(callId: call.id)
            TelegramCallSoundPlayer.shared.playOneShot("group_call_start")
            activeGroupVoiceChatId = newGroupChatId
            presentToast("Added \(additionalUserIds.count) \(additionalUserIds.count == 1 ? "person" : "people") to call", kind: .success)
        } catch {
            presentToast((error as? TDLibError)?.message ?? error.localizedDescription, kind: .error)
        }
    }

    /// Invites one or more users into an active Group / Conference Call (`inviteVideoChatParticipants` +
    /// `inviteGroupCallParticipant`).
    public func inviteParticipantsToGroupCall(groupCallId: Int32, userIds: [Int64], isVideo: Bool = false) async {
        let cleanIds = userIds.filter { $0 != 0 }
        guard groupCallId != 0, !cleanIds.isEmpty else { return }

        _ = try? await engine.send([
            "@type": "inviteVideoChatParticipants",
            "group_call_id": .int(Int64(groupCallId)),
            "user_ids": .array(cleanIds.map { .int($0) })
        ])

        for uid in cleanIds {
            _ = try? await engine.send([
                "@type": "inviteGroupCallParticipant",
                "group_call_id": .int(Int64(groupCallId)),
                "user_id": .int(uid),
                "is_video": .bool(isVideo)
            ])
        }
    }

    /// Convenience helper that immediately clears `activeCall` on `@MainActor` and discards any active TDLib
    /// call session.
    public func endOrDismissActiveCall() async {
        guard let currentCallId = activeCall?.id else {
            activeCall = nil
            return
        }
        await discardCall(callId: currentCallId)
    }

    /// Toggles microphone mute state on the active call overlay.
    public func toggleCallMute() {
        activeCall?.isMuted.toggle()
        CallMediaController.shared.setMuted(activeCall?.isMuted ?? false)
    }

    // MARK: - Pre-Send Media Editor (`inputMessagePhoto(has_spoiler:)` vs `inputMessageDocument`)

    /// Sends pre-edited media from `PreSendMediaEditorSheet` as either a compressed photo (with optional or a
    /// spoiler) original document, staging the URL into verified readable cache path first so TDLib never fails with.
    public func sendEditedMedia(
        chatId: Int64,
        fileURL: URL,
        asCompressedPhoto: Bool,
        hasSpoiler: Bool = false,
        caption: String = "",
        replyToMessageId: Int64? = nil
    ) async throws {
        let item = PreparedMediaSendItem(
            url: fileURL,
            sendAsDocument: !asCompressedPhoto,
            hasSpoiler: hasSpoiler,
            selfDestructSeconds: nil
        )
        try await sendPreparedMediaBatch(
            [item],
            chatId: chatId,
            caption: caption,
            replyToMessageId: replyToMessageId
        )
    }

    // MARK: - Channel/Group Statistics, Export & Instant View

    /// Queries real channel or supergroup analytics (`getChatStatistics`).
    public func fetchChatStatistics(chatId: Int64, isDark: Bool = false) async throws -> ChatStatisticsData {
        let resp = try await engine.send([
            "@type": "getChatStatistics",
            "chat_id": .int(chatId),
            "is_dark": .bool(isDark)
        ])
        return TDLibMapper.parseChatStatistics(resp)
    }

    /// Fetches up to `limit` real chronological messages in `chatId` for `ChatHistoryExportSheet`.
    public func fetchMessagesForExport(chatId: Int64, limit: Int = 200) async -> [ChatMessage] {
        var collected = messagesByChatId[chatId] ?? []
        var cursor = collected.first?.id ?? 0
        while collected.count < limit {
            let batch = await fetchHistoryBatch(chatId: chatId, fromMessageId: cursor, offset: 0, limit: min(50, limit - collected.count))
            if batch.isEmpty { break }
            var added = 0
            for item in batch where collected.contains(where: { $0.id == item.id }) == false {
                collected.append(item)
                added += 1
            }
            collected.sort { $0.id < $1.id }
            guard added > 0, let nextOldest = collected.first?.id, nextOldest != cursor else { break }
            cursor = nextOldest
        }
        return Array(collected.suffix(limit))
    }

    /// Fetches a Telegram Instant View document (`getWebPageInstantView`) for `url`, if available.
    public func fetchInstantView(url: String) async throws -> InstantViewDocument? {
        let resp = try await engine.send([
            "@type": "getWebPageInstantView",
            "url": .string(url),
            "force_full": true
        ])
        guard resp.typeName == "webPageInstantView" else { return nil }
        harvestFilesRecursively(from: resp)
        return TDLibMapper.parseInstantView(url: url, resp)
    }

    // MARK: - My Profile (`Contacts.app` Card), Profile Photo & Stories (`#111`)

    /// Refreshes the authenticated user's full profile (`getMe` + `getUserFullInfo`), updating and downloading
    /// `currentUser?.bio` `currentUser?.avatarFileId` at `priority: 32` so `currentUserAvatarURL` resolves immediately.
    public func refreshMyFullProfile() async {
        guard let meJson = try? await engine.send(["@type": "getMe"]),
              var me = TDLibMapper.parseUser(meJson)
        else {
            return
        }
        harvestFilesRecursively(from: meJson)

        if let full = try? await engine.send(["@type": "getUserFullInfo", "user_id": .int(me.id)]) {
            harvestFilesRecursively(from: full)
            me.bio = full["bio"]["text"].stringValue ?? ""
            if let animId = full["photo"]["animation"]["file"]["id"].int32Value
                ?? full["photo"]["small_animation"]["file"]["id"].int32Value,
               animId > 0
            {
                me.animatedAvatarFileId = animId
                me.hasAnimatedAvatar = true
                downloadFile(fileId: animId, priority: 28)
            }
        } else if let existingBio = currentUser?.bio, me.bio.isEmpty {
            me.bio = existingBio
        }

        currentUser = me
        usersById[me.id] = me
        if let emojiId = me.emojiStatusCustomEmojiId, emojiId != 0 {
            ensureCustomEmojisLoaded([emojiId])
        }
        if let avatarId = me.avatarFileId, avatarId > 0 {
            if localFileURLs[avatarId] == nil {
                _ = await downloadFileAsync(fileId: avatarId, priority: 32)
            } else {
                downloadFile(fileId: avatarId, priority: 32)
            }
        }
        scheduleDiskCacheSave()
    }

    /// Updates the current user's First Name, Last Name, Bio, and `@username` via TDLib (`setName`, `setBio`,
    /// `setUsername`).
    public func updateMyProfile(
        firstName: String,
        lastName: String,
        bio: String,
        username: String
    ) async throws {
        let cleanFirst = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLast = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUsername = username.trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))

        guard cleanFirst.isEmpty == false else {
            throw TDLibError(code: 400, message: "First name cannot be empty.")
        }

        if currentUser?.firstName != cleanFirst || currentUser?.lastName != cleanLast {
            _ = try await engine.send([
                "@type": "setName",
                "first_name": .string(cleanFirst),
                "last_name": .string(cleanLast)
            ])
        }

        if currentUser?.bio != cleanBio {
            _ = try await engine.send([
                "@type": "setBio",
                "bio": .string(cleanBio)
            ])
        }

        if let existingUsername = currentUser?.username, existingUsername != cleanUsername {
            _ = try await engine.send([
                "@type": "setUsername",
                "username": .string(cleanUsername)
            ])
        }

        await refreshMyFullProfile()
        presentToast("Profile Saved", subtitle: cleanFirst, kind: .success)
    }

    /// Stages `imageURL` and sets it as the current user's public Telegram profile photo (`setProfilePhoto` +
    /// `inputChatPhotoStatic`).
    public func updateMyProfilePhoto(_ imageURL: URL) async throws {
        let staged = try Self.stageUploadFile(imageURL)
        _ = try await engine.send([
            "@type": "setProfilePhoto",
            "photo": [
                "@type": "inputChatPhotoStatic",
                "photo": [
                    "@type": "inputFileLocal",
                    "path": .string(staged.path(percentEncoded: false))
                ]
            ],
            "is_public": true
        ])
        await refreshMyFullProfile()
        presentToast("Profile Photo Updated", kind: .success)
    }

    /// Publishes a 24-hour Telegram Story (`postStory` + automatic `<= 1920px` JPEG transcoding so large never
    /// screenshots fail.).
    public func postMyPhotoStory(_ imageURL: URL, caption: String = "") async throws {
        try await postNewStory(mediaURL: imageURL, caption: caption, privacyEveryone: true)
    }

    /// Jumps directly to the user's Saved Messages chat and dismisses the My Profile sheet if open.
    public func openSavedMessages() async {
        isMyProfilePresented = false
        if let saved = dialogsById.values.first(where: { $0.kind == .savedMessages }) {
            selectedChatId = saved.id
            return
        }
        if let meId = currentUser?.id, meId != 0 {
            _ = await openPrivateChat(userId: meId)
        }
    }
}
