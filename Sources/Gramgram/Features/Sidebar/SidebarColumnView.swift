import SwiftUI

/// Apple Messages (iMessage) macOS Tahoe floating Liquid Glass sidebar supporting.
public struct SidebarColumnView: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter
    public var isCompactMode: Bool

    @State private var filterAnimationTrigger = 0
    @State private var lastPaginatedTailKey: String = ""
    @State private var lastPaginatedSearchTailKey: String = ""
    @State private var isSenderFilterPopoverPresented = false

    @FocusState private var isSidebarSearchFocused: Bool

    @Environment(\.openSettings) private var openSettings
    @AppStorage(WorkspaceRailPrefs.enabledKey) private var isRailEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        isCompactMode: Bool = false
    ) {
        self.store = store
        self.router = router
        self.isCompactMode = isCompactMode
    }

    private var trimmedSearchQuery: String {
        store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasActiveNonDefaultFilter: Bool {
        store.selectedChatList != .main || store.sidebarQuickFilter != .all
    }

    private var activeFilterChipTitle: String {
        switch store.selectedChatList {
        case .archive:
            return "Archived Chats"
        case .folder(let folderId):
            let folderName = store.chatFolders.first(where: { $0.id == folderId })?.title ?? "Folder"
            if store.sidebarQuickFilter != .all {
                return "\(folderName) · \(store.sidebarQuickFilter.title)"
            }
            return folderName
        case .main:
            return store.sidebarQuickFilter.title
        }
    }

    public var body: some View {
        Group {
            if isCompactMode {
                compactAvatarRailBody
            } else {
                fullSidebarBody
            }
        }
        .messagesFloatingSidebarGlass(cornerRadius: 18)
        .onChange(of: store.sidebarSearchFocusTrigger) { _, _ in
            DispatchQueue.main.async {
                isSidebarSearchFocused = true
            }
        }
        .task(id: store.authState.isReady) {
            guard store.authState.isReady else { return }
            if store.contacts.isEmpty {
                await store.loadContacts()
            }
            if store.storyRings.isEmpty {
                await store.loadActiveStoryRings()
            }
        }
    }

    // MARK: - Compact `76pt` Avatar-Only Rail Mode

    private var compactAvatarRailBody: some View {
        let activeDialogs = store.selectedChatList == .archive ? store.archivedDialogs : store.filteredDialogs

        return VStack(spacing: 0) {
            // Clear space for native macOS window traffic lights (`🔴🟡🟢`) at top of rail
            Color.clear
                .frame(height: 36)

            if AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                GeometryReader { geo in
                    VStack(spacing: 6) {
                        ForEach(headlessDialogSlice(from: activeDialogs, limit: 9)) { dialog in
                            makeCompactRailRow(for: dialog, in: store.selectedChatList)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(activeDialogs.enumerated()), id: \.element.id) { index, dialog in
                            EquatableView(
                                content: makeCompactRailRow(for: dialog, in: store.selectedChatList)
                            )
                            .onAppear {
                                triggerTailPaginationIfNeeded(index: index, totalCount: activeDialogs.count, dialogId: dialog.id)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                }
            }

            VStack(spacing: 8) {
                Rectangle()
                    .fill(GramgramPalette.separator.opacity(0.5))
                    .frame(width: 36, height: 0.5)

                if !isRailEnabled {
                    settingsGlassMenu(size: 34)

                    myProfileAvatarButton(size: 38)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
    }

    private func makeCompactRailRow(for dialog: DialogSummary, in listContext: ChatListSelection) -> CompactAvatarRailRowView {
        CompactAvatarRailRowView(
            dialog: dialog,
            isSelected: !store.isComposingNewMessage && store.selectedChatId == dialog.id,
            isPinned: dialog.isPinned(in: listContext),
            onSelect: {
                if !trimmedSearchQuery.isEmpty {
                    store.recordRecentSearchSelection(chatId: dialog.id, query: trimmedSearchQuery)
                }
                if store.isComposingNewMessage {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        store.cancelComposingNewMessage()
                    }
                }
                store.selectedChatId = dialog.id
            },
            onTogglePin: {
                Task { await store.togglePinDialog(dialog.id, in: listContext) }
            },
            onToggleArchive: {
                Task { await store.toggleArchiveDialog(dialog.id) }
            },
            onToggleUnread: {
                Task { await store.toggleUnreadDialog(dialog.id) }
            },
            onToggleMute: {
                Task { await store.toggleMuteDialog(dialog.id) }
            },
            onInspectInfo: {
                store.selectedChatId = dialog.id
                store.isInspectorVisible = true
            },
            onClearHistory: {
                Task { await store.clearChatHistory(dialog.id) }
            },
            onLeaveChat: {
                Task { await store.leaveChat(dialog.id) }
            }
        )
    }

    // MARK: - Full Floating Sidebar Mode

    private var fullSidebarBody: some View {
        VStack(spacing: 0) {
            topTrafficLightAndFilterBar
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.top, 5)
                .padding(.bottom, GramgramSpacing.xs)

            sidebarSearchPill
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.bottom, 6)

            let isShowingSearchStack = !trimmedSearchQuery.isEmpty
                || store.sidebarSearchScope != .allConversations
                || store.sidebarSearchSenderFilter != nil
            let isShowingRecentSearchOverlay = isSidebarSearchFocused && !isShowingSearchStack

            if !isShowingSearchStack && !isShowingRecentSearchOverlay {
                if store.shouldPresentWorkspaceImmediately {
                    SidebarStoryRingsStripView(store: store)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                SidebarFolderChipsStripView(store: store, router: router)
                    .padding(.horizontal, GramgramSpacing.sm)
                    .padding(.bottom, 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if store.sidebarSearchScope != .allConversations || (!trimmedSearchQuery.isEmpty && store.selectedDialog != nil) {
                SidebarSearchScopeBarView(store: store)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        if isShowingRecentSearchOverlay {
                            sidebarRecentSearchesStack
                        } else if !isShowingSearchStack {
                            headlessConversationListStack
                        } else {
                            globalSearchListStack
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
                }
            } else {
                ScrollView {
                    if isShowingRecentSearchOverlay {
                        sidebarRecentSearchesStack
                            .transition(
                                .opacity.combined(
                                    with: .scale(scale: 0.97, anchor: .top)
                                )
                            )
                    } else if !isShowingSearchStack {
                        conversationListStack
                            .transition(.opacity)
                    } else {
                        globalSearchListStack
                            .transition(.opacity)
                    }
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .animation(
                    GramgramMotion.resolved(.spring(response: 0.28, dampingFraction: 0.85), reduceMotion: reduceMotion),
                    value: isShowingRecentSearchOverlay
                )
            }
        }
    }

    // MARK: - Top Row: macOS Traffic Light Reserve + Minimalist Filter Menu Button

    private var topTrafficLightAndFilterBar: some View {
        let archiveUnreadBadge = store.formattedUnreadCount(for: .archive)

        return HStack(spacing: GramgramSpacing.xs) {
            Color.clear
                .frame(width: 68, height: 24)

            Spacer()

            Menu {
                Section {
                    ForEach(SidebarQuickFilter.allCases) { quickFilter in
                        let isCurrent = (store.selectedChatList == .main && store.sidebarQuickFilter == quickFilter)
                        Button {
                            applyFilter(list: .main, quick: quickFilter)
                        } label: {
                            HStack {
                                Label(quickFilter.title, systemImage: symbolForQuickFilter(quickFilter))
                                if isCurrent {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                if !store.chatFolders.isEmpty {
                    Section("Telegram Folders") {
                        ForEach(store.chatFolders) { folder in
                            let isCurrent = store.selectedChatList == .folder(id: folder.id)
                            let labelTitle = folder.formattedUnreadCount.isEmpty
                                ? folder.title
                                : "\(folder.title) (\(folder.formattedUnreadCount))"
                            Button {
                                applyFilter(list: .folder(id: folder.id), quick: .all)
                            } label: {
                                Label(labelTitle, systemImage: folder.sfSymbolName)
                            }
                            if isCurrent {
                                Button("Edit \"\(folder.title)\"…", systemImage: "slider.horizontal.3") {
                                    router.present(.chatFolderEditor(folderId: folder.id))
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        applyFilter(list: .archive, quick: .all)
                    } label: {
                        Label(
                            archiveUnreadBadge.isEmpty
                                ? (store.archivedDialogs.isEmpty ? "Archived Chats" : "Archived Chats (\(DialogSummary.formatCompactCount(store.archivedDialogs.count)))")
                                : "Archived Chats (\(archiveUnreadBadge))",
                            systemImage: "archivebox"
                        )
                    }

                    Button {
                        router.present(.chatFolderEditor(folderId: nil))
                    } label: {
                        Label("New Chat Folder…", systemImage: "folder.badge.plus")
                    }
                }
            } label: {
                AnimatedSymbolIcon(
                    systemName: hasActiveNonDefaultFilter
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease",
                    preset: .filterMorph,
                    trigger: filterAnimationTrigger,
                    size: 14,
                    weight: .medium,
                    foreground: hasActiveNonDefaultFilter
                        ? GramgramPalette.iMessageBlue
                        : GramgramPalette.floatingChromeIcon(for: colorScheme)
                )
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .focusEffectDisabled()
            .fixedSize()
            .help("Filter Conversations & Chat Folders")
            .accessibilityLabel("Filter Conversations and Folders")

            if !isRailEnabled {
                settingsGlassMenu(size: 26)

                myProfileAvatarButton(size: 26)
            }
        }
    }

    /// Liquid Glass gear: Settings, Telegram Stars & Passport, Calls and Contacts in one place.
    private func settingsGlassMenu(size: CGFloat) -> some View {
        Menu {
            Button("Settings…", systemImage: "gearshape") {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)

            Button("Telegram Stars & Passport…", systemImage: "star.circle") {
                router.present(.paymentsAndPassport(initialTab: .starsAndPayments))
            }

            Button("News…", systemImage: "newspaper") {
                router.present(.news)
            }

            Divider()

            Button("Calls History…", systemImage: "phone") {
                router.present(.callsHistory)
            }

            Button("Contacts…", systemImage: "person.crop.circle") {
                router.present(.contacts)
            }

            Divider()

            Button("Show Sidebar Rail", systemImage: "sidebar.right") {
                isRailEnabled = true
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: size * 0.5, weight: .medium))
                .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                .frame(width: size, height: size)
                .padding(3)
                .functionalGlass(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .focusEffectDisabled()
        .help("Settings, Stars & Passport")
        .accessibilityLabel("Settings")
    }

    @ViewBuilder
    private func myProfileAvatarButton(size: CGFloat) -> some View {
        let me = store.currentUser
        let avatarURL = store.currentUserAvatarURL
        let meTitle = me?.fullName.isEmpty == false ? (me?.fullName ?? "Me") : "My Profile"

        Button {
            store.isMyProfilePresented = true
        } label: {
            PeerAvatarView(
                peerID: me?.id ?? 0,
                title: meTitle,
                avatarURL: avatarURL,
                size: size,
                overridePalette: me.map { TelegramPeerColor(slot: $0.colorSlot) },
                isDecorative: true
            )
            .padding(3)
            .functionalGlass(in: Circle(), interactive: true)
            .contentShape(Circle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .contextMenu {
            Button("My Profile & Settings…", systemImage: "person.crop.circle") {
                store.isMyProfilePresented = true
            }
            Divider()
            let mgr = AccountSessionManager.shared
            ForEach(mgr.knownAccounts) { acc in
                Button {
                    mgr.switchToAccount(slot: acc.slot)
                } label: {
                    HStack {
                        Text(acc.displayTitle)
                        if acc.slot == mgr.activeSlot {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            if mgr.nextAvailableEmptySlot != nil {
                Button("Add Account…", systemImage: "person.badge.plus") {
                    mgr.addNewAccountSlot()
                }
            }
        }
        .help("My Profile (⇧⌘P) · Right-click to switch accounts")
        .accessibilityLabel("Open My Profile")
    }

    private func applyFilter(list: ChatListSelection, quick: SidebarQuickFilter) {
        filterAnimationTrigger += 1
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            if store.selectedChatList != list {
                store.selectedChatList = list
            }
            if store.sidebarQuickFilter != quick {
                store.sidebarQuickFilter = quick
            }
        }
    }

    private func symbolForQuickFilter(_ filter: SidebarQuickFilter) -> String {
        switch filter {
        case .all: "tray.full"
        case .unread: "circle.fill"
        case .groups: "person.2"
        case .channels: "megaphone"
        }
    }

    // MARK: - Full-Width Liquid Glass Capsule Search Pill (`` Apple `Messages.app` Tahoe)

    private var sidebarSearchPill: some View {
        let isSearchActive = !trimmedSearchQuery.isEmpty
            || store.sidebarSearchScope != .allConversations
            || store.sidebarSearchSenderFilter != nil
        let showsTrailingClearButton = !store.searchQuery.isEmpty || isSidebarSearchFocused || isSearchActive
        let canFilterBySender: Bool = {
            switch store.sidebarSearchScope {
            case .chat(let cid):
                return store.dialogsById[cid]?.kind == .basicGroup || store.dialogsById[cid]?.kind == .supergroup
            case .myMessages, .allConversations:
                return false
            }
        }()

        return HStack(spacing: 7) {
            if isSearchActive {
                Button {
                    withAnimation(GramgramMotion.resolved(.spring(response: 0.26, dampingFraction: 0.85), reduceMotion: reduceMotion)) {
                        store.clearSidebarSearchAndScope()
                        isSidebarSearchFocused = false
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .help("Back to Conversations")
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            TextField("Search", text: $store.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($isSidebarSearchFocused)
                .onSubmit {
                    if !trimmedSearchQuery.isEmpty {
                        store.recordRecentSearchSelection(chatId: nil, query: trimmedSearchQuery)
                    }
                }
                .onKeyPress(.escape) {
                    guard isSearchActive || isSidebarSearchFocused else { return .ignored }
                    withAnimation(GramgramMotion.resolved(.spring(response: 0.26, dampingFraction: 0.85), reduceMotion: reduceMotion)) {
                        if !store.searchQuery.isEmpty {
                            store.searchQuery = ""
                        } else {
                            store.clearSidebarSearchAndScope()
                            isSidebarSearchFocused = false
                        }
                    }
                    return .handled
                }

            if canFilterBySender {
                Button {
                    isSenderFilterPopoverPresented.toggle()
                } label: {
                    Image(systemName: store.sidebarSearchSenderFilter != nil ? "person.fill" : "person")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(
                            store.sidebarSearchSenderFilter != nil
                                ? GramgramPalette.iMessageBlue
                                : GramgramPalette.secondaryLabel
                        )
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(TactilePressButtonStyle())
                .help("Filter by Sender")
                .popover(isPresented: $isSenderFilterPopoverPresented, arrowEdge: .bottom) {
                    SidebarSearchSenderFilterPopover(
                        store: store,
                        onDismiss: { isSenderFilterPopoverPresented = false }
                    )
                }
            }

            if showsTrailingClearButton {
                Button {
                    withAnimation(GramgramMotion.resolved(.spring(response: 0.26, dampingFraction: 0.85), reduceMotion: reduceMotion)) {
                        if !store.searchQuery.isEmpty {
                            store.searchQuery = ""
                        } else {
                            store.clearSidebarSearchAndScope()
                            isSidebarSearchFocused = false
                        }
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(GramgramPalette.secondaryLabel.opacity(0.88))
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
                .help(store.searchQuery.isEmpty ? "Close Search" : "Clear Search")
                .accessibilityLabel(store.searchQuery.isEmpty ? "Close Search" : "Clear Search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 33)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .overlay {
            Capsule()
                .strokeBorder(
                    colorScheme == .dark
                        ? Color.white.opacity(isSidebarSearchFocused ? 0.36 : 0.18)
                        : Color.black.opacity(isSidebarSearchFocused ? 0.20 : 0.09),
                    lineWidth: isSidebarSearchFocused ? 1.25 : 0.85
                )
                .allowsHitTesting(false)
        }
        .animation(
            GramgramMotion.resolved(.spring(response: 0.24, dampingFraction: 0.86), reduceMotion: reduceMotion),
            value: isSidebarSearchFocused
        )
    }

    // MARK: - Focused Recent Searches Grid (`` Apple `Messages.app` )

    private var sidebarRecentSearchesStack: some View {
        let recentDialogs = store.resolvedRecentSearchDialogs
        let recentQueries = store.recentSearchQueries
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)

        return VStack(alignment: .leading, spacing: 14) {
            if !recentDialogs.isEmpty {
                HStack {
                    Text("Recent")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Spacer()
                    if !store.recentSearchPeerChatIds.isEmpty || !recentQueries.isEmpty {
                        Button("Clear") {
                            withAnimation(GramgramMotion.resolved(.spring(response: 0.26, dampingFraction: 0.86), reduceMotion: reduceMotion)) {
                                store.clearRecentSearches()
                            }
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)

                LazyVGrid(columns: gridColumns, spacing: 14) {
                    ForEach(recentDialogs) { dialog in
                        let avatarSlot = dialog.avatarFileId.map { store.fileSlot(for: $0) }
                        let resolvedURL = dialog.avatarLocalURL ?? avatarSlot?.localURL ?? store.fileURL(for: dialog.avatarFileId)

                        Button {
                            store.recordRecentSearchSelection(chatId: dialog.id, query: nil)
                            withAnimation(GramgramMotion.resolved(.spring(response: 0.26, dampingFraction: 0.86), reduceMotion: reduceMotion)) {
                                store.selectedChatId = dialog.id
                                isSidebarSearchFocused = false
                            }
                        } label: {
                            VStack(spacing: 6) {
                                PeerAvatarView(
                                    dialog: dialog,
                                    avatarURL: resolvedURL,
                                    size: 54,
                                    isDecorative: true
                                )
                                .onAppear {
                                    if resolvedURL == nil, let fid = dialog.avatarFileId {
                                        store.downloadFile(fileId: fid, priority: 32)
                                    }
                                }

                                Text(dialog.title)
                                    .font(.system(size: 11.5, weight: .regular))
                                    .foregroundStyle(GramgramPalette.primaryLabel.opacity(0.88))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePressButtonStyle())
                    }
                }
            }

            if !recentQueries.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recent Searches")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 2)

                    ForEach(recentQueries, id: \.self) { query in
                        HStack(spacing: 8) {
                            Button {
                                store.searchQuery = query
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                    Text(query)
                                        .font(.system(size: 13))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                    store.removeRecentSearchQuery(query)
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                    }
                }
            }

            if recentDialogs.isEmpty && recentQueries.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("Recent Searches")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            }
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.top, 10)
        .padding(.bottom, GramgramSpacing.md)
    }

    // MARK: - Compact Dismissible Active Filter Chip (Shown Only When Filtered)

    private var compactActiveFilterBanner: some View {
        HStack(spacing: GramgramSpacing.xs) {
            Image(systemName: store.selectedChatList == .archive ? "archivebox.fill" : "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)

            Text(activeFilterChipTitle)
                .font(GramgramTypography.controlLabel)
                .foregroundStyle(GramgramPalette.primaryLabel)
                .lineLimit(1)

            Spacer()

            if case .folder(let folderId) = store.selectedChatList {
                Button("Edit") {
                    router.present(.chatFolderEditor(folderId: folderId))
                }
                .font(GramgramTypography.sectionLabel)
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .buttonStyle(.plain)
            }

            Button("Show All Messages", systemImage: "xmark.circle.fill") {
                applyFilter(list: .main, quick: .all)
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 12))
            .foregroundStyle(GramgramPalette.secondaryLabel)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(GramgramPalette.iMessageBlue.opacity(0.10))
        )
    }

    // MARK: - 120fps Conversation Source List

    private func headlessDialogSlice(from baseDialogs: [DialogSummary], limit: Int) -> [DialogSummary] {
        let selectedID = store.selectedChatId
        var slice = Array(baseDialogs.prefix(limit))
        if let selectedID,
           !slice.contains(where: { $0.id == selectedID }),
           let selectedDialog = baseDialogs.first(where: { $0.id == selectedID }) {
            slice.insert(selectedDialog, at: min(1, slice.count))
            if slice.count > limit { slice.removeLast() }
        }
        return slice
    }

    private var headlessConversationListStack: some View {
        let baseDialogs = store.selectedChatList == .archive ? store.archivedDialogs : store.filteredDialogs
        let selectedID = store.selectedChatId
        let slice = headlessDialogSlice(from: baseDialogs, limit: 10)

        return VStack(spacing: 0) {
            ForEach(Array(slice.enumerated()), id: \.element.id) { index, dialog in
                let nextIsSelected = (index + 1 < slice.count) && (slice[index + 1].id == selectedID)
                let showsSeparator = (index + 1 < slice.count) && !nextIsSelected
                makeDialogRow(
                    for: dialog,
                    in: store.selectedChatList,
                    showsBottomSeparator: showsSeparator
                )
            }
        }
        .padding(.horizontal, GramgramSpacing.xs)
    }

    private var conversationListStack: some View {
        let activeDialogs = store.selectedChatList == .archive ? store.archivedDialogs : store.filteredDialogs
        let selectedID = store.isComposingNewMessage ? nil : store.selectedChatId

        return LazyVStack(spacing: 0) {
            if store.isComposingNewMessage {
                NewMessageSidebarActiveRowView(
                    recipientTitle: store.newMessageLockedRecipient?.title
                        ?? (store.newMessageRecipientQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? nil
                            : store.newMessageRecipientQuery),
                    onCancel: {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            store.cancelComposingNewMessage()
                        }
                    }
                )
                .padding(.bottom, 2)
                .transition(
                    .asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .top)),
                        removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
                    )
                )
            }

            if activeDialogs.isEmpty && !store.isComposingNewMessage {
                emptyChatListPlaceholder
            } else {
                ForEach(Array(activeDialogs.enumerated()), id: \.element.id) { index, dialog in
                    let nextIsSelected = (index + 1 < activeDialogs.count) && (activeDialogs[index + 1].id == selectedID)
                    let showsSeparator = (index + 1 < activeDialogs.count) && !nextIsSelected
                    let isRowPinned = dialog.isPinned(in: store.selectedChatList)

                    EquatableView(
                        content: makeDialogRow(
                            for: dialog,
                            in: store.selectedChatList,
                            showsBottomSeparator: showsSeparator
                        )
                    )
                    .draggable(isRowPinned ? "pinned-chat:\(dialog.id)" : "")
                    .dropDestination(for: String.self) { items, _ in
                        guard isRowPinned,
                              let first = items.first,
                              first.hasPrefix("pinned-chat:"),
                              let draggedId = Int64(first.dropFirst("pinned-chat:".count)),
                              draggedId != dialog.id
                        else { return false }
                        Task {
                            await store.reorderPinnedDialogs(
                                dragging: draggedId,
                                onto: dialog.id,
                                in: store.selectedChatList
                            )
                        }
                        return true
                    }
                    .onAppear {
                        triggerTailPaginationIfNeeded(index: index, totalCount: activeDialogs.count, dialogId: dialog.id)
                    }
                }
            }
        }
        .padding(.horizontal, GramgramSpacing.xs)
        .padding(.bottom, GramgramSpacing.sm)
        .animation(
            GramgramMotion.resolved(.spring(response: 0.28, dampingFraction: 0.82), reduceMotion: reduceMotion),
            value: store.pinnedDialogIdsInActiveList
        )
    }

    private func triggerTailPaginationIfNeeded(index: Int, totalCount: Int, dialogId: Int64) {
        guard index == totalCount - 1 else { return }
        let tailKey = "\(store.selectedChatList.id)-\(dialogId)-\(totalCount)"
        if lastPaginatedTailKey != tailKey {
            lastPaginatedTailKey = tailKey
            Task { await store.loadMoreChats(in: store.selectedChatList) }
        }
    }

    // MARK: - Global Search Results (`searchChats` + Contacts + `searchPublicChats`)

    private var globalSearchListStack: some View {
        let isScopedOnly = (store.sidebarSearchScope != .allConversations)
        let messageHits = store.sidebarMessageSearchResults
        let totalMessagesCount = store.sidebarMessageSearchTotalCount
        let localMatches = isScopedOnly ? [] : store.filteredDialogs
        let localChatIDs = Set(localMatches.map(\.id))
        let localPeerIDs = Set(localMatches.map(\.peerId))
        let selectedID = store.selectedChatId

        let matchingContacts: [TelegramUserProfile] = isScopedOnly ? [] : store.contacts.filter { contact in
            guard !localPeerIDs.contains(contact.id) else { return false }
            return contact.fullName.localizedStandardContains(trimmedSearchQuery)
                || contact.username.localizedStandardContains(trimmedSearchQuery)
                || contact.phoneNumber.localizedStandardContains(trimmedSearchQuery)
        }

        let globalDialogs: [DialogSummary] = isScopedOnly ? [] : store.publicSearchDialogs.filter { !localChatIDs.contains($0.id) }

        return LazyVStack(alignment: .leading, spacing: 0) {
            if isScopedOnly {
                if !trimmedSearchQuery.isEmpty || store.sidebarSearchSenderFilter != nil || !messageHits.isEmpty {
                    HStack(spacing: 6) {
                        Text(formattedMessagesFoundTitle(count: totalMessagesCount))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .contentTransition(.numericText())

                        if store.isSidebarSearchingMessages {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, GramgramSpacing.sm)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
                }

                let lastHitID = messageHits.last?.id
                let prefetchThresholdID: String? = messageHits.count >= 14
                    ? messageHits[messageHits.count - 14].id
                    : messageHits.first?.id
                let selectedSearchID = store.selectedSidebarSearchResultID

                ForEach(messageHits) { hit in
                    let isRowSelected = (selectedSearchID == hit.id)

                    EquatableView(
                        content: SidebarSearchedMessageRowView(
                            store: store,
                            item: hit,
                            isSelected: isRowSelected,
                            showsBottomSeparator: hit.id != lastHitID && !isRowSelected,
                            onSelect: {
                                store.selectedSidebarSearchResultID = hit.id
                                Task { await store.jumpToMessage(hit.messageId, in: hit.chatId) }
                            }
                        )
                    )
                    .onAppear {
                        if hit.id == prefetchThresholdID || hit.id == lastHitID {
                            triggerMessageSearchPaginationIfNeeded(totalLoaded: messageHits.count)
                        }
                    }
                }

                if messageHits.isEmpty && !store.isSidebarSearchingMessages {
                    VStack(spacing: GramgramSpacing.xs) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Text(
                            trimmedSearchQuery.isEmpty
                                ? "Type to Search Messages"
                                : "No Messages Found"
                        )
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        Text(
                            trimmedSearchQuery.isEmpty
                                ? "Instant full-text search across this conversation."
                                : "No messages matched \"\(trimmedSearchQuery)\"."
                        )
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(GramgramSpacing.xl)
                }
            } else {
                if !localMatches.isEmpty {
                    searchSectionLabel("CONVERSATIONS")
                    ForEach(Array(localMatches.enumerated()), id: \.element.id) { index, dialog in
                        let nextSelected = (index + 1 < localMatches.count) && (localMatches[index + 1].id == selectedID)
                        EquatableView(
                            content: makeDialogRow(
                                for: dialog,
                                in: .main,
                                showsBottomSeparator: (index + 1 < localMatches.count) && !nextSelected
                            )
                        )
                    }
                }

                if !matchingContacts.isEmpty {
                    searchSectionLabel("CONTACTS")
                    ForEach(matchingContacts) { contact in
                        contactSearchRow(contact)
                    }
                }

                if !globalDialogs.isEmpty {
                    searchSectionLabel("PUBLIC DIRECTORY")
                    ForEach(Array(globalDialogs.enumerated()), id: \.element.id) { index, dialog in
                        let nextSelected = (index + 1 < globalDialogs.count) && (globalDialogs[index + 1].id == selectedID)
                        EquatableView(
                            content: makeDialogRow(
                                for: dialog,
                                in: .main,
                                showsBottomSeparator: (index + 1 < globalDialogs.count) && !nextSelected
                            )
                        )
                    }
                }

                if !messageHits.isEmpty || store.isSidebarSearchingMessages {
                    HStack(spacing: 6) {
                        Text(
                            totalMessagesCount > 0
                                ? formattedMessagesFoundTitle(count: totalMessagesCount).uppercased()
                                : "MESSAGES"
                        )
                        .font(GramgramTypography.sectionLabel)
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                        if store.isSidebarSearchingMessages {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, GramgramSpacing.sm)
                    .padding(.top, GramgramSpacing.sm)
                    .padding(.bottom, GramgramSpacing.xxs)

                    let lastHitID = messageHits.last?.id
                    let prefetchThresholdID: String? = messageHits.count >= 14
                        ? messageHits[messageHits.count - 14].id
                        : messageHits.first?.id
                    let selectedSearchID = store.selectedSidebarSearchResultID

                    ForEach(messageHits) { hit in
                        let isRowSelected = (selectedSearchID == hit.id)

                        EquatableView(
                            content: SidebarSearchedMessageRowView(
                                store: store,
                                item: hit,
                                isSelected: isRowSelected,
                                showsBottomSeparator: hit.id != lastHitID && !isRowSelected,
                                onSelect: {
                                    store.selectedSidebarSearchResultID = hit.id
                                    Task { await store.jumpToMessage(hit.messageId, in: hit.chatId) }
                                }
                            )
                        )
                        .onAppear {
                            if hit.id == prefetchThresholdID || hit.id == lastHitID {
                                triggerMessageSearchPaginationIfNeeded(totalLoaded: messageHits.count)
                            }
                        }
                    }
                }

                if localMatches.isEmpty && matchingContacts.isEmpty && globalDialogs.isEmpty && messageHits.isEmpty && !store.isSidebarSearchingMessages {
                    VStack(spacing: GramgramSpacing.xs) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Text("No Results for \"\(trimmedSearchQuery)\"")
                            .font(GramgramTypography.rowTitle)
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Text("Search matches messages, chats, contacts, and public @usernames.")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(GramgramSpacing.xl)
                }
            }
        }
        .padding(.horizontal, GramgramSpacing.xs)
        .padding(.bottom, GramgramSpacing.sm)
    }

    private func formattedMessagesFoundTitle(count: Int) -> String {
        let formatted = count.formatted(.number)
        return count == 1 ? "1 message found" : "\(formatted) messages found"
    }

    private func triggerMessageSearchPaginationIfNeeded(totalLoaded: Int) {
        guard store.hasMoreSidebarSearchMessages else { return }
        let key = "page-\(totalLoaded)"
        if lastPaginatedSearchTailKey != key {
            lastPaginatedSearchTailKey = key
            Task { await store.loadMoreSidebarSearchMessages() }
        }
    }

    private func searchSectionLabel(_ title: String) -> some View {
        Text(title)
            .font(GramgramTypography.sectionLabel)
            .foregroundStyle(GramgramPalette.secondaryLabel)
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.top, GramgramSpacing.sm)
            .padding(.bottom, GramgramSpacing.xxs)
    }

    private func contactSearchRow(_ contact: TelegramUserProfile) -> some View {
        let avatarSlot = contact.avatarFileId.map { store.fileSlot(for: $0) }
        let resolvedAvatarURL = avatarSlot?.localURL ?? store.fileURL(for: contact.avatarFileId)

        return Button {
            let savedQuery = trimmedSearchQuery
            Task {
                if let chatId = await store.openPrivateChat(userId: contact.id) {
                    store.recordRecentSearchSelection(chatId: chatId, query: savedQuery)
                    store.selectedChatId = chatId
                    store.searchQuery = ""
                    isSidebarSearchFocused = false
                }
            }
        } label: {
            HStack(spacing: GramgramSpacing.xs) {
                Color.clear.frame(width: 10, height: 8)

                PeerAvatarView(
                    peerID: contact.id,
                    title: contact.fullName,
                    avatarURL: resolvedAvatarURL,
                    size: 40,
                    isOnline: contact.presence.isOnlineIndicatorVisible,
                    overridePalette: TelegramPeerColor(slot: contact.colorSlot),
                    isDecorative: true
                )
                .onAppear {
                    if resolvedAvatarURL == nil, let fid = contact.avatarFileId {
                        store.downloadFile(fileId: fid, priority: 32)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(contact.fullName)
                            .font(GramgramTypography.dialogRowTitle)
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)

                        if let customEmojiId = contact.emojiStatusCustomEmojiId {
                            CustomEmojiInlineIconView(
                                store: store,
                                customEmojiId: customEmojiId,
                                size: 13.5,
                                allowsAnimation: false
                            )
                        } else if contact.isPremium {
                            TelegramPremiumStarBadge(size: 12)
                        }
                    }

                    Text(contact.username.isEmpty ? contact.presence.subtitle : "@\(contact.username)")
                        .font(GramgramTypography.sidebarSecondary)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }

                Spacer()
            }
            .padding(.leading, 6)
            .padding(.trailing, GramgramSpacing.sm)
            .padding(.vertical, 8)
            .contentShape(.rect(cornerRadius: GramgramPalette.sidebarSelectionCornerRadius))
        }
        .buttonStyle(.plain)
    }

    private func makeDialogRow(
        for dialog: DialogSummary,
        in listContext: ChatListSelection,
        showsBottomSeparator: Bool
    ) -> DialogRowView {
        DialogRowView(
            dialog: dialog,
            isSelected: !store.isComposingNewMessage && store.selectedChatId == dialog.id,
            isPinned: dialog.isPinned(in: listContext),
            showsBottomSeparator: showsBottomSeparator,
            store: store,
            onSelect: {
                if !trimmedSearchQuery.isEmpty {
                    store.recordRecentSearchSelection(chatId: dialog.id, query: trimmedSearchQuery)
                }
                if store.isComposingNewMessage {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        store.cancelComposingNewMessage()
                    }
                }
                store.selectedChatId = dialog.id
            },
            onOpenStory: dialog.activeStoryState != .none ? {
                Task { await store.openStoriesForChat(dialog.id) }
            } : nil,
            onOpenWebApp: dialog.hasMainWebApp ? {
                store.selectedChatId = dialog.id
                let isDark = (colorScheme == .dark)
                Task {
                    await store.launchBotWebApp(
                        chatId: dialog.id,
                        botUserId: dialog.peerId,
                        isDark: isDark
                    )
                }
            } : nil,
            onTogglePin: {
                Task { await store.togglePinDialog(dialog.id, in: listContext) }
            },
            onMovePinUp: dialog.isPinned(in: listContext) ? {
                Task { await store.movePinnedDialog(dialog.id, direction: -1, in: listContext) }
            } : nil,
            onMovePinDown: dialog.isPinned(in: listContext) ? {
                Task { await store.movePinnedDialog(dialog.id, direction: 1, in: listContext) }
            } : nil,
            onToggleArchive: {
                Task { await store.toggleArchiveDialog(dialog.id) }
            },
            onToggleUnread: {
                Task { await store.toggleUnreadDialog(dialog.id) }
            },
            onToggleMute: {
                Task { await store.toggleMuteDialog(dialog.id) }
            },
            onCopyHandle: {
                store.copyToPasteboard(dialog.handle)
            },
            onInspectInfo: {
                store.selectedChatId = dialog.id
                store.isInspectorVisible = true
            },
            onExportHistory: {
                router.present(.exportChatHistory(chatId: dialog.id))
            },
            onClearHistory: {
                Task { await store.clearChatHistory(dialog.id) }
            },
            onLeaveChat: {
                Task { await store.leaveChat(dialog.id) }
            }
        )
    }

    private var emptyChatListPlaceholder: some View {
        VStack(spacing: GramgramSpacing.xs) {
            Image(systemName: store.selectedChatList == .archive ? "archivebox" : "bubble.left.and.bubble.right")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            Text(
                store.selectedChatList == .archive
                    ? "No Archived Chats"
                    : (store.sidebarQuickFilter != .all ? "No Matching Conversations" : "Loading Conversations…")
            )
            .font(GramgramTypography.rowTitle)
            .foregroundStyle(GramgramPalette.primaryLabel)

            if store.sidebarQuickFilter != .all || store.selectedChatList != .main {
                Button("Show All Messages") {
                    applyFilter(list: .main, quick: .all)
                }
                .buttonStyle(.link)
                .font(GramgramTypography.controlLabel)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, GramgramSpacing.xxl)
    }
}

/// Apple Messages Collapsed Avatar-Only Rail Row (`56 × 56pt` `#0A84FF` `14pt` squircle around `44pt` avatar — ).
private struct CompactAvatarRailRowView: View, Equatable {
    let dialog: DialogSummary
    let isSelected: Bool
    let isPinned: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onToggleArchive: () -> Void
    let onToggleUnread: () -> Void
    let onToggleMute: () -> Void
    let onInspectInfo: () -> Void
    let onClearHistory: () -> Void
    let onLeaveChat: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    nonisolated static func == (lhs: CompactAvatarRailRowView, rhs: CompactAvatarRailRowView) -> Bool {
        lhs.dialog == rhs.dialog
            && lhs.isSelected == rhs.isSelected
            && lhs.isPinned == rhs.isPinned
    }

    private var hasUnread: Bool {
        dialog.unreadCount > 0 || dialog.isMarkedAsUnread
    }

    var body: some View {
        let highContrast = contrast == .increased
        let selectionFill = GramgramPalette.sidebarSelectionFill(colorScheme: colorScheme, highContrast: highContrast)
        let cutoutColor: Color = isSelected
            ? selectionFill
            : (colorScheme == .dark ? Color(red: 0.12, green: 0.12, blue: 0.14) : .white)

        Button(action: onSelect) {
            ZStack {
                RoundedRectangle(
                    cornerRadius: GramgramPalette.compactRailSelectionCornerRadius,
                    style: .continuous
                )
                .fill(
                    isSelected
                        ? AnyShapeStyle(selectionFill)
                        : (isHovered ? AnyShapeStyle(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)) : AnyShapeStyle(.clear))
                )
                .frame(width: 56, height: 56)

                PeerAvatarView(
                    dialog: dialog,
                    avatarURL: dialog.avatarLocalURL,
                    size: 44,
                    badgeCutoutColor: cutoutColor,
                    isDecorative: true
                )
                .overlay(alignment: .topTrailing) {
                    if hasUnread && !isSelected {
                        Circle()
                            .fill(dialog.isMuted ? GramgramPalette.secondaryLabel : GramgramPalette.iMessageBlue)
                            .frame(width: 10, height: 10)
                            .overlay {
                                Circle()
                                    .strokeBorder(cutoutColor, lineWidth: 1.5)
                            }
                            .offset(x: 1, y: -1)
                    }
                }
            }
            .frame(width: 56, height: 56)
            .contentShape(.rect(cornerRadius: GramgramPalette.compactRailSelectionCornerRadius))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .help(
            dialog.formattedUnreadCount.isEmpty
                ? dialog.title
                : "\(dialog.title) (\(dialog.formattedUnreadCount))"
        )
        .contextMenu {
            Button(
                isPinned ? "Unpin Conversation" : "Pin Conversation",
                systemImage: isPinned ? "pin.slash" : "pin",
                action: onTogglePin
            )
            if dialog.kind != .savedMessages {
                Button(
                    dialog.isArchived ? "Unarchive Conversation" : "Archive Conversation",
                    systemImage: dialog.isArchived ? "tray.and.arrow.up" : "archivebox",
                    action: onToggleArchive
                )
            }
            Button(
                hasUnread ? "Mark as Read" : "Mark as Unread",
                systemImage: hasUnread ? "envelope.open" : "envelope.badge",
                action: onToggleUnread
            )
            if dialog.kind != .savedMessages {
                Button(
                    dialog.isMuted ? "Unmute Notifications" : "Mute Notifications",
                    systemImage: dialog.isMuted ? "bell" : "bell.slash",
                    action: onToggleMute
                )
            }
            Divider()
            Button("Conversation Info", systemImage: "info.circle", action: onInspectInfo)
            Divider()
            Button("Clear History…", systemImage: "trash", role: .destructive, action: onClearHistory)
            if dialog.kind.isGroupOrChannel {
                Button(
                    dialog.kind == .channel ? "Leave Channel…" : "Leave Group…",
                    systemImage: "rectangle.portrait.and.arrow.right",
                    role: .destructive,
                    action: onLeaveChat
                )
            }
        }
    }
}
