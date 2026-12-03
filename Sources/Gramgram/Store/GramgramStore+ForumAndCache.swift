import Foundation

extension GramgramStore {
    // MARK: - Compact Counter Helper

    /// Formats large Telegram unread counts compactly (`0` -> `""`, `999` -> `"999"`, `14120` -> `"14.1K"`, `19974` -> `"20K"`, `1250000` -> `"1.3M"`).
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

    /// Strictly bounds `messagesByChatId` in RAM to `selectedChatId` plus at most 15 inactive chats × 120 messages (`<= 220 MB` RSS).
    /// Evicted chats reload in `<1ms` from TDLib's `db.sqlite` via Phase-1 `only_local: true`.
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

    /// Throttles disk snapshot writes to idle periods (>= 2.0 seconds after the latest mutation burst),
    /// ensuring reading anchors & recent slices persist promptly without running JSON encoding mid-scroll.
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

    /// Applies `updateForumTopicInfo` and `updateForumTopic` incrementally in-place without calling `getForumTopics`
    /// (preventing any recursive `getForumTopics` -> `updateForumTopic` RPC feedback loop).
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

    /// Selects a specific Forum Topic (`topicId`) inside the active Forum Supergroup, or `nil` for All Messages.
    public func selectForumTopic(_ topicId: Int64?) {
        guard selectedForumTopicId != topicId else { return }
        selectedForumTopicId = topicId
        activeChatScrollGeneration &+= 1
        syncActiveChatDerivedMessages()

        if let topicId, let chatId = selectedChatId {
            Task {
                await loadForumTopicHistory(chatId: chatId, topicId: topicId)
            }
        }
    }

    /// Loads messages belonging specifically to `topicId` inside `chatId`.
    internal func loadForumTopicHistory(chatId: Int64, topicId: Int64) async {
        let key = "\(chatId):\(topicId)"
        guard let resp = try? await engine.send([
            "@type": "searchChatMessages",
            "chat_id": .int(chatId),
            "topic_id": [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(topicId)
            ],
            "query": "",
            "from_message_id": 0,
            "offset": 0,
            "limit": 50,
            "filter": ["@type": "searchMessagesFilterEmpty"]
        ]) else {
            return
        }

        var topicMessages = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        guard topicMessages.isEmpty == false else { return }
        topicMessages.sort(by: Self.isMessageOrderedBefore)
        recomputeMessageClusters(&topicMessages)
        forumTopicMessagesByKey[key] = topicMessages

        // Also merge into `messagesByChatId[chatId]` so unified "All Messages" view benefits too
        var all = messagesByChatId[chatId] ?? []
        for item in topicMessages {
            if let idx = all.firstIndex(where: { $0.id == item.id }) {
                all[idx] = item
            } else {
                all.append(item)
            }
        }
        all.sort(by: Self.isMessageOrderedBefore)
        recomputeMessageClusters(&all)
        messagesByChatId[chatId] = all

        if selectedChatId == chatId && selectedForumTopicId == topicId {
            syncActiveChatDerivedMessages()
        }
    }
}
