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

    private func isChipSelected(_ chip: FolderChipItem) -> Bool {
        store.selectedChatList == chip.targetList && store.sidebarQuickFilter == chip.targetQuick
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(chipItems) { chip in
                        let selected = isChipSelected(chip)
                        Button {
                            withAnimation(
                                GramgramMotion.resolved(
                                    .spring(response: 0.30, dampingFraction: 0.84),
                                    reduceMotion: reduceMotion
                                )
                            ) {
                                store.selectedChatList = chip.targetList
                                store.sidebarQuickFilter = chip.targetQuick
                                proxy.scrollTo(chip.id, anchor: .center)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(chip.title)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(
                                        selected
                                            ? GramgramPalette.primaryLabel
                                            : GramgramPalette.secondaryLabel
                                    )
                                    .lineLimit(1)

                                if chip.badgeCount > 0 {
                                    Text(DialogSummary.formatCompactCount(chip.badgeCount))
                                        .font(.system(size: 10.5, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            Capsule()
                                                .fill(selected ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel.opacity(0.65))
                                        )
                                }
                            }
                            .padding(.horizontal, 11)
                            .frame(height: 26)
                            .background {
                                if selected {
                                    Capsule()
                                        .fill(
                                            colorScheme == .dark
                                                ? Color.white.opacity(0.16)
                                                : Color.white.opacity(0.92)
                                        )
                                        .matchedGeometryEffect(id: "activeFolderPill", in: folderCapsuleNamespace)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(chip.id)
                        .contextMenu {
                            if let fid = chip.folderId {
                                Button("Edit \"\(chip.title)\"…", systemImage: "slider.horizontal.3") {
                                    router.present(.chatFolderEditor(folderId: fid))
                                }
                            }
                            Button("New Chat Folder…", systemImage: "folder.badge.plus") {
                                router.present(.chatFolderEditor(folderId: nil))
                            }
                        }
                    }
                }
                .padding(3)
            }
            .adaptiveFunctionalGlass(
                in: Capsule(),
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
    }
}

