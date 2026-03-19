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

// MARK: - 1B. 1:1 Apple Messages Sidebar "New Message" Active Row (Image 2)

struct NewMessageSidebarActiveRowView: View {
    let recipientTitle: String?
    let onCancel: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: GramgramSpacing.xs) {
            Color.clear
                .frame(width: 10, height: 8)

            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.38),
                                Color.white.opacity(0.20)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Image(systemName: "person.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(y: 1)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(recipientTitle?.isEmpty == false ? (recipientTitle ?? "New Message") : "New Message")
                    .font(GramgramTypography.dialogRowTitle)
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text("Draft")
                    .font(GramgramTypography.sidebarSecondary)
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isHovered {
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.84))
                }
                .buttonStyle(.plain)
                .help("Cancel New Message (Esc)")
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, GramgramSpacing.sm)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: GramgramPalette.sidebarSelectionCornerRadius, style: .continuous)
                .fill(GramgramPalette.iMessageBlue)
        )
        .contentShape(RoundedRectangle(cornerRadius: GramgramPalette.sidebarSelectionCornerRadius, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - 2. "Search messages in" Scope Selector Strip & Liquid Glass Menu (Images 4, 5, 6)

struct SidebarSearchScopeBarView: View {
    @Bindable var store: GramgramStore

    @State private var isScopeMenuPresented = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var referenceChat: DialogSummary? {
        switch store.sidebarSearchScope {
        case .chat(let cid):
            return store.dialogsById[cid] ?? store.selectedDialog
        case .myMessages(let cid):
            if let cid { return store.dialogsById[cid] }
            return store.selectedDialog
        case .allConversations:
            return store.selectedDialog
        }
    }

    private var currentScopeLabel: String {
        switch store.sidebarSearchScope {
        case .chat(let cid):
            guard let chat = store.dialogsById[cid] else { return "This Chat" }
            switch chat.kind {
            case .basicGroup, .supergroup:
                return "This Group"
            case .channel:
                return "This Channel"
            case .direct, .bot, .savedMessages, .replies, .secretChat:
                return chat.title
            }
        case .myMessages:
            return "My Messages"
        case .allConversations:
            return "All Chats"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Search messages in")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .padding(.horizontal, 4)

            HStack(spacing: 6) {
                Button {
                    isScopeMenuPresented.toggle()
                } label: {
                    HStack(spacing: 6) {
                        scopeLeadingIcon(size: 20)

                        Text(currentScopeLabel)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)

                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 9)
                    .padding(.vertical, 4.5)
                    .adaptiveFunctionalGlass(
                        in: Capsule(),
                        interactive: true,
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .popover(isPresented: $isScopeMenuPresented, arrowEdge: .bottom) {
                    scopePickerPopoverContent
                }

                if let sender = store.sidebarSearchSenderFilter {
                    HStack(spacing: 4) {
                        PeerAvatarView(
                            peerID: sender.id,
                            title: sender.title,
                            avatarURL: store.fileURL(for: sender.avatarFileId),
                            size: 16,
                            overridePalette: TelegramPeerColor(slot: sender.colorSlot),
                            isDecorative: true
                        )

                        Text(sender.isCurrentUser ? "Me" : sender.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Button {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                store.sidebarSearchSenderFilter = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.84))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, 6)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(GramgramPalette.iMessageBlue))
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }

                Spacer(minLength: 2)

                if store.sidebarSearchScope != .allConversations || store.sidebarSearchSenderFilter != nil {
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            store.clearSidebarSearchAndScope()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .help("Exit Scoped Search")
                }
            }
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, 4)
    }

    @ViewBuilder

}
