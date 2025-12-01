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

}
}
