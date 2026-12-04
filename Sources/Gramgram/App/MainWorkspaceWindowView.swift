import AppKit
import SwiftUI

/// Primary resizable macOS 26 Tahoe workspace booting straight into the cached desktop workspace on Frame
/// 0 via `store.shouldPresentWorkspaceImmediately`, with floating inset Apple Messages Liquid Glass sidebars.
public struct MainWorkspaceWindowView: View {
    @Bindable public var store: GramgramStore
    @Bindable public var router: WorkspaceSheetRouter
    @Binding public var isSidebarVisible: Bool
    @Binding public var isSidebarCompact: Bool

    @AppStorage("gramgram.ui.sidebarWidth") private var sidebarWidth: Double = 300
    @AppStorage(WorkspaceRailPrefs.enabledKey) private var isRailEnabled = true
    @AppStorage(WorkspaceRailPrefs.sideKey) private var railSide = "right"
    @AppStorage(WorkspaceRailPrefs.labelsKey) private var railShowsLabels = false
    @State private var isForumTopicsColumnVisible = false
    @State private var appLock = AppLockManager.shared
    @State private var composerFocusTick: Int = 0

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        isSidebarVisible: Binding<Bool>,
        isSidebarCompact: Binding<Bool> = .constant(false)
    ) {
        self.store = store
        self.router = router
        self._isSidebarVisible = isSidebarVisible
        self._isSidebarCompact = isSidebarCompact
    }

    private var shouldShowWorkspace: Bool {
        store.shouldPresentWorkspaceImmediately && !AppWindowScreenshotExporter.isAuthCaptureOverrideEnabled
    }

    private var effectiveCompactSidebar: Bool {
        AppWindowScreenshotExporter.shared.isCompactSidebarOverride ?? isSidebarCompact
    }

    private var resolvedSidebarFrameWidth: CGFloat {
        effectiveCompactSidebar
            ? 76
            : CGFloat(min(380, max(240, sidebarWidth)))
    }

    public var body: some View {
        ZStack(alignment: .top) {
            GramgramPalette.conversationCanvas(
                colorScheme: colorScheme,
                highContrast: contrast == .increased
            )
            .ignoresSafeArea()

            // Full-window atmospheric Chat Backdrop underneath BOTH the floating Liquid Glass Sidebar and the floating Liquid.
            if shouldShowWorkspace,
               router.activeRailPage == nil,
               let activeDialogId = store.selectedChatId,
               let tintSlot = store.perChatBackdropTintByChatId[activeDialogId]
            {
                let stops = TelegramPeerColor(slot: tintSlot).monogramGradientStops(highContrast: false)
                let primaryTint = stops.first ?? GramgramPalette.iMessageBlue
                let secondaryTint = stops.last ?? primaryTint
                LinearGradient(
                    colors: [
                        primaryTint.opacity(colorScheme == .dark ? 0.24 : 0.14),
                        secondaryTint.opacity(colorScheme == .dark ? 0.12 : 0.07),
                        primaryTint.opacity(colorScheme == .dark ? 0.06 : 0.03)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.25), value: tintSlot)
            }

            if shouldShowWorkspace {
                authenticatedFloatingSplitWorkspace
                    .transition(.opacity)
            } else {
                TelegramAuthView(store: store)
                    .transition(.opacity)
            }

            if store.activeCall != nil && shouldShowWorkspace && AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                HStack {
                    Spacer()
                    ActiveCallOverlayView(store: store)
                        .padding(GramgramSpacing.md)
                        .padding(.top, 52)
                }
                .zIndex(20)
            }

            if store.activeStoryViewerPeerId != nil {
                LiquidGlassStoryViewerOverlay(store: store)
                    .zIndex(900)
            }

            if appLock.isLocked && shouldShowWorkspace {
                AppLockOverlayView(store: store)
                    .zIndex(2000)
            }
        }
        .environment(
            \.customEmojiImageLookup,
            CustomEmojiImageLookup(
                resolve: { id, pt in
                    CustomEmojiInlineIconView.cachedInlineImage(
                        store: store,
                        customEmojiId: id,
                        pointSize: pt
                    )
                },
                version: store.customEmojiRenderVersion
            )
        )
        .environment(
            \.animatedCustomEmojiFactory,
            AnimatedCustomEmojiViewFactory { id, pt in
                AnyView(
                    CustomEmojiInlineIconView(
                        store: store,
                        customEmojiId: id,
                        size: pt,
                        allowsAnimation: true
                    )
                )
            }
        )
        .background(MacWindowChromeConfigurator(
            trafficLightBaseX: (isRailEnabled && railSide == "left")
                ? WorkspaceRailPrefs.leftTrafficLightX(showsLabels: railShowsLabels)
                : 20
        ))
        .preferredColorScheme(AppWindowScreenshotExporter.shared.colorSchemeOverride)
        .ignoresSafeArea(.container, edges: .top)
        .animation(
            GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion),
            value: shouldShowWorkspace
        )
        .frame(minWidth: 820, minHeight: 540)
        .alert(
            store.activeNativeAlert?.title ?? "Gramgram",
            isPresented: Binding(
                get: { store.activeNativeAlert != nil },
                set: { if !$0 { store.activeNativeAlert = nil } }
            ),
            presenting: store.activeNativeAlert
        ) { _ in
            Button("OK", role: .cancel) {
                store.activeNativeAlert = nil
            }
        } message: { alert in
            Text(alert.message)
        }
        .sheet(item: unifiedWorkspaceSheetBinding) { sheet in
            unifiedWorkspaceSheetDestination(for: sheet)
        }
        .onChange(of: store.isMyProfilePresented) { _, presented in
            if presented {
                store.isMyProfilePresented = false
                if router.activeRailPage != .profile { router.showRailPage(.profile) }
            }
        }
        .onChange(of: store.selectedChatId) { _, id in
            if id != nil, router.activeRailPage != nil {
                withAnimation(.smooth(duration: 0.3)) { router.activeRailPage = nil }
            }
        }
        .onChange(of: store.isNewMessageSheetPresented) { _, presented in
            if presented {
                store.isNewMessageSheetPresented = false
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    if !isSidebarVisible { isSidebarVisible = true }
                    if isSidebarCompact { isSidebarCompact = false }
                    store.beginComposingNewMessage()
                }
            }
        }
        .onChange(of: store.activeCall) { _, _ in
            FloatingCallPanelController.shared.sync(with: store)
        }
        .onAppear {
            FloatingCallPanelController.shared.sync(with: store)
            AppWindowScreenshotExporter.shared.runIfRequested(store: store)
        }
    }

    // MARK: - Apple Messages Tahoe Floating Liquid Glass Split Workspace

    private var authenticatedFloatingSplitWorkspace: some View {
        HStack(spacing: 0) {
            if isRailEnabled && railSide == "left" {
                WorkspaceRailView(store: store, router: router)
                    .padding(.leading, 8)
                    .padding(.vertical, 8)
            }
            if isSidebarVisible {
                SidebarColumnView(
                    store: store,
                    router: router,
                    isCompactMode: effectiveCompactSidebar
                )
                .frame(width: router.activeRailPage == nil ? resolvedSidebarFrameWidth : 0)
                .clipped()
                .opacity(router.activeRailPage == nil ? 1 : 0)
                .allowsHitTesting(router.activeRailPage == nil)
                .padding(.leading, router.activeRailPage == nil ? 8 : 0)
                .padding(.vertical, 8)
                .overlay(alignment: .trailing) {
                  if router.activeRailPage == nil {
                    SidebarResizeDividerRepresentable(
                        sidebarLeadingInset: 8,
                        isCompact: effectiveCompactSidebar,
                        onDragWindowX: { proposedSidebarWidth in
                            handleSidebarDrag(proposedWidth: proposedSidebarWidth)
                        },
                        onDoubleClick: {
                            toggleSidebarCompactWithSpring()
                        }
                    )
                    .frame(width: 12)
                    .offset(x: 6)
                    .zIndex(50)
                  }
                }
                .zIndex(10)
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack {
                HStack(spacing: 0) {
                    ConversationDetailView(
                        store: store,
                        router: router,
                        composerFocusTick: $composerFocusTick,
                        isSidebarVisible: $isSidebarVisible,
                        isForumTopicsColumnVisible: $isForumTopicsColumnVisible
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if store.isInspectorVisible {
                        ChatInspectorColumnView(
                            store: store,
                            router: router,
                            isForumTopicsColumnVisible: $isForumTopicsColumnVisible
                        )
                        .frame(width: 304)
                        .padding(.trailing, 8)
                        .padding(.vertical, 8)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .opacity(router.activeRailPage == nil ? 1 : 0)
                .allowsHitTesting(router.activeRailPage == nil)

                if router.activeRailPage != nil {
                    WorkspaceRailPageHost(store: store, router: router)
                        .padding(8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if isRailEnabled && railSide == "right" {
                WorkspaceRailView(store: store, router: router)
                    .padding(.trailing, 8)
                    .padding(.vertical, 8)
                    .padding(.leading, store.isInspectorVisible ? 0 : 0)
            }
        }
        .animation(.snappy(duration: 0.25), value: isRailEnabled)
        .animation(.snappy(duration: 0.25), value: railSide)
    }

    private func handleSidebarDrag(proposedWidth: CGFloat) {
        if !isSidebarCompact {
            if proposedWidth < 156 {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    isSidebarCompact = true
                }
            } else {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    sidebarWidth = min(380, max(240, Double(proposedWidth)))
                }
            }
        } else {
            if proposedWidth > 132 {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                let expandedWidth = min(380, max(268, Double(proposedWidth)))
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    sidebarWidth = expandedWidth
                    isSidebarCompact = false
                }
            }
        }
    }

    private func toggleSidebarCompactWithSpring() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            if isSidebarCompact {
                if sidebarWidth < 240 {
                    sidebarWidth = 288
                }
                isSidebarCompact = false
            } else {
                isSidebarCompact = true
            }
        }
    }

    // MARK: - Single Unified Workspace Sheet Presenter (Eliminates Multi-SheetBridge Layout Crashes)

    private enum UnifiedWorkspaceSheet: Identifiable {
        case quickSwitcher
        case myProfile
        case postStory
        case sendGift(Int64)
        case receivedGift(ReceivedPeerGiftItem)
        case checkout(InvoiceCheckoutRequest)
        case adminEventLog(Int64)
        case webApp(ActiveWebAppSession)
        case forwardMessages
        case mediaEditor(MediaEditPayload)
        case subsystemModal(WorkspaceSheetRouter.ActiveModal)
        case stickerSetPreview(Int64)
        case manageBot(Int64)
        case addBotToGroup(Int64)
        case shareBotLink(ShareBotLinkTarget)
        case reportPeer(Int64)
        case joinChatPreview(PendingJoinChatPreviewInfo)
        case managePeerChat(ManagePeerChatTarget)
        case pollVoters(PollVotersTarget)
        case folderInvite(FolderInvitePreview)
        case scheduledMessages(Int64)
        case forumTopicEditor(Int64)
        case groupVoiceChat(Int64)
        case peerProfile(Int64)

        var id: String {
            switch self {
            case .quickSwitcher: return "quick-switcher"
            case .myProfile: return "my-profile"
            case .peerProfile(let uid): return "peer-profile-\(uid)"
            case .postStory: return "post-story"
            case .sendGift(let uid): return "send-gift-\(uid)"
            case .receivedGift(let gift): return "received-gift-\(gift.id)"
            case .checkout(let r): return r.id
            case .adminEventLog(let cid): return "admin-log-\(cid)"
            case .webApp(let s): return "webapp-\(s.id)"
            case .forwardMessages: return "forward-messages"
            case .mediaEditor(let p): return "media-edit-\(p.id)"
            case .subsystemModal(let m): return "modal-\(m.id)"
            case .stickerSetPreview(let sid): return "stickerset-\(sid)"
            case .manageBot(let uid): return "manage-bot-\(uid)"
            case .addBotToGroup(let uid): return "add-bot-group-\(uid)"
            case .shareBotLink(let t): return "share-bot-\(t.id)"
            case .reportPeer(let cid): return "report-peer-\(cid)"
            case .joinChatPreview(let p): return "join-preview-\(p.id)"
            case .managePeerChat(let m): return m.id
            case .pollVoters(let t): return t.id
            case .folderInvite(let p): return "folder-invite-\(p.link)"
            case .scheduledMessages(let cid): return "scheduled-\(cid)"
            case .forumTopicEditor(let cid): return "forum-topic-editor-\(cid)-\(storeTopicKey)"
            case .groupVoiceChat(let cid): return "group-voice-\(cid)"
            }
        }

        private var storeTopicKey: String {
            "edit"
        }
    }

    private var currentActiveWorkspaceSheet: UnifiedWorkspaceSheet? {
        if appLock.isLocked { return nil }
        if let voiceCid = store.activeGroupVoiceChatId {
            return .groupVoiceChat(voiceCid)
        }
        if let topicCid = store.forumTopicEditorChatId {
            return .forumTopicEditor(topicCid)
        }
        if let invite = store.pendingFolderInvite {
            return .folderInvite(invite)
        }
        if let pollTarget = store.pollVotersTarget {
            return .pollVoters(pollTarget)
        }
        if let schedCid = store.scheduledMessagesSheetChatId {
            return .scheduledMessages(schedCid)
        }
        if let manageChat = store.managePeerChatTarget {
            return .managePeerChat(manageChat)
        }
        if let preview = store.activeJoinChatPreview {
            return .joinChatPreview(preview)
        }
        if let shareTarget = store.shareBotLinkTarget {
            return .shareBotLink(shareTarget)
        }
        if let addBotUid = store.addBotToGroupTargetUserId {
            return .addBotToGroup(addBotUid)
        }
        if let manageBotUid = store.manageBotTargetUserId {
            return .manageBot(manageBotUid)
        }
        if let reportCid = store.reportTargetChatId {
            return .reportPeer(reportCid)
        }
        if let gift = store.inspectedReceivedGift {
            return .receivedGift(gift)
        }
        if let checkout = store.pendingCheckout {
            return .checkout(checkout)
        }
        if let uid = store.sendGiftTargetUserId {
            return .sendGift(uid)
        }
        if let cid = store.adminEventLogChatId {
            return .adminEventLog(cid)
        }
        if let setId = store.previewingStickerSetId {
            return .stickerSetPreview(setId)
        }
        if let payload = router.pendingMediaEdit {
            return .mediaEditor(payload)
        }
        if let session = store.activeWebAppSession {
            return .webApp(session)
        }
        if store.isForwardSheetPresented {
            return .forwardMessages
        }
        if store.isPostStorySheetPresented {
            return .postStory
        }
        if let peerUid = store.inspectedPeerUserId {
            return .peerProfile(peerUid)
        }
        if store.isQuickSwitcherPresented {
            return .quickSwitcher
        }
        if let modal = router.activeModal {
            return .subsystemModal(modal)
        }
        return nil
    }

    private var unifiedWorkspaceSheetBinding: Binding<UnifiedWorkspaceSheet?> {
        Binding(
            get: { currentActiveWorkspaceSheet },
            set: { newValue in
                guard newValue == nil, let dismissed = currentActiveWorkspaceSheet else { return }
                switch dismissed {
                case .quickSwitcher:
                    store.isQuickSwitcherPresented = false
                case .myProfile:
                    store.isMyProfilePresented = false
                case .peerProfile:
                    store.inspectedPeerUserId = nil
                case .postStory:
                    store.isPostStorySheetPresented = false
                case .sendGift:
                    store.sendGiftTargetUserId = nil
                case .receivedGift:
                    store.inspectedReceivedGift = nil
                case .checkout:
                    store.pendingCheckout = nil
                case .adminEventLog:
                    store.adminEventLogChatId = nil
                case .webApp:
                    store.activeWebAppSession = nil
                case .forwardMessages:
                    store.isForwardSheetPresented = false
                case .mediaEditor:
                    router.pendingMediaEdit = nil
                case .subsystemModal:
                    router.activeModal = nil
                case .stickerSetPreview:
                    store.dismissStickerSetPreview()
                case .manageBot:
                    store.manageBotTargetUserId = nil
                case .addBotToGroup:
                    store.addBotToGroupTargetUserId = nil
                case .shareBotLink:
                    store.shareBotLinkTarget = nil
                case .reportPeer:
                    store.reportTargetChatId = nil
                case .joinChatPreview:
                    store.activeJoinChatPreview = nil
                case .managePeerChat:
                    store.managePeerChatTarget = nil
                case .pollVoters:
                    store.pollVotersTarget = nil
                case .folderInvite:
                    store.pendingFolderInvite = nil
                case .scheduledMessages:
                    store.scheduledMessagesSheetChatId = nil
                case .forumTopicEditor:
                    store.forumTopicEditorChatId = nil
                    store.editingForumTopic = nil
                case .groupVoiceChat:
                    store.activeGroupVoiceChatId = nil
                }
            }
        )
    }

    @ViewBuilder
    private func unifiedWorkspaceSheetDestination(for sheet: UnifiedWorkspaceSheet) -> some View {
        switch sheet {
        case .quickSwitcher:
            QuickSwitcherSheetView(store: store)
        case .myProfile:
            MyProfileContactsSheetView(store: store)
        case .peerProfile(let uid):
            PeerContactsProfileSheetView(store: store, userId: uid)
        case .postStory:
            PostStorySheetView(store: store)
        case .sendGift(let uid):
            SendGiftCatalogSheetView(store: store, recipientUserId: uid)
        case .receivedGift(let gift):
            ReceivedGiftDetailSheetView(store: store, gift: gift)
        case .checkout(let request):
            InvoiceCheckoutSheet(store: store, request: request)
        case .adminEventLog(let cid):
            ChatAdminEventLogSheetView(store: store, chatId: cid)
        case .webApp(let session):
            BotMiniWebAppSheetView(store: store, session: session)
        case .forwardMessages:
            ForwardDestinationSheet(store: store, messagesToForward: store.forwardingMessages)
        case .mediaEditor(let payload):
            PreSendMediaEditorSheet(store: store, payload: payload)
        case .subsystemModal(let modal):
            TelegramSubsystemSheetView(store: store, sheet: modal.subsystemSheet)
        case .stickerSetPreview(let setId):
            StickerSetPreviewSheet(
                store: store,
                setId: setId,
                onDismiss: { store.dismissStickerSetPreview() }
            )
        case .manageBot(let uid):
            ManageOwnedBotSheetView(store: store, botUserId: uid)
        case .addBotToGroup(let uid):
            AddBotToGroupSheetView(store: store, botUserId: uid)
        case .shareBotLink(let target):
            ShareBotLinkPickerSheetView(
                store: store,
                botTitle: target.botTitle,
                botLinkURL: target.botLinkURL
            )
        case .reportPeer(let cid):
            ReportPeerSheetView(store: store, chatId: cid)
        case .joinChatPreview(let preview):
            JoinGroupOrChannelPreviewSheetView(store: store, preview: preview)
        case .managePeerChat(let target):
            ManageGroupAndChannelSheetView(store: store, target: target)
        case .pollVoters(let target):
            PollVotersSheetView(store: store, target: target)
        case .folderInvite(let preview):
            FolderInviteSheetView(store: store, preview: preview)
        case .scheduledMessages(let cid):
            ScheduledMessagesSheetView(store: store, chatId: cid)
        case .forumTopicEditor(let cid):
            ForumTopicEditorSheetView(store: store, chatId: cid, editingTopic: store.editingForumTopic)
        case .groupVoiceChat(let cid):
            GroupVoiceChatSheetView(store: store, chatId: cid)
        }
    }
}

// MARK: - AppKit Window-Coordinate Sidebar Resize Handle (`mouseDownCanMoveWindow == false`)

private struct SidebarResizeDividerRepresentable: NSViewRepresentable {
    let sidebarLeadingInset: CGFloat
    let isCompact: Bool
    let onDragWindowX: @MainActor (CGFloat) -> Void
    let onDoubleClick: @MainActor () -> Void

    func makeNSView(context: Context) -> DividerHandleNSView {
        let view = DividerHandleNSView()
        view.sidebarLeadingInset = sidebarLeadingInset
        view.isCompact = isCompact
        view.onDragWindowX = onDragWindowX
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: DividerHandleNSView, context: Context) {
        nsView.sidebarLeadingInset = sidebarLeadingInset
        nsView.isCompact = isCompact
        nsView.onDragWindowX = onDragWindowX
        nsView.onDoubleClick = onDoubleClick
    }

    final class DividerHandleNSView: NSView {
        var sidebarLeadingInset: CGFloat = 8
        var isCompact: Bool = false
        var onDragWindowX: (@MainActor (CGFloat) -> Void)?
        var onDoubleClick: (@MainActor () -> Void)?

        private var trackingAreaRef: NSTrackingArea?
        private var isDraggingDivider = false
        private var grabOffsetFromRightEdge: CGFloat = 0

        override var mouseDownCanMoveWindow: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingAreaRef {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingAreaRef = area
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.resizeLeftRight.set()
        }

        override func mouseEntered(with event: NSEvent) {
            NSCursor.resizeLeftRight.set()
        }

        override func mouseExited(with event: NSEvent) {
            if !isDraggingDivider {
                NSCursor.arrow.set()
            }
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount >= 2 {
                onDoubleClick?()
                return
            }
            isDraggingDivider = true
            let handleCenterInWindow = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil).x
            grabOffsetFromRightEdge = event.locationInWindow.x - handleCenterInWindow
            NSCursor.resizeLeftRight.push()
        }

        override func mouseDragged(with event: NSEvent) {
            guard isDraggingDivider else { return }
            let adjustedRightEdgeX = event.locationInWindow.x - grabOffsetFromRightEdge
            let proposedWidth = adjustedRightEdgeX - sidebarLeadingInset
            onDragWindowX?(proposedWidth)
        }

        override func mouseUp(with event: NSEvent) {
            if isDraggingDivider {
                isDraggingDivider = false
                NSCursor.pop()
            }
        }
    }
}
