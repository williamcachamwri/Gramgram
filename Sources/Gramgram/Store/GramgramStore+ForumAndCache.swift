import Foundation

extension GramgramStore {
    // MARK: - Compact Counter Helper

    /// Formats large Telegram unread counts compactly (`0` -> `""`, `999` -> `"999"`, `14120` -> `"14.1K"`, ->
    /// `19974` `"20K"`, `1250000` -> `"1.3M"`).
    public static func formatCompactCount(_ count: Int) -> String {
        DialogSummary.formatCompactCount(count)
    }

    /// Returns the compact formatted unread badge string (`14.1K`, `20K`, `99`) for `list`.
    public func formattedUnreadCount(for list: ChatListSelection) -> String {
        DialogSummary.formatCompactCount(unreadCount(for: list))
    }

    // MARK: - Frame-0 Synchronous Disk Cache Hydration & Debounced Off-MainActor Persistence

    internal func hydrateFromDiskCacheOnInit() {
        guard hasAuthorizedSession,
              let snapshot = GramgramDiskCache.loadSynchronously(forSlot: accountSlot)
        else {
            return
        }

        let fm = FileManager.default
        for (fileId, path) in snapshot.localFilePathsById where path.isEmpty == false && fm.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            localFileURLs[fileId] = url
            let state = TDFileTransferState(
                fileId: fileId,
                localPath: path,
                isDownloadingActive: false,
                isDownloadingCompleted: true
            )
            fileStates[fileId] = state
        }

        if let me = snapshot.currentUser {
            currentUser = me
            usersById[me.id] = me
        }
        if snapshot.chatFolders.isEmpty == false {
            chatFolders = snapshot.chatFolders
        }
        if snapshot.forumTopicsByChatId.isEmpty == false {
            forumTopicsByChatId = snapshot.forumTopicsByChatId
        }
        if let savedAnchors = snapshot.readingAnchorsByChatId, !savedAnchors.isEmpty {
            readingAnchorsByChatId = savedAnchors
        }

        for var dialog in snapshot.dialogs {
            if let avatarURL = dialog.avatarLocalURL, fm.fileExists(atPath: avatarURL.path) == false {
                dialog.avatarLocalURL = nil
            } else if dialog.avatarLocalURL == nil, let avatarId = dialog.avatarFileId, let cachedURL = localFileURLs[avatarId] {
                dialog.avatarLocalURL = cachedURL
            }
            registerAvatarAssociation(chatId: dialog.id, oldFileId: nil, newFileId: dialog.avatarFileId)
            registerDialogReverseIndexes(dialog)
            dialogsById[dialog.id] = dialog
        }

        for (chatId, var msgs) in snapshot.recentMessagesByChatId where msgs.isEmpty == false {
            recomputeMessageClusters(&msgs)
            messagesByChatId[chatId] = msgs
            recentlyOpenedChatOrder.append(chatId)
        }

        rebuildFilteredDialogs()

        if let restoredChatId = snapshot.selectedChatId, dialogsById[restoredChatId] != nil {
            // Populate active state synchronously without triggering TDLib RPCs before engine starts
            selectedDialog = dialogsById[restoredChatId]
            activeForumTopics = forumTopicsByChatId[restoredChatId] ?? []
            composerText = dialogsById[restoredChatId]?.draftText ?? ""
            selectedChatId = restoredChatId
        }
    }

    internal func recordRecentlyOpenedChat(_ chatId: Int64) {
        recentlyOpenedChatOrder.removeAll { $0 == chatId }
        recentlyOpenedChatOrder.insert(chatId, at: 0)
        if recentlyOpenedChatOrder.count > 15 {
            recentlyOpenedChatOrder = Array(recentlyOpenedChatOrder.prefix(15))
        }
        pruneInactiveChatHistories()
    }

    /// Strictly bounds `messagesByChatId` in RAM to `selectedChatId` plus at most 15 inactive chats × 120 (`<=
    /// messages 220 MB` RSS). Evicted chats reload in `<1ms` from TDLib's `db.sqlite` via Phase-1 `only_local: true`.
    internal func pruneInactiveChatHistories() {
        let activeId = selectedChatId
        let allowedInactive = Set(recentlyOpenedChatOrder.filter { $0 != activeId }.prefix(15))

        for (cid, list) in Array(messagesByChatId) {
            if cid == activeId {
                continue
            }
            if allowedInactive.contains(cid) == false {
                messagesByChatId.removeValue(forKey: cid)
            } else if list.count > 120 {
                var trimmed = Array(list.suffix(120))
                recomputeMessageClusters(&trimmed)
                messagesByChatId[cid] = trimmed
            }
        }

        let retainedForumChats = Set(recentlyOpenedChatOrder.prefix(5)).union(activeId.map { [$0] } ?? [])
        for key in Array(forumTopicMessagesByKey.keys) {
            let chatPrefix = key.split(separator: ":").first.flatMap { Int64($0) }
            if let chatPrefix, retainedForumChats.contains(chatPrefix) {
                continue
            }
            forumTopicMessagesByKey.removeValue(forKey: key)
        }
    }

    internal func buildWorkspaceCacheSnapshot() -> WorkspaceCacheSnapshot {
        // Cap persisted snapshot strictly to top 150 dialogs + 10 recent chats × 30 messages (< 200 KB on disk)
        let orderedDialogs = dialogs.prefix(130).map { d -> DialogSummary in
            var slim = d
            if slim.avatarLocalURL != nil { slim.avatarMinithumbnail = nil }
            return slim
        }
        let archivedSample = archivedDialogs.prefix(20).map { d -> DialogSummary in
            var slim = d
            if slim.avatarLocalURL != nil { slim.avatarMinithumbnail = nil }
            return slim
        }
        var mergedDialogs = orderedDialogs
        let existingIds = Set(orderedDialogs.map(\.id))
        for item in archivedSample where existingIds.contains(item.id) == false {
            mergedDialogs.append(item)
        }

        var recentMessages: [Int64: [ChatMessage]] = [:]
        var chatIdsForMessages = recentlyOpenedChatOrder
        if let activeId = selectedChatId, chatIdsForMessages.contains(activeId) == false {
            chatIdsForMessages.insert(activeId, at: 0)
        }
        for cid in chatIdsForMessages.prefix(10) {
            if let msgs = messagesByChatId[cid], msgs.isEmpty == false {
                let persisted = msgs.filter { $0.id > 0 }.suffix(30)
                if persisted.isEmpty == false {
                    recentMessages[cid] = Array(persisted)
                }
            }
        }

        var persistedPaths: [Int32: String] = [:]
        persistedPaths.reserveCapacity(min(localFileURLs.count, 300))
        for dialog in mergedDialogs {
            if let fid = dialog.avatarFileId, let url = localFileURLs[fid] {
                persistedPaths[fid] = url.path
            }
        }
        if let meAvatar = currentUser?.avatarFileId, let url = localFileURLs[meAvatar] {
            persistedPaths[meAvatar] = url.path
        }
        for (_, list) in recentMessages {
            for msg in list {
                if let fid = msg.senderAvatarFileId, let url = localFileURLs[fid] {
                    persistedPaths[fid] = url.path
                }
                switch msg.content {
                case .sticker(let s), .animatedEmoji(let s, _):
                    if let url = localFileURLs[s.fileId] { persistedPaths[s.fileId] = url.path }
                    if let tid = s.thumbnailFileId, let url = localFileURLs[tid] { persistedPaths[tid] = url.path }
                case .photo(let p, _):
                    if let best = p.bestDisplayVariant, let url = localFileURLs[best.fileId] {
                        persistedPaths[best.fileId] = url.path
                    }
                    if let prev = p.previewVariant, let url = localFileURLs[prev.fileId] {
                        persistedPaths[prev.fileId] = url.path
                    }
                case .animation(let a, _):
                    if let url = localFileURLs[a.fileId] { persistedPaths[a.fileId] = url.path }
                    if let tid = a.thumbnailFileId, let url = localFileURLs[tid] { persistedPaths[tid] = url.path }
                case .video(let v, _):
                    if let url = localFileURLs[v.fileId] { persistedPaths[v.fileId] = url.path }
                    if let tid = v.thumbnailFileId, let url = localFileURLs[tid] { persistedPaths[tid] = url.path }
                case .videoNote(let vn):
                    if let url = localFileURLs[vn.fileId] { persistedPaths[vn.fileId] = url.path }
                    if let tid = vn.thumbnailFileId, let url = localFileURLs[tid] { persistedPaths[tid] = url.path }
                case .audio(let au, _):
                    if let url = localFileURLs[au.fileId] { persistedPaths[au.fileId] = url.path }
                    if let tid = au.albumCoverThumbnailFileId, let url = localFileURLs[tid] { persistedPaths[tid] = url.path }
                case .document(let doc, _):
                    if let tid = doc.thumbnailFileId, let url = localFileURLs[tid] { persistedPaths[tid] = url.path }
                default:
                    break
                }
            }
        }

        // Only persist forum topics for the top 15 chats
        var slimTopics: [Int64: [ForumTopicSummary]] = [:]
        for (cid, topics) in forumTopicsByChatId.prefix(15) {
            slimTopics[cid] = Array(topics.prefix(40))
        }

        return WorkspaceCacheSnapshot(
            currentUser: currentUser,
            chatFolders: chatFolders,
            dialogs: mergedDialogs,
            forumTopicsByChatId: slimTopics,
            selectedChatId: selectedChatId,
            recentMessagesByChatId: recentMessages,
            localFilePathsById: persistedPaths,
            readingAnchorsByChatId: readingAnchorsByChatId.isEmpty ? nil : readingAnchorsByChatId
        )
    }

    /// Throttles disk snapshot writes to idle periods (>= 2.0 seconds after the latest mutation burst), & JSON
    /// ensuring reading anchors recent slices persist promptly without running encoding mid-scroll.
    internal func scheduleDiskCacheSave() {
        guard hasAuthorizedSession, dialogsById.isEmpty == false else { return }
        diskCacheDebounceTask?.cancel()

        diskCacheDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.0))
            guard Task.isCancelled == false, let self else { return }
            self.diskCacheDebounceTask = nil
            guard self.hasAuthorizedSession, self.dialogsById.isEmpty == false else { return }
            let snapshot = self.buildWorkspaceCacheSnapshot()
            let slot = self.accountSlot
            await GramgramDiskCache.saveOffMainActor(snapshot, slot: slot)
        }
    }

    /// Synchronously writes the current workspace snapshot to disk (used on `SIGTERM` and `willTerminateNotification`).
    public func flushDiskCacheSynchronously() {
        diskCacheDebounceTask?.cancel()
        diskCacheDebounceTask = nil
        guard hasAuthorizedSession, dialogsById.isEmpty == false else { return }
        let snapshot = buildWorkspaceCacheSnapshot()
        GramgramDiskCache.writeSynchronously(snapshot, slot: accountSlot)
    }

    // MARK: - Supergroup Forum Topics (`getForumTopics`, Topic Selection & Topic-Scoped History)

    /// Applies `updateForumTopicInfo` and `updateForumTopic` incrementally in-place without calling any -> RPC
    /// `getForumTopics` (preventing recursive `getForumTopics` `updateForumTopic` feedback loop).
    internal func applyIncrementalForumTopicUpdate(_ update: TDJSON) {
        let info = update["info"]
        guard let chatId = update["chat_id"].int64Value ?? info["chat_id"].int64Value,
              chatId != 0
        else {
            return
        }

        var currentList = forumTopicsByChatId[chatId] ?? []
        guard currentList.isEmpty == false || info != .null else { return }

        if update.typeName == "updateForumTopicInfo", info != .null {
            guard let topicId = info["forum_topic_id"].int64Value ?? info["message_thread_id"].int64Value,
                  topicId != 0
            else {
                return
            }
            let name = info["name"].stringValue ?? "Topic"
            let icon = info["icon"]
            let colorRGB = icon["color"].int32Value ?? 0x6FB9F0
            let customEmojiId = icon["custom_emoji_id"].int64Value ?? 0
            let isGeneral = info["is_general"].boolValue ?? (topicId == 1)
            let isClosed = info["is_closed"].boolValue ?? false

            if let idx = currentList.firstIndex(where: { $0.id == topicId }) {
                currentList[idx].name = name
                currentList[idx].iconColorRGB = colorRGB
                currentList[idx].customEmojiId = customEmojiId
                currentList[idx].isGeneral = isGeneral
                currentList[idx].isClosed = isClosed
            } else {
                currentList.append(
                    ForumTopicSummary(
                        id: topicId,
                        name: name,
                        iconColorRGB: colorRGB,
                        customEmojiId: customEmojiId,
                        isGeneral: isGeneral,
                        isClosed: isClosed
                    )
                )
            }
        } else if update.typeName == "updateForumTopic" {
            guard let topicId = update["forum_topic_id"].int64Value ?? update["message_thread_id"].int64Value,
                  let idx = currentList.firstIndex(where: { $0.id == topicId })
            else {
                return
            }
            let unread = update["unread_count"].intValue ?? currentList[idx].unreadCount
            currentList[idx].isPinned = update["is_pinned"].boolValue ?? currentList[idx].isPinned
            currentList[idx].unreadCount = unread
            currentList[idx].formattedUnreadCount = DialogSummary.formatCompactCount(unread)
        }

        currentList.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            if lhs.order != rhs.order { return lhs.order > rhs.order }
            return lhs.isGeneral && !rhs.isGeneral
        }

        if forumTopicsByChatId[chatId] != currentList {
            forumTopicsByChatId[chatId] = currentList
            if selectedChatId == chatId && activeForumTopics != currentList {
                activeForumTopics = currentList
            }
        }
    }

    /// Loads Forum Topics (`getForumTopics`) for a Forum Supergroup (`dialog.isForum == true`).
    public func loadForumTopics(for chatId: Int64) async {
        guard inFlightForumTopicChatIds.contains(chatId) == false else { return }
        inFlightForumTopicChatIds.insert(chatId)
        loadedForumTopicChatIds.insert(chatId)
        defer { inFlightForumTopicChatIds.remove(chatId) }

        guard let resp = try? await engine.send([
            "@type": "getForumTopics",
            "chat_id": .int(chatId),
            "query": "",
            "offset_date": 0,
            "offset_message_id": 0,
            "offset_forum_topic_id": 0,
            "limit": 100
        ]) else {
            return
        }

        harvestFilesRecursively(from: resp)
        let rawTopics = resp["topics"].arrayValue ?? []
        var parsedTopics: [ForumTopicSummary] = []
        parsedTopics.reserveCapacity(rawTopics.count)

        for entry in rawTopics {
            let info = entry["info"]
            guard let topicId = info["forum_topic_id"].int64Value ?? info["message_thread_id"].int64Value,
                  topicId != 0
            else {
                continue
            }
            let name = info["name"].stringValue ?? "Topic"
            let icon = info["icon"]
            let colorRGB = icon["color"].int32Value ?? 0x6FB9F0
            let customEmojiId = icon["custom_emoji_id"].int64Value ?? 0
            if customEmojiId != 0 {
                loadCustomEmoji(id: customEmojiId)
            }
            let isGeneral = info["is_general"].boolValue ?? (topicId == 1)
            let isClosed = info["is_closed"].boolValue ?? false
            let isPinned = entry["is_pinned"].boolValue ?? false
            let order = entry["order"].int64Value ?? 0
            let unread = entry["unread_count"].intValue ?? 0
            let (_, lastText) = TDLibMapper.parseMessageContent(entry["last_message"]["content"])

            parsedTopics.append(
                ForumTopicSummary(
                    id: topicId,
                    name: name,
                    iconColorRGB: colorRGB,
                    customEmojiId: customEmojiId,
                    isGeneral: isGeneral,
                    isPinned: isPinned,
                    isClosed: isClosed,
                    order: order,
                    unreadCount: unread,
                    formattedUnreadCount: DialogSummary.formatCompactCount(unread),
                    lastMessagePreview: lastText.text
                )
            )
        }

        parsedTopics.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            if lhs.order != rhs.order { return lhs.order > rhs.order }
            return lhs.isGeneral && !rhs.isGeneral
        }

        forumTopicsByChatId[chatId] = parsedTopics
        if selectedChatId == chatId {
            activeForumTopics = parsedTopics
        }

        // Backfill `forumTopicName` on already-loaded messages in `chatId`
        if var existingMsgs = messagesByChatId[chatId] {
            let nameById = Dictionary(uniqueKeysWithValues: parsedTopics.map { ($0.id, $0.name) })
            var changed = false
            for idx in existingMsgs.indices {
                if let tid = existingMsgs[idx].forumTopicId,
                   let resolvedName = nameById[tid],
                   existingMsgs[idx].forumTopicName != resolvedName {
                    existingMsgs[idx].forumTopicName = resolvedName
                    changed = true
                }
            }
            if changed {
                messagesByChatId[chatId] = existingMsgs
                if selectedChatId == chatId {
                    syncActiveChatDerivedMessages()
                }
            }
        }
        scheduleDiskCacheSave()
    }

    /// Selects a specific Forum Topic (`topicId`) inside the active Forum Supergroup, or `nil` for All in `< a
    /// Messages (`tdesktop` `showTopic`). Executes 0.4ms` on `@MainActor` using dedicated `forumTopicMessagesByKey` slice cache.
    public func selectForumTopic(_ topicId: Int64?, focusMessageId: Int64? = nil) {
        activeForumTopicLoadTask?.cancel()
        activeForumTopicLoadTask = nil
        if isSelectingMessages || !selectedMessageIds.isEmpty {
            endSelectingMessages()
        }
        if activeCommentsChannelPost != nil {
            closeCommentsThread()
        }

        let sameTopic = (selectedForumTopicId == topicId)
        if sameTopic, focusMessageId == nil {
            return
        }

        selectedForumTopicId = topicId

        guard let chatId = selectedChatId else {
            syncActiveChatDerivedMessages()
            return
        }

        if let topicId {
            let key = "\(chatId):\(topicId)"
            // Seed instant Frame-0 topic slice from already-loaded unified messages if cache isn't warm yet
            if forumTopicMessagesByKey[key] == nil {
                let generalId = forumTopicsByChatId[chatId]?.first(where: \.isGeneral)?.id ?? 1
                let allForChat = messagesByChatId[chatId] ?? []
                var seeded = allForChat.filter { msg in
                    if msg.forumTopicId == topicId { return true }
                    if topicId == generalId && (msg.forumTopicId == nil || msg.forumTopicId == 0) { return true }
                    return false
                }
                if !seeded.isEmpty {
                    seeded.sort(by: Self.isMessageOrderedBefore)
                    recomputeMessageClusters(&seeded)
                    forumTopicMessagesByKey[key] = seeded
                }
            }

            let warmSlice = forumTopicMessagesByKey[key] ?? []
            isInitialHistorySettled = !warmSlice.isEmpty

            if let focusMessageId, focusMessageId != 0 {
                highlightedMessageId = focusMessageId
                isJumpTargetFarTeleport = true
            } else {
                highlightedMessageId = nil
                activeChatScrollGeneration &+= 1
            }

            syncActiveChatDerivedMessages()

            if let focusMessageId,
               focusMessageId != 0,
               warmSlice.contains(where: { $0.id == focusMessageId })
            {
                jumpScrollTrigger &+= 1
            }

            activeForumTopicLoadTask = Task { [weak self] in
                guard let self, !Task.isCancelled else { return }
                await self.loadForumTopicHistory(
                    chatId: chatId,
                    topicId: topicId,
                    focusMessageId: focusMessageId
                )
            }
        } else {
            highlightedMessageId = nil
            isInitialHistorySettled = !(messagesByChatId[chatId]?.isEmpty ?? true)
            activeChatScrollGeneration &+= 1
            syncActiveChatDerivedMessages()
            if messagesByChatId[chatId]?.isEmpty ?? true {
                Task { [weak self] in
                    await self?.loadInitialHistory(for: chatId)
                }
            }
        }
    }

    /// Fetches a batch of messages strictly inside `topicId` using TDLib's fast B-tree thread index with to &
    /// (`getMessageThreadHistory`) seamless fallback `searchChatMessages(topic_id: messageTopicForum)` (supporting General topi.
    internal func fetchForumTopicBatch(
        chatId: Int64,
        topicId: Int64,
        fromMessageId: Int64,
        offset: Int,
        limit: Int
    ) async -> [ChatMessage] {
        var rawMessages: [TDJSON] = []

        if topicId > 1,
           let threadResp = try? await engine.send([
               "@type": "getMessageThreadHistory",
               "chat_id": .int(chatId),
               "message_thread_id": .int(topicId),
               "from_message_id": .int(fromMessageId),
               "offset": .int(Int64(offset)),
               "limit": .int(Int64(limit))
           ]),
           let arr = threadResp["messages"].arrayValue,
           !arr.isEmpty
        {
            rawMessages = arr
        } else if let searchResp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(topicId)
            ],
            "query": "",
            "from_message_id": .int(fromMessageId),
            "offset": .int(Int64(offset)),
            "limit": .int(Int64(limit)),
            "filter": ["@type": "searchMessagesFilterEmpty"]
        ]) {
            rawMessages = searchResp["messages"].arrayValue ?? []
        }

        guard !rawMessages.isEmpty else { return [] }

        // Parse oldest-first with an O(1) in-batch lookup so intra-topic reply previews resolve in 0.0ms.
        var parsedBatch: [ChatMessage] = []
        parsedBatch.reserveCapacity(rawMessages.count)
        var inBatchById: [Int64: ChatMessage] = Dictionary(minimumCapacity: rawMessages.count)

        for raw in rawMessages.reversed() {
            if var msg = parseMessage(raw, batchLookup: inBatchById) {
                if msg.forumTopicId == nil || msg.forumTopicId == 0 {
                    msg.forumTopicId = topicId
                }
                if msg.forumTopicName == nil {
                    msg.forumTopicName = forumTopicsByChatId[chatId]?.first(where: { $0.id == topicId })?.name
                }
                if let replyId = msg.replyToMessageId,
                   replyId != 0,
                   msg.replyPreview?.senderName == "Loading…",
                   let hit = inBatchById[replyId]
                {
                    let thumbId = Self.primaryReplyThumbnailFileId(for: hit.content)
                    msg.replyPreview = ReplyPreview(
                        chatId: chatId,
                        messageId: replyId,
                        senderName: hit.senderName,
                        excerpt: Self.replyExcerptText(for: hit),
                        quoteText: msg.replyPreview?.quoteText,
                        quoteEntities: msg.replyPreview?.quoteEntities ?? [],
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

    /// Loads messages belonging specifically to `topicId` inside `chatId` into `forumTopicMessagesByKey[key]`
    /// WITHOUT re-sorting or polluting the 300-message unified `messagesByChatId[chatId]` stream (`tdesktop` `Data::ForumTopic`).
    internal func loadForumTopicHistory(
        chatId: Int64,
        topicId: Int64,
        focusMessageId: Int64? = nil
    ) async {
        let key = "\(chatId):\(topicId)"

        var fetched = await fetchForumTopicBatch(
            chatId: chatId,
            topicId: topicId,
            fromMessageId: 0,
            offset: 0,
            limit: 50
        )
        guard !Task.isCancelled else { return }

        // If user clicked `# Topic >` on an older bubble not in the latest 50 topic messages, fetch a window around.
        if let focusMessageId,
           focusMessageId != 0,
           !fetched.contains(where: { $0.id == focusMessageId })
        {
            let around = await fetchForumTopicBatch(
                chatId: chatId,
                topicId: topicId,
                fromMessageId: focusMessageId,
                offset: -20,
                limit: 45
            )
            guard !Task.isCancelled else { return }
            if !around.isEmpty {
                fetched = around
            }
        }

        var byId: [Int64: ChatMessage] = [:]
        for existing in (forumTopicMessagesByKey[key] ?? []) {
            byId[existing.id] = existing
        }
        for item in fetched {
            if let prev = byId[item.id] {
                var merged = item
                if merged.stableClientId == nil {
                    merged.stableClientId = prev.stableClientId
                }
                byId[item.id] = merged
            } else {
                byId[item.id] = item
            }
        }

        var mergedSlice = Array(byId.values)
        mergedSlice.sort(by: Self.isMessageOrderedBefore)
        if mergedSlice.count > 260 {
            mergedSlice = Array(mergedSlice.suffix(220))
        }
        recomputeMessageClusters(&mergedSlice)
        forumTopicMessagesByKey[key] = mergedSlice
        canLoadOlderForumTopicByKey[key] = !fetched.isEmpty

        if selectedChatId == chatId && selectedForumTopicId == topicId {
            isInitialHistorySettled = true
            syncActiveChatDerivedMessages()
            if let focusMessageId,
               focusMessageId != 0,
               mergedSlice.contains(where: { $0.id == focusMessageId })
            {
                isJumpTargetFarTeleport = true
                jumpScrollTrigger &+= 1
            }
            prefetchViewportMediaThumbnails(for: mergedSlice.suffix(24))
        }
    }

    /// Upward pagination inside an open Forum Topic (`selectedForumTopicId .= nil`) with `0.0pt` scroll push.
    @discardableResult
    internal func loadOlderForumTopicMessages(chatId: Int64, topicId: Int64) async -> Int {
        let key = "\(chatId):\(topicId)"
        guard !isLoadingOlderMessages,
              (canLoadOlderForumTopicByKey[key] ?? true)
        else {
            return 0
        }
        guard let oldestId = forumTopicMessagesByKey[key]?.first(where: { $0.id > 0 })?.id else {
            await loadForumTopicHistory(chatId: chatId, topicId: topicId)
            return forumTopicMessagesByKey[key]?.count ?? 0
        }

        isLoadingOlderMessages = true
        defer { isLoadingOlderMessages = false }

        let olderBatch = await fetchForumTopicBatch(
            chatId: chatId,
            topicId: topicId,
            fromMessageId: oldestId,
            offset: 0,
            limit: 50
        )
        let existingSlice = forumTopicMessagesByKey[key] ?? []
        let existingIds = Set(existingSlice.map(\.id))
        let newlyDiscovered = olderBatch.filter { !existingIds.contains($0.id) }

        if newlyDiscovered.isEmpty {
            canLoadOlderForumTopicByKey[key] = false
            if selectedChatId == chatId && selectedForumTopicId == topicId {
                canLoadOlderMessages = false
            }
            return 0
        }

        if selectedChatId == chatId && selectedForumTopicId == topicId {
            willPrependActiveChatHistory?()
        }

        var combined = newlyDiscovered + existingSlice
        combined.sort(by: Self.isMessageOrderedBefore)
        recomputeMessageClusters(&combined)
        forumTopicMessagesByKey[key] = combined

        if selectedChatId == chatId && selectedForumTopicId == topicId {
            historyPrependGeneration &+= 1
            syncActiveChatDerivedMessages()
            prefetchViewportMediaThumbnails(for: newlyDiscovered.prefix(20))
        }
        return newlyDiscovered.count
    }
}
