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


}
