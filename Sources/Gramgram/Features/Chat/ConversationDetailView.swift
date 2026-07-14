import AppKit
import SwiftUI

/// Center Apple Messages + Telegram Desktop conversation stage enforcing strict two-layer Liquid Glass discipline:
/// - **Content layer**: Calm iMessage canvas (`#161618` Dark / `#FFFFFF` Light), locked visit unread marker,
///   `Equatable` intrinsic-width & full-bleed mosaic bubbles (`0` `NSViewRepresentable`s and `0` `.onGeometryChange` per row),
///   and live Apple iMessage `•••` typing bubble.
/// - **Functional layer (`#100` Item 1)**: Sibling `ZStack` top & bottom Liquid Glass overlays (`sv.contentInsets == 0`!)
///   with measured `headerOverlayHeight` & `bottomOverlayHeight` applied directly inside `LazyVStack` so sending `"hi"`
///   ALWAYS lands 100% clear above the composer bar (Image 3) and opening `+` or `🙂` popovers NEVER jumps scroll (Image 4).
public struct ConversationDetailView: View {
    fileprivate struct TimelineCacheKey: Equatable {
        let chatId: Int64
        let openedLastReadInboxMessageId: Int64
        let openedUnreadCount: Int
        let messages: [ChatMessage]
    }

    @MainActor
    private final class TimelineMemoBox {
        var lastKey: TimelineCacheKey?
        var items: [ConversationDisplayItem] = []

        func resolve(for key: TimelineCacheKey) -> [ConversationDisplayItem] {
            if lastKey == key {
                return items
            }
            let built = ConversationTimelineBuilder.build(
                from: key.messages,
                lastReadInboxMessageId: key.openedLastReadInboxMessageId,
                unreadCount: key.openedUnreadCount
            )
            lastKey = key
            items = built
            return built
        }
    }

    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter
    @Binding public var composerFocusTick: Int
    @Binding public var isSidebarVisible: Bool
    @Binding public var isForumTopicsColumnVisible: Bool

    @State private var isNearBottom = true
    @State private var explicitBottomTrigger = 0
    @State private var headerOverlayHeight: CGFloat = 86
    @State private var bottomOverlayHeight: CGFloat = 62
    @State private var timelineMemo = TimelineMemoBox()
    @State private var rightClickRegistry = StageBubbleRightClickRegistry()
    @State private var activeContextOverlayTarget: MessageContextOverlayTarget?
    @State private var isDropTargeted = false
    @State private var composeTapTrigger = 0
    @State private var pinActionTrigger = 0
    @State private var searchDebounceTask: Task<Void, Never>?
    @FocusState private var isSearchFieldFocused: Bool
    @Namespace private var detailGlassNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let isHeadlessCapture = AppWindowScreenshotExporter.isCaptureEnvironmentEnabled

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        composerFocusTick: Binding<Int> = .constant(0),
        isSidebarVisible: Binding<Bool> = .constant(true),
        isForumTopicsColumnVisible: Binding<Bool> = .constant(false)
    ) {
        self.store = store
        self.router = router
        self._composerFocusTick = composerFocusTick
        self._isSidebarVisible = isSidebarVisible
        self._isForumTopicsColumnVisible = isForumTopicsColumnVisible
    }

    private var canvasColor: Color {
        GramgramPalette.conversationCanvas(
            colorScheme: colorScheme,
            highContrast: contrast == .increased
        )
    }

    public var body: some View {
        ZStack {
            Color.clear
                .ignoresSafeArea()

            if store.isComposingNewMessage {
                NewMessageComposeStageView(
                    store: store,
                    router: router,
                    isSidebarVisible: $isSidebarVisible,
                    composerFocusTick: $composerFocusTick
                )
                .transition(.opacity)
            } else if let dialog = store.selectedDialog {
                HStack(spacing: 0) {
                    if dialog.isForum && isForumTopicsColumnVisible && !store.activeForumTopics.isEmpty {
                        ForumTopicsSideColumnView(
                            store: store,
                            isVisible: $isForumTopicsColumnVisible
                        )
                        .padding(.leading, isSidebarVisible ? 4 : 8)
                        .padding(.vertical, 8)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    activeConversationBody(for: dialog)
                }
                .task(id: dialog.id) {
                    if dialog.isForum {
                        await store.loadForumTopics(for: dialog.id)
                    }
                    if dialog.kind == .savedMessages {
                        await store.loadSavedMessagesReactionTags()
                    }
                }
            } else {
                emptySelectionStage
            }

            if isDropTargeted {
                finderDropOverlay
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty, store.selectedChatId != nil else { return false }
            let imageOrVideoExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "mp4", "mov"]
            if NSEvent.modifierFlags.contains(.option),
               let chatId = store.selectedChatId,
               urls.contains(where: { imageOrVideoExtensions.contains($0.pathExtension.lowercased()) }) {
                let staged = urls.map { (try? GramgramStore.stageUploadFile($0)) ?? $0 }
                router.presentMediaEditor(
                    chatId: chatId,
                    urls: staged,
                    initialCaption: store.composerText
                )
            } else {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.sendDroppedFiles(urls)
                }
            }
            return true
        } isTargeted: { targeted in
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                isDropTargeted = targeted
            }
        }
    }

    // MARK: - Active 120fps Conversation Timeline (Sibling `ZStack` Overlays, `sv.contentInsets == 0`)

    @ViewBuilder
    private func activeConversationBody(for dialog: DialogSummary) -> some View {
        let messages = store.activeMessages
        let currentKey = TimelineCacheKey(
            chatId: dialog.id,
            openedLastReadInboxMessageId: store.activeChatOpenedLastReadInboxId,
            openedUnreadCount: store.activeChatOpenedUnreadCount,
            messages: messages
        )
        let timelineItems = timelineMemo.resolve(for: currentKey)
        let showsFloatingForumStrip = dialog.isForum && !store.activeForumTopics.isEmpty && !isForumTopicsColumnVisible

        if isHeadlessCapture {
            let topClearance: CGFloat = 96
                + (showsFloatingForumStrip ? 40 : 0)
                + (store.pinnedMessageInActiveDialog != nil ? 42 : 0)
                + (store.isInChatSearchVisible ? 42 : 0)
            let bottomClearance: CGFloat = 82
                + ((store.activeReplyTarget != nil || store.editingMessageId != nil) ? 48 : 0)

            ZStack {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)

                        if timelineItems.isEmpty {
                            emptyConversationHistoryNotice(for: dialog)
                        } else {
                            ForEach(Array(timelineItems.suffix(6))) { item in
                                renderTimelineItem(item, dialog: dialog, isMultiAuthor: dialog.kind.isGroupOrChannel)
                            }
                        }
                    }
                    .padding(.horizontal, GramgramSpacing.md)
                    .frame(
                        width: geo.size.width,
                        height: max(120, geo.size.height - topClearance - bottomClearance),
                        alignment: .bottom
                    )
                    .clipped()
                    .padding(.top, topClearance)
                    .padding(.bottom, bottomClearance)
                }

                VStack(spacing: 0) {
                    floatingAppleMessagesHeaderOverlay(for: dialog, showsForumStrip: showsFloatingForumStrip)
                    Spacer(minLength: 0)
                    bottomAccessoryAndComposerOverlay(for: dialog, messages: messages)
                }
            }
            .coordinateSpace(name: "conversation-stage")
        } else {
            ZStack {
                conversationScrollCore(
                    dialog: dialog,
                    messages: messages,
                    timelineItems: timelineItems,
                    topClearance: headerOverlayHeight + 14,
                    bottomClearance: bottomOverlayHeight + 16
                )

                StageRightClickMonitorRepresentable(
                    registry: rightClickRegistry,
                    isSelectionMode: store.isSelectingMessages,
                    onRightClickCluster: { targetMessages, stagePoint in
                        rightClickRegistry.isOverlayCurrentlyPresented = true
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            activeContextOverlayTarget = MessageContextOverlayTarget(
                                messages: targetMessages,
                                anchorPoint: stagePoint,
                                isForumChat: dialog.isForum
                            )
                        }
                    }
                )
                .allowsHitTesting(false)
                .zIndex(1)
            }
            .overlay(alignment: .top) {
                floatingAppleMessagesHeaderOverlay(for: dialog, showsForumStrip: showsFloatingForumStrip)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { measuredHeight in
                        if measuredHeight > 20 && abs(headerOverlayHeight - measuredHeight) > 1.5 {
                            DispatchQueue.main.async {
                                if abs(headerOverlayHeight - measuredHeight) > 1.5 {
                                    headerOverlayHeight = measuredHeight
                                }
                            }
                        }
                    }
            }
            .overlay(alignment: .bottom) {
                bottomAccessoryAndComposerOverlay(for: dialog, messages: messages)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { measuredHeight in
                        let previousHeight = bottomOverlayHeight
                        if measuredHeight > 20 && abs(previousHeight - measuredHeight) > 1.5 {
                            DispatchQueue.main.async {
                                let prev = bottomOverlayHeight
                                if abs(prev - measuredHeight) > 1.5 {
                                    bottomOverlayHeight = measuredHeight
                                    if isNearBottom && measuredHeight > prev && !store.isUserLiveScrolling {
                                        explicitBottomTrigger &+= 1
                                    }
                                }
                            }
                        }
                    }
            }
            .overlay {
                if let overlayTarget = activeContextOverlayTarget {
                    MessageContextReactionOverlayView(
                        target: overlayTarget,
                        store: store,
                        onReply: { targetMsg in
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.beginReply(to: targetMsg)
                                composerFocusTick &+= 1
                            }
                        },
                        onEdit: { targetMsg in
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.beginEditing(targetMsg)
                                composerFocusTick &+= 1
                            }
                        },
                        onDismiss: {
                            rightClickRegistry.isOverlayCurrentlyPresented = false
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                activeContextOverlayTarget = nil
                            }
                        }
                    )
                    .transition(.opacity)
                    .zIndex(500)
                }
            }
            .coordinateSpace(name: "conversation-stage")
            .onChange(of: activeContextOverlayTarget) { _, next in
                rightClickRegistry.isOverlayCurrentlyPresented = (next != nil)
            }
            .onChange(of: dialog.id) { _, _ in
                activeContextOverlayTarget = nil
                rightClickRegistry.isOverlayCurrentlyPresented = false
                rightClickRegistry.clearAll()
            }
            .onChange(of: store.selectedForumTopicId) { _, _ in
                activeContextOverlayTarget = nil
                rightClickRegistry.isOverlayCurrentlyPresented = false
                rightClickRegistry.clearAll()
            }
        }
    }

    private func conversationScrollCore(
        dialog: DialogSummary,
        messages: [ChatMessage],
        timelineItems: [ConversationDisplayItem],
        topClearance: CGFloat,
        bottomClearance: CGFloat
    ) -> some View {
        let isMultiAuthor = dialog.kind.isGroupOrChannel
        let tailMessage = messages.last
        let tailId = tailMessage?.id
        let scrollIdentity = "\(dialog.id)-\(store.selectedForumTopicId ?? 0)"

        return ScrollViewReader { scrollProxy in
            let baseScroll = ScrollView {
                scrollTimelineLazyStack(
                    dialog: dialog,
                    messages: messages,
                    timelineItems: timelineItems,
                    isMultiAuthor: isMultiAuthor,
                    tailMessage: tailMessage,
                    topClearance: topClearance,
                    bottomClearance: bottomClearance
                )
            }
            .id(scrollIdentity)

            attachScrollLifecycleObservers(
                to: baseScroll,
                scrollProxy: scrollProxy,
                messages: messages,
                timelineItems: timelineItems,
                tailId: tailId
            )
        }
    }

    private func scrollTimelineLazyStack(
        dialog: DialogSummary,
        messages: [ChatMessage],
        timelineItems: [ConversationDisplayItem],
        isMultiAuthor: Bool,
        tailMessage: ChatMessage?,
        topClearance: CGFloat,
        bottomClearance: CGFloat
    ) -> some View {
        LazyVStack(spacing: 0) {
            if store.isLoadingOlderMessages && !messages.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
            }

            if timelineItems.isEmpty {
                emptyConversationHistoryNotice(for: dialog)
            } else {
                ForEach(timelineItems) { item in
                    renderTimelineItem(item, dialog: dialog, isMultiAuthor: isMultiAuthor)
                        .id(item.id)
                }
            }

            Color.clear
                .frame(height: 1)
                .id("conversation-bottom-anchor")
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.top, topClearance)
        .padding(.bottom, bottomClearance)
        .background {
            ChatScrollCoordinatorRepresentable(
                chatId: dialog.id,
                topicId: store.selectedForumTopicId,
                chatScrollGeneration: store.activeChatScrollGeneration,
                historyPrependGeneration: store.historyPrependGeneration,
                outgoingSendScrollTrigger: store.outgoingSendScrollTrigger,
                highlightedMessageId: store.highlightedMessageId,
                isInitialHistorySettled: store.isInitialHistorySettled,
                canLoadOlderMessages: store.canLoadOlderMessages,
                isLoadingOlderMessages: store.isLoadingOlderMessages,
                messageCount: messages.count,
                tailMessageId: tailMessage?.id,
                tailMessageIsOutgoing: tailMessage?.isOutgoing ?? false,
                explicitBottomTrigger: explicitBottomTrigger,
                onNearBottomChanged: { nowNearBottom in
                    if isNearBottom != nowNearBottom {
                        isNearBottom = nowNearBottom
                    }
                    if nowNearBottom && !store.isUserLiveScrolling {
                        markRecentIncomingViewed(in: store.activeMessages)
                    }
                },
                onLiveScrollStateChanged: { liveScrolling in
                    store.isUserLiveScrolling = liveScrolling
                    if !liveScrolling && isNearBottom {
                        markRecentIncomingViewed(in: store.activeMessages)
                    }
                },
                onLoadOlderMessages: {
                    await store.loadOlderMessages()
                }
            )
            .frame(width: 0, height: 0)
        }
    }

    private func attachScrollLifecycleObservers<Content: View>(
        to content: Content,
        scrollProxy: ScrollViewProxy,
        messages: [ChatMessage],
        timelineItems: [ConversationDisplayItem],
        tailId: Int64?
    ) -> some View {
        content
            .onAppear {
                markRecentIncomingViewed(in: messages)
            }
            .onDisappear {
                if store.isUserLiveScrolling {
                    store.isUserLiveScrolling = false
                }
            }
            .onChange(of: store.activeChatScrollGeneration) { _, _ in
                isNearBottom = true
                activeContextOverlayTarget = nil
                rightClickRegistry.isOverlayCurrentlyPresented = false
            }
            .onChange(of: store.outgoingSendScrollTrigger) { _, _ in
                isNearBottom = true
            }
            .onChange(of: explicitBottomTrigger) { _, _ in
                isNearBottom = true
            }
            .onChange(of: store.isInitialHistorySettled) { _, settled in
                if settled && isNearBottom && !store.isUserLiveScrolling {
                    markRecentIncomingViewed(in: messages)
                }
            }
            .onChange(of: tailId) { _, _ in
                if store.isInitialHistorySettled && isNearBottom {
                    markRecentIncomingViewed(in: messages)
                }
            }
            .onChange(of: store.highlightedMessageId) { _, highlightedId in
                guard let highlightedId else { return }
                let targetClusterId = timelineItems.first(where: { $0.contains(messageId: highlightedId) })?.id
                    ?? highlightedId
                DispatchQueue.main.async {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        scrollProxy.scrollTo(targetClusterId, anchor: .center)
                    }
                }
            }
            .onChange(of: store.isInChatSearchVisible) { _, visible in
                if visible {
                    isSearchFieldFocused = true
                }
            }
    }

    private func scrollToBottomWithoutAnimation(_ scrollProxy: ScrollViewProxy) {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            scrollProxy.scrollTo("conversation-bottom-anchor", anchor: .bottom)
        }
    }

    private func scrollToBottomSmoothly(_ scrollProxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) {
            scrollProxy.scrollTo("conversation-bottom-anchor", anchor: .bottom)
        }
    }

    private func renderTimelineItem(
        _ item: ConversationDisplayItem,
        dialog: DialogSummary,
        isMultiAuthor: Bool
    ) -> some View {
        VStack(spacing: 0) {
            switch item {
            case .unreadDivider(_, let count):
                unreadMessagesDivider(count: count)

            case .messageCluster(
                let clusterMessages,
                let isFirstInGroup,
                let isLastInGroup,
                let showsDateHeader,
                let isLatestOutgoingInChat
            ):
                let isHighlighted = store.highlightedMessageId.map { targetId in
                    clusterMessages.contains { $0.id == targetId }
                } ?? false
                let isSelectionMode = store.isSelectingMessages
                let isSelectedForBatch = isSelectionMode && clusterMessages.contains { msg in
                    store.selectedMessageIds.contains(msg.id)
                }
                let isDisintegrating = !store.deletingMessageIds.isEmpty && clusterMessages.contains { msg in
                    store.deletingMessageIds.contains(msg.id)
                }
                let isRecentlySentEntrance = (!store.recentlySentRenderIds.isEmpty || !store.recentlyReceivedRenderIds.isEmpty)
                    && clusterMessages.contains { msg in
                        store.recentlySentRenderIds.contains(msg.stableRenderIdentity)
                            || store.recentlySentRenderIds.contains(msg.id)
                            || store.recentlyReceivedRenderIds.contains(msg.stableRenderIdentity)
                            || store.recentlyReceivedRenderIds.contains(msg.id)
                    }
                let primaryTranslated: String? = store.translatedTextByMessageId.isEmpty
                    ? nil
                    : clusterMessages.first.flatMap { store.translatedTextByMessageId[$0.id] }

                EquatableView(
                    content: MessageBubbleRowView(
                        messages: clusterMessages,
                        isFirstInGroup: isFirstInGroup,
                        isLastInGroup: isLastInGroup,
                        showsDateHeader: showsDateHeader,
                        isLatestOutgoingInChat: isLatestOutgoingInChat,
                        isGroupOrChannel: isMultiAuthor,
                        isForumChat: dialog.isForum,
                        selectedForumTopicId: store.selectedForumTopicId,
                        isHighlighted: isHighlighted,
                        isSelectionMode: isSelectionMode,
                        isSelectedForBatch: isSelectedForBatch,
                        isDisintegrating: isDisintegrating,
                        isRecentlySentEntrance: isRecentlySentEntrance,
                        translatedText: primaryTranslated,
                        showCompactTimestamps: store.showCompactTimestamps,
                        chatHandle: dialog.handle,
                        store: store,
                        router: router,
                        rightClickRegistry: rightClickRegistry,
                        onReply: { target in
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.beginReply(to: target)
                                composerFocusTick &+= 1
                            }
                        },
                        onEdit: { target in
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.beginEditing(target)
                                composerFocusTick &+= 1
                            }
                        },
                        onJumpToMessage: { msgId, targetChatId in
                            Task { await store.jumpToMessage(msgId, in: targetChatId) }
                        },
                        onOpenComments: { channelPost in
                            store.activeCommentsChannelPost = channelPost
                        }
                    )
                )
            }
        }
    }


}
