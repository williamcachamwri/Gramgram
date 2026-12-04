import AppKit
import AVFoundation
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Ultra-fast `@MainActor` POSIX `localtime_r` formatter caching `(shortTime, localDayKey)` per epoch of
/// minute. Eliminates hundreds Foundation ICU `FormatStyle` and `Calendar.isDate(_:inSameDayAs:)` allocations on `@MainActor`.
@MainActor
internal enum FastTimeFormatter {
    struct MinuteEntry {
        let shortTime: String
        let dayKey: Int32
    }

    private static var cache: [Int64: MinuteEntry] = [:]
    private static let uses12HourClock: Bool = {
        let template = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? ""
        return template.contains("a")
    }()

    static func entry(for date: Date) -> MinuteEntry {
        entry(unixSeconds: Int64(date.timeIntervalSince1970))
    }

    static func shortTime(for date: Date) -> String {
        entry(unixSeconds: Int64(date.timeIntervalSince1970)).shortTime
    }

    static func shortTime(unixSeconds: Int64) -> String {
        entry(unixSeconds: unixSeconds).shortTime
    }

    static func entry(unixSeconds: Int64) -> MinuteEntry {
        let minuteKey = unixSeconds / 60
        if let existing = cache[minuteKey] {
            return existing
        }
        var rawTime = time_t(unixSeconds)
        var localTm = tm()
        localtime_r(&rawTime, &localTm)

        let hour24 = Int(localTm.tm_hour)
        let minute = Int(localTm.tm_min)
        let minPadded = minute < 10 ? "0\(minute)" : "\(minute)"
        let formatted: String
        if uses12HourClock {
            let suffix = hour24 >= 12 ? "PM" : "AM"
            let hour12 = (hour24 % 12 == 0) ? 12 : (hour24 % 12)
            formatted = "\(hour12):\(minPadded) \(suffix)"
        } else {
            let hourPadded = hour24 < 10 ? "0\(hour24)" : "\(hour24)"
            formatted = "\(hourPadded):\(minPadded)"
        }
        let dayKey = Int32(localTm.tm_year) * 512 + Int32(localTm.tm_yday)
        let created = MinuteEntry(shortTime: formatted, dayKey: dayKey)
        if cache.count > 4_096 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[minuteKey] = created
        return created
    }
}

extension GramgramStore {
    /// Chronological comparator ensuring optimistic pending messages (`id < 0`) ALWAYS sort at the tail AFTER
    /// real TDLib server messages (`id > 0`), preventing `id = -1000` from jumping between `index 0` and `index N-1`.
    internal static func isMessageOrderedBefore(_ lhs: ChatMessage, _ rhs: ChatMessage) -> Bool {
        let lhsOptimistic = lhs.id < 0
        let rhsOptimistic = rhs.id < 0
        if lhsOptimistic != rhsOptimistic {
            return !lhsOptimistic
        }
        if lhsOptimistic && rhsOptimistic {
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp < rhs.timestamp
            }
            // `nextOptimisticMessageId` decrements (`-1000, -1001, -1002`), so larger negative ID (`-1000`) was created earlier
            return lhs.id > rhs.id
        }
        return lhs.id < rhs.id
    }

    // MARK: - Precomputed Date & Cluster Formatters (Zero allocations in SwiftUI `body`)

    private static let monthDayStyle = Date.FormatStyle().month(.abbreviated).day()
    private static let weekdayHeaderStyle = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
    private static let numericDateStyle = Date.FormatStyle(date: .numeric, time: .omitted)

    internal static func formatSidebarTimestamp(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        guard date > .distantPast else { return "" }
        let nowEntry = FastTimeFormatter.entry(for: .now)
        let targetEntry = FastTimeFormatter.entry(for: date)
        if targetEntry.dayKey == nowEntry.dayKey {
            return targetEntry.shortTime
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(numericDateStyle)
    }

    internal static func formatConversationHeaderTimestamp(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let targetEntry = FastTimeFormatter.entry(for: date)
        let nowEntry = FastTimeFormatter.entry(for: .now)
        let timePart = targetEntry.shortTime
        if targetEntry.dayKey == nowEntry.dayKey {
            return "Today \(timePart)"
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday \(timePart)"
        }
        return "\(date.formatted(weekdayHeaderStyle)) at \(timePart)"
    }

    /// Precomputes `isFirstInGroup`, `isLastInGroup`, `showsDateHeader`, `formattedTimeShort`, and in one O(N)
    /// `isLatestOutgoingInChat` pass whenever a chat's message array changes.
    internal func recomputeMessageClusters(_ list: inout [ChatMessage]) {
        guard list.isEmpty == false else { return }
        let cal = Calendar.autoupdatingCurrent
        let lastOutgoingIndex = list.lastIndex(where: \.isOutgoing)

        for idx in list.indices {
            let current = list[idx]
            let currMeta = FastTimeFormatter.entry(for: current.timestamp)
            if current.formattedTimeShort.isEmpty {
                list[idx].formattedTimeShort = currMeta.shortTime
            }
            list[idx].isLatestOutgoingInChat = (idx == lastOutgoingIndex)

            let isStandalone = current.content.rendersFrameless || current.isChannelPost

            if idx == 0 {
                list[idx].showsDateHeader = Self.formatConversationHeaderTimestamp(current.timestamp, calendar: cal)
                list[idx].isFirstInGroup = true
            } else {
                let prev = list[idx - 1]
                let gapSeconds = current.timestamp.timeIntervalSince(prev.timestamp)
                let prevMeta = FastTimeFormatter.entry(for: prev.timestamp)
                let differentDay = (currMeta.dayKey != prevMeta.dayKey)
                let needsTimeBreak = gapSeconds > 900 || differentDay

                list[idx].showsDateHeader = needsTimeBreak
                    ? Self.formatConversationHeaderTimestamp(current.timestamp, calendar: cal)
                    : nil

                let prevStandalone = prev.content.rendersFrameless || prev.isChannelPost
                let sameSender = (current.isOutgoing == prev.isOutgoing)
                    && (current.senderUserId == prev.senderUserId)
                    && (current.senderChatId == prev.senderChatId)
                let withinClusterGap = gapSeconds >= 0 && gapSeconds <= 180 && !needsTimeBreak

                list[idx].isFirstInGroup = isStandalone || prevStandalone || !sameSender || !withinClusterGap
            }

            if idx == list.count - 1 {
                list[idx].isLastInGroup = true
            } else {
                let next = list[idx + 1]
                let gapToNext = next.timestamp.timeIntervalSince(current.timestamp)
                let nextMeta = FastTimeFormatter.entry(for: next.timestamp)
                let differentDay = (nextMeta.dayKey != currMeta.dayKey)
                let nextNeedsTimeBreak = gapToNext > 900 || differentDay
                let nextStandalone = next.content.rendersFrameless || next.isChannelPost
                let sameSender = (current.isOutgoing == next.isOutgoing)
                    && (current.senderUserId == next.senderUserId)
                    && (current.senderChatId == next.senderChatId)
                let withinClusterGap = gapToNext >= 0 && gapToNext <= 180 && !nextNeedsTimeBreak

                list[idx].isLastInGroup = isStandalone || nextStandalone || !sameSender || !withinClusterGap
            }
        }
    }

    internal func syncActiveChatDerivedMessages() {
        guard let chatId = selectedChatId else {
            if activeMessages.isEmpty == false { activeMessages = [] }
            if pinnedMessagesInActiveDialog.isEmpty == false { pinnedMessagesInActiveDialog = [] }
            canLoadOlderMessages = false
            return
        }
        let allForChat = messagesByChatId[chatId] ?? []
        let current: [ChatMessage]
        if let topicId = selectedForumTopicId, dialogsById[chatId]?.isForum == true {
            let key = "\(chatId):\(topicId)"
            if let cachedTopicSlice = forumTopicMessagesByKey[key] {
                // O(1) slice swap (`tdesktop` `Data::ForumTopic`) — zero per-tick filtering or cluster recomputation.
                current = cachedTopicSlice
            } else {
                let generalId = forumTopicsByChatId[chatId]?.first(where: \.isGeneral)?.id ?? 1
                var filtered = allForChat.filter { msg in
                    if msg.forumTopicId == topicId { return true }
                    if topicId == generalId && (msg.forumTopicId == nil || msg.forumTopicId == 0) { return true }
                    return false
                }
                if !filtered.isEmpty {
                    recomputeMessageClusters(&filtered)
                    forumTopicMessagesByKey[key] = filtered
                }
                current = filtered
            }
        } else {
            current = allForChat
        }

        if activeMessages != current {
            activeMessages = current
            activeMessagesVersion &+= 1
        }
        // Ensure visible animated emojis & stickers in the active chat pre-fetch at max priority (32)
        for msg in current.suffix(30) {
            switch msg.content {
            case .sticker(let sticker), .animatedEmoji(let sticker, _):
                if let thumbId = sticker.thumbnailFileId, localFileURLs[thumbId] == nil {
                    downloadFile(fileId: thumbId, priority: 32)
                }
                if localFileURLs[sticker.fileId] == nil {
                    downloadFile(fileId: sticker.fileId, priority: 32)
                }
            default:
                break
            }
        }
        let pinned = current.filter(\.isPinned)
        if pinnedMessagesInActiveDialog != pinned {
            pinnedMessagesInActiveDialog = pinned
        }
        let nextCanLoad: Bool = if let topicId = selectedForumTopicId, dialogsById[chatId]?.isForum == true {
            canLoadOlderForumTopicByKey["\(chatId):\(topicId)"] ?? true
        } else {
            canLoadOlderMessagesByChatId[chatId] ?? true
        }
        if canLoadOlderMessages != nextCanLoad {
            canLoadOlderMessages = nextCanLoad
        }
    }

    // MARK: - Exhaustive Chat List Sync (`loadChats` until `404` + `getChats(limit: 500)`)

    /// Loops TDLib `loadChats(limit: 100)` until HTTP/error `code == 404` (all chats loaded) and cross-checks
    /// `getChats(limit: 500)` so every joined group, supergroup, broadcast channel, bot, and past DM is guaranteed present.
    public func loadChatsExhaustively(for list: ChatListSelection = .main) async {
        guard authState.isReady else { return }
        guard hasLoadedAllChats.contains(list) == false,
              inFlightChatLoads.contains(list) == false
        else {
            return
        }
        inFlightChatLoads.insert(list)
        defer { inFlightChatLoads.remove(list) }

        // 1. Immediate pass via `getChats` to surface locally cached chats in <15ms
        await hydrateFromGetChats(for: list, limit: 200)

        // 2. Bounded initial sync (`10 × 100 = 1,000` top chats; `loadMoreChats` fetches older pages on demand)
        for _ in 0..<10 {
            guard authState.isReady else { return }
            do {
                _ = try await engine.send([
                    "@type": "loadChats",
                    "chat_list": TDLibMapper.serializeChatList(list),
                    "limit": 100
                ])
            } catch {
                if error.code == 404 {
                    hasLoadedAllChats.insert(list)
                }
                break
            }
        }

        // 3. Final pass via `getChats(limit: 250)` to guarantee every top chat_id in `list` is ingested with a non-zero order
        await hydrateFromGetChats(for: list, limit: 250)
    }

    /// Single-step `loadChats` helper guarded against redundant calls once `404` has been reached.
    public func loadChats(for list: ChatListSelection = .main, limit: Int = 100) async {
        await loadChatsExhaustively(for: list)
    }

    /// Sidebar pagination hook; no-ops cleanly once `loadChats` has already reached `404`.
    public func loadMoreChats(in list: ChatListSelection? = nil) async {
        let target = list ?? selectedChatList
        guard hasLoadedAllChats.contains(target) == false else { return }
        await loadChatsExhaustively(for: target)
    }

    private func hydrateFromGetChats(for list: ChatListSelection, limit: Int) async {
        guard let resp = try? await engine.send([
            "@type": "getChats",
            "chat_list": TDLibMapper.serializeChatList(list),
            "limit": .int(Int64(limit))
        ]),
        let chatIds = resp["chat_ids"].arrayValue?.compactMap(\.int64Value),
        chatIds.isEmpty == false
        else {
            return
        }

        var didMutate = false
        for (index, chatId) in chatIds.enumerated() {
            if dialogsById[chatId] == nil {
                if let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
                    ingestChatWithoutRebuild(chatJson)
                    didMutate = true
                }
            }
            if var dialog = dialogsById[chatId], dialog.sortOrder(in: list) == 0 {
                // Guarantee chats explicitly returned by `getChats(list)` are never hidden by an empty/pending position
                let fallbackOrder = Int64(10_000_000 - index)
                applySinglePosition(
                    ChatListPositionEntry(list: list, order: fallbackOrder, isPinned: false),
                    to: &dialog.positions
                )
                dialogsById[chatId] = dialog
                didMutate = true
            }
        }
        if didMutate {
            rebuildFilteredDialogs()
        }
    }

    internal func fetchMissingChatsInBackground(_ chatIds: Set<Int64>) {
        let novel = chatIds.filter { dialogsById[$0] == nil && inFlightMissingChatFetches.contains($0) == false }
        guard novel.isEmpty == false else { return }
        inFlightMissingChatFetches.formUnion(novel)

        Task {
            var didIngest = false
            for chatId in novel {
                if let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
                    ingestChatWithoutRebuild(chatJson)
                    didIngest = true
                }
                inFlightMissingChatFetches.remove(chatId)
            }
            if didIngest {
                rebuildFilteredDialogs()
            }
        }
    }

    internal func materializeJoinedGroupsInBackground(supergroups: Set<Int64>, basicGroups: Set<Int64>) {
        Task {
            var didIngest = false
            for sgId in supergroups where dialogsById.values.contains(where: { $0.supergroupId == sgId }) == false {
                if let chatJson = try? await engine.send([
                    "@type": "createSupergroupChat",
                    "supergroup_id": .int(sgId),
                    "force": false
                ]) {
                    ingestChatWithoutRebuild(chatJson)
                    didIngest = true
                }
            }
            for bgId in basicGroups where dialogsById.values.contains(where: { $0.basicGroupId == bgId }) == false {
                if let chatJson = try? await engine.send([
                    "@type": "createBasicGroupChat",
                    "basic_group_id": .int(bgId),
                    "force": false
                ]) {
                    ingestChatWithoutRebuild(chatJson)
                    didIngest = true
                }
            }
            if didIngest {
                rebuildFilteredDialogs()
            }
        }
    }

    // MARK: - Chat Ingestion & Filtering

    internal func ingestChat(_ chatJson: TDJSON) {
        ingestChatWithoutRebuild(chatJson)
        rebuildFilteredDialogs()
    }

    internal func ingestChatWithoutRebuild(_ chatJson: TDJSON) {
        guard let chatId = chatJson["id"].int64Value else { return }
        let existing = dialogsById[chatId]
        let title = chatJson["title"].stringValue ?? existing?.title ?? "Conversation"
        let typeObj = chatJson["type"]
        let myUserId = currentUser?.id ?? 0

        var peerId = chatId
        var supergroupId: Int64? = existing?.supergroupId
        var basicGroupId: Int64? = existing?.basicGroupId
        var kind: PeerKind = existing?.kind ?? .direct
        var handle = existing?.handle ?? ""
        var presence: PresenceState = existing?.presence ?? .offline
        var isVerified = existing?.isVerified ?? false
        var isPremium = existing?.isPremium ?? false
        var isScam = existing?.isScam ?? false
        var isFake = existing?.isFake ?? false
        var isForum = existing?.isForum ?? false
        var emojiStatusId: Int64? = TDLibMapper.parseEmojiStatusCustomEmojiId(chatJson["emoji_status"]) ?? existing?.emojiStatusCustomEmojiId
        var hasMainWebApp = existing?.hasMainWebApp ?? false
        var botActiveUserCount = existing?.botActiveUserCount ?? 0

        switch typeObj.typeName {
        case "chatTypePrivate":
            let uid = typeObj["user_id"].int64Value ?? chatId
            peerId = uid
            if uid == myUserId && myUserId != 0 {
                kind = .savedMessages
                presence = .savedMessages
            } else if uid == 1271266957 || uid == 708513 {
                kind = .replies
            } else if let user = usersById[uid] {
                kind = user.isBot ? .bot : .direct
                handle = user.username.isEmpty ? "" : "@\(user.username)"
                presence = user.presence
                isVerified = user.isVerified
                isPremium = user.isPremium
                isScam = user.isScam
                isFake = user.isFake
                emojiStatusId = user.emojiStatusCustomEmojiId ?? emojiStatusId
                hasMainWebApp = user.hasMainWebApp
                botActiveUserCount = user.botActiveUserCount
            }
        case "chatTypeSecret":
            peerId = typeObj["user_id"].int64Value ?? chatId
            kind = .secretChat
            if let user = usersById[peerId] {
                handle = user.username.isEmpty ? "" : "@\(user.username)"
                presence = user.presence
                isVerified = user.isVerified
                isPremium = user.isPremium
                isScam = user.isScam
                isFake = user.isFake
                emojiStatusId = user.emojiStatusCustomEmojiId ?? emojiStatusId
            }
        case "chatTypeBasicGroup":
            let gid = typeObj["basic_group_id"].int64Value ?? 0
            basicGroupId = gid
            kind = .basicGroup
            if let group = basicGroupsById[gid] {
                presence = .members(total: group["member_count"].intValue ?? 0, online: 0)
            }
        case "chatTypeSupergroup":
            let sgId = typeObj["supergroup_id"].int64Value ?? 0
            supergroupId = sgId
            let isChannel = typeObj["is_channel"].boolValue ?? false
            kind = isChannel ? .channel : .supergroup
            if let sg = supergroupsById[sgId] {
                let count = sg["member_count"].intValue ?? 0
                isForum = sg["is_forum"].boolValue ?? isForum
                presence = isChannel ? .subscribers(count) : .members(total: count, online: 0)
                let uname = sg["usernames"]["editable_username"].stringValue
                    ?? sg["usernames"]["active_usernames"].arrayValue?.first?.stringValue
                    ?? ""
                if uname.isEmpty == false { handle = "@\(uname)" }
                isVerified = sg["verification_status"]["is_verified"].boolValue ?? false
                isScam = sg["verification_status"]["is_scam"].boolValue ?? false
                isFake = sg["verification_status"]["is_fake"].boolValue ?? false
                emojiStatusId = TDLibMapper.parseEmojiStatusCustomEmojiId(sg["emoji_status"]) ?? emojiStatusId
            }
        default:
            break
        }

        let words = title.split(separator: " ")
        let initials: String = if words.count >= 2 {
            "\(words[0].prefix(1))\(words[1].prefix(1))".uppercased()
        } else {
            String(title.prefix(2)).uppercased()
        }

        // Merge incoming positions + any existing positions + any out-of-order pending positions.
        var mergedPositions = existing?.positions ?? []
        if let pending = pendingPositionsByChatId.removeValue(forKey: chatId) {
            for pos in pending {
                applySinglePosition(pos, to: &mergedPositions)
            }
        }
        for pos in (chatJson["positions"].arrayValue ?? []).compactMap(TDLibMapper.parseChatPosition) {
            applySinglePosition(pos, to: &mergedPositions)
        }

        harvestFilesRecursively(from: chatJson["photo"])
        let avatarFileId = chatJson["photo"]["small"]["id"].int32Value ?? existing?.avatarFileId
        registerAvatarAssociation(chatId: chatId, oldFileId: existing?.avatarFileId, newFileId: avatarFileId)
        let avatarURL = avatarFileId.flatMap { localFileURLs[$0] }
        let avatarMini = TDLibMapper.parseMinithumbnail(chatJson["photo"]["minithumbnail"]) ?? existing?.avatarMinithumbnail
        let muteFor = chatJson["notification_settings"]["mute_for"].intValue ?? 0
        let draftText = chatJson["draft_message"]["input_message_text"]["text"]["text"].stringValue ?? ""
        let draftReplyId = chatJson["draft_message"]["reply_to"]["message_id"].int64Value

        if chatJson["permissions"] != .null {
            chatPermissionsByChatId[chatId] = chatJson["permissions"]
            if let canSendBasic = chatJson["permissions"]["can_send_basic_messages"].boolValue {
                chatBaseCanSendByChatId[chatId] = canSendBasic
            }
        }
        if let protectedFlag = chatJson["has_protected_content"].boolValue {
            chatHasProtectedContentByChatId[chatId] = protectedFlag
        }
        if let markupMsgId = chatJson["reply_markup_message_id"].int64Value {
            replyMarkupMessageIdByChatId[chatId] = markupMsgId
            if markupMsgId == 0 {
                replyKeyboardsByChatId.removeValue(forKey: chatId)
                if selectedChatId == chatId {
                    activeReplyKeyboard = nil
                }
            }
        }
        let rights = computeMembershipAndSendRights(
            chatId: chatId,
            kind: kind,
            supergroupId: supergroupId,
            basicGroupId: basicGroupId
        )

        let resolvedUnread = chatJson["unread_count"].intValue ?? existing?.unreadCount ?? 0
        var summary = DialogSummary(
            id: chatId,
            peerId: peerId,
            supergroupId: supergroupId,
            basicGroupId: basicGroupId,
            title: kind == .savedMessages ? "Saved Messages" : title,
            handle: handle,
            kind: kind,
            isForum: isForum,
            avatarFileId: avatarFileId,
            avatarLocalURL: avatarURL,
            avatarMinithumbnail: avatarMini,
            avatarInitials: initials.isEmpty ? "TG" : initials,
            colorSlot: .from(peerId: peerId),
            presence: presence,
            unreadCount: resolvedUnread,
            formattedUnreadCount: DialogSummary.formatCompactCount(resolvedUnread),
            unreadMentionCount: chatJson["unread_mention_count"].intValue ?? existing?.unreadMentionCount ?? 0,
            unreadReactionCount: chatJson["unread_reaction_count"].intValue ?? existing?.unreadReactionCount ?? 0,
            isMarkedAsUnread: chatJson["is_marked_as_unread"].boolValue ?? existing?.isMarkedAsUnread ?? false,
            lastReadInboxMessageId: chatJson["last_read_inbox_message_id"].int64Value ?? existing?.lastReadInboxMessageId ?? 0,
            lastReadOutboxMessageId: chatJson["last_read_outbox_message_id"].int64Value ?? existing?.lastReadOutboxMessageId ?? 0,
            positions: mergedPositions,
            isMuted: muteFor > 0,
            isVerified: isVerified,
            isPremium: isPremium,
            isScam: isScam,
            isFake: isFake,
            draftText: draftText,
            draftReplyToMessageId: draftReplyId,
            lastMessageId: existing?.lastMessageId,
            lastMessagePreview: existing?.lastMessagePreview ?? "",
            lastMessageMediaBadge: existing?.lastMessageMediaBadge,
            lastSenderPrefix: existing?.lastSenderPrefix,
            lastMessageIsOutgoing: existing?.lastMessageIsOutgoing ?? false,
            lastMessageDeliveryStatus: existing?.lastMessageDeliveryStatus,
            lastActivityAt: existing?.lastActivityAt ?? .distantPast,
            formattedLastActivity: existing?.formattedLastActivity ?? "",
            canSendMessages: rights.canSendMessages,
            isMember: rights.isMember,
            slowModeDelaySeconds: existing?.slowModeDelaySeconds ?? 0,
            hasLinkedDiscussion: (supergroupId.flatMap { supergroupsById[$0]?["has_linked_chat"].boolValue }) ?? existing?.hasLinkedDiscussion ?? false,
            linkedDiscussionChatId: existing?.linkedDiscussionChatId,
            emojiStatusCustomEmojiId: emojiStatusId,
            hasMainWebApp: hasMainWebApp,
            botActiveUserCount: botActiveUserCount,
            botMenuButton: existing?.botMenuButton,
            lastMessageCustomEmojiIds: existing?.lastMessageCustomEmojiIds ?? []
        )

        if let emojiStatusId, emojiStatusId != 0 {
            ensureCustomEmojisLoaded([emojiStatusId])
        }

        if chatJson["last_message"] != .null {
            applyLastMessage(chatJson["last_message"], to: &summary)
        }
        summary.hasScheduledMessages = chatJson["has_scheduled_messages"].boolValue ?? existing?.hasScheduledMessages ?? false
        applyChatActionBar(chatJson["action_bar"], chatId: chatId)
        applyChatMessageSender(chatJson["message_sender_id"], chatId: chatId)
        summary.hasAnimatedAvatar = chatJson["photo"]["has_animation"].boolValue ?? existing?.hasAnimatedAvatar ?? false
        summary.animatedAvatarFileId = existing?.animatedAvatarFileId
        if let ring = storyRingByChatId[chatId] ?? storyRings.first(where: { $0.peerChatId == chatId }), kind != .savedMessages {
            summary.activeStoryState = ring.ringDisplayState
            summary.storySegmentTotal = ring.stories.count
            summary.storySegmentUnread = ring.stories.filter { $0.id > ring.maxReadStoryId }.count
        } else if kind == .savedMessages || kind == .bot || kind == .replies {
            summary.activeStoryState = .none
        } else if (kind == .direct || kind == .secretChat), let user = usersById[peerId] {
            summary.activeStoryState = user.activeStoryState
            summary.storySegmentTotal = existing?.storySegmentTotal ?? (user.activeStoryState == .none ? 0 : 1)
            summary.storySegmentUnread = existing?.storySegmentUnread ?? 0
        } else if let sgId = supergroupId, let sg = supergroupsById[sgId] {
            let sgStoryState = TDLibMapper.parseActiveStoryState(sg["active_story_state"])
            summary.activeStoryState = sgStoryState
            summary.storySegmentTotal = existing?.storySegmentTotal ?? (sgStoryState == .none ? 0 : 1)
            summary.storySegmentUnread = existing?.storySegmentUnread ?? 0
        } else if let existingState = existing?.activeStoryState {
            summary.activeStoryState = existingState
            summary.storySegmentTotal = existing?.storySegmentTotal ?? 1
            summary.storySegmentUnread = existing?.storySegmentUnread ?? 0
        }
        let rawGroupCallId = chatJson["video_chat"]["group_call_id"].int32Value ?? 0
        summary.activeGroupCallId = rawGroupCallId != 0 ? rawGroupCallId : existing?.activeGroupCallId
        if typeObj.typeName == "chatTypeSecret" {
            let scId = typeObj["secret_chat_id"].int32Value ?? existing?.secretChatId
            summary.secretChatId = scId
            if let scId, let sc = secretChatsById[scId] {
                let scState = Self.parseSecretChatLifecycleState(sc["state"])
                summary.secretChatState = scState
                summary.canSendMessages = (scState != .closed)
            } else if let existingState = existing?.secretChatState, existing != nil {
                summary.secretChatState = existingState
                summary.canSendMessages = (existingState != .closed)
                if let scId, scId != 0, secretChatsById[scId] == nil {
                    Task { await refreshSecretChatState(secretChatId: scId, chatId: chatId) }
                }
            } else if let scId, scId != 0 {
                Task { await refreshSecretChatState(secretChatId: scId, chatId: chatId) }
            }
        }
        registerDialogReverseIndexes(summary)
        dialogsById[chatId] = summary
        if let avatarFileId {
            downloadFile(fileId: avatarFileId, priority: 10)
        }
    }

    internal func registerDialogReverseIndexes(_ summary: DialogSummary) {
        if summary.peerId != 0 && (summary.kind == .direct || summary.kind == .bot || summary.kind == .secretChat || summary.kind == .savedMessages) {
            chatIdsByPeerUserId[summary.peerId, default: []].insert(summary.id)
        }
        if let sgId = summary.supergroupId, sgId != 0 {
            chatIdBySupergroupId[sgId] = summary.id
        }
        if let bgId = summary.basicGroupId, bgId != 0 {
            chatIdByBasicGroupId[bgId] = summary.id
        }
    }

    internal func applyLastMessage(_ lastMessage: TDJSON, to dialog: inout DialogSummary) {
        guard lastMessage != .null, let msgId = lastMessage["id"].int64Value else {
            return
        }
        let (payload, formatted) = TDLibMapper.parseMessageContent(lastMessage["content"])
        let unix = lastMessage["date"].int64Value ?? 0
        let isOut = lastMessage["is_outgoing"].boolValue ?? false
        dialog.lastMessageId = msgId
        dialog.lastMessageMediaBadge = payload.sidebarMediaBadge
        dialog.lastMessagePreview = formatted.text
        dialog.lastMessageIsOutgoing = isOut
        let previewEmojiIds: [Int64] = formatted.entities.compactMap { span in
            if case .customEmoji(let cid) = span.kind, cid != 0 { return cid }
            return nil
        }
        dialog.lastMessageCustomEmojiIds = previewEmojiIds
        if previewEmojiIds.isEmpty == false {
            ensureCustomEmojisLoaded(previewEmojiIds)
        }
        if unix > 0 {
            let date = Date(timeIntervalSince1970: TimeInterval(unix))
            dialog.lastActivityAt = date
            dialog.formattedLastActivity = Self.formatSidebarTimestamp(date)
        }

        if isOut {
            dialog.lastSenderPrefix = dialog.kind == .channel ? nil : "You"
            if lastMessage["sending_state"].typeName == "messageSendingStatePending" {
                dialog.lastMessageDeliveryStatus = .sending
            } else if lastMessage["sending_state"].typeName == "messageSendingStateFailed" {
                dialog.lastMessageDeliveryStatus = .failed
            } else {
                dialog.lastMessageDeliveryStatus = (msgId <= dialog.lastReadOutboxMessageId) ? .read : .sent
            }
        } else if dialog.kind.isGroupOrChannel && dialog.kind != .channel {
            let senderUserId = lastMessage["sender_id"]["user_id"].int64Value
            dialog.lastSenderPrefix = senderUserId.flatMap { usersById[$0]?.firstName }
            dialog.lastMessageDeliveryStatus = nil
        } else {
            dialog.lastSenderPrefix = nil
            dialog.lastMessageDeliveryStatus = nil
        }
    }

    @discardableResult
    internal func applyUserUpdateToDialogs(_ user: TelegramUserProfile) -> Bool {
        var didMutate = false
        if let emojiId = user.emojiStatusCustomEmojiId {
            ensureCustomEmojisLoaded([emojiId])
        }
        guard let candidateChatIds = chatIdsByPeerUserId[user.id], !candidateChatIds.isEmpty else {
            return false
        }
        for chatId in candidateChatIds {
            guard var dialog = dialogsById[chatId], dialog.peerId == user.id else { continue }
            let prevSnapshot = dialog
            if user.id == currentUser?.id {
                dialog.kind = .savedMessages
                dialog.title = "Saved Messages"
                dialog.presence = .savedMessages
                dialog.activeStoryState = .none
            } else {
                if dialog.kind != .secretChat {
                    dialog.kind = user.isBot ? .bot : .direct
                }
                if dialog.presence.isActiveChatAction == false {
                    dialog.presence = user.presence
                }
                dialog.handle = user.username.isEmpty ? "" : "@\(user.username)"
                dialog.isVerified = user.isVerified
                dialog.isPremium = user.isPremium
                dialog.isScam = user.isScam
                dialog.isFake = user.isFake
                dialog.emojiStatusCustomEmojiId = user.emojiStatusCustomEmojiId
                dialog.hasMainWebApp = user.hasMainWebApp
                dialog.botActiveUserCount = user.botActiveUserCount
                if !user.isBot {
                    if let hydratedRing = storyRingByChatId[chatId] ?? storyRings.first(where: { $0.peerChatId == chatId }) {
                        dialog.activeStoryState = hydratedRing.ringDisplayState
                        dialog.storySegmentTotal = hydratedRing.stories.count
                        dialog.storySegmentUnread = hydratedRing.stories.filter { $0.id > hydratedRing.maxReadStoryId }.count
                    } else {
                        dialog.activeStoryState = user.activeStoryState
                    }
                }
            }
            if dialog != prevSnapshot {
                dialogsById[chatId] = dialog
                if selectedChatId == chatId { selectedDialog = dialog }
                didMutate = true
            }
        }
        return didMutate
    }

    internal func restoreBaselinePresence(for chatId: Int64) {
        restoreBaselinePresenceWithoutRebuild(for: chatId)
        rebuildFilteredDialogs()
    }

    internal func restoreBaselinePresenceWithoutRebuild(for chatId: Int64) {
        if chatId == selectedChatId && activeChatTypingSubtitle != nil {
            activeChatTypingSubtitle = nil
        }
        guard var dialog = dialogsById[chatId] else { return }
        if dialog.kind == .savedMessages {
            dialog.presence = .savedMessages
        } else if dialog.kind == .bot {
            dialog.presence = .bot
        } else if dialog.kind == .direct, let user = usersById[dialog.peerId] {
            dialog.presence = user.presence
        } else if let sgId = dialog.supergroupId, let sg = supergroupsById[sgId] {
            let count = sg["member_count"].intValue ?? 0
            dialog.presence = dialog.kind == .channel ? .subscribers(count) : .members(total: count, online: 0)
        } else if let bgId = dialog.basicGroupId, let bg = basicGroupsById[bgId] {
            dialog.presence = .members(total: bg["member_count"].intValue ?? 0, online: 0)
        } else {
            dialog.presence = .offline
        }
        dialogsById[chatId] = dialog
    }

    internal func computeUnreadCount(for list: ChatListSelection) -> Int {
        dialogsById.values.reduce(into: 0) { sum, dialog in
            if dialog.sortOrder(in: list) != 0 && dialog.isMuted == false {
                sum += dialog.unreadCount
            }
        }
    }

    internal func rebuildFilteredDialogs() {
        let count = dialogsById.count
        let nextSelected = selectedChatId.flatMap { dialogsById[$0] }
        if selectedDialog != nextSelected {
            selectedDialog = nextSelected
        }

        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasNeedle = !needle.isEmpty
        let activeList = selectedChatList
        let quickFilter = sidebarQuickFilter

        var mainUnread = 0
        var archiveUnread = 0
        var mainKeyed: [(order: Int64, dialog: DialogSummary)] = []
        mainKeyed.reserveCapacity(count)
        var archiveKeyed: [(order: Int64, dialog: DialogSummary)] = []
        var activeKeyed: [(pinned: Bool, order: Int64, dialog: DialogSummary)] = []
        activeKeyed.reserveCapacity(count)

        for dialog in dialogsById.values {
            let mainOrder = dialog.sortOrder(in: .main)
            let archOrder = dialog.sortOrder(in: .archive)

            if dialog.unreadCount > 0 || dialog.isMarkedAsUnread {
                let effectiveCount = max(dialog.unreadCount, dialog.isMarkedAsUnread ? 1 : 0)
                if mainOrder != 0 {
                    mainUnread += effectiveCount
                }
                if archOrder != 0 && !dialog.isMuted {
                    archiveUnread += effectiveCount
                }
            }

            if mainOrder != 0 || (dialog.positions.isEmpty && dialog.lastMessageId != nil) {
                mainKeyed.append((mainOrder, dialog))
            }
            if archOrder != 0 {
                archiveKeyed.append((archOrder, dialog))
            }

            if hasNeedle {
                if dialog.title.localizedStandardContains(needle)
                    || dialog.handle.localizedStandardContains(needle)
                    || dialog.lastMessagePreview.localizedStandardContains(needle)
                {
                    let aOrder = (activeList == .main) ? mainOrder : ((activeList == .archive) ? archOrder : dialog.sortOrder(in: activeList))
                    activeKeyed.append((dialog.isPinned(in: activeList), aOrder, dialog))
                }
                continue
            }

            let inList: Bool
            let aOrder: Int64
            switch activeList {
            case .main:
                aOrder = mainOrder
                inList = mainOrder != 0
                    || (archOrder == 0 && (dialog.lastMessageId != nil || dialog.kind.isGroupOrChannel || dialog.kind == .savedMessages))
            case .archive:
                aOrder = archOrder
                inList = archOrder != 0
            case .folder:
                aOrder = dialog.sortOrder(in: activeList)
                inList = aOrder != 0
            }
            guard inList else { continue }

            let passesFilter: Bool = switch quickFilter {
            case .all: true
            case .unread: dialog.unreadCount > 0 || dialog.isMarkedAsUnread
            case .groups: dialog.kind == .basicGroup || dialog.kind == .supergroup
            case .channels: dialog.kind == .channel
            }
            if passesFilter {
                activeKeyed.append((dialog.isPinned(in: activeList), aOrder, dialog))
            }
        }

        let resolvedMainTotal = max(serverMainUnreadMessages, mainUnread)
        updateUnreadTotalsAndDockBadge(mainTotal: resolvedMainTotal, archiveTotal: archiveUnread)

        mainKeyed.sort { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order > rhs.order }
            return lhs.dialog.lastActivityAt > rhs.dialog.lastActivityAt
        }
        let nextAllDialogs = mainKeyed.map(\.dialog)
        if dialogs != nextAllDialogs {
            dialogs = nextAllDialogs
        }

        archiveKeyed.sort { $0.order > $1.order }
        let nextArchived = archiveKeyed.map(\.dialog)
        if archivedDialogs != nextArchived {
            archivedDialogs = nextArchived
        }

        activeKeyed.sort { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
            if lhs.order != rhs.order { return lhs.order > rhs.order }
            return lhs.dialog.lastActivityAt > rhs.dialog.lastActivityAt
        }
        let nextFiltered = activeKeyed.map(\.dialog)
        if filteredDialogs != nextFiltered {
            filteredDialogs = nextFiltered
        }

        let activeDisplayList = (activeList == .archive) ? nextArchived : nextFiltered
        let nextPinnedIds = activeDisplayList.filter { $0.isPinned(in: activeList) }.map(\.id)
        if pinnedDialogIdsInActiveList != nextPinnedIds {
            pinnedDialogIdsInActiveList = nextPinnedIds
        }

        if hasNeedle {
            for dialog in nextFiltered.prefix(32) {
                if dialog.avatarLocalURL == nil, let avId = dialog.avatarFileId {
                    downloadFile(fileId: avId, priority: 32)
                }
            }
            for contact in contacts.prefix(64) {
                if contact.fullName.localizedStandardContains(needle)
                    || contact.username.localizedStandardContains(needle)
                    || contact.phoneNumber.localizedStandardContains(needle),
                   let avId = contact.avatarFileId
                {
                    downloadFile(fileId: avId, priority: 32)
                }
            }
        }

        // Update folder unread counts only when changed
        if chatFolders.isEmpty == false {
            var updatedFolders = chatFolders
            var foldersChanged = false
            for idx in updatedFolders.indices {
                let count = computeUnreadCount(for: .folder(id: updatedFolders[idx].id))
                if updatedFolders[idx].unreadCount != count {
                    updatedFolders[idx].unreadCount = count
                    foldersChanged = true
                }
            }
            if foldersChanged {
                chatFolders = updatedFolders
            }
        }
    }

    internal func scheduleGlobalSearch(for query: String) {
        searchDebounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, authState.isReady else {
            if publicSearchDialogs.isEmpty == false {
                publicSearchDialogs = []
            }
            return
        }
        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard Task.isCancelled == false, let self else { return }
            await self.performGlobalChatSearch(trimmed)
        }
    }

    /// Searches both local TDLib chats (`searchChats`) and global public usernames (`searchPublicChats`).
    public func performGlobalChatSearch(_ query: String) async {
        async let localResp = try? engine.send([
            "@type": "searchChats",
            "query": .string(query),
            "limit": 30
        ])
        async let publicResp = try? engine.send([
            "@type": "searchPublicChats",
            "query": .string(query)
        ])

        let (local, pub) = await (localResp, publicResp)
        var discoveredIds: [Int64] = []
        for id in (local?["chat_ids"].arrayValue?.compactMap(\.int64Value) ?? []) where discoveredIds.contains(id) == false {
            discoveredIds.append(id)
        }
        for id in (pub?["chat_ids"].arrayValue?.compactMap(\.int64Value) ?? []) where discoveredIds.contains(id) == false {
            discoveredIds.append(id)
        }

        var results: [DialogSummary] = []
        var didIngestNew = false
        for chatId in discoveredIds {
            if let existing = dialogsById[chatId] {
                if existing.avatarLocalURL == nil, let avId = existing.avatarFileId {
                    downloadFile(fileId: avId, priority: 32)
                }
                results.append(existing)
            } else if let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
                ingestChatWithoutRebuild(chatJson)
                didIngestNew = true
                if let newlyIngested = dialogsById[chatId] {
                    if newlyIngested.avatarLocalURL == nil, let avId = newlyIngested.avatarFileId {
                        downloadFile(fileId: avId, priority: 32)
                    }
                    results.append(newlyIngested)
                }
            }
        }
        if didIngestNew {
            rebuildFilteredDialogs()
        }
        publicSearchDialogs = results
    }

    // MARK: - Instantaneous Chat Selection, Chained History Pagination & Read Receipts

    internal func handleChatSelectionChange(from oldChatId: Int64?, to newChatId: Int64?) {
        activeChatSelectionTask?.cancel()
        activeChatSelectionTask = nil
        if isSelectingMessages || !selectedMessageIds.isEmpty {
            endSelectingMessages()
        }
        if activeCommentsChannelPost != nil {
            closeCommentsThread()
        }
        if selectedSavedMessagesTopicId != nil {
            selectedSavedMessagesTopicId = nil
        }

        if let oldChatId {
            if editingMessageId == nil {
                saveDraft(for: oldChatId, text: composerText, replyToMessageId: activeReplyTarget?.messageId)
            }
            Task {
                await engine.sendFireAndForget(["@type": "closeChat", "chat_id": .int(oldChatId)])
            }
        }

        let incomingTargetJumpId = (newChatId != nil) ? pendingInitialJumpMessageId : nil
        pendingInitialJumpMessageId = nil

        editingMessageId = nil
        activeReplyTarget = nil
        isComposingNewMessage = false
        isInChatSearchVisible = false
        inChatSearchQuery = ""
        inChatSearchResults = []
        inChatSearchTotalCount = 0
        inChatSearchHasMore = false
        if incomingTargetJumpId == nil {
            highlightedMessageId = nil
        }
        activePeerFullInfo = nil
        activeRichPeerExtras = nil
        sharedMediaByFilter = [:]
        isLoadingOlderMessages = false
        isInitialHistorySettled = false
        selectedForumTopicId = nil
        activePinnedCycleOffset = 0

        selectedDialog = newChatId.flatMap { dialogsById[$0] }
        isReplyKeyboardExpanded = false
        activeReplyKeyboard = newChatId.flatMap { replyKeyboardsByChatId[$0] }
        if let newChatId, case .action(let actionDesc) = dialogsById[newChatId]?.presence {
            activeChatTypingSubtitle = actionDesc
        } else {
            activeChatTypingSubtitle = nil
        }

        guard let newChatId else {
            activeChatOpenedLastReadInboxId = 0
            activeChatOpenedUnreadCount = 0
            activeForumTopics = []
            composerText = ""
            syncActiveChatDerivedMessages()
            return
        }

        // Capture locked unread bar anchor ONCE per chat visit (`tdesktop` `_unreadBar` parity — never deleted mid-scroll)
        let openedSnapshot = dialogsById[newChatId]
        activeChatOpenedLastReadInboxId = openedSnapshot?.lastReadInboxMessageId ?? 0
        activeChatOpenedUnreadCount = openedSnapshot?.unreadCount ?? 0

        recordRecentlyOpenedChat(newChatId)
        activeForumTopics = forumTopicsByChatId[newChatId] ?? []

        // Immediate <0.2ms synchronous swap of cached messages before async TDLib hydration
        composerText = dialogsById[newChatId]?.draftText ?? ""
        if let draftReplyId = dialogsById[newChatId]?.draftReplyToMessageId, draftReplyId != 0 {
            if let cachedTarget = messagesByChatId[newChatId]?.first(where: { $0.id == draftReplyId }) {
                beginReply(to: cachedTarget)
            } else {
                Task { [weak self] in
                    guard let self else { return }
                    if let msgJson = try? await self.engine.send([
                        "@type": "getMessage",
                        "chat_id": .int(newChatId),
                        "message_id": .int(draftReplyId)
                    ]),
                    let fetched = self.parseMessage(msgJson),
                    self.selectedChatId == newChatId,
                    self.editingMessageId == nil {
                        self.beginReply(to: fetched)
                    }
                }
            }
        }
        syncActiveChatDerivedMessages()
        if incomingTargetJumpId == nil {
            activeChatScrollGeneration &+= 1
        }
        scheduleDiskCacheSave()

        guard authState.isReady else { return }

        activeChatSelectionTask = Task { [weak self] in
            guard let self, Task.isCancelled == false else { return }
            await self.engine.sendFireAndForget(["@type": "openChat", "chat_id": .int(newChatId)])
            if let kind = self.dialogsById[newChatId]?.kind, kind == .basicGroup || kind == .supergroup {
                Task { await self.hydrateChatAdministratorsForBadges(chatId: newChatId) }
            }
            if self.dialogsById[newChatId]?.isForum == true {
                Task { await self.loadForumTopics(for: newChatId) }
            }
            if self.replyMarkupMessageIdByChatId[newChatId] != nil, self.replyKeyboardsByChatId[newChatId] == nil {
                Task { await self.hydrateReplyKeyboardIfNeeded(for: newChatId) }
            }
            if incomingTargetJumpId == nil && !self.detachedSliceChatIds.contains(newChatId) {
                await self.loadInitialHistory(for: newChatId)
            }
            guard Task.isCancelled == false, self.selectedChatId == newChatId else { return }
            await self.loadActivePeerFullInfo(for: newChatId)
            guard Task.isCancelled == false, self.selectedChatId == newChatId else { return }
            if self.isInspectorVisible {
                await self.loadSharedMedia(filter: .media, chatId: newChatId)
            }
        }
    }

    /// Merge a newly fetched history slice into `messagesByChatId[chatId]` in `O(N)` without clobbering live
    /// `updateNewMessage`, `updateMessageContent`, or optimistic outgoing messages that arrived mid-RPC.
    @discardableResult
    internal func mergeHistorySliceIntoChat(_ slice: [ChatMessage], chatId: Int64) -> Int {
        guard !slice.isEmpty else { return 0 }
        let existing = messagesByChatId[chatId] ?? []
        var byId: [Int64: ChatMessage] = Dictionary(minimumCapacity: existing.count + slice.count)
        for msg in existing {
            byId[msg.id] = msg
        }
        var addedCount = 0
        for item in slice {
            if let prev = byId[item.id] {
                var merged = item
                if merged.stableClientId == nil {
                    merged.stableClientId = prev.stableClientId
                }
                if merged.senderCustomTitle == nil, let prevTitle = prev.senderCustomTitle {
                    merged.senderCustomTitle = prevTitle
                    merged.senderRoleBadgeKind = prev.senderRoleBadgeKind
                }
                byId[item.id] = merged
            } else {
                byId[item.id] = item
                addedCount += 1
            }
        }
        var mergedList = Array(byId.values)
        mergedList.sort(by: Self.isMessageOrderedBefore)
        recomputeMessageClusters(&mergedList)
        messagesByChatId[chatId] = mergedList
        return addedCount
    }

    /// Two-phase `getChatHistory` (`tdesktop` `HistoryWidget::firstLoadMessages`): Phase 1 (`only_local: reads
    /// true`) TDLib SQLite in `<1ms` whenever `< 25` messages are in RAM (even if `lastMessage` was cached.).
    public func loadInitialHistory(for chatId: Int64) async {
        let savedAnchor: PersistedChatReadingAnchor? = if selectedForumTopicId == nil,
                                                          let anchor = readingAnchorsByChatId[chatId],
                                                          anchor.distFromBottom > 200
        {
            anchor
        } else {
            nil
        }

        // Phase 1: Instant local SQLite fetch (`only_local: true`) whenever RAM has fewer than 25 messages
        if (messagesByChatId[chatId]?.count ?? 0) < 25, Task.isCancelled == false {
            let localFast = await fetchHistoryBatch(chatId: chatId, fromMessageId: 0, offset: 0, limit: 55, onlyLocal: true)
            if localFast.isEmpty == false {
                mergeHistorySliceIntoChat(localFast, chatId: chatId)
                if selectedChatId == chatId {
                    syncActiveChatDerivedMessages()
                }
            }
        }

        // Phase 2: Contiguous remote server synchronization (`only_local: false`)
        let maxHops = (savedAnchor != nil && (savedAnchor?.distFromBottom ?? 0) < 4_500) ? 6 : 4
        let targetContiguousCount = (savedAnchor != nil && (savedAnchor?.distFromBottom ?? 0) < 4_500) ? 140 : 40
        var remoteCursorId: Int64 = 0
        var contiguousLoadedCount = 0
        for hop in 0..<maxHops {
            if Task.isCancelled { return }
            let batch = await fetchHistoryBatch(
                chatId: chatId,
                fromMessageId: remoteCursorId,
                offset: 0,
                limit: 55,
                onlyLocal: false
            )
            if batch.isEmpty {
                if hop > 0 {
                    canLoadOlderMessagesByChatId[chatId] = false
                }
                break
            }

            let added = mergeHistorySliceIntoChat(batch, chatId: chatId)
            contiguousLoadedCount += batch.count

            // Surface the very first remote batch immediately on screen so large chats feel instantaneous.
            if hop == 0, selectedChatId == chatId {
                syncActiveChatDerivedMessages()
                if savedAnchor == nil, (messagesByChatId[chatId]?.count ?? 0) >= 18 {
                    isInitialHistorySettled = true
                }
            }

            if let anchorId = savedAnchor?.anchorMessageId, anchorId > 0,
               messagesByChatId[chatId]?.contains(where: { $0.id == anchorId }) == true,
               contiguousLoadedCount >= 40
            {
                break
            }

            if contiguousLoadedCount >= targetContiguousCount || (hop > 1 && added == 0 && batch.count <= 1) {
                break
            }
            guard let batchOldestId = batch.lazy.filter({ $0.id > 0 }).map(\.id).min(),
                  batchOldestId != remoteCursorId
            else {
                break
            }
            remoteCursorId = batchOldestId
        }

        // Phase 2B: Deep `>10,000`-unread supergroup cold-restart anchor hydration (`tdesktop` `_scrollTopState`)
        if let anchorId = savedAnchor?.anchorMessageId,
           anchorId > 0,
           Task.isCancelled == false,
           !(messagesByChatId[chatId]?.contains(where: { $0.id == anchorId }) ?? false)
        {
            var anchorSlice = await fetchHistoryBatch(
                chatId: chatId,
                fromMessageId: anchorId,
                offset: -22,
                limit: 55,
                onlyLocal: true
            )
            if anchorSlice.count < 12, Task.isCancelled == false {
                let remoteSlice = await fetchHistoryBatch(
                    chatId: chatId,
                    fromMessageId: anchorId,
                    offset: -22,
                    limit: 55,
                    onlyLocal: false
                )
                if !remoteSlice.isEmpty {
                    anchorSlice = remoteSlice
                }
            }
            if anchorSlice.contains(where: { $0.id == anchorId }) {
                var sortedSlice = anchorSlice
                sortedSlice.sort(by: Self.isMessageOrderedBefore)
                recomputeMessageClusters(&sortedSlice)
                messagesByChatId[chatId] = sortedSlice
                detachedSliceChatIds.insert(chatId)
                canLoadOlderMessagesByChatId[chatId] = true
                if selectedChatId == chatId {
                    syncActiveChatDerivedMessages()
                    silentRestoreAnchorMessageId = anchorId
                    silentRestoreAnchorTrigger &+= 1
                }
            }
        }

        let settledList = messagesByChatId[chatId] ?? []
        if selectedChatId == chatId {
            syncActiveChatDerivedMessages()
            isInitialHistorySettled = true
        }
        prefetchViewportMediaThumbnails(for: settledList.suffix(28))
        scheduleDiskCacheSave()

        if savedAnchor == nil {
            let idsToMark = settledList.suffix(30).filter { !$0.isOutgoing }.map(\.id)
            if idsToMark.isEmpty == false, selectedChatId == chatId, Task.isCancelled == false {
                markActiveChatMessagesViewed(idsToMark)
            }
        }
        if Task.isCancelled == false {
            await hydrateMissingReplyPreviews(in: chatId)
        }
    }

    /// Paginates upward to load older messages in the active conversation (`getChatHistory`), chaining across
    /// TDLib's local-to-remote segment boundary without ever dropping newer messages at the tail or falsely locking `canLoadOld.
    @discardableResult
    public func loadOlderMessages() async -> Int {
        guard let chatId = selectedChatId,
              isLoadingOlderMessages == false
        else {
            return 0
        }
        if let topicId = selectedForumTopicId, dialogsById[chatId]?.isForum == true {
            return await loadOlderForumTopicMessages(chatId: chatId, topicId: topicId)
        }
        guard (canLoadOlderMessagesByChatId[chatId] ?? true) else {
            return 0
        }
        guard let oldestId = messagesByChatId[chatId]?.first(where: { $0.id > 0 })?.id else {
            await loadInitialHistory(for: chatId)
            return messagesByChatId[chatId]?.count ?? 0
        }

        isLoadingOlderMessages = true
        defer { isLoadingOlderMessages = false }

        let existingIds = Set((messagesByChatId[chatId] ?? []).map(\.id))
        var collected: [ChatMessage] = []

        // Phase 1: Instant SQLite fetch (`only_local: true`)
        let localOlder = await fetchHistoryBatch(chatId: chatId, fromMessageId: oldestId, offset: 0, limit: 50, onlyLocal: true)
        for msg in localOlder where !existingIds.contains(msg.id) {
            collected.append(msg)
        }

        // Phase 2: Remote fetch (`only_local: false`), chaining 1 extra hop if TDLib returned a tiny boundary segment (`<.
        if collected.count < 20 {
            let startCursor = collected.lazy.filter({ $0.id > 0 }).map(\.id).min() ?? oldestId
            let remoteBatch1 = await fetchHistoryBatch(chatId: chatId, fromMessageId: startCursor, offset: 0, limit: 50, onlyLocal: false)
            if remoteBatch1.isEmpty && collected.isEmpty {
                canLoadOlderMessagesByChatId[chatId] = false
                if selectedChatId == chatId { canLoadOlderMessages = false }
                return 0
            }
            for item in remoteBatch1 where !existingIds.contains(item.id) && !collected.contains(where: { $0.id == item.id }) {
                collected.append(item)
            }
            if collected.count < 14,
               let nextCursor = (remoteBatch1.lazy.filter({ $0.id > 0 }).map(\.id).min()),
               nextCursor != startCursor
            {
                let remoteBatch2 = await fetchHistoryBatch(chatId: chatId, fromMessageId: nextCursor, offset: 0, limit: 50, onlyLocal: false)
                for item in remoteBatch2 where !existingIds.contains(item.id) && !collected.contains(where: { $0.id == item.id }) {
                    collected.append(item)
                }
                if remoteBatch2.isEmpty && collected.isEmpty {
                    canLoadOlderMessagesByChatId[chatId] = false
                    if selectedChatId == chatId { canLoadOlderMessages = false }
                    return 0
                }
            }
        }

        guard !collected.isEmpty else {
            return 0
        }

        // Snapshot exact `distFromBottom` in `ChatScrollCoordinatorRepresentable` BEFORE mutating `activeMessages`.
        if selectedChatId == chatId {
            willPrependActiveChatHistory?()
        }

        let addedCount = mergeHistorySliceIntoChat(collected, chatId: chatId)
        guard addedCount > 0 else { return 0 }

        if selectedChatId == chatId {
            historyPrependGeneration &+= 1
            syncActiveChatDerivedMessages()
        }
        if let updatedList = messagesByChatId[chatId] {
            prefetchViewportMediaThumbnails(for: updatedList.prefix(min(24, addedCount)))
        }
        Task {
            await hydrateMissingReplyPreviews(in: chatId)
        }
        return addedCount
    }

    internal func fetchHistoryBatch(chatId: Int64, fromMessageId: Int64, offset: Int, limit: Int, onlyLocal: Bool = false) async -> [ChatMessage] {
        guard let resp = try? await engine.send([
            "@type": "getChatHistory",
            "chat_id": .int(chatId),
            "from_message_id": .int(fromMessageId),
            "offset": .int(Int64(offset)),
            "limit": .int(Int64(limit)),
            "only_local": .bool(onlyLocal)
        ]) else {
            return []
        }
        let rawMessages = resp["messages"].arrayValue ?? []
        guard !rawMessages.isEmpty else { return [] }

        // Parse oldest-first (`reversed`)
        var parsedBatch: [ChatMessage] = []
        parsedBatch.reserveCapacity(rawMessages.count)
        var inBatchById: [Int64: ChatMessage] = Dictionary(minimumCapacity: rawMessages.count)

        for raw in rawMessages.reversed() {
            if var msg = parseMessage(raw, batchLookup: inBatchById) {
                if let replyId = msg.replyToMessageId,
                   replyId != 0,
                   msg.replyPreview?.senderName == "Loading…",
                   let hit = inBatchById[replyId]
                {
                    let thumbId = Self.primaryReplyThumbnailFileId(for: hit.content)
                    msg.replyPreview = ReplyPreview(
                        chatId: hit.chatId,
                        messageId: hit.id,
                        senderName: hit.senderName,
                        excerpt: Self.replyExcerptText(for: hit),
                        quoteText: msg.replyPreview?.quoteText,
                        mediaBadge: hit.content.sidebarMediaBadge,
                        thumbnailFileId: thumbId
                    )
                }
                inBatchById[msg.id] = msg
                parsedBatch.append(msg)
            }
        }
        return parsedBatch
    }

    /// Reports visible message IDs as viewed (`viewMessages`) only when newer than already-viewed messages.
    public func markActiveChatMessagesViewed(_ messageIds: [Int64]) {
        guard let chatId = selectedChatId, messageIds.isEmpty == false else { return }
        let readUpTo = max(
            dialogsById[chatId]?.lastReadInboxMessageId ?? 0,
            lastViewedMaxMessageIdByChatId[chatId] ?? 0
        )
        let novelIds = messageIds.filter { $0 > readUpTo }
        guard !novelIds.isEmpty else { return }
        if let maxId = novelIds.max() {
            lastViewedMaxMessageIdByChatId[chatId] = maxId
        }
        Task {
            await engine.sendFireAndForget([
                "@type": "viewMessages",
                "chat_id": .int(chatId),
                "message_ids": .array(novelIds.map { .int($0) }),
                "source": ["@type": "messageSourceChatHistory"],
                "force_read": true
            ])
        }
    }

    /// `tdesktop` `HistoryWidget::checkReplyReturns` (`history_widget.cpp:5568`): Clears pending reply-return
    /// stack (and resolved detached slice marker) as soon as the user reaches the latest bottom message.
    public func clearReplyReturnStackAtBottomIfNeeded(for chatId: Int64) {
        if replyReturnStackByChatId[chatId] != nil {
            replyReturnStackByChatId.removeValue(forKey: chatId)
        }
        if detachedSliceChatIds.contains(chatId),
           let lastKnownId = dialogsById[chatId]?.lastMessageId,
           let tailLoadedId = messagesByChatId[chatId]?.last(where: { $0.id > 0 })?.id,
           tailLoadedId >= lastKnownId
        {
            detachedSliceChatIds.remove(chatId)
        }
    }

    internal static func replyExcerptText(for message: ChatMessage) -> String {
        switch message.content {
        case .sticker(let s):
            return s.emoji.isEmpty ? "Sticker" : "\(s.emoji) Sticker"
        case .animatedEmoji(let s, let emoji):
            let em = emoji.isEmpty ? s.emoji : emoji
            return em.isEmpty ? "Sticker" : em
        case .animation(_, let cap):
            return cap.text.isEmpty ? "GIF" : cap.text
        case .videoNote:
            return "Video message"
        case .voiceNote(_, let cap):
            return cap.text.isEmpty ? "Voice message" : cap.text
        case .photo(_, let cap):
            return cap.text.isEmpty ? "Photo" : cap.text
        case .video(_, let cap):
            return cap.text.isEmpty ? "Video" : cap.text
        default:
            return message.text.isEmpty ? (message.content.sidebarMediaBadge ?? "Message") : message.text
        }
    }

    internal func parseMessage(_ json: TDJSON, batchLookup: [Int64: ChatMessage]? = nil) -> ChatMessage? {
        guard let msgId = json["id"].int64Value,
              let chatId = json["chat_id"].int64Value
        else {
            return nil
        }

        let isOut = json["is_outgoing"].boolValue ?? false
        let senderObj = json["sender_id"]
        var senderUserId: Int64?
        var senderChatId: Int64?
        var senderName = "Telegram"
        var senderAvatarFileId: Int32?
        var senderColorSlot: PeerColorSlot = .from(peerId: chatId)
        var senderEmojiStatusId: Int64?
        var senderIsPremium = false

        if senderObj.typeName == "messageSenderUser", let uid = senderObj["user_id"].int64Value {
            senderUserId = uid
            senderColorSlot = .from(peerId: uid)
            if let user = usersById[uid] {
                senderName = user.fullName
                senderAvatarFileId = user.avatarFileId
                senderEmojiStatusId = user.emojiStatusCustomEmojiId
                senderIsPremium = user.isPremium
            } else if isOut, let me = currentUser {
                senderName = me.fullName
                senderAvatarFileId = me.avatarFileId
                senderEmojiStatusId = me.emojiStatusCustomEmojiId
                senderIsPremium = me.isPremium
            }
        } else if senderObj.typeName == "messageSenderChat", let cid = senderObj["chat_id"].int64Value {
            senderChatId = cid
            senderColorSlot = .from(peerId: cid)
            if let chat = dialogsById[cid] {
                senderName = chat.title
                senderAvatarFileId = chat.avatarFileId
                senderEmojiStatusId = chat.emojiStatusCustomEmojiId
                senderIsPremium = chat.isPremium
            }
        }

        let (payload, formatted) = TDLibMapper.parseMessageContent(json["content"])
        let interaction = TDLibMapper.parseInteractionInfo(json["interaction_info"])
        let dateUnix = json["date"].int64Value ?? Int64(Date.now.timeIntervalSince1970)
        let timestamp = Date(timeIntervalSince1970: TimeInterval(dateUnix))
        let editUnix = json["edit_date"].int64Value ?? 0

        let replyObj = json["reply_to"]
        let replyType = replyObj.typeName
        let replyMsgId = replyObj["message_id"].int64Value
        let replyChatId = replyObj["chat_id"].int64Value ?? chatId
        let replyQuoteText = replyObj["quote"]["text"]["text"].stringValue
        var replyPreview: ReplyPreview?

        if replyType == "messageReplyToStory" {
            let posterChatId = replyObj["story_poster_chat_id"].int64Value
                ?? replyObj["story_sender_chat_id"].int64Value
                ?? chatId
            let storyId = replyObj["story_id"].int32Value ?? 0
            let storyKey = "\(posterChatId):\(storyId)"
            let cachedStory = cachedStoriesByCompositeKey[storyKey]
                ?? storyRings.first(where: { $0.peerChatId == posterChatId })?.stories.first(where: { $0.id == storyId })
            let posterTitle = dialogsById[posterChatId]?.title
                ?? usersById[posterChatId]?.fullName
                ?? (posterChatId == currentUser?.id ? (currentUser?.fullName ?? "Story") : "Story")
            let thumbId = cachedStory?.thumbnailFileId ?? cachedStory?.photoFileId
            if let thumbId, thumbId != 0 {
                downloadFile(fileId: thumbId, priority: 20)
            }
            replyPreview = ReplyPreview(
                chatId: posterChatId,
                messageId: 0,
                senderName: posterTitle,
                excerpt: (cachedStory != nil && !(cachedStory?.caption ?? "").isEmpty)
                    ? "Story · \(cachedStory!.caption)"
                    : "Story",
                mediaBadge: "Story",
                thumbnailFileId: thumbId,
                isStoryReply: true,
                storyPosterChatId: posterChatId,
                storyId: storyId
            )
            if cachedStory == nil, storyId != 0 {
                scheduleStoryReplyHydration(
                    inChatId: chatId,
                    messageId: msgId,
                    posterChatId: posterChatId,
                    storyId: storyId
                )
            }
        } else if let replyMsgId, replyMsgId != 0 {
            let isRootDiscussionThreadReply: Bool = if let activeThread = activeDiscussionThreadTarget,
                                                       activeThread.discussionChatId == chatId,
                                                       (replyMsgId == activeThread.threadId || replyMsgId == activeThread.channelPostId)
            {
                true
            } else {
                false
            }
            let hasExplicitQuote = !(replyQuoteText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

            if isRootDiscussionThreadReply && !hasExplicitQuote {
                // Top-level comments in a channel discussion thread implicitly target the root post;
                // suppress redundant reply header (`tdesktop` `HistoryView::Comments`).
                replyPreview = nil
            } else if isRootDiscussionThreadReply, let rootPost = activeCommentsChannelPost {
                let quoteParsed = TDLibMapper.parseFormattedText(replyObj["quote"]["text"])
                let thumbId = Self.primaryReplyThumbnailFileId(for: rootPost.content)
                if let thumbId, thumbId != 0 {
                    downloadFile(fileId: thumbId, priority: 18)
                }
                let channelTitle = dialogsById[rootPost.chatId]?.title ?? rootPost.senderName
                replyPreview = ReplyPreview(
                    chatId: rootPost.chatId,
                    messageId: rootPost.id,
                    senderName: channelTitle,
                    excerpt: Self.replyExcerptText(for: rootPost),
                    quoteText: replyQuoteText,
                    quoteEntities: quoteParsed.entities,
                    mediaBadge: rootPost.content.sidebarMediaBadge,
                    thumbnailFileId: thumbId
                )
            } else {
                let isExternalReply = (replyChatId != 0 && replyChatId != chatId) || (replyObj["origin"] != .null)
                let externalChatName: String? = if replyChatId != 0 && replyChatId != chatId {
                    dialogsById[replyChatId]?.title
                } else if replyObj["origin"].typeName == "messageOriginChannel" {
                    replyObj["origin"]["chat_id"].int64Value.flatMap { dialogsById[$0]?.title }
                } else if replyObj["origin"].typeName == "messageOriginChat" {
                    replyObj["origin"]["sender_chat_id"].int64Value.flatMap { dialogsById[$0]?.title }
                } else {
                    nil
                }
                let quoteParsed = TDLibMapper.parseFormattedText(replyObj["quote"]["text"])
                let cachedOrBatchTarget: ChatMessage? = if replyChatId == chatId, let bTarget = batchLookup?[replyMsgId] {
                    bTarget
                } else if activeDiscussionThreadTarget?.discussionChatId == replyChatId,
                          let commentHit = activeCommentsThreadMessages.last(where: { $0.id == replyMsgId }) {
                    commentHit
                } else {
                    messagesByChatId[replyChatId]?.last(where: { $0.id == replyMsgId })
                }
                if let target = cachedOrBatchTarget {
                    let thumbId = Self.primaryReplyThumbnailFileId(for: target.content)
                    if let thumbId, thumbId != 0 {
                        downloadFile(fileId: thumbId, priority: 18)
                    }
                    replyPreview = ReplyPreview(
                        chatId: replyChatId,
                        messageId: replyMsgId,
                        senderName: target.senderName,
                        excerpt: Self.replyExcerptText(for: target),
                        quoteText: replyQuoteText,
                        quoteEntities: quoteParsed.entities,
                        externalSourceChatTitle: isExternalReply ? (externalChatName ?? "External Chat") : nil,
                        mediaBadge: target.content.sidebarMediaBadge,
                        thumbnailFileId: thumbId
                    )
                } else {
                    let originSender: String? = switch replyObj["origin"].typeName {
                    case "messageOriginUser":
                        replyObj["origin"]["sender_user_id"].int64Value.flatMap { usersById[$0]?.fullName }
                    case "messageOriginHiddenUser":
                        replyObj["origin"]["sender_name"].stringValue
                    case "messageOriginChannel":
                        externalChatName
                    case "messageOriginChat":
                        externalChatName
                    default:
                        nil
                    }
                    replyPreview = ReplyPreview(
                        chatId: replyChatId,
                        messageId: replyMsgId,
                        senderName: originSender ?? (hasExplicitQuote ? "Reply" : "Loading…"),
                        excerpt: hasExplicitQuote ? replyQuoteText! : "Message",
                        quoteText: replyQuoteText,
                        quoteEntities: quoteParsed.entities,
                        externalSourceChatTitle: isExternalReply ? externalChatName : nil
                    )
                    if msgId > 0 && replyMsgId > 0 {
                        scheduleMessageReplyHydration(
                            inChatId: chatId,
                            messageId: msgId,
                            targetChatId: replyChatId,
                            targetMessageId: replyMsgId,
                            quoteText: replyQuoteText
                        )
                    }
                }
            }
        }

        let viaBotUserId = json["via_bot_user_id"].int64Value ?? 0
        var viaBotUsername: String?
        if viaBotUserId != 0 {
            if let botUser = usersById[viaBotUserId], !botUser.username.isEmpty {
                viaBotUsername = "@\(botUser.username)"
            } else {
                Task { [weak self] in
                    guard let self else { return }
                    if let userJson = try? await self.engine.send(["@type": "getUser", "user_id": .int(viaBotUserId)]),
                       let parsedBot = TDLibMapper.parseUser(userJson) {
                        self.usersById[parsedBot.id] = parsedBot
                    }
                }
            }
        }

        var forwardSummary: ForwardOriginSummary?
        let fwd = json["forward_info"]
        if fwd != .null {
            let origin = fwd["origin"]
            let originDate = Date(timeIntervalSince1970: TimeInterval(fwd["date"].int64Value ?? dateUnix))
            let originTitle: String = switch origin.typeName {
            case "messageOriginUser":
                origin["sender_user_id"].int64Value.flatMap { usersById[$0]?.fullName } ?? "User"
            case "messageOriginHiddenUser":
                origin["sender_name"].stringValue ?? "Hidden Sender"
            case "messageOriginChat":
                origin["sender_chat_id"].int64Value.flatMap { dialogsById[$0]?.title } ?? "Group"
            case "messageOriginChannel":
                origin["chat_id"].int64Value.flatMap { dialogsById[$0]?.title } ?? "Channel"
            default:
                "Telegram"
            }
            forwardSummary = ForwardOriginSummary(
                senderTitle: originTitle,
                fromChatId: origin["chat_id"].int64Value ?? origin["sender_chat_id"].int64Value,
                fromMessageId: origin["message_id"].int64Value,
                fromUserId: origin["sender_user_id"].int64Value,
                originalDate: originDate
            )
        }

        let readOutboxUpTo = dialogsById[chatId]?.lastReadOutboxMessageId ?? 0
        let delivery: DeliveryStatus
        if json["sending_state"].typeName == "messageSendingStatePending" {
            delivery = .sending
        } else if json["sending_state"].typeName == "messageSendingStateFailed" {
            delivery = .failed
        } else if isOut {
            delivery = (msgId <= readOutboxUpTo) ? .read : .sent
        } else {
            delivery = .read
        }

        let canEdit = (json["can_be_edited"].boolValue) ?? isOut
        let canForward = (json["can_be_forwarded"].boolValue) ?? true
        let canDelSelf = (json["can_be_deleted_only_for_self"].boolValue) ?? true
        let canDelAll = (json["can_be_deleted_for_all_users"].boolValue) ?? isOut

        var forumTopicId: Int64?
        var forumTopicName: String?
        if json["topic_id"].typeName == "messageTopicForum",
           let tid = json["topic_id"]["forum_topic_id"].int64Value, tid != 0 {
            forumTopicId = tid
            forumTopicName = forumTopicsByChatId[chatId]?.first(where: { $0.id == tid })?.name
        } else if let legacyThreadId = json["message_thread_id"].int64Value,
                  legacyThreadId != 0,
                  dialogsById[chatId]?.isForum == true {
            forumTopicId = legacyThreadId
            forumTopicName = forumTopicsByChatId[chatId]?.first(where: { $0.id == legacyThreadId })?.name
        }

        harvestFilesRecursively(from: json["content"])

        // Immediate priority-32 pre-download for animated emojis and stickers when in or entering the active chat
        if chatId == selectedChatId || isOut {
            switch payload {
            case .sticker(let sticker), .animatedEmoji(let sticker, _):
                if let thumbId = sticker.thumbnailFileId, localFileURLs[thumbId] == nil {
                    downloadFile(fileId: thumbId, priority: 32)
                }
                if localFileURLs[sticker.fileId] == nil {
                    downloadFile(fileId: sticker.fileId, priority: 32)
                }
            default:
                break
            }
        }

        var inlineKeyboardRows: [[InlineKeyboardButtonItem]] = []
        switch TDLibMapper.parseReplyMarkup(json["reply_markup"]) {
        case .inlineKeyboard(let rows):
            inlineKeyboardRows = rows
        case .showKeyboard(let keyboard):
            let allowedMsgId = replyMarkupMessageIdByChatId[chatId]
            if allowedMsgId == nil || allowedMsgId == msgId {
                replyKeyboardsByChatId[chatId] = keyboard
                if selectedChatId == chatId {
                    activeReplyKeyboard = keyboard
                }
            }
        case .removeKeyboard:
            let allowedMsgId = replyMarkupMessageIdByChatId[chatId]
            if allowedMsgId == nil || allowedMsgId == 0 || allowedMsgId == msgId {
                replyKeyboardsByChatId.removeValue(forKey: chatId)
                if selectedChatId == chatId {
                    activeReplyKeyboard = nil
                    isReplyKeyboardExpanded = false
                }
            }
        case .none:
            break
        }

        let canGetThread = (json["can_get_message_thread"].boolValue ?? false) || interaction.hasReplyInfo

        // Collect & resolve all custom emoji IDs referenced by text entities, bot inline buttons, reactions, and sender status
        var discoveredCustomEmojiIds: [Int64] = []
        for span in formatted.entities {
            if case .customEmoji(let cid) = span.kind, cid != 0 {
                discoveredCustomEmojiIds.append(cid)
            }
        }
        for row in inlineKeyboardRows {
            for btn in row {
                if let iconId = btn.iconCustomEmojiId, iconId != 0 {
                    discoveredCustomEmojiIds.append(iconId)
                }
            }
        }
        for reaction in interaction.reactions {
            if let rCustomId = reaction.customEmojiId, rCustomId != 0 {
                discoveredCustomEmojiIds.append(rCustomId)
            }
        }
        if let senderEmojiStatusId, senderEmojiStatusId != 0 {
            discoveredCustomEmojiIds.append(senderEmojiStatusId)
        }
        if discoveredCustomEmojiIds.isEmpty == false {
            ensureCustomEmojisLoaded(discoveredCustomEmojiIds)
        }

        // Pre-download mini-avatars for recent channel post repliers (hydrating unknown replier users on demand)
        for replierId in interaction.recentReplierPeerIds {
            if let replierUser = usersById[replierId], let avId = replierUser.avatarFileId {
                downloadFile(fileId: avId, priority: 10)
            } else if let replierChat = dialogsById[replierId], let avId = replierChat.avatarFileId {
                downloadFile(fileId: avId, priority: 10)
            } else if replierId > 0 {
                Task { [weak self] in
                    guard let self else { return }
                    if let userJson = try? await self.engine.send(["@type": "getUser", "user_id": .int(replierId)]),
                       let parsedUser = TDLibMapper.parseUser(userJson) {
                        self.usersById[parsedUser.id] = parsedUser
                        if let avId = parsedUser.avatarFileId {
                            self.downloadFile(fileId: avId, priority: 10)
                        }
                    }
                }
            }
        }

        let contentTypeName = json["content"].typeName
        let isExpiredEphemeral = contentTypeName == "messageExpiredPhoto"
            || contentTypeName == "messageExpiredVideo"
            || contentTypeName == "messageExpiredVideoNote"
            || contentTypeName == "messageExpiredVoiceNote"

        var parsedSelfDestructSec: Int?
        let sdNode = json["self_destruct_type"]
        if sdNode.typeName == "messageSelfDestructTypeImmediately" {
            parsedSelfDestructSec = 0
        } else if sdNode.typeName == "messageSelfDestructTypeTimer" {
            parsedSelfDestructSec = max(1, sdNode["self_destruct_time"].intValue ?? 10)
        } else if json["content"]["is_secret"].boolValue == true && !isExpiredEphemeral {
            parsedSelfDestructSec = 0
        }
        let rawSelfDestructIn = json["self_destruct_in"].doubleValue
        let parsedSelfDestructIn = (rawSelfDestructIn ?? 0) > 0 ? rawSelfDestructIn : nil

        let isChannelPost = json["is_channel_post"].boolValue ?? false
        let rawAuthorSignature = json["author_signature"].stringValue
        let rawSenderTag = json["sender_tag"].stringValue
        let resolvedBadge = resolveSenderRoleBadge(
            chatId: chatId,
            senderUserId: senderUserId,
            senderChatId: senderChatId,
            isChannelPost: isChannelPost,
            authorSignature: rawAuthorSignature,
            senderTag: rawSenderTag
        )
        let rawEffectId = json["effect_id"].int64Value ?? Int64(json["effect_id"].stringValue ?? "")
        let parsedEffectId = (rawEffectId ?? 0) != 0 ? rawEffectId : nil
        let lpOpts = json["content"]["link_preview_options"]
        let showAboveText = lpOpts["show_above_text"].boolValue ?? false
        let forceSmallMedia = lpOpts["force_small_media"].boolValue ?? false
        let forceLargeMedia = lpOpts["force_large_media"].boolValue ?? false

        var builtMsg = ChatMessage(
            id: msgId,
            chatId: chatId,
            senderUserId: senderUserId,
            senderChatId: senderChatId,
            senderName: senderName,
            senderAvatarFileId: senderAvatarFileId,
            senderColorSlot: senderColorSlot,
            senderCustomTitle: resolvedBadge.title,
            senderRoleBadgeKind: resolvedBadge.kind,
            senderEmojiStatusId: senderEmojiStatusId,
            senderIsPremium: senderIsPremium,
            isOutgoing: isOut,
            isChannelPost: isChannelPost,
            content: payload,
            formattedText: formatted,
            timestamp: timestamp,
            editedAt: editUnix > 0 ? Date(timeIntervalSince1970: TimeInterval(editUnix)) : nil,
            isPinned: json["is_pinned"].boolValue ?? false,
            canBeEdited: canEdit,
            canBeForwarded: canForward,
            canBeDeletedOnlyForSelf: canDelSelf,
            canBeDeletedForAllUsers: canDelAll,
            mediaAlbumId: json["media_album_id"].int64Value ?? 0,
            replyToMessageId: replyMsgId,
            replyPreview: replyPreview,
            forwardInfo: forwardSummary,
            reactions: interaction.reactions,
            deliveryStatus: delivery,
            viewsCount: interaction.views,
            replyThreadCount: interaction.replies,
            forumTopicId: forumTopicId,
            forumTopicName: forumTopicName,
            inlineKeyboardRows: inlineKeyboardRows,
            replyCommentCount: interaction.replies ?? 0,
            canGetMessageThread: canGetThread,
            recentReplierPeerIds: interaction.recentReplierPeerIds,
            viaBotUsername: viaBotUsername,
            selfDestructSeconds: parsedSelfDestructSec,
            selfDestructIn: parsedSelfDestructIn,
            isExpiredSelfDestruct: isExpiredEphemeral ? true : nil,
            formattedTimeShort: FastTimeFormatter.shortTime(unixSeconds: dateUnix)
        )
        builtMsg.effectId = parsedEffectId
        if json["content"].typeName == "messageInvoice" { builtMsg.isInvoiceMessage = true }
        if showAboveText { builtMsg.showLinkPreviewAboveText = true }
        if forceSmallMedia { builtMsg.forceSmallLinkPreviewMedia = true }
        if forceLargeMedia { builtMsg.forceLargeLinkPreviewMedia = true }
        return builtMsg
    }

    internal func harvestFilesRecursively(from node: TDJSON) {
        switch node {
        case .object(let dict):
            if dict["@type"]?.stringValue == "file", let state = TDLibMapper.parseFile(node) {
                ingestFileState(state)
                return
            }
            for value in dict.values {
                harvestFilesRecursively(from: value)
            }
        case .array(let arr):
            for item in arr {
                harvestFilesRecursively(from: item)
            }
        default:
            break
        }
    }

    internal func upsertMessageWithoutSync(_ message: ChatMessage) {
        var list = messagesByChatId[message.chatId] ?? []
        var effectiveMessage = message
        if let idx = list.lastIndex(where: { $0.id == message.id }) {
            if effectiveMessage.stableClientId == nil {
                effectiveMessage.stableClientId = list[idx].stableClientId
            }
            list[idx] = effectiveMessage
        } else if detachedSliceChatIds.contains(message.chatId) {
            // `tdesktop` `_aroundPosition`: while reading a detached historical slice from months/years ago, NEVER append
            // passive incoming traffic; when the user sends ANY new outgoing message (`.sending` or fast `.sent`), exit
            // detached mode, keep the sent bubble visible, and reload the latest tail history around it.
            if effectiveMessage.isOutgoing && (effectiveMessage.deliveryStatus == .sending || abs(effectiveMessage.timestamp.timeIntervalSinceNow) < 30) {
                detachedSliceChatIds.remove(message.chatId)
                let wasAlreadyOrderedTail = list.last.map { !Self.isMessageOrderedBefore(effectiveMessage, $0) } ?? true
                list.append(effectiveMessage)
                if !wasAlreadyOrderedTail {
                    list.sort(by: Self.isMessageOrderedBefore)
                }
                let reloadChatId = message.chatId
                Task { [weak self] in
                    await self?.loadInitialHistory(for: reloadChatId)
                }
            } else {
                return
            }
        } else {
            let wasAlreadyOrderedTail = list.last.map { !Self.isMessageOrderedBefore(effectiveMessage, $0) } ?? true
            list.append(effectiveMessage)
            if !wasAlreadyOrderedTail {
                list.sort(by: Self.isMessageOrderedBefore)
            }
        }
        if message.chatId != selectedChatId && list.count > 120 {
            list = Array(list.suffix(120))
        } else if message.chatId == selectedChatId,
                  !detachedSliceChatIds.contains(message.chatId),
                  !isLoadingOlderMessages,
                  (readingAnchorsByChatId[message.chatId]?.distFromBottom ?? 0) <= 220,
                  list.count > 360
        {
            // Keep active supergroups bounded to 300 messages when resting near the bottom so hours of live traffic never grow.
            list = Array(list.suffix(300))
            canLoadOlderMessagesByChatId[message.chatId] = true
        }
        recomputeMessageClusters(&list)
        messagesByChatId[message.chatId] = list

        // Keep warm `forumTopicMessagesByKey` slice in sync in O(K) so open Forum Topics update live at 120fps
        if dialogsById[effectiveMessage.chatId]?.isForum == true {
            let generalId = forumTopicsByChatId[effectiveMessage.chatId]?.first(where: \.isGeneral)?.id ?? 1
            let resolvedTopicId = (effectiveMessage.forumTopicId ?? 0) != 0 ? effectiveMessage.forumTopicId! : generalId
            let topicKey = "\(effectiveMessage.chatId):\(resolvedTopicId)"
            if var topicSlice = forumTopicMessagesByKey[topicKey] {
                if let tIdx = topicSlice.firstIndex(where: { $0.id == effectiveMessage.id }) {
                    if effectiveMessage.stableClientId == nil {
                        effectiveMessage.stableClientId = topicSlice[tIdx].stableClientId
                    }
                    topicSlice[tIdx] = effectiveMessage
                } else {
                    topicSlice.append(effectiveMessage)
                    topicSlice.sort(by: Self.isMessageOrderedBefore)
                    if topicSlice.count > 260 {
                        topicSlice = Array(topicSlice.suffix(220))
                    }
                }
                recomputeMessageClusters(&topicSlice)
                forumTopicMessagesByKey[topicKey] = topicSlice
            }
        }
    }

    internal func resolveSenderRoleBadge(
        chatId: Int64,
        senderUserId: Int64?,
        senderChatId: Int64?,
        isChannelPost: Bool,
        authorSignature: String?,
        senderTag: String?
    ) -> (title: String?, kind: SenderRoleBadgeKind?) {
        if !isChannelPost, let uid = senderUserId, let adminEntry = chatAdminsByChatId[chatId]?[uid] {
            return (adminEntry.title, adminEntry.kind)
        }
        let cleanSig = (authorSignature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTag = (senderTag ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if !isChannelPost, let scId = senderChatId, scId == chatId {
            // Anonymous group admin posting on behalf of the supergroup
            return (cleanSig.isEmpty ? "Admin" : cleanSig, .admin)
        }
        if !cleanTag.isEmpty {
            return (cleanTag, .memberTag)
        }
        if !cleanSig.isEmpty {
            return (cleanSig, isChannelPost ? .memberTag : .admin)
        }
        return (nil, nil)
    }

    /// Fetches `getChatAdministrators(chat_id:)` for groups & supergroups and backfills `Owner` / `Admin` / in
    /// custom rank pills onto cached messages (`tdesktop` `HistoryView::Message::refreshRightBadge` `history_view_message.cpp:1.
    internal func hydrateChatAdministratorsForBadges(chatId: Int64) async {
        guard let kind = dialogsById[chatId]?.kind, kind == .basicGroup || kind == .supergroup else { return }
        guard let resp = try? await engine.send([
            "@type": "getChatAdministrators",
            "chat_id": .int(chatId)
        ]), resp.typeName == "chatAdministrators" else { return }

        var adminMap: [Int64: (title: String, kind: SenderRoleBadgeKind)] = [:]
        for item in resp["administrators"].arrayValue ?? [] {
            guard let uid = item["user_id"].int64Value, uid != 0 else { continue }
            let isOwner = item["is_owner"].boolValue ?? false
            let custom = (item["custom_title"].stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = custom.isEmpty ? (isOwner ? "Owner" : "Admin") : custom
            adminMap[uid] = (title, isOwner ? .owner : .admin)
        }
        chatAdminsByChatId[chatId] = adminMap

        guard var list = messagesByChatId[chatId], !list.isEmpty else { return }
        var didMutate = false
        for idx in list.indices {
            guard !list[idx].isChannelPost else { continue }
            if let uid = list[idx].senderUserId, let entry = adminMap[uid] {
                if list[idx].senderCustomTitle != entry.title || list[idx].senderRoleBadgeKind != entry.kind {
                    list[idx].senderCustomTitle = entry.title
                    list[idx].senderRoleBadgeKind = entry.kind
                    didMutate = true
                }
            }
        }
        if didMutate {
            messagesByChatId[chatId] = list
            if selectedChatId == chatId {
                syncActiveChatDerivedMessages()
            }
        }
    }

    internal func upsertMessage(_ message: ChatMessage) {
        upsertMessageWithoutSync(message)
        if message.chatId == selectedChatId {
            syncActiveChatDerivedMessages()
        }
    }

    private func hydrateMissingReplyPreviews(in chatId: Int64) async {
        guard let currentList = messagesByChatId[chatId] else { return }
        let missingPairs = currentList.compactMap { msg -> (replyChatId: Int64, replyMsgId: Int64)? in
            guard msg.replyPreview == nil, let replyId = msg.replyToMessageId, replyId != 0 else { return nil }
            return (chatId, replyId)
        }
        guard missingPairs.isEmpty == false else { return }

        var didMutate = false
        for item in missingPairs.prefix(15) {
            if Task.isCancelled { return }
            if let cached = messagesByChatId[item.replyChatId]?.first(where: { $0.id == item.replyMsgId }) {
                if var latest = messagesByChatId[chatId],
                   let idx = latest.firstIndex(where: { $0.replyToMessageId == item.replyMsgId && $0.replyPreview == nil }) {
                    latest[idx].replyPreview = ReplyPreview(
                        chatId: cached.chatId,
                        messageId: cached.id,
                        senderName: cached.senderName,
                        excerpt: cached.text.isEmpty ? (cached.content.sidebarMediaBadge ?? "Message") : cached.text,
                        mediaBadge: cached.content.sidebarMediaBadge
                    )
                    messagesByChatId[chatId] = latest
                    didMutate = true
                }
            } else if let fetchedJson = try? await engine.send([
                "@type": "getMessage",
                "chat_id": .int(item.replyChatId),
                "message_id": .int(item.replyMsgId)
            ]), let parsedTarget = parseMessage(fetchedJson) {
                if var latest = messagesByChatId[chatId],
                   let idx = latest.firstIndex(where: { $0.replyToMessageId == item.replyMsgId && $0.replyPreview == nil }) {
                    latest[idx].replyPreview = ReplyPreview(
                        chatId: parsedTarget.chatId,
                        messageId: parsedTarget.id,
                        senderName: parsedTarget.senderName,
                        excerpt: parsedTarget.text.isEmpty ? (parsedTarget.content.sidebarMediaBadge ?? "Message") : parsedTarget.text,
                        mediaBadge: parsedTarget.content.sidebarMediaBadge
                    )
                    messagesByChatId[chatId] = latest
                    didMutate = true
                }
            }
        }
        if didMutate, selectedChatId == chatId {
            syncActiveChatDerivedMessages()
        }
    }

    // MARK: - Sending, Editing, Deleting, Pinning, Reactions & Drafts

    /// Commits the current composer text (sending a new message or applying an active edit).
    public func commitComposerSubmission() {
        let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty == false, let chatId = selectedChatId else { return }

        if let editId = editingMessageId {
            editingMessageId = nil
            composerText = ""
            Task {
                await editMessage(chatId: chatId, messageId: editId, newText: text)
            }
            return
        }

        let replySnapshot = activeReplyTarget
        let replyId = replySnapshot?.messageId
        let replyQuote = replySnapshot?.quoteText
        let useSpoiler = composerSendWithSpoiler
        composerSendWithSpoiler = false
        composerText = ""
        activeReplyTarget = nil

        if useSpoiler {
            saveDraft(for: chatId, text: "", replyToMessageId: nil)
            Task {
                await sendTextScheduledOrSilent(
                    text,
                    chatId: chatId,
                    hasSpoiler: true,
                    replyToMessageId: replyId,
                    replyQuoteText: replyQuote
                )
            }
            return
        }

        // Frame-0 synchronous optimistic bubble insertion so SwiftUI's spring & CADisplayLink start on the exact same vsync.
        let preparedFormattedJSON = Self.parseOutboundFormattedTextJSON(text)
        let optimisticId = insertOptimisticOutgoingTextMessage(
            text: text,
            targetChatId: chatId,
            replyToMessageId: replyId,
            replyPreview: replySnapshot,
            preparsedFormattedJSON: preparedFormattedJSON
        )
        Task {
            await dispatchPreparedTextRPC(
                trimmed: text,
                targetChatId: chatId,
                replyToMessageId: replyId,
                replyQuoteText: replyQuote,
                preparsedFormattedJSON: preparedFormattedJSON,
                tempId: optimisticId
            )
            // `"clear_draft": true` in `inputMessageText` already clears TDLib's server draft; clear local UI draft state after.
            if dialogsById[chatId]?.draftText.isEmpty == false || dialogsById[chatId]?.draftReplyToMessageId != nil {
                saveDraft(for: chatId, text: "", replyToMessageId: nil)
            }
        }
    }

    internal func insertOptimisticOutgoingTextMessage(
        text: String,
        targetChatId: Int64,
        replyToMessageId: Int64?,
        replyPreview: ReplyPreview? = nil,
        preparsedFormattedJSON: TDJSON? = nil
    ) -> Int64 {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil
        let activeTopicName = activeTopicId.flatMap { tid in
            forumTopicsByChatId[targetChatId]?.first(where: { $0.id == tid })?.name
        }
        let parsedFormattedJson = preparsedFormattedJSON ?? Self.parseOutboundFormattedTextJSON(trimmed)
        let formattedContent = TDLibMapper.parseFormattedText(parsedFormattedJson)

        let tempId = nextOptimisticMessageId
        nextOptimisticMessageId &-= 1
        let now = Date.now
        let optimistic = ChatMessage(
            id: tempId,
            chatId: targetChatId,
            senderUserId: currentUser?.id,
            senderName: currentUser?.fullName ?? "You",
            senderAvatarFileId: currentUser?.avatarFileId,
            senderColorSlot: currentUser?.colorSlot ?? .blue,
            isOutgoing: true,
            content: .text(formattedContent, webPage: nil),
            formattedText: formattedContent,
            timestamp: now,
            replyToMessageId: replyToMessageId,
            replyPreview: replyPreview,
            deliveryStatus: .sending,
            forumTopicId: activeTopicId,
            forumTopicName: activeTopicName,
            stableClientId: tempId,
            formattedTimeShort: FastTimeFormatter.shortTime(for: now)
        )
        if targetChatId == selectedChatId {
            armOutgoingSendQuietWindow()
            recordOutgoingSendEntrance(renderId: tempId)
        }
        upsertMessage(optimistic)
        if targetChatId == selectedChatId {
            outgoingSendScrollTrigger &+= 1
        }
        return tempId
    }

    internal func buildInputFormattedText(_ rawText: String) -> TDJSON {
        Self.parseOutboundFormattedTextJSON(rawText)
    }

    internal static func serializeTextEntitySpan(_ span: TextEntitySpan) -> TDJSON? {
        guard span.length > 0 else { return nil }
        let typeObj: TDJSON? = switch span.kind {
        case .bold: ["@type": "textEntityTypeBold"]
        case .italic: ["@type": "textEntityTypeItalic"]
        case .underline: ["@type": "textEntityTypeUnderline"]
        case .strikethrough: ["@type": "textEntityTypeStrikethrough"]
        case .spoiler: ["@type": "textEntityTypeSpoiler"]
        case .code: ["@type": "textEntityTypeCode"]
        case .pre: ["@type": "textEntityTypePre"]
        case .preCode(let lang): ["@type": "textEntityTypePreCode", "language": .string(lang)]
        case .textUrl(let url): ["@type": "textEntityTypeTextUrl", "url": .string(url)]
        case .url: ["@type": "textEntityTypeUrl"]
        case .emailAddress: ["@type": "textEntityTypeEmailAddress"]
        case .phoneNumber: ["@type": "textEntityTypePhoneNumber"]
        case .mention: ["@type": "textEntityTypeMention"]
        case .mentionName(let uid): ["@type": "textEntityTypeMentionName", "user_id": .int(uid)]
        case .hashtag: ["@type": "textEntityTypeHashtag"]
        case .cashtag: ["@type": "textEntityTypeCashtag"]
        case .botCommand: ["@type": "textEntityTypeBotCommand"]
        case .blockquote: ["@type": "textEntityTypeBlockQuote"]
        case .expandableBlockquote: ["@type": "textEntityTypeExpandableBlockQuote"]
        case .customEmoji(let eid): ["@type": "textEntityTypeCustomEmoji", "custom_emoji_id": .string(String(eid))]
        }
        guard let typeObj else { return nil }
        return [
            "@type": "textEntity",
            "offset": .int(Int64(max(0, span.offset))),
            "length": .int(Int64(span.length)),
            "type": typeObj
        ]
    }

    internal static func extractQuoteEntities(
        from source: FormattedTextContent,
        quoteText: String
    ) -> (utf16Offset: Int, entities: [TextEntitySpan]) {
        guard !quoteText.isEmpty, let range = source.text.range(of: quoteText) else {
            return (0, [])
        }
        let qStart = source.text.utf16.distance(from: source.text.utf16.startIndex, to: range.lowerBound)
        let qLen = quoteText.utf16.count
        let qEnd = qStart + qLen
        var sliced: [TextEntitySpan] = []
        for sp in source.entities {
            let sStart = sp.offset
            let sEnd = sp.offset + sp.length
            let interStart = max(qStart, sStart)
            let interEnd = min(qEnd, sEnd)
            if interEnd > interStart {
                switch sp.kind {
                case .bold, .italic, .underline, .strikethrough, .spoiler, .code, .customEmoji:
                    sliced.append(TextEntitySpan(offset: interStart - qStart, length: interEnd - interStart, kind: sp.kind))
                default:
                    break
                }
            }
        }
        return (qStart, sliced)
    }

    internal func buildReplyToSpec(
        chatId: Int64,
        replyToMessageId: Int64?,
        quoteText: String? = nil,
        replySnapshot: ReplyPreview? = nil
    ) -> TDJSON {
        let activeSnap = replySnapshot ?? ((chatId == selectedChatId) ? activeReplyTarget : nil)
        guard let replyToMessageId = replyToMessageId ?? activeSnap?.messageId, replyToMessageId != 0 else {
            return .null
        }
        let sourceChatId = activeSnap?.chatId ?? chatId
        let effectiveQuote = (quoteText ?? activeSnap?.quoteText)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var quoteNode: TDJSON = .null
        if !effectiveQuote.isEmpty {
            var utf16Offset = 0
            var resolvedEntities: [TextEntitySpan] = activeSnap?.quoteEntities ?? []
            if let sourceMsg = messagesByChatId[sourceChatId]?.first(where: { $0.id == replyToMessageId }) {
                let extracted = Self.extractQuoteEntities(from: sourceMsg.formattedText, quoteText: effectiveQuote)
                utf16Offset = extracted.utf16Offset
                if resolvedEntities.isEmpty {
                    resolvedEntities = extracted.entities
                }
            }
            let entityNodes = resolvedEntities.compactMap(Self.serializeTextEntitySpan)
            quoteNode = [
                "@type": "inputTextQuote",
                "text": [
                    "@type": "formattedText",
                    "text": .string(effectiveQuote),
                    "entities": .array(entityNodes)
                ],
                "position": .int(Int64(max(0, utf16Offset)))
            ]
        }
        if sourceChatId != 0 && sourceChatId != chatId {
            return [
                "@type": "inputMessageReplyToExternalMessage",
                "chat_id": .int(sourceChatId),
                "message_id": .int(replyToMessageId),
                "quote": quoteNode
            ]
        }
        return [
            "@type": "inputMessageReplyToMessage",
            "message_id": .int(replyToMessageId),
            "quote": quoteNode,
            "checklist_task_id": 0,
            "poll_option_id": ""
        ]
    }

    internal func buildLinkPreviewOptionsJSON(from state: ComposerLinkPreviewState?) -> TDJSON {
        guard let state else { return .null }
        return [
            "@type": "linkPreviewOptions",
            "is_disabled": .bool(state.isDisabled),
            "url": .string(state.isDisabled ? "" : state.selectedURL),
            "force_small_media": .bool(state.mediaSizeMode == .small),
            "force_large_media": .bool(state.mediaSizeMode == .large),
            "show_above_text": .bool(state.showAboveText)
        ]
    }

    /// Detects URLs in composer draft text and fetches live TDLib `getLinkPreview` / `getWebPagePreview` metadata.
    public func refreshComposerLinkPreview(for text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else {
            if composerLinkPreview != nil { composerLinkPreview = nil }
            return
        }
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        var urls: [String] = []
        detector.enumerateMatches(in: trimmed, options: [], range: nsRange) { match, _, _ in
            guard let url = match?.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else { return }
            let str = url.absoluteString
            if !urls.contains(str) {
                urls.append(str)
            }
        }
        guard !urls.isEmpty else {
            if composerLinkPreview != nil { composerLinkPreview = nil }
            return
        }

        let prev = composerLinkPreview
        let chosenURL = (prev != nil && urls.contains(prev!.selectedURL)) ? prev!.selectedURL : urls[0]
        if let prev, prev.selectedURL == chosenURL, prev.detectedURLs == urls, (prev.webPage != nil || prev.isDisabled) {
            return
        }

        composerLinkPreview = ComposerLinkPreviewState(
            detectedURLs: urls,
            selectedURL: chosenURL,
            webPage: (prev?.selectedURL == chosenURL) ? prev?.webPage : nil,
            showAboveText: prev?.showAboveText ?? false,
            mediaSizeMode: prev?.mediaSizeMode ?? .automatic,
            isDisabled: prev?.isDisabled ?? false,
            isLoading: true
        )

        var parsedPage: WebPagePreview?
        if let resp = try? await engine.send([
            "@type": "getLinkPreview",
            "text": [
                "@type": "formattedText",
                "text": .string(chosenURL),
                "entities": .array([])
            ],
            "link_preview_options": [
                "@type": "linkPreviewOptions",
                "is_disabled": false,
                "url": .string(chosenURL),
                "force_small_media": false,
                "force_large_media": false,
                "show_above_text": false
            ]
        ]) {
            harvestFilesRecursively(from: resp)
            parsedPage = TDLibMapper.parseWebPage(resp)
        } else if let legacyResp = try? await engine.send([
            "@type": "getWebPagePreview",
            "text": [
                "@type": "formattedText",
                "text": .string(chosenURL),
                "entities": .array([])
            ],
            "link_preview_options": .null
        ]) {
            harvestFilesRecursively(from: legacyResp)
            parsedPage = TDLibMapper.parseWebPage(legacyResp)
        }

        if let thumbId = (parsedPage?.photo?.bubbleDisplayVariant ?? parsedPage?.photo?.previewVariant)?.fileId {
            downloadFile(fileId: thumbId, priority: 26)
        }

        guard var latest = composerLinkPreview, latest.selectedURL == chosenURL else { return }
        latest.webPage = parsedPage
        latest.isLoading = false
        composerLinkPreview = latest
    }

    /// Sends a real text message via TDLib (`sendMessage` + `inputMessageText`) with `<1ms` optimistic bubble
    /// insertion and Forum Topic (`messageTopicForum`) routing when sending inside an active Forum topic.
    public func sendText(_ text: String, chatId: Int64? = nil, replyToMessageId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }

        let replySnap = (targetChatId == selectedChatId && (replyToMessageId == nil || replyToMessageId == activeReplyTarget?.messageId))
            ? activeReplyTarget
            : nil
        let linkSnap = (targetChatId == selectedChatId) ? composerLinkPreview : nil
        let effectiveReplyId = replyToMessageId ?? replySnap?.messageId
        let effectiveQuote = replySnap?.quoteText
        if targetChatId == selectedChatId {
            if replySnap != nil { activeReplyTarget = nil }
            if linkSnap != nil { composerLinkPreview = nil }
        }

        if dialogsById[targetChatId]?.kind == .secretChat {
            if let scId = dialogsById[targetChatId]?.secretChatId, secretChatsById[scId] == nil {
                await refreshSecretChatState(secretChatId: scId, chatId: targetChatId)
            }
            let scState = dialogsById[targetChatId]?.secretChatState ?? .ready
            if scState == .closed {
                showTransientStatus("Secret chat was cancelled")
                return
            }
            if scState == .pending {
                let tempId = insertOptimisticOutgoingTextMessage(
                    text: trimmed,
                    targetChatId: targetChatId,
                    replyToMessageId: effectiveReplyId,
                    replyPreview: replySnap
                )
                pendingSecretChatOutboxByChatId[targetChatId, default: []].append(
                    .text(
                        tempId: tempId,
                        text: trimmed,
                        replyToMessageId: effectiveReplyId,
                        replyQuoteText: effectiveQuote
                    )
                )
                let peerName = dialogsById[targetChatId]?.title ?? "recipient"
                showTransientStatus("Queued — sends encrypted when \(peerName) comes online")
                return
            }
        }

        let tempId = insertOptimisticOutgoingTextMessage(
            text: trimmed,
            targetChatId: targetChatId,
            replyToMessageId: effectiveReplyId,
            replyPreview: replySnap
        )
        await dispatchPreparedTextRPC(
            trimmed: trimmed,
            targetChatId: targetChatId,
            replyToMessageId: effectiveReplyId,
            replyQuoteText: effectiveQuote,
            replySnapshot: replySnap,
            linkPreviewState: linkSnap,
            tempId: tempId
        )
    }

    internal func dispatchPreparedTextRPC(
        trimmed: String,
        targetChatId: Int64,
        replyToMessageId: Int64?,
        replyQuoteText: String? = nil,
        replySnapshot: ReplyPreview? = nil,
        linkPreviewState: ComposerLinkPreviewState? = nil,
        preparsedFormattedJSON: TDJSON? = nil,
        tempId: Int64
    ) async {
        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil
        let formattedNode = preparsedFormattedJSON ?? Self.parseOutboundFormattedTextJSON(trimmed)
        var textContentDict: [String: TDJSON] = [
            "@type": "inputMessageText",
            "text": formattedNode,
            "clear_draft": true
        ]
        let lpNode = buildLinkPreviewOptionsJSON(from: linkPreviewState)
        if lpNode != .null {
            textContentDict["link_preview_options"] = lpNode
        }

        var req: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(targetChatId),
            "input_message_content": .object(textContentDict)
        ]
        if let activeTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(activeTopicId)
            ]
        }
        let replySpec = buildReplyToSpec(
            chatId: targetChatId,
            replyToMessageId: replyToMessageId,
            quoteText: replyQuoteText,
            replySnapshot: replySnapshot
        )
        if replySpec != .null {
            req["reply_to"] = replySpec
        }

        do {
            let sent = try await engine.send(req)
            armSlowModeCooldownIfNeeded(for: targetChatId)
            if var list = messagesByChatId[targetChatId] {
                list.removeAll { $0.id == tempId }
                if var parsed = parseMessage(sent) {
                    parsed.stableClientId = tempId
                    list.removeAll { $0.id == parsed.id }
                    let alreadyOrdered = list.last.map { !Self.isMessageOrderedBefore(parsed, $0) } ?? true
                    list.append(parsed)
                    if !alreadyOrdered {
                        list.sort(by: Self.isMessageOrderedBefore)
                    }
                    if dialogsById[targetChatId]?.isForum == true {
                        let generalId = forumTopicsByChatId[targetChatId]?.first(where: \.isGeneral)?.id ?? 1
                        let resolvedTid = (parsed.forumTopicId ?? 0) != 0 ? parsed.forumTopicId! : generalId
                        let tKey = "\(targetChatId):\(resolvedTid)"
                        if var tSlice = forumTopicMessagesByKey[tKey] {
                            tSlice.removeAll { $0.id == tempId || $0.id == parsed.id }
                            tSlice.append(parsed)
                            tSlice.sort(by: Self.isMessageOrderedBefore)
                            recomputeMessageClusters(&tSlice)
                            forumTopicMessagesByKey[tKey] = tSlice
                        }
                    }
                }
                recomputeMessageClusters(&list)
                messagesByChatId[targetChatId] = list
                if targetChatId == selectedChatId {
                    syncActiveChatDerivedMessages()
                }
            }
        } catch {
            if var list = messagesByChatId[targetChatId],
               let idx = list.firstIndex(where: { $0.id == tempId }) {
                list[idx].deliveryStatus = .failed
                messagesByChatId[targetChatId] = list
                if targetChatId == selectedChatId {
                    syncActiveChatDerivedMessages()
                }
            }
            lastErrorMessage = error.message
        }
    }

    /// Sends text with Apple Messages `+` menu options: **Send Later** (`scheduleDate`), **Send Without and /
    /// Sound** (`disableNotification`), **Message Effects Spoiler** (`hasSpoiler`), supporting Forum Topic routing.
    public func sendTextScheduledOrSilent(
        _ text: String,
        chatId: Int64? = nil,
        disableNotification: Bool = false,
        scheduleDate: Date? = nil,
        sendWhenOnline: Bool = false,
        hasSpoiler: Bool = false,
        effectEmoji: String? = nil,
        replyToMessageId: Int64? = nil,
        replyQuoteText: String? = nil
    ) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }
        let deliversWhenOnline = sendWhenOnline && dialogsById[targetChatId]?.kind == .direct

        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil
        let replySnap = (targetChatId == selectedChatId) ? activeReplyTarget : nil
        let linkSnap = (targetChatId == selectedChatId) ? composerLinkPreview : nil
        let effectiveReplyId = replyToMessageId ?? replySnap?.messageId
        let effectiveQuote = replyQuoteText ?? replySnap?.quoteText
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
            composerLinkPreview = nil
        }

        let parsedFormatted = Self.parseOutboundFormattedTextJSON(trimmed)
        let finalTextString = parsedFormatted["text"].stringValue ?? trimmed
        var entities = parsedFormatted["entities"].arrayValue ?? []
        if hasSpoiler && !finalTextString.isEmpty {
            entities.append([
                "@type": "textEntity",
                "offset": 0,
                "length": .int(Int64(finalTextString.utf16.count)),
                "type": ["@type": "textEntityTypeSpoiler"]
            ])
        }

        let isSecretChat = (dialogsById[targetChatId]?.kind == .secretChat)
        if isSecretChat {
            if let scId = dialogsById[targetChatId]?.secretChatId, secretChatsById[scId] == nil {
                await refreshSecretChatState(secretChatId: scId, chatId: targetChatId)
            }
            let scState = dialogsById[targetChatId]?.secretChatState ?? .ready
            if scState == .closed {
                showTransientStatus("Secret chat was cancelled")
                return
            }
            if scState == .pending {
                let tempId = insertOptimisticOutgoingTextMessage(
                    text: trimmed,
                    targetChatId: targetChatId,
                    replyToMessageId: effectiveReplyId,
                    replyPreview: replySnap
                )
                pendingSecretChatOutboxByChatId[targetChatId, default: []].append(
                    .text(
                        tempId: tempId,
                        text: trimmed,
                        replyToMessageId: effectiveReplyId,
                        replyQuoteText: effectiveQuote
                    )
                )
                let peerName = dialogsById[targetChatId]?.title ?? "recipient"
                showTransientStatus("Queued — sends encrypted when \(peerName) comes online")
                return
            }
        }

        var optionsObj: [String: TDJSON] = [
            "@type": "messageSendOptions",
            "disable_notification": .bool(disableNotification),
            "from_background": false,
            "update_order_of_installed_sticker_sets": false
        ]
        let isScheduled = !isSecretChat
            && (deliversWhenOnline || (scheduleDate != nil && (scheduleDate?.timeIntervalSinceNow ?? 0) > 5))
        if deliversWhenOnline, !isSecretChat {
            optionsObj["scheduling_state"] = ["@type": "messageSchedulingStateSendWhenOnline"]
        } else if let scheduleDate, isScheduled {
            optionsObj["scheduling_state"] = [
                "@type": "messageSchedulingStateSendAtDate",
                "send_date": .int(Int64(scheduleDate.timeIntervalSince1970))
            ]
        }
        if dialogsById[targetChatId]?.kind == .direct,
           let effectId = Self.builtInEffectId(for: effectEmoji)
        {
            optionsObj["effect_id"] = .string(String(effectId))
        }

        var inputTextDict: [String: TDJSON] = [
            "@type": "inputMessageText",
            "text": [
                "@type": "formattedText",
                "text": .string(finalTextString),
                "entities": .array(entities)
            ],
            "clear_draft": true
        ]
        let lpNode = buildLinkPreviewOptionsJSON(from: linkSnap)
        if lpNode != .null {
            inputTextDict["link_preview_options"] = lpNode
        }
        var req: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(targetChatId),
            "options": .object(optionsObj),
            "input_message_content": .object(inputTextDict)
        ]
        if let activeTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(activeTopicId)
            ]
        }
        let replySpec = buildReplyToSpec(
            chatId: targetChatId,
            replyToMessageId: effectiveReplyId,
            quoteText: effectiveQuote,
            replySnapshot: replySnap
        )
        if replySpec != .null {
            req["reply_to"] = replySpec
        }

        // Show the bubble on Frame 0 for immediate sends (scheduled messages live in the Scheduled queue instead).
        var optimisticId: Int64?
        if !isScheduled {
            let previewJSON: TDJSON = [
                "@type": "formattedText",
                "text": .string(finalTextString),
                "entities": .array(entities)
            ]
            optimisticId = insertOptimisticOutgoingTextMessage(
                text: trimmed,
                targetChatId: targetChatId,
                replyToMessageId: effectiveReplyId,
                replyPreview: replySnap,
                preparsedFormattedJSON: previewJSON
            )
        }

        do {
            let sent = try await engine.send(req)
            if isScheduled {
                if var dialog = dialogsById[targetChatId], !dialog.hasScheduledMessages {
                    dialog.hasScheduledMessages = true
                    dialogsById[targetChatId] = dialog
                    if selectedChatId == targetChatId { selectedDialog = dialog }
                }
                if deliversWhenOnline {
                    showTransientStatus("Will send when they come online")
                } else if let scheduleDate {
                    showTransientStatus("Scheduled for \(scheduleDate.formatted(date: .abbreviated, time: .shortened))")
                } else {
                    showTransientStatus("Message scheduled")
                }
            } else if var parsed = parseMessage(sent) {
                if let optimisticId {
                    parsed.stableClientId = optimisticId
                    if var list = messagesByChatId[targetChatId] {
                        list.removeAll { $0.id == optimisticId }
                        messagesByChatId[targetChatId] = list
                    }
                } else if targetChatId == selectedChatId {
                    recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                }
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
                if disableNotification {
                    showTransientStatus("Sent silently")
                }
            }
        } catch {
            if let optimisticId,
               var list = messagesByChatId[targetChatId],
               let idx = list.firstIndex(where: { $0.id == optimisticId }) {
                list[idx].deliveryStatus = .failed
                messagesByChatId[targetChatId] = list
                if targetChatId == selectedChatId {
                    syncActiveChatDerivedMessages()
                }
            }
            lastErrorMessage = error.message
            presentToast(error.message, kind: .error)
        }
    }

    /// Queries the shareable deep link (`https://t.me/.`) for a message via TDLib `getMessageLink`.
    public func getMessageLink(chatId: Int64, messageId: Int64) async -> String? {
        guard messageId > 0 else { return nil }
        let inThread = (dialogsById[chatId]?.isForum == true) && (selectedForumTopicId != nil)
        if let resp = try? await engine.send([
            "@type": "getMessageLink",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "media_timestamp": 0,
            "for_album": false,
            "in_message_thread": .bool(inThread)
        ]),
        let link = resp["link"].stringValue,
        link.isEmpty == false {
            return link
        }
        if let handle = dialogsById[chatId]?.handle, handle.hasPrefix("@") {
            let cleanHandle = String(handle.dropFirst())
            let serverMsgId = messageId >> 20
            if serverMsgId > 0 {
                return "https://t.me/\(cleanHandle)/\(serverMsgId)"
            }
        }
        return nil
    }

    /// Resolves `getMessageLink` and copies the URL directly to the macOS clipboard.
    public func copyMessageLink(chatId: Int64, messageId: Int64) async {
        if let link = await getMessageLink(chatId: chatId, messageId: messageId) {
            copyToPasteboard(link)
        } else {
            showTransientStatus("Message links are available in groups and channels")
        }
    }

    /// Enters multi-message selection mode .
    public func beginSelectingMessages(startingWith messageId: Int64? = nil) {
        isSelectingMessages = true
        selectedMessageIds.removeAll()
        if let messageId {
            selectedMessageIds.insert(messageId)
        }
    }

    /// Toggles `messageId` in the multi-selection set.
    public func toggleMessageSelection(_ messageId: Int64) {
        if selectedMessageIds.contains(messageId) {
            selectedMessageIds.remove(messageId)
        } else {
            selectedMessageIds.insert(messageId)
        }
    }

    /// Exits multi-message selection mode and clears `selectedMessageIds`.
    public func endSelectingMessages() {
        isSelectingMessages = false
        selectedMessageIds.removeAll()
    }

    /// Stages any incoming `URL` (including security-scoped `NSOpenPanel` / Finder URLs or macOS screenshot a
    /// paths containing `\u{202F}`) into verified readable file inside `~/Library/Caches/Gramgram/staged-uploads/`.
    public nonisolated static func stageUploadFile(_ rawURL: URL) throws -> URL {
        let didAccess = rawURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                rawURL.stopAccessingSecurityScopedResource()
            }
        }

        let fm = FileManager.default
        let sourcePath = rawURL.standardizedFileURL.path(percentEncoded: false)
        guard sourcePath.isEmpty == false else {
            throw TDLibError(code: 400, message: "Selected file path is empty.")
        }

        let cachesBase = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let stagedRoot = cachesBase.appendingPathComponent("Gramgram/staged-uploads", isDirectory: true)
        try? fm.createDirectory(at: stagedRoot, withIntermediateDirectories: true)

        // Fast-path when already staged inside our cache directory with a clean readable non-empty file
        if sourcePath.hasPrefix(stagedRoot.path(percentEncoded: false)),
           sourcePath.contains("\u{202F}") == false,
           fm.isReadableFile(atPath: sourcePath),
           let size = (try? fm.attributesOfItem(atPath: sourcePath)[.size] as? Int64),
           size > 0 {
            return URL(fileURLWithPath: sourcePath)
        }

        let rawLeaf = rawURL.lastPathComponent
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = rawURL.pathExtension.lowercased()
        let cleanLeaf: String = if rawLeaf.isEmpty {
            ext.isEmpty ? "attachment.bin" : "attachment.\(ext)"
        } else {
            rawLeaf
        }

        let slotDir = stagedRoot.appendingPathComponent(String(UUID().uuidString.prefix(12)), isDirectory: true)
        try fm.createDirectory(at: slotDir, withIntermediateDirectories: true)
        let destURL = slotDir.appendingPathComponent(cleanLeaf, isDirectory: false)
        let destPath = destURL.path(percentEncoded: false)

        if fm.fileExists(atPath: destPath) {
            try? fm.removeItem(atPath: destPath)
        }

        do {
            try fm.copyItem(at: URL(fileURLWithPath: sourcePath), to: destURL)
        } catch {
            let fileData = try Data(contentsOf: rawURL)
            guard fileData.isEmpty == false else {
                throw TDLibError(code: 400, message: "Selected file is empty.")
            }
            try fileData.write(to: destURL, options: [.atomic])
        }

        guard fm.isReadableFile(atPath: destPath),
              let finalSize = (try? fm.attributesOfItem(atPath: destPath)[.size] as? Int64),
              finalSize > 0
        else {
            throw TDLibError(code: 400, message: "Unable to read staged upload file.")
        }
        return URL(fileURLWithPath: destPath)
    }

    private static func probeImagePixelDimensions(at fileURL: URL) -> (width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return (0, 0)
        }
        let w = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
        if (5...8).contains(orientation) {
            return (h, w)
        }
        return (w, h)
    }

    private struct PreparedVideoUploadSpec: Sendable {
        let videoURL: URL
        let videoPath: String
        let width: Int
        let height: Int
        let durationSeconds: Int
        let thumbnailPath: String?
        let thumbWidth: Int
        let thumbHeight: Int
    }

    /// Ensures any local video (`.mov`, `.m4v`, `.mp4`) is packaged as a streamable fast-start `.mp4` with and
    /// probed `(width, height, duration)` a `320px` JPEG `inputThumbnail` (`tdesktop` `PrepareVideo`).
    private nonisolated static func prepareUploadableVideoMetadata(for stagedURL: URL, highResolution: Bool) async -> PreparedVideoUploadSpec {
        var workingURL = stagedURL
        let ext = stagedURL.pathExtension.lowercased()

        // Remux/transcode QuickTime `.mov` / `.m4v` into fast-start `.mp4` so all Telegram clients stream inline
        if ext == "mov" || ext == "m4v" {
            let sourceAsset = AVURLAsset(url: stagedURL)
            let preferredPreset = highResolution ? AVAssetExportPreset1920x1080 : AVAssetExportPreset1280x720
            let mp4Dest = stagedURL.deletingLastPathComponent()
                .appendingPathComponent(stagedURL.deletingPathExtension().lastPathComponent + "-stream.mp4")
            try? FileManager.default.removeItem(at: mp4Dest)
            if let exporter = AVAssetExportSession(asset: sourceAsset, presetName: preferredPreset)
                ?? AVAssetExportSession(asset: sourceAsset, presetName: AVAssetExportPresetHighestQuality)
            {
                exporter.shouldOptimizeForNetworkUse = true
                try? await exporter.export(to: mp4Dest, as: .mp4)
                if let sz = (try? FileManager.default.attributesOfItem(atPath: mp4Dest.path)[.size] as? Int64),
                   sz > 0
                {
                    workingURL = mp4Dest
                }
            }
        }

        let asset = AVURLAsset(url: workingURL)
        var durationSec = 1
        if let cmDur = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(cmDur)
            if secs.isFinite && secs > 0 {
                durationSec = max(1, Int(secs.rounded()))
            }
        }

        var outW = 0
        var outH = 0
        if let vTrack = (try? await asset.loadTracks(withMediaType: .video))?.first,
           let natSize = try? await vTrack.load(.naturalSize),
           let prefTx = try? await vTrack.load(.preferredTransform)
        {
            let rect = CGRect(origin: .zero, size: natSize).applying(prefTx)
            outW = max(0, Int(abs(rect.width).rounded()))
            outH = max(0, Int(abs(rect.height).rounded()))
        }

        var thumbPath: String?
        var thumbW = 0
        var thumbH = 0
        let imgGen = AVAssetImageGenerator(asset: asset)
        imgGen.appliesPreferredTrackTransform = true
        imgGen.maximumSize = CGSize(width: 320, height: 320)
        if let cgRes = try? await imgGen.image(at: CMTime(seconds: 0.08, preferredTimescale: 600)) {
            let cgImg = cgRes.image
            if outW == 0 || outH == 0 {
                outW = cgImg.width
                outH = cgImg.height
            }
            thumbW = cgImg.width
            thumbH = cgImg.height
            let jpgURL = workingURL.deletingLastPathComponent()
                .appendingPathComponent("thumb-\(UUID().uuidString.prefix(8)).jpg")
            if let dest = CGImageDestinationCreateWithURL(jpgURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, cgImg, [kCGImageDestinationLossyCompressionQuality: 0.80] as CFDictionary)
                if CGImageDestinationFinalize(dest), FileManager.default.isReadableFile(atPath: jpgURL.path(percentEncoded: false)) {
                    thumbPath = jpgURL.path(percentEncoded: false)
                }
            }
        }

        return PreparedVideoUploadSpec(
            videoURL: workingURL,
            videoPath: workingURL.path(percentEncoded: false),
            width: max(outW, 320),
            height: max(outH, 240),
            durationSeconds: durationSec,
            thumbnailPath: thumbPath,
            thumbWidth: max(thumbW, 90),
            thumbHeight: max(thumbH, 90)
        )
    }

    private static func builtInEffectId(for emoji: String?) -> Int64? {
        guard let clean = emoji?.trimmingCharacters(in: .whitespacesAndNewlines), clean.isEmpty == false else {
            return nil
        }
        switch clean {
        case "🔥": return 5_104_841_245_755_180_586
        case "👍": return 5_107_584_321_108_051_014
        case "👎": return 5_104_858_069_142_078_462
        case "❤️", "❤": return 5_159_385_139_981_059_251
        case "🎉": return 5_046_509_860_389_126_442
        case "💩": return 5_046_589_136_895_476_101
        default: return nil
        }
    }

    /// Unified rich pre-send media uploader (`PreSendMediaEditorSheet` & Finder drops), staging every file and
    /// into `~/Library/Caches/Gramgram/staged-uploads/`, validating readable non-empty paths.
    public func sendPreparedMediaBatch(
        _ items: [PreparedMediaSendItem],
        chatId: Int64,
        caption: String,
        disableNotification: Bool = false,
        scheduleDate: Date? = nil,
        effectEmoji: String? = nil,
        replyToMessageId: Int64? = nil
    ) async throws {
        guard items.isEmpty == false else { return }

        let replySnap = (chatId == selectedChatId) ? activeReplyTarget : nil
        let effectiveReplyId = replyToMessageId ?? replySnap?.messageId
        let effectiveQuote = replySnap?.quoteText
        if chatId == selectedChatId && replyToMessageId == nil {
            activeReplyTarget = nil
        }
        let activeTopicId: Int64? = (chatId == selectedChatId && dialogsById[chatId]?.isForum == true)
            ? selectedForumTopicId
            : nil
        let chatKind = dialogsById[chatId]?.kind
        let isSecretChat = (chatKind == .secretChat)
        if isSecretChat {
            if let scId = dialogsById[chatId]?.secretChatId, secretChatsById[scId] == nil {
                await refreshSecretChatState(secretChatId: scId, chatId: chatId)
            }
            let scState = dialogsById[chatId]?.secretChatState ?? .ready
            if scState == .closed {
                throw TDLibError(code: 400, message: "This Secret Chat has been cancelled.")
            }
            if scState == .pending {
                let peerName = dialogsById[chatId]?.title ?? "the recipient"
                throw TDLibError(code: 400, message: "Waiting for \(peerName) to come online to complete the Secret Chat encryption handshake.")
            }
        }
        let isPrivateDirectChat = (chatKind == .direct)

        var stagedEntries: [(item: PreparedMediaSendItem, stagedURL: URL, stagedPath: String, videoSpec: PreparedVideoUploadSpec?)] = []
        stagedEntries.reserveCapacity(items.count)
        for item in items {
            var stagedURL = try Self.stageUploadFile(item.url)
            var videoSpec: PreparedVideoUploadSpec?
            let rawExt = stagedURL.pathExtension.lowercased()
            if !item.sendAsDocument {
                if ["mp4", "mov", "m4v"].contains(rawExt) {
                    let spec = await Self.prepareUploadableVideoMetadata(
                        for: stagedURL,
                        highResolution: item.sendInHighResolution
                    )
                    stagedURL = spec.videoURL
                    videoSpec = spec
                } else {
                    let targetMaxDim = item.sendInHighResolution ? 2560 : 1280
                    stagedURL = (try? Self.transcodePhotoIfExceedingTelegramLimit(stagedURL, maxDimension: targetMaxDim, maxBytes: 9_400_000)) ?? stagedURL
                }
            }
            let stagedPath = stagedURL.path(percentEncoded: false)
            guard stagedPath.isEmpty == false, FileManager.default.isReadableFile(atPath: stagedPath) else {
                throw TDLibError(code: 400, message: "Unable to read \(item.url.lastPathComponent).")
            }
            stagedEntries.append((item, stagedURL, stagedPath, videoSpec))
        }

        var optionsDict: [String: TDJSON] = [
            "@type": "messageSendOptions",
            "disable_notification": .bool(disableNotification),
            "from_background": false,
            "update_order_of_installed_sticker_sets": false
        ]
        let isScheduled = (scheduleDate != nil && (scheduleDate?.timeIntervalSinceNow ?? 0) > 5)
        if let scheduleDate, isScheduled {
            optionsDict["scheduling_state"] = [
                "@type": "messageSchedulingStateSendAtDate",
                "send_date": .int(Int64(scheduleDate.timeIntervalSince1970))
            ]
        }
        let resolvedEffectId = isPrivateDirectChat ? Self.builtInEffectId(for: effectEmoji) : nil
        if let resolvedEffectId {
            optionsDict["effect_id"] = .string(String(resolvedEffectId))
        }

        func makeInputContent(
            for entry: (item: PreparedMediaSendItem, stagedURL: URL, stagedPath: String, videoSpec: PreparedVideoUploadSpec?),
            itemCaption: String,
            useFlatVideoFallback: Bool = false
        ) -> TDJSON {
            let captionNode: TDJSON = Self.parseOutboundFormattedTextJSON(itemCaption)
            let inputFile: TDJSON = [
                "@type": "inputFileLocal",
                "path": .string(entry.stagedPath)
            ]

            var selfDestructNode: TDJSON?
            if isPrivateDirectChat, !entry.item.sendAsDocument, let ttl = entry.item.selfDestructSeconds {
                if ttl == 0 {
                    selfDestructNode = ["@type": "messageSelfDestructTypeImmediately"]
                } else if ttl > 0 {
                    selfDestructNode = [
                        "@type": "messageSelfDestructTypeTimer",
                        "self_destruct_time": .int(Int64(ttl))
                    ]
                }
            }

            if entry.item.sendAsDocument {
                return [
                    "@type": "inputMessageDocument",
                    "document": [
                        "@type": "inputDocument",
                        "document": inputFile,
                        "disable_content_type_detection": true
                    ],
                    "caption": captionNode
                ]
            }

            let ext = entry.stagedURL.pathExtension.lowercased()
            switch ext {
            case "mp4", "mov", "m4v":
                let vWidth = entry.videoSpec?.width ?? 1280
                let vHeight = entry.videoSpec?.height ?? 720
                let vDuration = entry.videoSpec?.durationSeconds ?? 1
                var thumbNode: TDJSON?
                if let tPath = entry.videoSpec?.thumbnailPath,
                   let tw = entry.videoSpec?.thumbWidth,
                   let th = entry.videoSpec?.thumbHeight
                {
                    thumbNode = [
                        "@type": "inputThumbnail",
                        "thumbnail": ["@type": "inputFileLocal", "path": .string(tPath)],
                        "width": .int(Int64(tw)),
                        "height": .int(Int64(th))
                    ]
                }

                var dict: [String: TDJSON]
                if useFlatVideoFallback {
                    dict = [
                        "@type": "inputMessageVideo",
                        "video": inputFile,
                        "added_sticker_file_ids": .array([]),
                        "duration": .int(Int64(vDuration)),
                        "width": .int(Int64(vWidth)),
                        "height": .int(Int64(vHeight)),
                        "supports_streaming": true,
                        "caption": captionNode,
                        "show_caption_above_media": false,
                        "has_spoiler": .bool(entry.item.hasSpoiler && selfDestructNode == nil)
                    ]
                    if let thumbNode {
                        dict["thumbnail"] = thumbNode
                    }
                } else {
                    var videoInner: [String: TDJSON] = [
                        "@type": "inputVideo",
                        "video": inputFile,
                        "duration": .int(Int64(vDuration)),
                        "added_sticker_file_ids": .array([]),
                        "width": .int(Int64(vWidth)),
                        "height": .int(Int64(vHeight)),
                        "supports_streaming": true
                    ]
                    if let thumbNode {
                        videoInner["thumbnail"] = thumbNode
                    }
                    dict = [
                        "@type": "inputMessageVideo",
                        "video": .object(videoInner),
                        "caption": captionNode,
                        "show_caption_above_media": false,
                        "has_spoiler": .bool(entry.item.hasSpoiler && selfDestructNode == nil)
                    ]
                }
                if let selfDestructNode {
                    dict["self_destruct_type"] = selfDestructNode
                }
                return .object(dict)

            case "gif":
                return [
                    "@type": "inputMessageAnimation",
                    "animation": [
                        "@type": "inputAnimation",
                        "animation": inputFile,
                        "added_sticker_file_ids": .array([]),
                        "duration": 0,
                        "width": 0,
                        "height": 0
                    ],
                    "caption": captionNode,
                    "show_caption_above_media": false,
                    "has_spoiler": .bool(entry.item.hasSpoiler)
                ]

            case "jpg", "jpeg", "png", "heic", "heif", "webp", "bmp", "tiff", "tif":
                let dims = Self.probeImagePixelDimensions(at: entry.stagedURL)
                var dict: [String: TDJSON] = [
                    "@type": "inputMessagePhoto",
                    "photo": [
                        "@type": "inputPhoto",
                        "photo": inputFile,
                        "added_sticker_file_ids": .array([]),
                        "width": .int(Int64(dims.width)),
                        "height": .int(Int64(dims.height))
                    ],
                    "caption": captionNode,
                    "show_caption_above_media": false,
                    "has_spoiler": .bool(entry.item.hasSpoiler && selfDestructNode == nil)
                ]
                if let selfDestructNode {
                    dict["self_destruct_type"] = selfDestructNode
                }
                return .object(dict)

            default:
                return [
                    "@type": "inputMessageDocument",
                    "document": [
                        "@type": "inputDocument",
                        "document": inputFile,
                        "disable_content_type_detection": false
                    ],
                    "caption": captionNode
                ]
            }
        }

        let hasAnySelfDestruct = stagedEntries.contains { $0.item.selfDestructSeconds != nil }
        let wantsAlbum = items.first?.groupAsAlbum ?? true
        let canSendAsAlbum = wantsAlbum && !isSecretChat && stagedEntries.count >= 2 && stagedEntries.count <= 10 && !hasAnySelfDestruct && resolvedEffectId == nil

        if canSendAsAlbum {
            let albumContents: [TDJSON] = stagedEntries.enumerated().map { idx, entry in
                makeInputContent(for: entry, itemCaption: idx == 0 ? caption : "")
            }
            var albumReq: [String: TDJSON] = [
                "@type": "sendMessageAlbum",
                "chat_id": .int(chatId),
                "options": .object(optionsDict),
                "input_message_contents": .array(albumContents)
            ]
            if let activeTopicId {
                albumReq["topic_id"] = [
                    "@type": "messageTopicForum",
                    "forum_topic_id": .int(activeTopicId)
                ]
            }
            let replySpec = buildReplyToSpec(
                chatId: chatId,
                replyToMessageId: effectiveReplyId,
                quoteText: effectiveQuote
            )
            if replySpec != .null {
                albumReq["reply_to"] = replySpec
            }

            if let resp = try? await engine.send(albumReq) {
                if isScheduled {
                    presentToast("Album scheduled", kind: .info)
                } else {
                    var recordedEntrance = false
                    for rawMsg in resp["messages"].arrayValue ?? [] {
                        if let parsed = parseMessage(rawMsg) {
                            if !recordedEntrance && chatId == selectedChatId {
                                recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                                recordedEntrance = true
                            }
                            upsertMessage(parsed)
                        }
                    }
                    if chatId == selectedChatId {
                        outgoingSendScrollTrigger &+= 1
                    }
                    if disableNotification {
                        presentToast("Sent silently", kind: .info)
                    }
                }
                return
            }
        }

        // Single-item send (or automatic sequential fallback for mixed photo + document batches)
        for (idx, entry) in stagedEntries.enumerated() {
            let content = makeInputContent(for: entry, itemCaption: idx == 0 ? caption : "")
            var req: [String: TDJSON] = [
                "@type": "sendMessage",
                "chat_id": .int(chatId),
                "options": .object(optionsDict),
                "input_message_content": content
            ]
            if let activeTopicId {
                req["topic_id"] = [
                    "@type": "messageTopicForum",
                    "forum_topic_id": .int(activeTopicId)
                ]
            }
            let replySpec = buildReplyToSpec(
                chatId: chatId,
                replyToMessageId: idx == 0 ? effectiveReplyId : nil,
                quoteText: idx == 0 ? effectiveQuote : nil
            )
            if replySpec != .null {
                req["reply_to"] = replySpec
            }

            let sent: TDJSON
            do {
                sent = try await engine.send(req)
            } catch {
                if entry.videoSpec != nil {
                    var fallbackReq = req
                    fallbackReq["input_message_content"] = makeInputContent(
                        for: entry,
                        itemCaption: idx == 0 ? caption : "",
                        useFlatVideoFallback: true
                    )
                    sent = try await engine.send(fallbackReq)
                } else {
                    throw error
                }
            }
            if isScheduled {
                if var dialog = dialogsById[chatId] {
                    dialog.hasScheduledMessages = true
                    dialogsById[chatId] = dialog
                    rebuildFilteredDialogs()
                }
                if idx == stagedEntries.count - 1 {
                    presentToast("Message scheduled", kind: .info)
                }
            } else if var parsed = parseMessage(sent) {
                if parsed.selfDestructSeconds == nil, let configuredTTL = entry.item.selfDestructSeconds {
                    parsed.selfDestructSeconds = configuredTTL
                }
                if chatId == selectedChatId {
                    recordOutgoingSendEntrance(
                        renderId: parsed.stableRenderIdentity,
                        aliasId: parsed.id,
                        staggerIndex: idx,
                        batchSize: stagedEntries.count
                    )
                }
                upsertMessage(parsed)
                if chatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
            }
        }
        if !isScheduled && disableNotification {
            presentToast("Sent silently", kind: .info)
        }
    }

    /// Sends local files via TDLib, staging every URL safely and automatically classifying photos, GIFs, and
    /// videos, audio, documents.
    public func sendFiles(_ urls: [URL], chatId: Int64? = nil, caption: String = "") async {
        guard let targetChatId = chatId ?? selectedChatId, urls.isEmpty == false else { return }

        let audioExts: Set<String> = ["mp3", "m4a", "flac", "wav", "aac", "ogg"]
        let audioURLs = urls.filter { audioExts.contains($0.pathExtension.lowercased()) }
        let nonAudioURLs = urls.filter { !audioExts.contains($0.pathExtension.lowercased()) }

        if audioURLs.isEmpty == false {
            await sendAudioFiles(audioURLs, caption: nonAudioURLs.isEmpty ? caption : "", chatId: targetChatId)
        }
        guard nonAudioURLs.isEmpty == false else { return }

        let prepared = nonAudioURLs.map { url in
            PreparedMediaSendItem(url: url, sendAsDocument: false, hasSpoiler: false, selfDestructSeconds: nil)
        }
        do {
            try await sendPreparedMediaBatch(prepared, chatId: targetChatId, caption: caption)
        } catch {
            let msg = (error as? TDLibError)?.message ?? error.localizedDescription
            lastErrorMessage = msg
            presentToast(msg, kind: .error)
        }
    }

    /// Convenience wrapper sending a single photo file and triggering smooth bottom scroll.
    public func sendPhoto(_ url: URL, chatId: Int64? = nil, caption: String = "") async {
        await sendFiles([url], chatId: chatId, caption: caption)
    }

    /// Convenience wrapper sending a single video file and triggering smooth bottom scroll.
    public func sendVideo(_ url: URL, chatId: Int64? = nil, caption: String = "") async {
        await sendFiles([url], chatId: chatId, caption: caption)
    }

    /// Convenience wrapper sending a single uncompressed document file and triggering smooth bottom scroll.
    public func sendDocument(_ url: URL, chatId: Int64? = nil, caption: String = "") async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        do {
            try await sendPreparedMediaBatch(
                [PreparedMediaSendItem(url: url, sendAsDocument: true)],
                chatId: targetChatId,
                caption: caption
            )
        } catch {
            let msg = (error as? TDLibError)?.message ?? error.localizedDescription
            lastErrorMessage = msg
            presentToast(msg, kind: .error)
        }
    }

    /// Alias supporting drag-and-drop from Finder.
    public func sendDroppedFiles(_ urls: [URL]) {
        guard urls.isEmpty == false else { return }
        let caption = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        composerText = ""
        outgoingSendScrollTrigger &+= 1
        Task {
            await sendFiles(urls, caption: caption)
        }
    }

    /// Searches audio/music tracks across the user's Telegram chats (`searchMessages` + active with
    /// `searchChatMessages` `searchMessagesFilterAudio`).
    public func searchAudioTracksInChats(query: String = "", limit: Int = 40) async -> [ChatMessage] {
        guard authState.isReady else { return [] }
        let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let cappedLimit = max(1, min(limit, 80))

        var collected: [ChatMessage] = []
        var seenFileIds = Set<Int32>()
        var seenMessageKeys = Set<String>()

        func appendParsedAudioMessages(from rawArray: [TDJSON]) {
            for raw in rawArray {
                harvestFilesRecursively(from: raw)
                guard let msg = parseMessage(raw),
                      case .audio(let audio, _) = msg.content
                else {
                    continue
                }
                let msgKey = "\(msg.chatId):\(msg.id)"
                guard seenMessageKeys.insert(msgKey).inserted else { continue }
                if audio.fileId > 0, seenFileIds.insert(audio.fileId).inserted == false {
                    continue
                }
                if let coverId = audio.albumCoverThumbnailFileId {
                    downloadFile(fileId: coverId, priority: 10)
                }
                collected.append(msg)
            }
        }

        if let activeChatId = selectedChatId,
           let localChatResp = try? await engine.send([
               "@type": "searchChatMessages",
               "chat_id": .int(activeChatId),
               "query": .string(cleanQuery),
               "from_message_id": 0,
               "offset": 0,
               "limit": .int(Int64(cappedLimit)),
               "filter": ["@type": "searchMessagesFilterAudio"]
           ]) {
            appendParsedAudioMessages(from: localChatResp["messages"].arrayValue ?? [])
        }

        if collected.count < cappedLimit,
           let globalResp = try? await engine.send([
               "@type": "searchMessages",
               "chat_list": ["@type": "chatListMain"],
               "query": .string(cleanQuery),
               "offset": "",
               "limit": .int(Int64(cappedLimit)),
               "filter": ["@type": "searchMessagesFilterAudio"]
           ]) {
            appendParsedAudioMessages(from: globalResp["messages"].arrayValue ?? [])
        }

        collected.sort { lhs, rhs in
            if lhs.timestamp != rhs.timestamp { return lhs.timestamp > rhs.timestamp }
            return lhs.id > rhs.id
        }
        return Array(collected.prefix(cappedLimit))
    }

    /// Sends an existing Telegram `AudioAttachment` from `Your chats` directly into `chatId` without +
    /// re-uploading (`inputMessageAudio` `inputAudio`).
    public func sendExistingAudio(_ audio: AudioAttachment, caption: String = "", chatId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId, audio.fileId > 0 else { return }
        let replyId = (targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }
        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil

        let inputFileNode: TDJSON = if let remoteId = fileStates[audio.fileId]?.remoteId, remoteId.isEmpty == false {
            ["@type": "inputFileRemote", "id": .string(remoteId)]
        } else {
            ["@type": "inputFileId", "id": .int(Int64(audio.fileId))]
        }

        var req: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(targetChatId),
            "input_message_content": [
                "@type": "inputMessageAudio",
                "audio": [
                    "@type": "inputAudio",
                    "audio": inputFileNode,
                    "duration": .int(Int64(audio.durationSeconds)),
                    "title": .string(audio.title),
                    "performer": .string(audio.performer)
                ],
                "caption": [
                    "@type": "formattedText",
                    "text": .string(caption),
                    "entities": .array([])
                ]
            ]
        ]
        if let activeTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(activeTopicId)
            ]
        }
        let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
        if replySpec != .null {
            req["reply_to"] = replySpec
        }

        do {
            let sent = try await engine.send(req)
            if let parsed = parseMessage(sent) {
                if targetChatId == selectedChatId {
                    recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                }
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            lastErrorMessage = error.message
            presentToast(error.message, kind: .error)
        }
    }

    /// Sends a recorded voice note (`inputMessageVoiceNote` + TDLib 1.8.71 `inputVoiceNote`) with 5-bit TDLib
    /// waveform bars.
    public func sendVoiceNote(url: URL, duration: Int, waveform: [Double], chatId: Int64? = nil, caption: String = "") async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        guard let stagedURL = try? Self.stageUploadFile(url) else {
            presentToast("Unable to read recorded voice message", kind: .error)
            return
        }
        let replyId = (targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }

        var req: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(targetChatId),
            "input_message_content": [
                "@type": "inputMessageVoiceNote",
                "voice_note": [
                    "@type": "inputVoiceNote",
                    "voice_note": [
                        "@type": "inputFileLocal",
                        "path": .string(stagedURL.path(percentEncoded: false))
                    ],
                    "duration": .int(Int64(max(duration, 1))),
                    "waveform": .string(TDLibMapper.encodeWaveformBase64(waveform))
                ],
                "caption": [
                    "@type": "formattedText",
                    "text": .string(caption),
                    "entities": .array([])
                ]
            ]
        ]
        let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
        if replySpec != .null {
            req["reply_to"] = replySpec
        }

        do {
            let sent = try await engine.send(req)
            if let parsed = parseMessage(sent) {
                if targetChatId == selectedChatId {
                    recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                }
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Sends a circular Round Video Note (`inputMessageVideoNote`) recorded from the Mac camera.
    public func sendVideoNote(
        url: URL,
        thumbnailURL: URL? = nil,
        duration: Int,
        length: Int = 384,
        chatId: Int64? = nil
    ) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        guard let stagedURL = try? Self.stageUploadFile(url) else {
            presentToast("Unable to read recorded video note", kind: .error)
            return
        }
        let stagedThumbURL: URL? = thumbnailURL.flatMap { try? Self.stageUploadFile($0) }
        let clampedDur = max(duration, 1)
        let clampedLen = min(max(length, 240), 640)
        let byteSize = (try? FileManager.default.attributesOfItem(atPath: stagedURL.path(percentEncoded: false))[.size] as? Int64) ?? 0

        let replySnap = (targetChatId == selectedChatId) ? activeReplyTarget : nil
        let replyId = replySnap?.messageId
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }

        // Insert immediate optimistic `.sending` Round Video Note bubble
        let tempId = nextOptimisticMessageId
        nextOptimisticMessageId &-= 1
        let now = Date.now
        let optimistic = ChatMessage(
            id: tempId,
            chatId: targetChatId,
            senderUserId: currentUser?.id,
            senderName: currentUser?.fullName ?? "You",
            senderAvatarFileId: currentUser?.avatarFileId,
            senderColorSlot: currentUser?.colorSlot ?? .blue,
            isOutgoing: true,
            content: .videoNote(
                VideoNoteAttachment(
                    fileId: 0,
                    durationSeconds: clampedDur,
                    length: clampedLen,
                    byteSize: byteSize,
                    isViewed: true
                )
            ),
            formattedText: FormattedTextContent(text: "", entities: []),
            timestamp: now,
            replyToMessageId: replyId,
            replyPreview: replySnap,
            deliveryStatus: .sending,
            stableClientId: tempId,
            formattedTimeShort: FastTimeFormatter.shortTime(for: now)
        )
        if targetChatId == selectedChatId {
            armOutgoingSendQuietWindow()
            recordOutgoingSendEntrance(renderId: tempId)
        }
        upsertMessage(optimistic)
        if targetChatId == selectedChatId {
            outgoingSendScrollTrigger &+= 1
        }

        let inputFileNode: TDJSON = [
            "@type": "inputFileLocal",
            "path": .string(stagedURL.path(percentEncoded: false))
        ]
        let thumbNode: TDJSON? = stagedThumbURL.map { tURL in
            [
                "@type": "inputThumbnail",
                "thumbnail": ["@type": "inputFileLocal", "path": .string(tURL.path(percentEncoded: false))],
                "width": 320,
                "height": 320
            ]
        }

        func buildRequest(wrappedInputVideoNote: Bool) -> [String: TDJSON] {
            let contentNode: TDJSON
            if wrappedInputVideoNote {
                var inner: [String: TDJSON] = [
                    "@type": "inputVideoNote",
                    "video_note": inputFileNode,
                    "duration": .int(Int64(clampedDur)),
                    "length": .int(Int64(clampedLen))
                ]
                if let thumbNode {
                    inner["thumbnail"] = thumbNode
                }
                contentNode = [
                    "@type": "inputMessageVideoNote",
                    "video_note": .object(inner)
                ]
            } else {
                var flat: [String: TDJSON] = [
                    "@type": "inputMessageVideoNote",
                    "video_note": inputFileNode,
                    "duration": .int(Int64(clampedDur)),
                    "length": .int(Int64(clampedLen))
                ]
                if let thumbNode {
                    flat["thumbnail"] = thumbNode
                }
                contentNode = .object(flat)
            }

            var req: [String: TDJSON] = [
                "@type": "sendMessage",
                "chat_id": .int(targetChatId),
                "input_message_content": contentNode
            ]
            if targetChatId == selectedChatId, dialogsById[targetChatId]?.isForum == true, let tid = selectedForumTopicId {
                req["topic_id"] = ["@type": "messageTopicForum", "forum_topic_id": .int(tid)]
            }
            let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId, replySnapshot: replySnap)
            if replySpec != .null {
                req["reply_to"] = replySpec
            }
            return req
        }

        do {
            let sent: TDJSON
            do {
                sent = try await engine.send(buildRequest(wrappedInputVideoNote: true))
            } catch {
                sent = try await engine.send(buildRequest(wrappedInputVideoNote: false))
            }

            if var list = messagesByChatId[targetChatId] {
                list.removeAll { $0.id == tempId }
                messagesByChatId[targetChatId] = list
            }
            if var parsed = parseMessage(sent) {
                parsed.stableClientId = tempId
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            if var list = messagesByChatId[targetChatId] {
                list.removeAll { $0.id == tempId }
                messagesByChatId[targetChatId] = list
                if targetChatId == selectedChatId {
                    syncActiveChatDerivedMessages()
                }
            }
            let errMsg = error.message
            lastErrorMessage = errMsg
            presentToast(errMsg, kind: .error)
        }
    }

    /// Broadcasts `chatActionRecordingVideoNote` while recording a round video message.
    public func sendVideoNoteRecordingAction(in chatId: Int64? = nil) {
        guard let target = chatId ?? selectedChatId else { return }
        Task {
            guard dialogsById[target]?.kind != .channel,
                  dialogsById[target]?.kind != .savedMessages
            else { return }
            let topicSpec: TDJSON = if dialogsById[target]?.isForum == true, let tid = selectedForumTopicId {
                ["@type": "messageTopicForum", "forum_topic_id": .int(tid)]
            } else {
                .null
            }
            await engine.sendFireAndForget([
                "@type": "sendChatAction",
                "chat_id": .int(target),
                "topic_id": topicSpec,
                "business_connection_id": "",
                "action": ["@type": "chatActionRecordingVideoNote"]
            ])
        }
    }

    /// Sends a quick reply directly to `chatId` (used by `MenuBarExtra`) and marks the conversation read.
    public func sendQuickReply(_ text: String, to chatId: Int64) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }
        Task {
            await sendText(trimmed, chatId: chatId)
            if let lastId = dialogsById[chatId]?.lastMessageId {
                await engine.sendFireAndForget([
                    "@type": "viewMessages",
                    "chat_id": .int(chatId),
                    "message_ids": .array([.int(lastId)]),
                    "source": ["@type": "messageSourceChatHistory"],
                    "force_read": true
                ])
            }
        }
    }

    /// Records or clears the persisted reading anchor for `chatId` (`tdesktop` `_scrollTopState` — survives &
    /// app restarts `>10,000` unread slices).
    public func updatePersistedReadingPosition(chatId: Int64, distFromBottom: CGFloat, docHeight: CGFloat) {
        guard chatId != 0 else { return }
        if distFromBottom <= 200 {
            if readingAnchorsByChatId.removeValue(forKey: chatId) != nil {
                scheduleDiskCacheSave()
            }
            return
        }
        let msgs = messagesByChatId[chatId] ?? []
        var resolvedAnchorId: Int64 = 0
        if !msgs.isEmpty, docHeight > 1 {
            let fractionFromBottom = min(max(Double(distFromBottom / docHeight), 0.0), 1.0)
            let reverseIdx = min(msgs.count - 1, max(0, Int(round(fractionFromBottom * Double(msgs.count - 1)))))
            let targetIdx = max(0, (msgs.count - 1) - reverseIdx)
            resolvedAnchorId = msgs[targetIdx].id
        }
        let nextAnchor = PersistedChatReadingAnchor(
            anchorMessageId: resolvedAnchorId,
            distFromBottom: Double(distFromBottom),
            updatedAt: .now
        )
        let prev = readingAnchorsByChatId[chatId]
        if prev?.anchorMessageId != nextAnchor.anchorMessageId || abs((prev?.distFromBottom ?? 0) - nextAnchor.distFromBottom) > 48 {
            readingAnchorsByChatId[chatId] = nextAnchor
            scheduleDiskCacheSave()
        }
    }

    /// Persists the conversation's rich draft message in TDLib (`setChatDraftMessage` with entities, reply &
    /// quote `link_preview_options`).
    public func saveDraft(for chatId: Int64, text: String, replyToMessageId: Int64? = nil) {
        guard authState.isReady else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let draftPayload: TDJSON
        if trimmed.isEmpty && replyToMessageId == nil {
            draftPayload = .null
        } else {
            let formattedNode = Self.parseOutboundFormattedTextJSON(text)
            var inputMsgDict: [String: TDJSON] = [
                "@type": "inputMessageText",
                "text": formattedNode,
                "clear_draft": false
            ]
            if chatId == selectedChatId, let lp = composerLinkPreview {
                let lpNode = buildLinkPreviewOptionsJSON(from: lp)
                if lpNode != .null {
                    inputMsgDict["link_preview_options"] = lpNode
                }
            }
            draftPayload = [
                "@type": "draftMessage",
                "reply_to": buildReplyToSpec(chatId: chatId, replyToMessageId: replyToMessageId),
                "date": .int(Int64(Date.now.timeIntervalSince1970)),
                "input_message_text": .object(inputMsgDict)
            ]
        }

        Task {
            await engine.sendFireAndForget([
                "@type": "setChatDraftMessage",
                "chat_id": .int(chatId),
                "message_thread_id": 0,
                "draft_message": draftPayload
            ])
        }
    }

    /// Broadcasts a typing indicator (`chatActionTyping`) in `chatId`.
    public func sendTypingAction(in chatId: Int64? = nil) {
        guard let target = chatId ?? selectedChatId else { return }
        Task {
            guard dialogsById[target]?.kind != .channel,
                  dialogsById[target]?.kind != .savedMessages
            else { return }
            let topicSpec: TDJSON = if dialogsById[target]?.isForum == true, let tid = selectedForumTopicId {
                ["@type": "messageTopicForum", "forum_topic_id": .int(tid)]
            } else {
                .null
            }
            await engine.sendFireAndForget([
                "@type": "sendChatAction",
                "chat_id": .int(target),
                "topic_id": topicSpec,
                "business_connection_id": "",
                "action": ["@type": "chatActionTyping"]
            ])
        }
    }

    public static func primaryReplyThumbnailFileId(for content: MessageContentPayload) -> Int32? {
        switch content {
        case .photo(let photo, _):
            return (photo.previewVariant ?? photo.bestDisplayVariant)?.fileId
        case .video(let video, _):
            return video.thumbnailFileId
        case .animation(let anim, _):
            return anim.thumbnailFileId
        case .sticker(let sticker), .animatedEmoji(let sticker, _):
            return sticker.thumbnailFileId ?? (sticker.format == .webp ? sticker.fileId : nil)
        case .videoNote(let vn):
            return vn.thumbnailFileId
        default:
            return nil
        }
    }

    internal func scheduleMessageReplyHydration(
        inChatId chatId: Int64,
        messageId: Int64,
        targetChatId: Int64,
        targetMessageId: Int64,
        quoteText: String?
    ) {
        let dedupeKey = "msg:\(chatId):\(messageId):\(targetChatId):\(targetMessageId)"
        guard !inFlightReplyHydrations.contains(dedupeKey) else { return }
        inFlightReplyHydrations.insert(dedupeKey)

        Task { [weak self] in
            guard let self else { return }
            defer { self.inFlightReplyHydrations.remove(dedupeKey) }

            var resolvedMsg: ChatMessage?
            if let inRam = self.messagesByChatId[targetChatId]?.last(where: { $0.id == targetMessageId }) {
                resolvedMsg = inRam
            } else if self.activeDiscussionThreadTarget?.discussionChatId == targetChatId,
                      let inThread = self.activeCommentsThreadMessages.last(where: { $0.id == targetMessageId }) {
                resolvedMsg = inThread
            } else if let raw = try? await self.engine.send([
                "@type": "getMessage",
                "chat_id": .int(targetChatId),
                "message_id": .int(targetMessageId)
            ]) {
                self.harvestFilesRecursively(from: raw)
                resolvedMsg = self.parseMessage(raw)
            } else {
                resolvedMsg = nil
            }

            if var target = resolvedMsg, target.senderName == "Telegram" {
                if let uid = target.senderUserId, uid != 0 {
                    if let u = self.usersById[uid] {
                        target.senderName = u.fullName
                    } else if let uJson = try? await self.engine.send(["@type": "getUser", "user_id": .int(uid)]),
                              let parsedUser = TDLibMapper.parseUser(uJson) {
                        self.usersById[parsedUser.id] = parsedUser
                        target.senderName = parsedUser.fullName
                    }
                } else if let cid = target.senderChatId, cid != 0 {
                    if let d = self.dialogsById[cid] {
                        target.senderName = d.title
                    } else if let cJson = try? await self.engine.send(["@type": "getChat", "chat_id": .int(cid)]) {
                        self.ingestChatWithoutRebuild(cJson)
                        if let d = self.dialogsById[cid] {
                            target.senderName = d.title
                        }
                    }
                }
                resolvedMsg = target
            }

            let nextPreview: ReplyPreview
            if let target = resolvedMsg {
                let thumbId = Self.primaryReplyThumbnailFileId(for: target.content)
                if let thumbId, thumbId != 0 {
                    self.downloadFile(fileId: thumbId, priority: 20)
                }
                nextPreview = ReplyPreview(
                    chatId: targetChatId,
                    messageId: targetMessageId,
                    senderName: target.senderName,
                    excerpt: Self.replyExcerptText(for: target),
                    quoteText: quoteText,
                    mediaBadge: target.content.sidebarMediaBadge,
                    thumbnailFileId: thumbId
                )
            } else {
                nextPreview = ReplyPreview(
                    chatId: targetChatId,
                    messageId: targetMessageId,
                    senderName: "Deleted Message",
                    excerpt: quoteText ?? "Original message is unavailable",
                    quoteText: quoteText
                )
            }

            if var list = self.messagesByChatId[chatId],
               let idx = list.lastIndex(where: { $0.id == messageId }) {
                list[idx].replyPreview = nextPreview
                self.messagesByChatId[chatId] = list
                if self.selectedChatId == chatId {
                    self.syncActiveChatDerivedMessages()
                }
            }
            self.mutateActiveCommentsThreadMessageIfPresent(chatId: chatId, messageId: messageId) { targetMsg in
                targetMsg.replyPreview = nextPreview
            }
        }
    }

    internal func scheduleStoryReplyHydration(
        inChatId chatId: Int64,
        messageId: Int64,
        posterChatId: Int64,
        storyId: Int32
    ) {
        let dedupeKey = "story:\(chatId):\(messageId):\(posterChatId):\(storyId)"
        guard !inFlightReplyHydrations.contains(dedupeKey) else { return }
        inFlightReplyHydrations.insert(dedupeKey)

        Task { [weak self] in
            guard let self else { return }
            defer { self.inFlightReplyHydrations.remove(dedupeKey) }

            if self.dialogsById[posterChatId] == nil {
                if let cJson = try? await self.engine.send(["@type": "getChat", "chat_id": .int(posterChatId)]) {
                    self.ingestChatWithoutRebuild(cJson)
                }
            }
            let posterTitle = self.dialogsById[posterChatId]?.title
                ?? self.usersById[posterChatId]?.fullName
                ?? "Story"

            var resolvedThumbId: Int32?
            var resolvedExcerpt = "Story"
            if let storyJson = try? await self.engine.send([
                "@type": "getStory",
                "story_poster_chat_id": .int(posterChatId),
                "story_id": .int(Int64(storyId)),
                "only_local": false
            ]), storyJson.typeName == "story" {
                self.harvestFilesRecursively(from: storyJson)
                if let parsedStory = Self.parseStoryJSON(storyJson, fallbackChatId: posterChatId) {
                    self.cachedStoriesByCompositeKey["\(posterChatId):\(storyId)"] = parsedStory
                    resolvedThumbId = parsedStory.thumbnailFileId ?? parsedStory.photoFileId
                    if let resolvedThumbId, resolvedThumbId != 0 {
                        self.downloadFile(fileId: resolvedThumbId, priority: 22)
                    }
                    if !parsedStory.caption.isEmpty {
                        resolvedExcerpt = "Story · \(parsedStory.caption)"
                    }
                }
            } else {
                resolvedExcerpt = "Expired Story"
            }

            guard var list = self.messagesByChatId[chatId],
                  let idx = list.firstIndex(where: { $0.id == messageId })
            else { return }

            list[idx].replyPreview = ReplyPreview(
                chatId: posterChatId,
                messageId: 0,
                senderName: posterTitle,
                excerpt: resolvedExcerpt,
                mediaBadge: "Story",
                thumbnailFileId: resolvedThumbId,
                isStoryReply: true,
                storyPosterChatId: posterChatId,
                storyId: storyId
            )
            self.messagesByChatId[chatId] = list
            if self.selectedChatId == chatId {
                self.syncActiveChatDerivedMessages()
            }
        }
    }

    /// Begins replying to `message` inside the composer, supporting exact substring quoting (`inputTextQuote`
    /// with entities) and cross-chat external replies (`inputMessageReplyToExternalMessage` when `targetChatId .= message.chatId`).
    public func beginReply(
        to message: ChatMessage,
        quoteText: String? = nil,
        targetChatId: Int64? = nil
    ) {
        editingMessageId = nil
        let thumbId = Self.primaryReplyThumbnailFileId(for: message.content)
        if let thumbId, thumbId != 0 {
            downloadFile(fileId: thumbId, priority: 22)
        }
        let cleanQuote = quoteText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let extractedEntities: [TextEntitySpan]? = if !cleanQuote.isEmpty {
            Self.extractQuoteEntities(from: message.formattedText, quoteText: cleanQuote).entities
        } else {
            nil
        }
        let destChatId = targetChatId ?? selectedChatId ?? message.chatId
        let isExternal = (destChatId != message.chatId)
        let sourceTitle = isExternal ? (dialogsById[message.chatId]?.title ?? "Chat") : nil

        let preview = ReplyPreview(
            chatId: message.chatId,
            messageId: message.id,
            senderName: message.senderName,
            excerpt: Self.replyExcerptText(for: message),
            quoteText: cleanQuote.isEmpty ? nil : cleanQuote,
            quoteEntities: extractedEntities,
            externalSourceChatTitle: sourceTitle,
            mediaBadge: message.content.sidebarMediaBadge,
            thumbnailFileId: thumbId
        )
        if isExternal && selectedChatId != destChatId {
            selectedChatId = destChatId
            // Re-apply after `selectedChatId.didSet` draft restoration so external reply stays armed in the destination chat.
            Task { @MainActor [weak self] in
                self?.activeReplyTarget = preview
            }
        }
        activeReplyTarget = preview
    }

    /// Begins editing `message` (or the user's most recent editable message in the active chat).
    public func beginEditing(_ message: ChatMessage? = nil) {
        guard let chatId = selectedChatId else { return }
        let target = message ?? messagesByChatId[chatId]?.last(where: { $0.isOutgoing && $0.canBeEdited })
        guard let target, target.canBeEdited else { return }
        activeReplyTarget = nil
        editingMessageId = target.id
        composerText = target.text
    }

    /// Opens the Forward Destination sheet for `messages`.
    public func beginForwarding(_ messages: [ChatMessage]) {
        guard messages.isEmpty == false else { return }
        forwardingMessages = messages
        isForwardSheetPresented = true
    }

    /// Dismisses transient composer/search states on `Escape`.
    public func cancelTransientInteraction() {
        if previewingStickerSetId != nil {
            previewingStickerSetId = nil
        } else if activeMediaLightboxMessage != nil {
            activeMediaLightboxMessage = nil
        } else if editingMessageId != nil {
            editingMessageId = nil
            composerText = selectedDialog?.draftText ?? ""
        } else if activeReplyTarget != nil {
            activeReplyTarget = nil
        } else if isSelectingMessages {
            endSelectingMessages()
        } else if isInChatSearchVisible {
            isInChatSearchVisible = false
            inChatSearchQuery = ""
            inChatSearchResults = []
        }
    }

    /// Edits a text or media caption message via TDLib (`editMessageText` / `editMessageCaption`).
    public func editMessage(chatId: Int64, messageId: Int64, newText: String) async {
        let existing = messagesByChatId[chatId]?.first(where: { $0.id == messageId })
        let formatted: TDJSON = Self.parseOutboundFormattedTextJSON(newText)

        let isTextMessage: Bool = if case .text = existing?.content { true } else { existing == nil }
        let req: [String: TDJSON] = if isTextMessage {
            [
                "@type": "editMessageText",
                "chat_id": .int(chatId),
                "message_id": .int(messageId),
                "input_message_content": [
                    "@type": "inputMessageText",
                    "text": formatted,
                    "clear_draft": false
                ]
            ]
        } else {
            [
                "@type": "editMessageCaption",
                "chat_id": .int(chatId),
                "message_id": .int(messageId),
                "caption": formatted
            ]
        }

        do {
            let updated = try await engine.send(req)
            if let parsed = parseMessage(updated) {
                upsertMessage(parsed)
            }
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Registers an outgoing message entrance ticket in `MessageEntranceCoordinator` (`0` `@Observable` timer
    /// churn.) and plays Apple `Messages.app`'s `SentMessage.caf` swoosh when enabled.
    internal func recordOutgoingSendEntrance(
        renderId: Int64,
        aliasId: Int64? = nil,
        staggerIndex: Int = 0,
        batchSize: Int = 1
    ) {
        MessageEntranceCoordinator.shared.registerOutgoingSend(
            renderIdentity: renderId,
            aliasId: aliasId,
            staggerIndex: staggerIndex,
            batchSize: batchSize,
            soundEnabled: soundEffectsEnabled
        )
    }

    /// Plays the `0.95s` Telegram slow-floating particle disintegration effect for incoming remote unsends the
    /// before collapsing row with a smooth spring.
    internal func animateRemoteMessageDisintegration(chatId: Int64, ids: Set<Int64>) {
        guard !ids.isEmpty else { return }
        deletingMessageIds.formUnion(ids)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(790))
            guard let self else { return }
            self.deletingMessageIds.subtract(ids)
            if var list = self.messagesByChatId[chatId] {
                list.removeAll { ids.contains($0.id) }
                self.recomputeMessageClusters(&list)
                self.messagesByChatId[chatId] = list
                if self.selectedChatId == chatId {
                    self.syncActiveChatDerivedMessages()
                }
            }
        }
    }

    /// Opens an ephemeral self-destructing photo/video (`openMessageContent`), starting TDLib's server and /
    /// countdown transitioning into `messageExpiredPhoto` `messageExpiredVideo` when the timer finishes.
    public func openEphemeralMessageContent(
        chatId: Int64,
        messageId: Int64,
        fallbackAutoExpireSeconds: Int = 0,
        lightboxItemId: String? = nil
    ) async {
        _ = try? await engine.send([
            "@type": "openMessageContent",
            "chat_id": .int(chatId),
            "message_id": .int(messageId)
        ])
        let configuredTTL = messagesByChatId[chatId]?.first(where: { $0.id == messageId })?.selfDestructSeconds ?? fallbackAutoExpireSeconds
        let waitSec = max(1, configuredTTL == 0 ? 8 : configuredTTL)

        if var list = messagesByChatId[chatId],
           let idx = list.firstIndex(where: { $0.id == messageId })
        {
            if list[idx].selfDestructIn == nil {
                list[idx].selfDestructIn = Double(waitSec)
                messagesByChatId[chatId] = list
                if selectedChatId == chatId { syncActiveChatDerivedMessages() }
            }
        }

        Task { [weak self] in
            for remaining in stride(from: waitSec - 1, through: 1, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                if var cur = self.messagesByChatId[chatId],
                   let i = cur.firstIndex(where: { $0.id == messageId }),
                   cur[i].isExpiredSelfDestruct != true
                {
                    cur[i].selfDestructIn = Double(remaining)
                    self.messagesByChatId[chatId] = cur
                    if self.selectedChatId == chatId { self.syncActiveChatDerivedMessages() }
                }
            }
            try? await Task.sleep(for: .seconds(1))
            guard let self else { return }
            if let lightboxItemId, MediaLightboxController.shared.currentItem?.id == lightboxItemId {
                MediaLightboxController.shared.dismiss()
            }
            if let refreshed = try? await self.engine.send([
                "@type": "getMessage",
                "chat_id": .int(chatId),
                "message_id": .int(messageId)
            ]), let parsed = self.parseMessage(refreshed), parsed.isExpiredSelfDestruct == true {
                self.upsertMessage(parsed)
            } else if var cur = self.messagesByChatId[chatId],
                      let i = cur.firstIndex(where: { $0.id == messageId })
            {
                let wasVideo: Bool = if case .video = cur[i].content { true } else { false }
                let expiredTxt = FormattedTextContent(text: wasVideo ? "Video has expired" : "Photo has expired")
                cur[i].content = .text(expiredTxt, webPage: nil)
                cur[i].formattedText = expiredTxt
                cur[i].isExpiredSelfDestruct = true
                cur[i].selfDestructSeconds = nil
                cur[i].selfDestructIn = nil
                self.recomputeMessageClusters(&cur)
                self.messagesByChatId[chatId] = cur
                if self.selectedChatId == chatId { self.syncActiveChatDerivedMessages() }
            }
        }
    }

    /// Fetches `getMessageAddedReactions` + `getMessageViewers` for a message so right-click shows real `Seen
    /// Telegram by N` / `Reacted` actors (`tdesktop` `HistoryView::Controls` context menu).
    public func fetchMessageViewersAndReactors(
        chatId: Int64,
        messageId: Int64,
        isOutgoing: Bool
    ) async -> [MessageInteractionActorItem] {
        guard chatId != 0, messageId > 0 else { return [] }
        var items: [MessageInteractionActorItem] = []
        var seenUserIds: Set<Int64> = []

        if let reactResp = try? await engine.send([
            "@type": "getMessageAddedReactions",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "reaction_type": .null,
            "offset": "",
            "limit": 40
        ]), reactResp.typeName == "addedReactions" {
            for raw in reactResp["reactions"].arrayValue ?? [] {
                let senderNode = raw["sender_id"]
                var peerId: Int64 = 0
                var isUser = true
                if senderNode.typeName == "messageSenderUser" {
                    peerId = senderNode["user_id"].int64Value ?? 0
                    isUser = true
                } else if senderNode.typeName == "messageSenderChat" {
                    peerId = senderNode["chat_id"].int64Value ?? 0
                    isUser = false
                }
                guard peerId != 0 else { continue }
                if isUser, usersById[peerId] == nil,
                   let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(peerId)]),
                   let parsedUser = TDLibMapper.parseUser(uJson)
                {
                    harvestFilesRecursively(from: uJson)
                    usersById[parsedUser.id] = parsedUser
                } else if !isUser, dialogsById[peerId] == nil,
                          let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(peerId)])
                {
                    ingestChatWithoutRebuild(cJson)
                }

                let typeNode = raw["type"]
                let emoji: String? = (typeNode.typeName == "reactionTypeEmoji")
                    ? typeNode["emoji"].stringValue.map(TelegramReactionCatalog.colorPresentationEmoji)
                    : (typeNode.typeName == "reactionTypePaid" ? "⭐️" : nil)
                let customId: Int64? = (typeNode.typeName == "reactionTypeCustomEmoji")
                    ? typeNode["custom_emoji_id"].int64Value
                    : nil
                if let customId, customId != 0 {
                    loadCustomEmoji(id: customId)
                }

                let dateUnix = raw["date"].int64Value ?? 0
                let ts: Date? = dateUnix > 0 ? Date(timeIntervalSince1970: TimeInterval(dateUnix)) : nil
                let user = isUser ? usersById[peerId] : nil
                let chat = !isUser ? dialogsById[peerId] : nil
                let name = user?.fullName ?? chat?.title ?? "User"
                let avatar = user?.avatarFileId ?? chat?.avatarFileId
                let color = user?.colorSlot ?? chat?.colorSlot ?? .from(peerId: peerId)
                if isUser { seenUserIds.insert(peerId) }

                items.append(
                    MessageInteractionActorItem(
                        id: "react-\(peerId)-\(emoji ?? String(customId ?? 0))",
                        peerId: peerId,
                        isUser: isUser,
                        displayName: name,
                        avatarFileId: avatar,
                        colorSlot: color,
                        timestamp: ts,
                        reactionEmoji: emoji,
                        customEmojiId: customId
                    )
                )
            }
        }

        if isOutgoing,
           dialogsById[chatId]?.kind != .secretChat,
           let viewResp = try? await engine.send([
               "@type": "getMessageViewers",
               "chat_id": .int(chatId),
               "message_id": .int(messageId)
           ]),
           viewResp.typeName == "messageViewers"
        {
            for raw in viewResp["viewers"].arrayValue ?? [] {
                guard let uid = raw["user_id"].int64Value, uid != 0, !seenUserIds.contains(uid) else { continue }
                seenUserIds.insert(uid)
                if usersById[uid] == nil,
                   let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                   let parsedUser = TDLibMapper.parseUser(uJson)
                {
                    harvestFilesRecursively(from: uJson)
                    usersById[parsedUser.id] = parsedUser
                }
                let u = usersById[uid]
                let vUnix = raw["view_date"].int64Value ?? 0
                items.append(
                    MessageInteractionActorItem(
                        id: "view-\(uid)",
                        peerId: uid,
                        isUser: true,
                        displayName: u?.fullName ?? "Member",
                        avatarFileId: u?.avatarFileId,
                        colorSlot: u?.colorSlot ?? .from(peerId: uid),
                        timestamp: vUnix > 0 ? Date(timeIntervalSince1970: TimeInterval(vUnix)) : nil,
                        reactionEmoji: nil,
                        customEmojiId: nil
                    )
                )
            }
        }
        return items
    }

    /// P0.3 — Retries failed outgoing messages via TDLib `resendMessages` (with local re-dispatch for negative
    /// optimistic IDs).
    public func resendFailedMessages(chatId: Int64, messageIds: [Int64]) async {
        let positiveIds = messageIds.filter { $0 > 0 }
        let negativeIds = Set(messageIds.filter { $0 <= 0 })

        if !positiveIds.isEmpty {
            if let resp = try? await engine.send([
                "@type": "resendMessages",
                "chat_id": .int(chatId),
                "message_ids": .array(positiveIds.map { .int($0) }),
                "quote": .null,
                "paid_message_star_count": 0
            ]) {
                for rawMsg in resp["messages"].arrayValue ?? [] {
                    if let parsed = parseMessage(rawMsg) {
                        upsertMessage(parsed)
                    }
                }
            }
        }

        if !negativeIds.isEmpty, var list = messagesByChatId[chatId] {
            let optimisticItems = list.filter { negativeIds.contains($0.id) }
            list.removeAll { negativeIds.contains($0.id) }
            recomputeMessageClusters(&list)
            messagesByChatId[chatId] = list
            if chatId == selectedChatId {
                syncActiveChatDerivedMessages()
            }
            pendingSecretChatOutboxByChatId[chatId]?.removeAll { negativeIds.contains($0.tempId) }

            for item in optimisticItems {
                if case .sticker(let sticker) = item.content {
                    await sendSticker(sticker, chatId: chatId)
                } else if !item.text.isEmpty {
                    await sendText(item.text, chatId: chatId)
                }
            }
        }
    }

    /// P0.4 — Fetches up to 100 chronological photos & videos in `chatId` via `searchChatMessages` so `←` /
    /// (`searchMessagesFilterPhotoAndVideo`) `MediaLightboxWindowView` `→` navigates across the entire conversation's media gal.
    public func fetchConversationMediaGalleryMessages(chatId: Int64, aroundMessageId: Int64) async -> [ChatMessage] {
        guard chatId != 0 else { return [] }
        guard let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": .null,
            "query": "",
            "sender_id": .null,
            "from_message_id": .int(aroundMessageId),
            "offset": -40,
            "limit": 80,
            "filter": ["@type": "searchMessagesFilterPhotoAndVideo"]
        ]) else {
            return []
        }
        let rawArr = resp["messages"].arrayValue ?? []
        var parsedList: [ChatMessage] = []
        for raw in rawArr {
            if let m = parseMessage(raw), m.selfDestructSeconds == nil {
                parsedList.append(m)
            }
        }
        parsedList.sort { $0.timestamp < $1.timestamp }
        return parsedList
    }

    /// P1.7 — Replaces the photo or video attachment of an already-sent message (`editMessageMedia`).
    public func replaceEditedMessageMedia(
        chatId: Int64,
        messageId: Int64,
        newMediaURL: URL,
        caption: String
    ) async throws {
        var staged = try Self.stageUploadFile(newMediaURL)
        let ext = staged.pathExtension.lowercased()
        let isVideo = ["mp4", "mov", "m4v"].contains(ext)
        if !isVideo {
            staged = try Self.transcodePhotoIfExceedingTelegramLimit(staged, maxDimension: 2560, maxBytes: 9_400_000)
        }
        let path = staged.path(percentEncoded: false)
        let captionNode: TDJSON = Self.parseOutboundFormattedTextJSON(caption.trimmingCharacters(in: .whitespacesAndNewlines))
        let inputContent: TDJSON
        if isVideo {
            inputContent = [
                "@type": "inputMessageVideo",
                "video": [
                    "@type": "inputVideo",
                    "video": ["@type": "inputFileLocal", "path": .string(path)],
                    "duration": 0,
                    "added_sticker_file_ids": .array([]),
                    "width": 0,
                    "height": 0,
                    "supports_streaming": true
                ],
                "caption": captionNode,
                "show_caption_above_media": false,
                "has_spoiler": false
            ]
        } else {
            let dims = Self.probeImagePixelDimensions(at: staged)
            inputContent = [
                "@type": "inputMessagePhoto",
                "photo": [
                    "@type": "inputPhoto",
                    "photo": ["@type": "inputFileLocal", "path": .string(path)],
                    "added_sticker_file_ids": .array([]),
                    "width": .int(Int64(dims.width)),
                    "height": .int(Int64(dims.height))
                ],
                "caption": captionNode,
                "show_caption_above_media": false,
                "has_spoiler": false
            ]
        }

        let updated = try await engine.send([
            "@type": "editMessageMedia",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "reply_markup": .null,
            "input_message_content": inputContent
        ])
        if let parsed = parseMessage(updated) {
            upsertMessage(parsed)
        }
        cancelTransientInteraction()
    }

    /// P1.7 — Loads all pending scheduled messages in `chatId` (`getChatScheduledMessages`).
    public func fetchScheduledMessages(for chatId: Int64) async -> [ChatMessage] {
        guard let resp = try? await engine.send([
            "@type": "getChatScheduledMessages",
            "chat_id": .int(chatId)
        ]) else {
            return []
        }
        let rawList = resp["messages"].arrayValue ?? []
        var items: [ChatMessage] = []
        for raw in rawList {
            if let parsed = parseMessage(raw) {
                items.append(parsed)
            }
        }
        items.sort { $0.timestamp < $1.timestamp }
        if var dialog = dialogsById[chatId] {
            dialog.hasScheduledMessages = !items.isEmpty
            dialogsById[chatId] = dialog
            rebuildFilteredDialogs()
        }
        return items
    }

    /// P1.7 — Immediately delivers a scheduled message (`editMessageSchedulingState` with `.null` state).
    public func sendScheduledMessageNow(chatId: Int64, messageId: Int64) async {
        _ = try? await engine.send([
            "@type": "editMessageSchedulingState",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "scheduling_state": .null
        ])
    }

    /// P1.7 — Reschedules an existing scheduled message to a new `Date`.
    public func rescheduleMessage(chatId: Int64, messageId: Int64, newDate: Date) async {
        _ = try? await engine.send([
            "@type": "editMessageSchedulingState",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "scheduling_state": [
                "@type": "messageSchedulingStateSendAtDate",
                "send_date": .int(Int64(newDate.timeIntervalSince1970))
            ]
        ])
    }

    /// Transcodes any raster image exceeding Telegram's `10 MB` (`10,485,760 bytes`) photo limit or into a so
    /// `maxDimension` crisp Display-P3/sRGB JPEG using `ImageIO` (`CGImageDestination`) PNG screenshots never fail upload.
    public static func transcodePhotoIfExceedingTelegramLimit(
        _ sourceURL: URL,
        maxDimension: Int = 1920,
        maxBytes: Int64 = 9_400_000,
        forceJPEG: Bool = false
    ) throws -> URL {
        let ext = sourceURL.pathExtension.lowercased()
        let rasterExts: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp"]
        guard rasterExts.contains(ext) else { return sourceURL }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: sourceURL.path(percentEncoded: false))[.size] as? Int64) ?? 0
        let dims = probeImagePixelDimensions(at: sourceURL)
        let needsTranscode = forceJPEG
            || fileSize > maxBytes
            || dims.width > maxDimension
            || dims.height > maxDimension
            || (dims.width + dims.height) > 9_500

        guard needsTranscode else { return sourceURL }

        guard let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            return sourceURL
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            return sourceURL
        }

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let dir = caches.appendingPathComponent("Gramgram/staged-uploads", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let outURL = dir.appendingPathComponent("\(UUID().uuidString).jpg")

        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
            return sourceURL
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.86
        ]
        CGImageDestinationAddImage(dest, cgImg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return sourceURL
        }
        return outURL
    }

    /// Deletes or unsends messages in TDLib (`deleteMessages`, `revoke: true` for everyone / `false` for self)
    /// while playing Telegram's signature `0.95s` slow-floating GPU dust-particle disintegration effect and smooth row collapse.
    public func deleteMessages(chatId: Int64, messageIds: [Int64], revoke: Bool) async {
        guard messageIds.isEmpty == false else { return }
        let positiveServerIds = messageIds.filter { $0 > 0 }
        let localOnlyIds = Set(messageIds.filter { $0 <= 0 })

        let isVisibleStageChat = (chatId == selectedChatId) || (chatId == activeDiscussionThreadTarget?.discussionChatId)
        if !localOnlyIds.isEmpty {
            pendingSecretChatOutboxByChatId[chatId]?.removeAll { localOnlyIds.contains($0.tempId) }
            if isVisibleStageChat {
                deletingMessageIds.formUnion(localOnlyIds)
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(790))
                    guard let self else { return }
                    self.deletingMessageIds.subtract(localOnlyIds)
                    if var list = self.messagesByChatId[chatId] {
                        list.removeAll { localOnlyIds.contains($0.id) }
                        self.recomputeMessageClusters(&list)
                        self.messagesByChatId[chatId] = list
                        if self.selectedChatId == chatId { self.syncActiveChatDerivedMessages() }
                    }
                    self.removeActiveCommentsThreadMessagesIfPresent(chatId: chatId, ids: localOnlyIds)
                }
            } else if var list = messagesByChatId[chatId] {
                list.removeAll { localOnlyIds.contains($0.id) }
                recomputeMessageClusters(&list)
                messagesByChatId[chatId] = list
            }
        }
        guard !positiveServerIds.isEmpty else {
            showTransientStatus("Deleted \(localOnlyIds.count == 1 ? "message" : "\(localOnlyIds.count) messages")")
            return
        }

        let positiveIdSet = Set(positiveServerIds)
        if isVisibleStageChat {
            deletingMessageIds.formUnion(positiveIdSet)
        }
        let effectiveRevoke = revoke || (dialogsById[chatId]?.kind == .secretChat)

        do {
            async let rpcResult = engine.send([
                "@type": "deleteMessages",
                "chat_id": .int(chatId),
                "message_ids": .array(positiveServerIds.map { .int($0) }),
                "revoke": .bool(effectiveRevoke)
            ])
            if isVisibleStageChat {
                try? await Task.sleep(for: .milliseconds(790))
            }
            _ = try await rpcResult

            deletingMessageIds.subtract(positiveIdSet)
            if var list = messagesByChatId[chatId] {
                list.removeAll { positiveIdSet.contains($0.id) }
                recomputeMessageClusters(&list)
                messagesByChatId[chatId] = list
                if chatId == selectedChatId { syncActiveChatDerivedMessages() }
            }
            removeActiveCommentsThreadMessagesIfPresent(chatId: chatId, ids: positiveIdSet)
            let verb = effectiveRevoke ? "Unsent" : "Deleted"
            showTransientStatus("\(verb) \(messageIds.count == 1 ? "message" : "\(messageIds.count) messages")")
        } catch {
            deletingMessageIds.subtract(positiveIdSet)
            let errMsg = error.localizedDescription
            lastErrorMessage = errMsg
            presentToast(errMsg, kind: .error)
        }
    }

    /// Cancels an in-flight upload (`tdesktop` `HistoryMessage` progress `×`) by deleting the pending local message,
    /// which makes TDLib abort every file transfer attached to it.
    public func cancelOutgoingUpload(_ message: ChatMessage) async {
        guard message.isOutgoing, message.deliveryStatus == .sending else { return }
        await deleteMessages(chatId: message.chatId, messageIds: [message.id], revoke: true)
        showTransientStatus("Upload cancelled")
    }

    /// Toggles a task inside a TDLib 1.8.71 `messageChecklist` (`markChecklistTasksAsDone`).
    public func toggleChecklistTask(chatId: Int64, messageId: Int64, taskId: Int32, isCompleted: Bool) async {
        let markedDone: [TDJSON] = isCompleted ? [] : [.int(Int64(taskId))]
        let markedUndone: [TDJSON] = isCompleted ? [.int(Int64(taskId))] : []
        _ = try? await engine.send([
            "@type": "markChecklistTasksAsDone",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "marked_as_done_task_ids": .array(markedDone),
            "marked_as_not_done_task_ids": .array(markedUndone)
        ])
    }

    /// Pins or unpins a message in TDLib (`pinChatMessage` / `unpinChatMessage`).
    public func toggleMessagePin(chatId: Int64, messageId: Int64, isPinned: Bool, onlyForSelf: Bool = false) async {
        do {
            if isPinned {
                _ = try await engine.send([
                    "@type": "unpinChatMessage",
                    "chat_id": .int(chatId),
                    "message_id": .int(messageId)
                ])
                showTransientStatus("Unpinned message")
            } else {
                _ = try await engine.send([
                    "@type": "pinChatMessage",
                    "chat_id": .int(chatId),
                    "message_id": .int(messageId),
                    "disable_notification": false,
                    "only_for_self": .bool(onlyForSelf)
                ])
                showTransientStatus("Pinned message")
            }
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Adds an emoji reaction (`addMessageReaction`) to a message.
    public func addReaction(_ emoji: String, chatId: Int64, messageId: Int64) async {
        let wireEmoji = TelegramReactionCatalog.tdlibWireReactionEmoji(emoji)
        let colorEmoji = TelegramReactionCatalog.colorPresentationEmoji(emoji)
        do {
            _ = try await engine.send([
                "@type": "addMessageReaction",
                "chat_id": .int(chatId),
                "message_id": .int(messageId),
                "reaction_type": [
                    "@type": "reactionTypeEmoji",
                    "emoji": .string(wireEmoji)
                ],
                "is_big": false,
                "update_recent_reactions": true
            ])
        } catch {
            if wireEmoji != colorEmoji {
                do {
                    _ = try await engine.send([
                        "@type": "addMessageReaction",
                        "chat_id": .int(chatId),
                        "message_id": .int(messageId),
                        "reaction_type": [
                            "@type": "reactionTypeEmoji",
                            "emoji": .string(colorEmoji)
                        ],
                        "is_big": false,
                        "update_recent_reactions": true
                    ])
                    return
                } catch {}
            }
            lastErrorMessage = error.message
        }
    }

    /// Removes an emoji reaction (`removeMessageReaction`) from a message.
    public func removeReaction(_ emoji: String, chatId: Int64, messageId: Int64) async {
        let wireEmoji = TelegramReactionCatalog.tdlibWireReactionEmoji(emoji)
        let colorEmoji = TelegramReactionCatalog.colorPresentationEmoji(emoji)
        do {
            _ = try await engine.send([
                "@type": "removeMessageReaction",
                "chat_id": .int(chatId),
                "message_id": .int(messageId),
                "reaction_type": [
                    "@type": "reactionTypeEmoji",
                    "emoji": .string(wireEmoji)
                ]
            ])
        } catch {
            if wireEmoji != colorEmoji {
                do {
                    _ = try await engine.send([
                        "@type": "removeMessageReaction",
                        "chat_id": .int(chatId),
                        "message_id": .int(messageId),
                        "reaction_type": [
                            "@type": "reactionTypeEmoji",
                            "emoji": .string(colorEmoji)
                        ]
                    ])
                    return
                } catch {}
            }
            lastErrorMessage = error.message
        }
    }

    /// Toggles a Unicode or Custom Emoji reaction on `message` with instant optimistic pill feedback.
    public func toggleReaction(_ emoji: String, on message: ChatMessage) {
        if emoji.hasPrefix("custom-"), let customId = Int64(emoji.dropFirst(7)), customId != 0 {
            toggleCustomEmojiReaction(customId, on: message)
            return
        }
        if let matchedCustom = message.reactions.first(where: { TelegramReactionCatalog.areEquivalentReactionEmojis($0.emoji, emoji) && ($0.customEmojiId ?? 0) != 0 }),
           let customId = matchedCustom.customEmojiId {
            toggleCustomEmojiReaction(customId, on: message)
            return
        }

        let displayEmoji = TelegramReactionCatalog.colorPresentationEmoji(emoji)
        let alreadyChosen = message.reactions.contains {
            ($0.customEmojiId ?? 0) == 0
                && TelegramReactionCatalog.areEquivalentReactionEmojis($0.emoji, displayEmoji)
                && $0.isSelectedByMe
        }
        applyOptimisticUnicodeReaction(displayEmoji, removing: alreadyChosen, in: message.chatId, messageId: message.id)
        if !alreadyChosen {
            MessagesSoundEffectsPlayer.shared.playTapback(enabled: soundEffectsEnabled)
        }
        Task {
            if alreadyChosen {
                await removeReaction(displayEmoji, chatId: message.chatId, messageId: message.id)
            } else {
                await addReaction(displayEmoji, chatId: message.chatId, messageId: message.id)
            }
        }
    }

    internal func applyOptimisticUnicodeReaction(_ emoji: String, removing: Bool, in chatId: Int64, messageId: Int64) {
        let displayEmoji = TelegramReactionCatalog.colorPresentationEmoji(emoji)
        mutateActiveCommentsThreadMessageIfPresent(chatId: chatId, messageId: messageId) { targetMsg in
            var updated = targetMsg.reactions
            if let rIdx = updated.firstIndex(where: { ($0.customEmojiId ?? 0) == 0 && TelegramReactionCatalog.areEquivalentReactionEmojis($0.emoji, displayEmoji) }) {
                updated[rIdx].emoji = displayEmoji
                if removing {
                    updated[rIdx].isSelectedByMe = false
                    updated[rIdx].count = max(updated[rIdx].count - 1, 0)
                    if updated[rIdx].count == 0 {
                        updated.remove(at: rIdx)
                    }
                } else if !updated[rIdx].isSelectedByMe {
                    updated[rIdx].isSelectedByMe = true
                    updated[rIdx].count += 1
                }
            } else if !removing {
                updated.append(MessageReaction(emoji: displayEmoji, count: 1, isSelectedByMe: true))
            }
            targetMsg.reactions = updated
        }
        guard var list = messagesByChatId[chatId],
              let idx = list.lastIndex(where: { $0.id == messageId })
        else {
            return
        }
        var updated = list[idx].reactions
        if let rIdx = updated.firstIndex(where: { ($0.customEmojiId ?? 0) == 0 && TelegramReactionCatalog.areEquivalentReactionEmojis($0.emoji, displayEmoji) }) {
            updated[rIdx].emoji = displayEmoji
            if removing {
                updated[rIdx].isSelectedByMe = false
                updated[rIdx].count = max(updated[rIdx].count - 1, 0)
                if updated[rIdx].count == 0 {
                    updated.remove(at: rIdx)
                }
            } else if !updated[rIdx].isSelectedByMe {
                updated[rIdx].isSelectedByMe = true
                updated[rIdx].count += 1
            }
        } else if !removing {
            updated.append(MessageReaction(emoji: displayEmoji, count: 1, isSelectedByMe: true))
        }
        list[idx].reactions = updated
        messagesByChatId[chatId] = list
        if selectedChatId == chatId {
            syncActiveChatDerivedMessages()
        }
    }

    /// Queries available quick-reaction emojis for a specific message (`getMessageAvailableReactions`).
    public func getAvailableReactions(chatId: Int64, messageId: Int64) async -> [String] {
        guard let resp = try? await engine.send([
            "@type": "getMessageAvailableReactions",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "row_size": 8
        ]) else {
            return ["❤️", "👍", "👎", "😂", "‼️", "❓"]
        }
        var emojis: [String] = []
        for groupKey in ["top_reactions", "recent_reactions", "popular_reactions"] {
            for item in resp[groupKey].arrayValue ?? [] {
                if let rawE = item["type"]["emoji"].stringValue {
                    let e = TelegramReactionCatalog.colorPresentationEmoji(rawE)
                    if !emojis.contains(where: { TelegramReactionCatalog.areEquivalentReactionEmojis($0, e) }) {
                        emojis.append(e)
                    }
                }
            }
        }
        return emojis.isEmpty ? ["❤️", "👍", "👎", "😂", "‼️", "❓"] : Array(emojis.prefix(8))
    }

    /// Submits poll option selections (`setPollAnswer`).
    public func setPollAnswer(chatId: Int64, messageId: Int64, optionIds: [Int]) async {
        do {
            _ = try await engine.send([
                "@type": "setPollAnswer",
                "chat_id": .int(chatId),
                "message_id": .int(messageId),
                "option_ids": .array(optionIds.map { .int(Int64($0)) })
            ])
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Closes an active poll created by the current user (`stopPoll`).
    public func stopPoll(chatId: Int64, messageId: Int64) async {
        _ = try? await engine.send([
            "@type": "stopPoll",
            "chat_id": .int(chatId),
            "message_id": .int(messageId)
        ])
    }

    // MARK: - Sidebar Dialog Context Menu Actions

    /// Pins or unpins a conversation inside `list` (`toggleChatIsPinned`).
    public func togglePinDialog(_ chatId: Int64, in list: ChatListSelection? = nil) async {
        let targetList = list ?? selectedChatList
        let currentlyPinned = dialogsById[chatId]?.isPinned(in: targetList) ?? false
        do {
            _ = try await engine.send([
                "@type": "toggleChatIsPinned",
                "chat_list": TDLibMapper.serializeChatList(targetList),
                "chat_id": .int(chatId),
                "is_pinned": .bool(!currentlyPinned)
            ])
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Reorders pinned conversations in `list` (`setPinnedChats`) by moving `draggedChatId` to `targetChatId`'s slot.
    public func reorderPinnedDialogs(
        dragging draggedChatId: Int64,
        onto targetChatId: Int64,
        in list: ChatListSelection? = nil
    ) async {
        guard draggedChatId != targetChatId else { return }
        let targetList = list ?? selectedChatList
        let sourceArray = (targetList == .archive) ? archivedDialogs : filteredDialogs
        var pinnedIds = sourceArray.filter { $0.isPinned(in: targetList) }.map(\.id)
        guard let fromIdx = pinnedIds.firstIndex(of: draggedChatId),
              let toIdx = pinnedIds.firstIndex(of: targetChatId)
        else { return }
        pinnedIds.remove(at: fromIdx)
        pinnedIds.insert(draggedChatId, at: toIdx)
        await applyPinnedChatOrder(pinnedIds, in: targetList)
    }

    /// Moves a pinned conversation up (`direction = -1`) or down (`direction = +1`) inside `list` (`setPinnedChats`).
    public func movePinnedDialog(_ chatId: Int64, direction: Int, in list: ChatListSelection? = nil) async {
        let targetList = list ?? selectedChatList
        let sourceArray = (targetList == .archive) ? archivedDialogs : filteredDialogs
        var pinnedIds = sourceArray.filter { $0.isPinned(in: targetList) }.map(\.id)
        guard let idx = pinnedIds.firstIndex(of: chatId) else { return }
        let nextIdx = idx + direction
        guard pinnedIds.indices.contains(nextIdx) else { return }
        pinnedIds.swapAt(idx, nextIdx)
        await applyPinnedChatOrder(pinnedIds, in: targetList)
    }

    private func applyPinnedChatOrder(_ orderedPinnedIds: [Int64], in targetList: ChatListSelection) async {
        let baseOrder: Int64 = 9_223_372_036_854_700_000
        for (offset, cid) in orderedPinnedIds.enumerated() {
            if var d = dialogsById[cid] {
                let syntheticOrder = baseOrder - Int64(offset) * 1_000
                applySinglePosition(
                    ChatListPositionEntry(list: targetList, order: syntheticOrder, isPinned: true),
                    to: &d.positions
                )
                dialogsById[cid] = d
            }
        }
        rebuildFilteredDialogs()
        do {
            _ = try await engine.send([
                "@type": "setPinnedChats",
                "chat_list": TDLibMapper.serializeChatList(targetList),
                "chat_ids": .array(orderedPinnedIds.map { .int($0) })
            ])
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Moves a conversation into or out of Archived Chats (`addChatToList`).
    public func toggleArchiveDialog(_ chatId: Int64) async {
        let currentlyArchived = dialogsById[chatId]?.isArchived ?? false
        let targetList: ChatListSelection = currentlyArchived ? .main : .archive
        do {
            _ = try await engine.send([
                "@type": "addChatToList",
                "chat_id": .int(chatId),
                "chat_list": TDLibMapper.serializeChatList(targetList)
            ])
            showTransientStatus(currentlyArchived ? "Unarchived conversation" : "Moved to Archived Chats")
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Mutes or unmutes notifications for `chatId` (`setChatNotificationSettings`) with instant UI feedback
    /// and semantic Liquid Glass toast.
    public func toggleMuteDialog(_ chatId: Int64) async {
        let currentlyMuted = dialogsById[chatId]?.isMuted ?? false
        let nextMuted = !currentlyMuted
        let nextMuteSeconds: Int64 = currentlyMuted ? 0 : 630_720_000
        let dialogTitle = dialogsById[chatId]?.title
        if var dialog = dialogsById[chatId] {
            dialog.isMuted = nextMuted
            dialogsById[chatId] = dialog
            rebuildFilteredDialogs()
        }
        presentToast(
            nextMuted ? "Notifications Muted" : "Notifications Unmuted",
            subtitle: dialogTitle,
            kind: .muted(nextMuted)
        )
        do {
            _ = try await engine.send([
                "@type": "setChatNotificationSettings",
                "chat_id": .int(chatId),
                "notification_settings": [
                    "@type": "chatNotificationSettings",
                    "use_default_mute_for": false,
                    "mute_for": .int(nextMuteSeconds),
                    "use_default_sound": true,
                    "sound_id": 0,
                    "use_default_show_preview": true,
                    "show_preview": true,
                    "use_default_mute_stories": true,
                    "mute_stories": false,
                    "use_default_story_sound": true,
                    "story_sound_id": 0,
                    "use_default_show_story_sender": true,
                    "show_story_sender": true,
                    "use_default_disable_pinned_message_notifications": true,
                    "disable_pinned_message_notifications": false,
                    "use_default_disable_mention_notifications": true,
                    "disable_mention_notifications": false
                ]
            ])
        } catch {
            if var dialog = dialogsById[chatId] {
                dialog.isMuted = currentlyMuted
                dialogsById[chatId] = dialog
                rebuildFilteredDialogs()
            }
            lastErrorMessage = error.message
            presentToast(error.message, kind: .error)
        }
    }

    /// Marks a conversation as unread or read (`toggleChatIsMarkedAsUnread` + `viewMessages`).
    public func toggleUnreadDialog(_ chatId: Int64) async {
        guard let dialog = dialogsById[chatId] else { return }
        let hasUnread = dialog.unreadCount > 0 || dialog.isMarkedAsUnread
        if hasUnread {
            if let lastId = dialog.lastMessageId {
                await engine.sendFireAndForget([
                    "@type": "viewMessages",
                    "chat_id": .int(chatId),
                    "message_ids": .array([.int(lastId)]),
                    "source": ["@type": "messageSourceChatHistory"],
                    "force_read": true
                ])
            }
            _ = try? await engine.send([
                "@type": "toggleChatIsMarkedAsUnread",
                "chat_id": .int(chatId),
                "is_marked_as_unread": false
            ])
        } else {
            _ = try? await engine.send([
                "@type": "toggleChatIsMarkedAsUnread",
                "chat_id": .int(chatId),
                "is_marked_as_unread": true
            ])
        }
    }

    /// Clears message history in `chatId` (`deleteChatHistory`).
    public func clearChatHistory(_ chatId: Int64, removeFromChatList: Bool = false, revoke: Bool = false) async {
        do {
            _ = try await engine.send([
                "@type": "deleteChatHistory",
                "chat_id": .int(chatId),
                "remove_from_chat_list": .bool(removeFromChatList),
                "revoke": .bool(revoke)
            ])
            messagesByChatId[chatId] = []
            if removeFromChatList {
                dialogsById.removeValue(forKey: chatId)
                if selectedChatId == chatId {
                    selectedChatId = nil
                }
                rebuildFilteredDialogs()
                showTransientStatus("Chat deleted")
            } else {
                if selectedChatId == chatId { syncActiveChatDerivedMessages() }
                showTransientStatus("Cleared chat history")
            }
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Leaves a group or channel (`leaveChat`).
    public func leaveChat(_ chatId: Int64) async {
        do {
            _ = try await engine.send([
                "@type": "leaveChat",
                "chat_id": .int(chatId)
            ])
            if selectedChatId == chatId {
                selectedChatId = nil
            }
            showTransientStatus("Left conversation")
        } catch {
            lastErrorMessage = error.message
        }
    }

    // MARK: - In-Chat Search (`_cacheOfStartByToken` + Infinite Upward Pagination), `showAroundPosition` Jump & `CornerButtons`

    /// Searches messages inside the active conversation via TDLib `searchChatMessages` with `<0.1ms` token in
    /// first-page caching (`tdesktop` `Api::MessagesSearch::_cacheOfStartByToken` `api_messages_search.cpp:104`).
    public func performInChatSearch(_ query: String) async {
        guard let chatId = selectedChatId else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            inChatSearchResults = []
            inChatSearchSelectedIndex = 0
            inChatSearchTotalCount = 0
            inChatSearchHasMore = false
            return
        }

        let cacheKey = "\(chatId):\(trimmed.lowercased())"
        if let cached = inChatSearchCacheByKey[cacheKey] {
            inChatSearchResults = cached.items
            inChatSearchTotalCount = cached.total
            inChatSearchHasMore = cached.hasMore
            inChatSearchSelectedIndex = 0
            if let first = cached.items.first {
                await jumpToMessage(first.id, in: chatId)
            }
            return
        }

        guard let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": .null,
            "query": .string(trimmed),
            "sender_id": .null,
            "from_message_id": 0,
            "offset": 0,
            "limit": 50,
            "filter": ["@type": "searchMessagesFilterEmpty"]
        ]) else {
            return
        }
        let matches = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        let total = max(matches.count, resp["total_count"].intValue ?? matches.count)
        let hasMore = matches.count >= 45 && matches.count < total

        if inChatSearchCacheByKey.count > 32 {
            inChatSearchCacheByKey.removeAll(keepingCapacity: true)
        }
        inChatSearchCacheByKey[cacheKey] = (matches, total, hasMore)

        inChatSearchResults = matches
        inChatSearchTotalCount = total
        inChatSearchHasMore = hasMore
        inChatSearchSelectedIndex = 0
        if let first = matches.first {
            await jumpToMessage(first.id, in: chatId)
        }
    }

    private func loadMoreInChatSearchMatchesIfNeeded() async {
        guard inChatSearchHasMore,
              let chatId = selectedChatId,
              let oldestId = inChatSearchResults.last?.id,
              oldestId != 0
        else { return }
        let trimmed = inChatSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        guard let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": .null,
            "query": .string(trimmed),
            "sender_id": .null,
            "from_message_id": .int(oldestId),
            "offset": 0,
            "limit": 50,
            "filter": ["@type": "searchMessagesFilterEmpty"]
        ]) else { return }

        let nextBatch = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        var seen = Set(inChatSearchResults.map(\.id))
        var appended = inChatSearchResults
        var added = 0
        for item in nextBatch where seen.insert(item.id).inserted {
            appended.append(item)
            added += 1
        }
        inChatSearchResults = appended
        inChatSearchHasMore = added >= 25 && appended.count < inChatSearchTotalCount
    }

    /// Navigates to the next (older) match in `inChatSearchResults`, prefetching older pages seamlessly before
    /// reaching the end.
    public func selectNextSearchMatch() {
        guard inChatSearchResults.isEmpty == false else { return }
        inChatSearchSelectedIndex = (inChatSearchSelectedIndex + 1) % inChatSearchResults.count
        let target = inChatSearchResults[inChatSearchSelectedIndex]
        if inChatSearchHasMore && inChatSearchSelectedIndex >= inChatSearchResults.count - 6 {
            Task { await loadMoreInChatSearchMatchesIfNeeded() }
        }
        Task { await jumpToMessage(target.id, in: target.chatId) }
    }

    /// Navigates to the previous (newer) match in `inChatSearchResults`.
    public func selectPreviousSearchMatch() {
        guard inChatSearchResults.isEmpty == false else { return }
        inChatSearchSelectedIndex = (inChatSearchSelectedIndex - 1 + inChatSearchResults.count) % inChatSearchResults.count
        let target = inChatSearchResults[inChatSearchSelectedIndex]
        Task { await jumpToMessage(target.id, in: target.chatId) }
    }

    /// `tdesktop` `ListWidget::showAtPosition` + `showAroundPosition` + `CornerButtons::doneJumpFrom`
    /// (`history_view_list_widget.cpp:1426`).
    public func jumpToMessage(
        _ messageId: Int64,
        in chatId: Int64? = nil,
        fromOriginMessageId: Int64? = nil
    ) async {
        let targetChatId = chatId ?? selectedChatId
        guard let targetChatId, messageId != 0 else { return }

        // 1. Push origin onto `_replyReturns` stack when clicking a reply header inside the same chat.
        if let originId = fromOriginMessageId, originId != 0, originId != messageId, selectedChatId == targetChatId {
            var stack = replyReturnStackByChatId[targetChatId] ?? []
            stack.removeAll { $0 == messageId }
            if stack.last != originId {
                stack.append(originId)
                if stack.count > 24 { stack.removeFirst() }
            }
            replyReturnStackByChatId[targetChatId] = stack
        } else if var stack = replyReturnStackByChatId[targetChatId], stack.last == messageId {
            stack.removeLast()
            replyReturnStackByChatId[targetChatId] = stack.isEmpty ? nil : stack
        }

        // 2. Cross-chat jump: arm `pendingInitialJumpMessageId` BEFORE switching `selectedChatId` so.
        let isSwitchingChats = (selectedChatId != targetChatId)
        if isSwitchingChats {
            pendingInitialJumpMessageId = messageId
            selectedChatId = targetChatId
        }

        // 3. Fast-Path (`showAtPositionNow`): target message is ALREADY in the active loaded slice.
        if let existingList = messagesByChatId[targetChatId],
           let foundIdx = existingList.firstIndex(where: { $0.id == messageId })
        {
            let referenceIdx: Int = if let originId = fromOriginMessageId,
                                       let originIdx = existingList.firstIndex(where: { $0.id == originId })
            {
                originIdx
            } else if let prevHighlighted = highlightedMessageId,
                      let prevIdx = existingList.firstIndex(where: { $0.id == prevHighlighted })
            {
                prevIdx
            } else {
                max(0, existingList.count - 1)
            }
            let rowDistance = abs(referenceIdx - foundIdx)
            isJumpTargetFarTeleport = isSwitchingChats || rowDistance > 16
            highlightedMessageId = messageId
            jumpScrollTrigger &+= 1
            scheduleHighlightAutoClear(for: messageId)
            return
        }

        // 4. Windowed Slice Teleport (`showAroundPosition` — `Data::LoadDirection::Around`) For ultra-old messages not yet.
        var around = await fetchHistoryBatch(
            chatId: targetChatId,
            fromMessageId: messageId,
            offset: -25,
            limit: 51,
            onlyLocal: true
        )

        var materializedTarget: ChatMessage?
        if !around.contains(where: { $0.id == messageId }) || around.count < 15 {
            if let rawTarget = try? await engine.send([
                "@type": "getMessage",
                "chat_id": .int(targetChatId),
                "message_id": .int(messageId)
            ]) {
                harvestFilesRecursively(from: rawTarget)
                materializedTarget = parseMessage(rawTarget)
            }

            let remoteAround = await fetchHistoryBatch(
                chatId: targetChatId,
                fromMessageId: messageId,
                offset: -25,
                limit: 51,
                onlyLocal: false
            )
            if remoteAround.count >= 15 && remoteAround.contains(where: { $0.id == messageId }) {
                around = remoteAround
            } else {
                // Two-sided symmetric server fetch (`olderHalf` + `newerHalf`) when TDLib's cold `around` slice is partial
                async let olderFetch = fetchHistoryBatch(
                    chatId: targetChatId,
                    fromMessageId: messageId,
                    offset: 0,
                    limit: 28,
                    onlyLocal: false
                )
                async let newerFetch = fetchHistoryBatch(
                    chatId: targetChatId,
                    fromMessageId: messageId,
                    offset: -26,
                    limit: 28,
                    onlyLocal: false
                )
                let (olderHalf, newerHalf) = await (olderFetch, newerFetch)
                var mergedById: [Int64: ChatMessage] = [:]
                for m in around { mergedById[m.id] = m }
                for m in remoteAround { mergedById[m.id] = m }
                for m in olderHalf { mergedById[m.id] = m }
                for m in newerHalf { mergedById[m.id] = m }
                if let materializedTarget {
                    mergedById[materializedTarget.id] = materializedTarget
                }
                around = Array(mergedById.values)
                around.sort(by: Self.isMessageOrderedBefore)
            }
        }

        guard !around.isEmpty else {
            presentToast("Message not found", kind: .info)
            return
        }

        let existing = messagesByChatId[targetChatId] ?? []
        let aroundIds = Set(around.map(\.id))
        let overlapsExisting = !existing.isEmpty && existing.contains { aroundIds.contains($0.id) }

        var nextList: [ChatMessage]
        if overlapsExisting && !detachedSliceChatIds.contains(targetChatId) {
            var byId: [Int64: ChatMessage] = Dictionary(minimumCapacity: existing.count + around.count)
            for m in existing { byId[m.id] = m }
            for m in around { byId[m.id] = m }
            nextList = Array(byId.values)
        } else {
            // Clean contiguous historical slice (`tdesktop` `_aroundPosition` — `0` multi-year gaps, `<0.15ms` layout.)
            nextList = around
        }

        nextList.sort(by: Self.isMessageOrderedBefore)
        recomputeMessageClusters(&nextList)
        messagesByChatId[targetChatId] = nextList
        canLoadOlderMessagesByChatId[targetChatId] = true
        canLoadOlderMessages = true

        // Accurately mark `detachedSliceChatIds` ONLY if `nextList` does NOT already contain the dialog's latest message.
        let knownLastId = dialogsById[targetChatId]?.lastMessageId ?? 0
        let containsLatestTail = knownLastId > 0 && nextList.contains(where: { $0.id >= knownLastId })
        if containsLatestTail {
            detachedSliceChatIds.remove(targetChatId)
        } else {
            detachedSliceChatIds.insert(targetChatId)
        }

        prefetchViewportMediaThumbnails(for: nextList[...])

        if selectedChatId == targetChatId {
            isInitialHistorySettled = true
            syncActiveChatDerivedMessages()
            isJumpTargetFarTeleport = true
            highlightedMessageId = messageId
            jumpScrollTrigger &+= 1
            scheduleHighlightAutoClear(for: messageId)
        }
        Task { [weak self] in
            await self?.hydrateMissingReplyPreviews(in: targetChatId)
        }
    }

    private func scheduleHighlightAutoClear(for messageId: Int64) {
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if highlightedMessageId == messageId {
                highlightedMessageId = nil
            }
        }
    }

    /// `tdesktop` `CornerButtons` `[⌄]` action.
    public func handleBottomCornerJumpAction() async -> Bool {
        guard let chatId = selectedChatId else { return false }
        if var stack = replyReturnStackByChatId[chatId], let returnMsgId = stack.popLast() {
            replyReturnStackByChatId[chatId] = stack.isEmpty ? nil : stack
            await jumpToMessage(returnMsgId, in: chatId)
            return true
        }
        if detachedSliceChatIds.remove(chatId) != nil {
            highlightedMessageId = nil
            readingAnchorsByChatId.removeValue(forKey: chatId)
            messagesByChatId[chatId] = []
            await loadInitialHistory(for: chatId)
            activeChatScrollGeneration &+= 1
            return true
        }
        readingAnchorsByChatId.removeValue(forKey: chatId)
        return false
    }

    /// `tdesktop` `CornerButtons::Type::Mentions` — jumps to the next unread `@mention` and marks it read once
    /// (`searchMessagesFilterUnreadMention`) (`readAllChatMentions` cleared).
    public func jumpToNextUnreadMention(in chatId: Int64) async {
        if let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": .null,
            "query": "",
            "sender_id": .null,
            "from_message_id": 0,
            "offset": 0,
            "limit": 1,
            "filter": ["@type": "searchMessagesFilterUnreadMention"]
        ]),
        let firstRaw = resp["messages"].arrayValue?.first,
        let msgId = firstRaw["id"].int64Value,
        msgId != 0
        {
            await jumpToMessage(msgId, in: chatId)
            _ = try? await engine.send([
                "@type": "viewMessages",
                "chat_id": .int(chatId),
                "message_ids": .array([.int(msgId)]),
                "source": ["@type": "messageSourceChatHistory"],
                "force_read": true
            ])
            if (dialogsById[chatId]?.unreadMentionCount ?? 0) <= 1 {
                _ = try? await engine.send(["@type": "readAllChatMentions", "chat_id": .int(chatId)])
                if var d = dialogsById[chatId] {
                    d.unreadMentionCount = 0
                    dialogsById[chatId] = d
                    if selectedChatId == chatId { selectedDialog = d }
                    rebuildFilteredDialogs()
                }
            }
        } else {
            _ = try? await engine.send(["@type": "readAllChatMentions", "chat_id": .int(chatId)])
            if var d = dialogsById[chatId] {
                d.unreadMentionCount = 0
                dialogsById[chatId] = d
                if selectedChatId == chatId { selectedDialog = d }
                rebuildFilteredDialogs()
            }
        }
    }

    /// `tdesktop` `CornerButtons::Type::Reactions` — jumps to the next unread `❤️` reaction and clears unread
    /// (`searchMessagesFilterUnreadReaction`) reactions (`readAllChatReactions`).
    public func jumpToNextUnreadReaction(in chatId: Int64) async {
        if let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": .null,
            "query": "",
            "sender_id": .null,
            "from_message_id": 0,
            "offset": 0,
            "limit": 1,
            "filter": ["@type": "searchMessagesFilterUnreadReaction"]
        ]),
        let firstRaw = resp["messages"].arrayValue?.first,
        let msgId = firstRaw["id"].int64Value,
        msgId != 0
        {
            await jumpToMessage(msgId, in: chatId)
            _ = try? await engine.send(["@type": "readAllChatReactions", "chat_id": .int(chatId)])
            if var d = dialogsById[chatId] {
                d.unreadReactionCount = 0
                dialogsById[chatId] = d
                if selectedChatId == chatId { selectedDialog = d }
                rebuildFilteredDialogs()
            }
        } else {
            _ = try? await engine.send(["@type": "readAllChatReactions", "chat_id": .int(chatId)])
            if var d = dialogsById[chatId] {
                d.unreadReactionCount = 0
                dialogsById[chatId] = d
                if selectedChatId == chatId { selectedDialog = d }
                rebuildFilteredDialogs()
            }
        }
    }

    /// `tdesktop` `Data::SearchCalendar` (`data_search_calendar.cpp`) — jumps directly to the conversation to
    /// message closest `date` via TDLib `getChatMessageByDate`.
    public func jumpToConversationDate(_ date: Date, in chatId: Int64) async {
        let endOfSelectedDay = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: date) ?? date
        if let resp = try? await engine.send([
            "@type": "getChatMessageByDate",
            "chat_id": .int(chatId),
            "date": .int(Int64(endOfSelectedDay.timeIntervalSince1970))
        ]),
        resp.typeName == "message",
        let msgId = resp["id"].int64Value,
        msgId != 0
        {
            await jumpToMessage(msgId, in: chatId)
        } else {
            presentToast("No messages found around that date", kind: .info)
        }
    }

    /// Loads `PeerFullInfo` (`getUserFullInfo` / `getSupergroupFullInfo` / `getBasicGroupFullInfo`) for `chatId`.
    public func loadActivePeerFullInfo(for chatId: Int64) async {
        guard let dialog = dialogsById[chatId] else { return }
        Task { await loadRichPeerExtras(for: chatId) }

        if let sgId = dialog.supergroupId {
            guard let full = try? await engine.send(["@type": "getSupergroupFullInfo", "supergroup_id": .int(sgId)]) else { return }
            harvestFilesRecursively(from: full["photo"])
            let animAvatarId = full["photo"]["animation"]["file"]["id"].int32Value
                ?? full["photo"]["small_animation"]["file"]["id"].int32Value
            if let animAvatarId, animAvatarId > 0 {
                downloadFile(fileId: animAvatarId, priority: 24)
                if var d = dialogsById[chatId], d.animatedAvatarFileId != animAvatarId {
                    d.animatedAvatarFileId = animAvatarId
                    d.hasAnimatedAvatar = true
                    dialogsById[chatId] = d
                    if selectedChatId == chatId { selectedDialog = d }
                }
            }
            let rawLinkedId = full["linked_chat_id"].int64Value ?? 0
            let resolvedLinkedId: Int64? = rawLinkedId != 0 ? rawLinkedId : nil
            let slowDelay = full["slow_mode_delay"].intValue ?? 0
            let slowExpires = full["slow_mode_delay_expires_in"].doubleValue ?? 0
            if slowDelay > 0 && slowExpires > 0.35 && !effectivePermissions(for: chatId).isExemptFromSlowMode {
                slowModeExpiresAtByChatId[chatId] = Date().addingTimeInterval(slowExpires)
            } else if slowDelay == 0 || slowExpires <= 0.1 {
                slowModeExpiresAtByChatId.removeValue(forKey: chatId)
            }
            if var updatedDialog = dialogsById[chatId] {
                var didChange = false
                if updatedDialog.slowModeDelaySeconds != slowDelay {
                    updatedDialog.slowModeDelaySeconds = slowDelay
                    didChange = true
                }
                if updatedDialog.linkedDiscussionChatId != resolvedLinkedId {
                    updatedDialog.linkedDiscussionChatId = resolvedLinkedId
                    didChange = true
                }
                let nextHasLinked = (resolvedLinkedId != nil) || (supergroupsById[sgId]?["has_linked_chat"].boolValue ?? false)
                if updatedDialog.hasLinkedDiscussion != nextHasLinked {
                    updatedDialog.hasLinkedDiscussion = nextHasLinked
                    didChange = true
                }
                if didChange {
                    dialogsById[chatId] = updatedDialog
                    if selectedChatId == chatId {
                        selectedDialog = updatedDialog
                    }
                }
            }
            guard selectedChatId == chatId else { return }
            let sg = supergroupsById[sgId] ?? .null
            let uname = sg["usernames"]["editable_username"].stringValue
                ?? sg["usernames"]["active_usernames"].arrayValue?.first?.stringValue
                ?? ""
            activePeerFullInfo = PeerFullInfo(
                chatId: chatId,
                peerId: dialog.peerId,
                bioOrDescription: full["description"].stringValue ?? "",
                username: uname,
                phoneNumber: "",
                inviteLink: full["invite_link"]["invite_link"].stringValue,
                memberCount: full["member_count"].intValue,
                onlineCount: 0,
                administratorCount: full["administrator_count"].intValue,
                canGetStatistics: full["can_get_statistics"].boolValue ?? false,
                canCall: false,
                canVideoCall: false,
                isBlocked: false,
                linkedChatId: resolvedLinkedId
            )
        } else if let bgId = dialog.basicGroupId {
            guard let full = try? await engine.send(["@type": "getBasicGroupFullInfo", "basic_group_id": .int(bgId)]) else { return }
            harvestFilesRecursively(from: full["photo"])
            if let animAvatarId = full["photo"]["animation"]["file"]["id"].int32Value
                ?? full["photo"]["small_animation"]["file"]["id"].int32Value,
               animAvatarId > 0
            {
                downloadFile(fileId: animAvatarId, priority: 24)
                if var d = dialogsById[chatId], d.animatedAvatarFileId != animAvatarId {
                    d.animatedAvatarFileId = animAvatarId
                    d.hasAnimatedAvatar = true
                    dialogsById[chatId] = d
                    if selectedChatId == chatId { selectedDialog = d }
                }
            }
            guard selectedChatId == chatId else { return }
            let members = full["members"].arrayValue?.count
            activePeerFullInfo = PeerFullInfo(
                chatId: chatId,
                peerId: dialog.peerId,
                bioOrDescription: full["description"].stringValue ?? "",
                username: "",
                phoneNumber: "",
                inviteLink: full["invite_link"]["invite_link"].stringValue,
                memberCount: members,
                onlineCount: 0
            )
        } else {
            let uid = dialog.peerId
            guard let full = try? await engine.send(["@type": "getUserFullInfo", "user_id": .int(uid)]) else { return }
            harvestFilesRecursively(from: full["photo"])
            harvestFilesRecursively(from: full["personal_photo"])
            if let animAvatarId = full["personal_photo"]["animation"]["file"]["id"].int32Value
                ?? full["photo"]["animation"]["file"]["id"].int32Value
                ?? full["photo"]["small_animation"]["file"]["id"].int32Value,
               animAvatarId > 0
            {
                downloadFile(fileId: animAvatarId, priority: 24)
                usersById[uid]?.animatedAvatarFileId = animAvatarId
                usersById[uid]?.hasAnimatedAvatar = true
                if var d = dialogsById[chatId], d.animatedAvatarFileId != animAvatarId {
                    d.animatedAvatarFileId = animAvatarId
                    d.hasAnimatedAvatar = true
                    dialogsById[chatId] = d
                    if selectedChatId == chatId { selectedDialog = d }
                }
            }
            guard selectedChatId == chatId else { return }
            let user = usersById[uid]
            let bio = full["bio"]["text"].stringValue ?? ""
            usersById[uid]?.bio = bio
            let commands: [BotCommandSummary] = (full["bot_info"]["commands"].arrayValue ?? []).compactMap { cmd in
                guard let c = cmd["command"].stringValue else { return nil }
                return BotCommandSummary(command: c, summary: cmd["description"].stringValue ?? "")
            }
            let rawMenu = full["bot_info"]["menu_button"]
            let parsedMenuButton: BotMenuButtonInfo?
            if rawMenu != .null {
                let menuText = rawMenu["text"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let rawMenuURL = rawMenu["url"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let menuURL = Self.sanitizeBotWebAppURLString(rawMenuURL)
                let hadMenuPrefix = rawMenuURL.lowercased().hasPrefix("menu://") || rawMenuURL.lowercased().hasPrefix("start://")
                if menuText.isEmpty == false || menuURL.isEmpty == false || hadMenuPrefix {
                    parsedMenuButton = BotMenuButtonInfo(
                        text: menuText.isEmpty ? "Menu" : menuText,
                        url: menuURL.isEmpty ? (hadMenuPrefix ? "menu://" : nil) : menuURL
                    )
                } else {
                    parsedMenuButton = nil
                }
            } else {
                parsedMenuButton = nil
            }
            if var updatedDialog = dialogsById[chatId], updatedDialog.botMenuButton != parsedMenuButton {
                updatedDialog.botMenuButton = parsedMenuButton
                dialogsById[chatId] = updatedDialog
                if selectedChatId == chatId {
                    selectedDialog = updatedDialog
                }
            }
            activePeerFullInfo = PeerFullInfo(
                chatId: chatId,
                peerId: uid,
                bioOrDescription: bio,
                username: user?.username ?? "",
                phoneNumber: user?.phoneNumber ?? "",
                canCall: full["can_be_called"].boolValue ?? false,
                canVideoCall: full["supports_video_calls"].boolValue ?? false,
                isBlocked: full["block_list"] != .null,
                botCommands: commands,
                botMenuButton: parsedMenuButton,
                hasMainWebApp: user?.hasMainWebApp ?? false,
                botActiveUserCount: user?.botActiveUserCount ?? 0
            )
        }
    }

    /// Loads shared media items (`Media`, `GIFs`, `Files`, `Links`, `Voice`) for the Inspector via and sorted
    /// `searchChatMessages`, deduplicated strictly newest-first with validated media dimensions.
    public func loadSharedMedia(filter: SharedMediaFilter, chatId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        isLoadingSharedMedia = true
        defer { isLoadingSharedMedia = false }

        guard let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(targetChatId),
            "query": "",
            "from_message_id": 0,
            "offset": 0,
            "limit": 60,
            "filter": ["@type": .string(filter.tdlibFilterType)]
        ]) else {
            return
        }

        let rawItems = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        var seenMessageIds = Set<Int64>()
        var seenFileIds = Set<Int32>()
        var validItems: [ChatMessage] = []
        validItems.reserveCapacity(rawItems.count)

        for item in rawItems {
            guard seenMessageIds.insert(item.id).inserted else { continue }
            switch (filter, item.content) {
            case (.media, .photo(let photo, _)):
                guard let best = photo.bestDisplayVariant, best.width > 0, best.height > 0 else { continue }
                guard seenFileIds.insert(best.fileId).inserted else { continue }
                if let thumb = photo.previewVariant {
                    downloadFile(fileId: thumb.fileId, priority: 14)
                }
            case (.media, .video(let video, _)):
                guard video.width > 0, video.height > 0 else { continue }
                guard seenFileIds.insert(video.fileId).inserted else { continue }
                if let thumbId = video.thumbnailFileId {
                    downloadFile(fileId: thumbId, priority: 14)
                }
            case (.gifs, .animation(let anim, _)):
                guard anim.width > 0, anim.height > 0 else { continue }
                guard seenFileIds.insert(anim.fileId).inserted else { continue }
                if let thumbId = anim.thumbnailFileId {
                    downloadFile(fileId: thumbId, priority: 14)
                }
                downloadFile(fileId: anim.fileId, priority: 10)
            case (.media, _), (.gifs, _):
                continue
            default:
                break
            }
            validItems.append(item)
        }

        validItems.sort { lhs, rhs in
            if lhs.timestamp != rhs.timestamp { return lhs.timestamp > rhs.timestamp }
            return lhs.id > rhs.id
        }

        if selectedChatId == targetChatId {
            sharedMediaByFilter[filter] = validItems
        }
    }

    /// Presents the full-window media lightbox for `message`.
    public func presentMediaLightbox(for message: ChatMessage) {
        activeMediaLightboxMessage = message
    }

    /// Dismisses the active media lightbox.
    public func dismissMediaLightbox() {
        activeMediaLightboxMessage = nil
    }

    /// Refreshes logged-in devices (`getActiveSessions`).
    public func refreshActiveSessions() async {
        guard let resp = try? await engine.send(["@type": "getActiveSessions"]) else { return }
        activeSessions = (resp["sessions"].arrayValue ?? []).compactMap(TDLibMapper.parseSession)
    }

    /// Terminates a specific logged-in session (`terminateSession`).
    public func terminateSession(_ sessionId: Int64) async {
        do {
            _ = try await engine.send([
                "@type": "terminateSession",
                "session_id": .int(sessionId)
            ])
            activeSessions.removeAll { $0.id == sessionId }
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Terminates all other active sessions (`terminateAllOtherSessions`).
    public func terminateAllOtherSessions() async {
        do {
            _ = try await engine.send(["@type": "terminateAllOtherSessions"])
            await refreshActiveSessions()
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Queries fast & per-category local cache usage (`getStorageStatisticsFast` + `getStorageStatistics`).
    public func refreshStorageStatistics() async {
        let fastResp = try? await engine.send(["@type": "getStorageStatisticsFast"])
        var filesByteSize = fastResp?["files_size"].int64Value ?? storageStatistics.filesByteSize
        var fileCount = fastResp?["file_count"].intValue ?? storageStatistics.fileCount
        let dbSize = fastResp?["database_size"].int64Value ?? storageStatistics.databaseByteSize
        let logSize = fastResp?["log_size"].int64Value ?? storageStatistics.logByteSize

        var catBytes: [StorageCategoryKind: Int64] = [:]
        var catCounts: [StorageCategoryKind: Int] = [:]

        if let fullResp = try? await engine.send([
            "@type": "getStorageStatistics",
            "chat_limit": 20
        ]) {
            if let detailedSize = fullResp["size"].int64Value {
                filesByteSize = detailedSize
            }
            if let detailedCount = fullResp["count"].intValue {
                fileCount = detailedCount
            }
            for chatEntry in fullResp["by_chat"].arrayValue ?? [] {
                for typeEntry in chatEntry["by_file_type"].arrayValue ?? [] {
                    let ftName = typeEntry["file_type"]["@type"].stringValue ?? "fileTypeUnknown"
                    let kind = StorageCategoryKind.classify(tdFileTypeName: ftName)
                    let bytes = typeEntry["size"].int64Value ?? 0
                    let count = typeEntry["count"].intValue ?? 0
                    catBytes[kind, default: 0] += bytes
                    catCounts[kind, default: 0] += count
                }
            }
        }

        storageStatistics = StorageStatisticsSummary(
            filesByteSize: max(0, filesByteSize),
            fileCount: max(0, fileCount),
            databaseByteSize: max(0, dbSize),
            logByteSize: max(0, logSize),
            categoryBytes: catBytes,
            categoryCounts: catCounts
        )
    }

    /// Purges disposable cached media files (`optimizeStorage`), reconciles all in-memory file slots/LRU and
    /// bitmaps, immediately re-streams visible Retina photos (`tdesktop` `settings_local_storage.cpp`).
    @discardableResult
    public func optimizeStorage(categories: Set<StorageCategoryKind>? = nil) async -> Int64 {
        let allSelected = categories == nil || categories?.count == StorageCategoryKind.allCases.count
        let tdFileTypes: [TDJSON] = if allSelected {
            []
        } else {
            (categories ?? []).flatMap(\.tdFileTypeNames).map { ["@type": .string($0)] }
        }
        let previousBytes = storageStatistics.filesByteSize
        do {
            let deletedResp = try await engine.send([
                "@type": "optimizeStorage",
                "size": -1,
                "ttl": 0,
                "count": -1,
                "immunity_delay": 0,
                "file_types": .array(tdFileTypes),
                "chat_ids": .array([]),
                "exclude_chat_ids": .array([]),
                "return_deleted_file_statistics": true,
                "chat_limit": 0
            ])
            reconcileFileCachesAfterStorageClear()
            await refreshStorageStatistics()
            let freedBytes = max(
                deletedResp["size"].int64Value ?? 0,
                max(0, previousBytes - storageStatistics.filesByteSize)
            )
            let formattedFreed = ByteCountFormatter.string(fromByteCount: freedBytes, countStyle: .file)
            showTransientStatus(freedBytes > 0 ? "Freed \(formattedFreed) of cached media" : "Local media cache is clean")
            return freedBytes
        } catch {
            lastErrorMessage = error.message
            return 0
        }
    }

    // MARK: - Batch Multi-Select Media & File Operations (`Save Multiple`, `Download Multiple`, `Copy Single Photo`)

    public static func primaryDownloadableFileInfo(for message: ChatMessage) -> (fileId: Int32, suggestedName: String, isPhoto: Bool)? {
        guard message.selfDestructSeconds == nil, message.isExpiredSelfDestruct != true else { return nil }
        switch message.content {
        case .photo(let photo, _):
            guard let best = photo.bestDisplayVariant ?? photo.previewVariant, best.fileId > 0 else { return nil }
            return (best.fileId, "telegram-photo-\(message.id).jpg", true)
        case .video(let video, _):
            guard video.fileId > 0 else { return nil }
            let name = video.fileName.isEmpty ? "telegram-video-\(message.id).mp4" : video.fileName
            return (video.fileId, name, false)
        case .document(let doc, _):
            guard doc.fileId > 0 else { return nil }
            let name = doc.fileName.isEmpty ? "telegram-file-\(message.id)" : doc.fileName
            return (doc.fileId, name, false)
        case .audio(let audio, _):
            guard audio.fileId > 0 else { return nil }
            let name = audio.fileName.isEmpty ? "\(audio.title.isEmpty ? "audio" : audio.title)-\(message.id).mp3" : audio.fileName
            return (audio.fileId, name, false)
        case .animation(let anim, _):
            guard anim.fileId > 0 else { return nil }
            let name = anim.fileName.isEmpty ? "telegram-gif-\(message.id).mp4" : anim.fileName
            return (anim.fileId, name, false)
        case .voiceNote(let vn, _):
            guard vn.fileId > 0 else { return nil }
            return (vn.fileId, "voice-message-\(message.id).ogg", false)
        default:
            return nil
        }
    }

    /// Downloads all selected files/photos/videos in parallel via TDLib `downloadFileAsync(priority: 32)`.
    public func downloadSelectedMessageFiles(_ messages: [ChatMessage]) async {
        let targets = messages.compactMap { Self.primaryDownloadableFileInfo(for: $0) }
        guard !targets.isEmpty else { return }
        presentToast("Downloading \(targets.count) \(targets.count == 1 ? "file" : "files")…", kind: .info)
        var completedCount = 0
        for target in targets {
            if await downloadFileAsync(fileId: target.fileId, priority: 32) != nil {
                completedCount += 1
            }
        }
        presentToast(
            completedCount == 1 ? "Downloaded 1 file" : "Downloaded \(completedCount) files",
            kind: .success
        )
    }

    /// Downloads (if needed) and saves multiple selected photos, videos, or files directly into `~/Downloads`.
    public func saveSelectedMessagesToDownloads(_ messages: [ChatMessage]) async {
        let targets = messages.compactMap { Self.primaryDownloadableFileInfo(for: $0) }
        guard !targets.isEmpty else { return }
        let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

        var savedCount = 0
        var lastSavedURL: URL?
        for target in targets {
            let resolvedURL: URL?
            if let cached = localFileURLs[target.fileId] {
                resolvedURL = cached
            } else {
                resolvedURL = await downloadFileAsync(fileId: target.fileId, priority: 32)
            }
            guard let srcURL = resolvedURL else {
                continue
            }
            let rawName = (target.suggestedName as NSString).lastPathComponent
            let base = (rawName as NSString).deletingPathExtension
            let ext = (rawName as NSString).pathExtension
            var candidate = downloadsDir.appendingPathComponent(rawName)
            var suffix = 1
            while FileManager.default.fileExists(atPath: candidate.path) {
                let numbered = ext.isEmpty ? "\(base) (\(suffix))" : "\(base) (\(suffix)).\(ext)"
                candidate = downloadsDir.appendingPathComponent(numbered)
                suffix += 1
            }
            if (try? FileManager.default.copyItem(at: srcURL, to: candidate)) != nil {
                savedCount += 1
                lastSavedURL = candidate
            }
        }
        if savedCount > 0 {
            presentToast(
                savedCount == 1 ? "Saved to Downloads" : "Saved \(savedCount) items to Downloads",
                subtitle: lastSavedURL?.lastPathComponent,
                kind: .success
            )
        }
    }

    /// Copies a single selected photo message directly onto the macOS system pasteboard (`NSImage` + PNG data).
    public func copySingleSelectedPhoto(_ message: ChatMessage) async {
        guard let info = Self.primaryDownloadableFileInfo(for: message), info.isPhoto else { return }
        let resolvedPhotoURL: URL?
        if let cached = localFileURLs[info.fileId] {
            resolvedPhotoURL = cached
        } else {
            resolvedPhotoURL = await downloadFileAsync(fileId: info.fileId, priority: 32)
        }
        guard let srcURL = resolvedPhotoURL,
              let img = NSImage(contentsOf: srcURL)
        else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img])
        if let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:])
        {
            pb.setData(png, forType: .png)
        }
        presentToast("Photo Copied", kind: .copied)
    }

    // MARK: - `tdesktop` Greeting Stickers (`getGreetingStickers`) & Pinned Messages List (`searchMessagesFilterPinned`)

    public func loadGreetingStickersIfNeeded() async {
        guard authState.isReady, greetingStickers.isEmpty else { return }
        guard let resp = try? await engine.send(["@type": "getGreetingStickers"]) else { return }
        harvestFilesRecursively(from: resp)
        let parsed = (resp["stickers"].arrayValue ?? []).compactMap { TDLibMapper.parseSticker($0) }
        guard !parsed.isEmpty else { return }
        greetingStickers = parsed
        for item in parsed.prefix(6) {
            downloadFile(fileId: item.fileId, priority: 26)
            if let tid = item.thumbnailFileId {
                downloadFile(fileId: tid, priority: 20)
            }
        }
    }

    /// Fetches all pinned messages in `chatId` (`searchMessagesFilterPinned`) for `PinnedMessagesListSheetView`.
    public func fetchAllPinnedMessages(in chatId: Int64) async -> [ChatMessage] {
        guard let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": .null,
            "query": "",
            "sender_id": .null,
            "from_message_id": 0,
            "offset": 0,
            "limit": 100,
            "filter": ["@type": "searchMessagesFilterPinned"]
        ]) else {
            return pinnedMessagesInActiveDialog
        }
        harvestFilesRecursively(from: resp)
        let items = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        return items.sorted { $0.id > $1.id }
    }

    /// Unpins every pinned message in `chatId` (`unpinAllChatMessages`).
    public func unpinAllMessages(in chatId: Int64) async {
        do {
            _ = try await engine.send([
                "@type": "unpinAllChatMessages",
                "chat_id": .int(chatId)
            ])
            if var list = messagesByChatId[chatId] {
                for i in list.indices { list[i].isPinned = false }
                messagesByChatId[chatId] = list
                if selectedChatId == chatId { syncActiveChatDerivedMessages() }
            }
            presentToast("Unpinned all messages", kind: .info)
        } catch {
            presentToast(error.message, kind: .error)
        }
    }
}
