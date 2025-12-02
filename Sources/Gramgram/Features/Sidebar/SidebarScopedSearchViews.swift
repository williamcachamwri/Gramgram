import SwiftUI

// MARK: - 1. Horizontal Scrollable iOS 26 / macOS Tahoe Liquid Glass Chat Folders Strip (Image 2)

struct SidebarFolderChipsStripView: View {
    @Bindable var store: GramgramStore
    var router: WorkspaceSheetRouter

    @Namespace private var folderCapsuleNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct FolderChipItem: Identifiable, Equatable {
        let id: String
        let title: String
        let badgeCount: Int
        let folderId: Int32?
        let targetList: ChatListSelection
        let targetQuick: SidebarQuickFilter
    }

    private var chipItems: [FolderChipItem] {
        let hasCustomUnreadFolder = store.chatFolders.contains {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Unread") == .orderedSame
        }

        var items: [FolderChipItem] = [
            FolderChipItem(
                id: "all",
                title: "All",
                badgeCount: 0,
                folderId: nil,
                targetList: .main,
                targetQuick: .all
            )
        ]

        if !hasCustomUnreadFolder {
            items.append(
                FolderChipItem(
                    id: "unread",
                    title: "Unread",
                    badgeCount: store.totalUnreadCount,
                    folderId: nil,
                    targetList: .main,
                    targetQuick: .unread
                )
            )
        }

        if !store.chatFolders.isEmpty {
            for folder in store.chatFolders {
                items.append(
                    FolderChipItem(
                        id: "folder-\(folder.id)",
                        title: folder.title,
                        badgeCount: folder.unreadCount,
                        folderId: folder.id,
                        targetList: .folder(id: folder.id),
                        targetQuick: .all
                    )
                )
            }
        } else {
            items.append(
                FolderChipItem(
                    id: "groups",
                    title: "Groups",
                    badgeCount: 0,
                    folderId: nil,
                    targetList: .main,
                    targetQuick: .groups
                )
            )
            items.append(
                FolderChipItem(
                    id: "channels",
                    title: "Channels",
                    badgeCount: 0,
                    folderId: nil,
                    targetList: .main,
                    targetQuick: .channels
                )
            )
        }

        if !store.archivedDialogs.isEmpty || store.selectedChatList == .archive {
            items.append(
                FolderChipItem(
                    id: "archive",
                    title: "Archived",
                    badgeCount: store.archivedUnreadCount,
                    folderId: nil,
                    targetList: .archive,
                    targetQuick: .all
                )
            )
        }

        return items
    }


}
