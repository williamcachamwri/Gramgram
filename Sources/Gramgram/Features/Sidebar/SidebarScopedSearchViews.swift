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
    private func scopeLeadingIcon(size: CGFloat) -> some View {
        switch store.sidebarSearchScope {
        case .chat(let cid):
            if let chat = store.dialogsById[cid] {
                PeerAvatarView(
                    dialog: chat,
                    avatarURL: chat.avatarLocalURL,
                    size: size,
                    isDecorative: true
                )
            } else {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: size * 0.62, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
            }
        case .myMessages:
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font(.system(size: size * 0.64, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .frame(width: size, height: size)
        case .allConversations:
            Image(systemName: "tray.full")
                .font(.system(size: size * 0.62, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .frame(width: size, height: size)
        }
    }

    private var scopePickerPopoverContent: some View {
        let refChat = referenceChat

        return VStack(alignment: .leading, spacing: 3) {
            if let chat = refChat {
                let thisChatLabel: String = switch chat.kind {
                case .basicGroup, .supergroup: "This Group"
                case .channel: "This Channel"
                case .direct, .bot, .savedMessages, .replies, .secretChat: "This Chat"
                }
                let isSelected = (store.sidebarSearchScope == .chat(chat.id))

                Button {
                    isScopeMenuPresented = false
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        store.sidebarSearchScope = .chat(chat.id)
                    }
                } label: {
                    HStack(spacing: 9) {
                        PeerAvatarView(
                            dialog: chat,
                            avatarURL: chat.avatarLocalURL,
                            size: 24,
                            isDecorative: true
                        )

                        VStack(alignment: .leading, spacing: 0.5) {
                            Text(thisChatLabel)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text(chat.title)
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            let myScopeTarget: SidebarMessageSearchScope = {
                if let chat = refChat, chat.kind.isGroupOrChannel {
                    return .myMessages(inChatId: chat.id)
                }
                return .myMessages(inChatId: nil)
            }()
            let isMySelected: Bool = {
                if case .myMessages = store.sidebarSearchScope { return true }
                return false
            }()

            Button {
                isScopeMenuPresented = false
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.sidebarSearchScope = myScopeTarget
                }
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(GramgramPalette.iMessageBlue.opacity(0.14))
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                    .frame(width: 24, height: 24)

                    Text("My Messages")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Spacer(minLength: 8)

                    if isMySelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)

            Divider()
                .padding(.vertical, 2)

            Button {
                isScopeMenuPresented = false
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.sidebarSearchScope = .allConversations
                }
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.08))
                        Image(systemName: "tray.full")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                    }
                    .frame(width: 24, height: 24)

                    Text("All Conversations")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Spacer(minLength: 8)

                    if store.sidebarSearchScope == .allConversations {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .frame(width: 236)
    }
}

// MARK: - 3. `👤` Sender Filter Popover (Image 6 Top-Right Search Icon)

struct SidebarSearchSenderFilterPopover: View {
    @Bindable var store: GramgramStore
    let onDismiss: () -> Void

    @State private var memberFilter: String = ""

    private var filteredSenders: [MessageSearchSenderOption] {
        let needle = memberFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return store.sidebarSearchAvailableSenders }
        return store.sidebarSearchAvailableSenders.filter {
            $0.title.localizedStandardContains(needle) || $0.subtitle.localizedStandardContains(needle)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Filter by Sender")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .padding(.horizontal, 6)

            SubsystemSearchPill(prompt: "Search member", text: $memberFilter)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    Button {
                        store.sidebarSearchSenderFilter = nil
                        onDismiss()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "person.2")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .frame(width: 26, height: 26)

                            Text("Anyone")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(GramgramPalette.primaryLabel)

                            Spacer()

                            if store.sidebarSearchSenderFilter == nil {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    ForEach(filteredSenders) { sender in
                        let isPicked = (store.sidebarSearchSenderFilter?.id == sender.id)
                        Button {
                            store.sidebarSearchSenderFilter = sender
                            onDismiss()
                        } label: {
                            HStack(spacing: 8) {
                                PeerAvatarView(
                                    peerID: sender.id,
                                    title: sender.title,
                                    avatarURL: store.fileURL(for: sender.avatarFileId),
                                    size: 26,
                                    overridePalette: TelegramPeerColor(slot: sender.colorSlot),
                                    isDecorative: true
                                )

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(sender.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    Text(sender.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                        .lineLimit(1)
                                }

                                Spacer()

                                if isPicked {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(GramgramPalette.iMessageBlue)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 250)
        }
        .padding(8)
        .frame(width: 252)
    }
}

// MARK: - 4. 1:1 Apple Messages Search Result Row with `#0A84FF` Highlighted Tokens

struct SidebarSearchedMessageRowView: View, Equatable {
    let item: SidebarSearchedMessageItem
    let highlightQuery: String
    let isSelected: Bool
    let showsBottomSeparator: Bool
    let avatarURL: URL?
    let onSelect: () -> Void

    nonisolated static func == (lhs: SidebarSearchedMessageRowView, rhs: SidebarSearchedMessageRowView) -> Bool {
        lhs.item == rhs.item
            && lhs.highlightQuery == rhs.highlightQuery
            && lhs.isSelected == rhs.isSelected
            && lhs.showsBottomSeparator == rhs.showsBottomSeparator
            && lhs.avatarURL == rhs.avatarURL
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: GramgramSpacing.xs) {
                    Color.clear
                        .frame(width: 10, height: 8)

                    PeerAvatarView(
                        peerID: item.avatarPeerId,
                        title: item.avatarTitle,
                        avatarURL: avatarURL,
                        size: 40,
                        overridePalette: TelegramPeerColor(slot: item.colorSlot),
                        isDecorative: true
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(item.title)
                                .font(GramgramTypography.dialogRowTitle)
                                .foregroundStyle(isSelected ? Color.white : GramgramPalette.primaryLabel)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(item.formattedTime)
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(isSelected ? Color.white.opacity(0.84) : GramgramPalette.secondaryLabel)
                                .monospacedDigit()
                        }

                        Text(makeHighlightedSnippet())
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(.leading, 6)
                .padding(.trailing, GramgramSpacing.sm)
                .padding(.vertical, 8)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: GramgramPalette.sidebarSelectionCornerRadius, style: .continuous)
                            .fill(GramgramPalette.iMessageBlue)
                    }
                }

                if showsBottomSeparator && !isSelected {
                    Rectangle()
                        .fill(GramgramPalette.separator.opacity(0.45))
                        .frame(height: 0.5)
                        .padding(.leading, 66)
                        .padding(.trailing, GramgramSpacing.sm)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: GramgramPalette.sidebarSelectionCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func makeHighlightedSnippet() -> AttributedString {
        let baseColor: Color = isSelected ? .white.opacity(0.86) : GramgramPalette.secondaryLabel
        let matchColor: Color = isSelected ? .white : GramgramPalette.iMessageBlue

        var fullString = ""
        if let prefix = item.senderPrefix, !prefix.isEmpty {
            fullString = "\(prefix): \(item.snippet)"
        } else {
            fullString = item.snippet
        }

        var attr = AttributedString(fullString)
        attr.font = .system(size: 12.5, weight: .regular)
        attr.foregroundColor = baseColor

        if let prefix = item.senderPrefix, !prefix.isEmpty {
            let prefixLabel = "\(prefix):"
            if let r = attr.range(of: prefixLabel) {
                attr[r].font = .system(size: 12.5, weight: .medium)
                attr[r].foregroundColor = isSelected ? .white.opacity(0.95) : GramgramPalette.primaryLabel.opacity(0.82)
            }
        }

        let rawTokens = highlightQuery
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }

        for token in rawTokens {
            var searchRange = fullString.startIndex..<fullString.endIndex
            while let found = fullString.range(
                of: token,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: searchRange
            ) {
                if let attrLower = AttributedString.Index(found.lowerBound, within: attr),
                   let attrUpper = AttributedString.Index(found.upperBound, within: attr)
                {
                    attr[attrLower..<attrUpper].foregroundColor = matchColor
                    attr[attrLower..<attrUpper].font = .system(size: 12.5, weight: .semibold)
                }
                searchRange = found.upperBound..<fullString.endIndex
            }
        }

        return attr
    }
}
