import AppKit
import SwiftUI

/// Center Apple Messages + Telegram Desktop conversation stage enforcing strict two-layer Liquid Glass discipline.
public struct ConversationDetailView: View {
    fileprivate struct TimelineCacheKey: Equatable {
        let chatId: Int64
        let openedLastReadInboxMessageId: Int64
        let openedUnreadCount: Int
        let messagesVersion: UInt64
        let messageCount: Int
        let firstMessageId: Int64
        let lastMessageId: Int64
    }

    @MainActor
    private final class TimelineMemoBox {
        var lastKey: TimelineCacheKey?
        var items: [ConversationDisplayItem] = []

        func resolve(for key: TimelineCacheKey, messages: [ChatMessage]) -> [ConversationDisplayItem] {
            if lastKey == key {
                return items
            }
            let built = ConversationTimelineBuilder.build(
                from: messages,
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
    @State private var isJumpCalendarPresented = false
    @State private var jumpCalendarDate = Date()
    @State private var isPinnedMessagesListPresented = false
    @State private var stageEntranceOpacity: Double = 1.0
    @State private var stageEntranceOffsetY: CGFloat = 0
    @State private var stageEntranceOffsetX: CGFloat = 0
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

                    ZStack {
                        let isShowingInlineComments = (store.activeCommentsChannelPost?.chatId == dialog.id)

                        activeConversationBody(for: dialog)
                            .opacity(isShowingInlineComments ? 0 : 1)
                            .offset(x: (isShowingInlineComments && !reduceMotion) ? -24 : 0)
                            .allowsHitTesting(!isShowingInlineComments)
                            .accessibilityHidden(isShowingInlineComments)

                        if let commentPost = store.activeCommentsChannelPost, commentPost.chatId == dialog.id {
                            ChannelCommentsInlineStageView(
                                store: store,
                                router: router,
                                channelDialog: dialog,
                                channelPost: commentPost
                            )
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .asymmetric(
                                        insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .move(edge: .trailing).combined(with: .opacity)
                                    )
                            )
                            .zIndex(420)
                        }
                    }
                    .clipped()
                }
                .task(id: dialog.id) {
                    if dialog.isForum {
                        await store.loadForumTopics(for: dialog.id)
                    }
                    if dialog.kind == .savedMessages {
                        await store.loadSavedMessagesReactionTags()
                        await store.loadSavedMessagesTopics()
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
            guard !urls.isEmpty, let chatId = store.selectedChatId else { return false }
            let validURLs = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !validURLs.isEmpty else { return false }
            let perms = store.effectivePermissions(for: chatId)
            guard perms.canSendPhotos || perms.canSendVideos || perms.canSendDocuments else {
                store.presentNativeAlert(
                    title: "Media Restricted",
                    message: "Sending files or photos is restricted in this conversation."
                )
                return false
            }
            // `tdesktop` `ShowSendFilesBox`: dropping images/videos/files opens the Pre-Send Preview Card so the user can.
            let staged = validURLs.map { (try? GramgramStore.stageUploadFile($0)) ?? $0 }
            let initialCap = store.composerText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !initialCap.isEmpty {
                store.composerText = ""
            }
            router.presentMediaEditor(
                chatId: chatId,
                urls: staged,
                initialCaption: initialCap,
                replyToMessageId: store.activeReplyTarget?.messageId
            )
            return true
        } isTargeted: { targeted in
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                isDropTargeted = targeted
            }
        }
        .onCopyCommand {
            guard store.isSelectingMessages,
                  let cid = store.selectedChatId,
                  !store.effectivePermissions(for: cid).hasProtectedContent
            else { return [] }
            let selected = store.activeMessages.filter { store.selectedMessageIds.contains($0.id) }
            let joined = selected.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
            guard !joined.isEmpty else { return [] }
            store.presentToast("Copied \(selected.count) message\(selected.count == 1 ? "" : "s")", kind: .copied)
            return [NSItemProvider(object: joined as NSString)]
        }
    }

    // MARK: - Active 120fps Conversation Timeline (Sibling `ZStack` Overlays, `sv.contentInsets == 0`)

    @ViewBuilder
    private func activeConversationBody(for dialog: DialogSummary) -> some View {
        let messages = store.activeMessages
        let currentKey = TimelineCacheKey(
            chatId: dialog.id,
            openedLastReadInboxMessageId: store.selectedForumTopicId == nil ? store.activeChatOpenedLastReadInboxId : 0,
            openedUnreadCount: store.selectedForumTopicId == nil ? store.activeChatOpenedUnreadCount : 0,
            messagesVersion: store.activeMessagesVersion,
            messageCount: messages.count,
            firstMessageId: messages.first?.id ?? 0,
            lastMessageId: messages.last?.id ?? 0
        )
        let timelineItems = timelineMemo.resolve(for: currentKey, messages: messages)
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
                    store: store,
                    registry: rightClickRegistry,
                    isSelectionMode: store.isSelectingMessages || store.activeCommentsChannelPost != nil,
                    onRightClickCluster: { targetMessages, stagePoint, screenPoint, _, selectedQuote in
                        rightClickRegistry.isOverlayCurrentlyPresented = true
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            activeContextOverlayTarget = MessageContextOverlayTarget(
                                messages: targetMessages,
                                anchorPoint: stagePoint,
                                anchorScreenPoint: screenPoint,
                                isForumChat: dialog.isForum,
                                preselectedQuoteText: selectedQuote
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
                if let burst = store.activeCelebrationEffectBurst, !reduceMotion {
                    CelebrationEmojiEffectsOverlayView(
                        burstID: burst.id,
                        emoji: burst.emoji,
                        startDate: burst.date,
                        onComplete: {
                            if store.activeCelebrationEffectBurst?.id == burst.id {
                                store.activeCelebrationEffectBurst = nil
                            }
                        }
                    )
                    .zIndex(480)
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
                if !reduceMotion {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        stageEntranceOpacity = 0.88
                        stageEntranceOffsetY = 5
                        stageEntranceOffsetX = 0
                    }
                    withAnimation(.easeOut(duration: 0.16)) {
                        stageEntranceOpacity = 1.0
                        stageEntranceOffsetY = 0
                    }
                }
            }
            .onChange(of: store.selectedForumTopicId) { oldTopic, nextTopic in
                activeContextOverlayTarget = nil
                rightClickRegistry.isOverlayCurrentlyPresented = false
                rightClickRegistry.clearAll()
                // `tdesktop` `Window::SectionShow::Way::Forward`: pure GPU-composited 120Hz directional slide-fade on the single.
                if !reduceMotion && oldTopic != nextTopic {
                    let deltaX: CGFloat = (nextTopic != nil) ? 14 : -14
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        stageEntranceOpacity = 0.88
                        stageEntranceOffsetX = deltaX
                        stageEntranceOffsetY = 0
                    }
                    withAnimation(.spring(duration: 0.22, bounce: 0.0)) {
                        stageEntranceOpacity = 1.0
                        stageEntranceOffsetX = 0
                    }
                }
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
            .opacity(stageEntranceOpacity)
            .offset(x: stageEntranceOffsetX, y: stageEntranceOffsetY)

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
        let showsSkeletonPlaceholders = timelineItems.isEmpty
            && !store.isInitialHistorySettled
            && (dialog.lastMessageId != nil || dialog.unreadCount > 0)

        return LazyVStack(spacing: 0) {
            if showsSkeletonPlaceholders {
                TDesktopConversationSkeletonView(
                    isGroupOrChannel: isMultiAuthor && dialog.kind != .channel,
                    isChannel: dialog.kind == .channel
                )
                .transition(.opacity)
            } else if timelineItems.isEmpty {
                emptyConversationHistoryNotice(for: dialog)
                    .transition(.opacity)
            } else {
                ForEach(Array(timelineItems.enumerated()), id: \.element.id) { idx, item in
                    let currPhotoSelected = isSelectedPhotoOrMediaTimelineItem(item)
                    let connectsTop = currPhotoSelected && idx > 0 && isSelectedPhotoOrMediaTimelineItem(timelineItems[idx - 1])
                    let connectsBottom = currPhotoSelected && (idx + 1 < timelineItems.count) && isSelectedPhotoOrMediaTimelineItem(timelineItems[idx + 1])

                    renderTimelineItem(
                        item,
                        dialog: dialog,
                        isMultiAuthor: isMultiAuthor,
                        connectsSelectionTop: connectsTop,
                        connectsSelectionBottom: connectsBottom
                    )
                    .id(item.id)
                }
            }

            Color.clear
                .frame(height: 1)
                .id("conversation-bottom-anchor")
        }
        .animation(.easeOut(duration: 0.16), value: showsSkeletonPlaceholders)
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.top, topClearance)
        .padding(.bottom, bottomClearance)
        .background {
            ChatScrollCoordinatorRepresentable(
                store: store,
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
                    if nowNearBottom {
                        store.clearReplyReturnStackAtBottomIfNeeded(for: dialog.id)
                        if !store.isUserLiveScrolling {
                            markRecentIncomingViewed(in: store.activeMessages)
                        }
                    }
                },
                onLiveScrollStateChanged: { liveScrolling in
                    store.isUserLiveScrolling = liveScrolling
                    if !liveScrolling && isNearBottom {
                        store.clearReplyReturnStackAtBottomIfNeeded(for: dialog.id)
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
                let hasSavedAnchor = (store.selectedForumTopicId == nil)
                    && ((store.readingAnchorsByChatId[store.selectedChatId ?? 0]?.distFromBottom ?? 0) > 200)
                if hasSavedAnchor {
                    isNearBottom = false
                } else {
                    markRecentIncomingViewed(in: messages)
                }
            }
            .onDisappear {
                if store.isUserLiveScrolling {
                    store.isUserLiveScrolling = false
                }
            }
            .onChange(of: store.activeChatScrollGeneration) { _, _ in
                let hasSavedAnchor = (store.selectedForumTopicId == nil)
                    && ((store.readingAnchorsByChatId[store.selectedChatId ?? 0]?.distFromBottom ?? 0) > 200)
                isNearBottom = !hasSavedAnchor
                activeContextOverlayTarget = nil
                rightClickRegistry.isOverlayCurrentlyPresented = false
            }
            .onChange(of: store.silentRestoreAnchorTrigger) { _, _ in
                guard let anchorMsgId = store.silentRestoreAnchorMessageId else { return }
                let targetClusterId = timelineMemo.items.first(where: { $0.contains(messageId: anchorMsgId) })?.id
                    ?? timelineItems.first(where: { $0.contains(messageId: anchorMsgId) })?.id
                    ?? anchorMsgId
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollProxy.scrollTo(targetClusterId, anchor: .center)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                    var tx2 = Transaction()
                    tx2.disablesAnimations = true
                    withTransaction(tx2) {
                        scrollProxy.scrollTo(targetClusterId, anchor: .center)
                    }
                }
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
            .onChange(of: store.jumpScrollTrigger) { _, _ in
                guard let highlightedId = store.highlightedMessageId else { return }
                if let cid = store.selectedChatId, store.detachedSliceChatIds.contains(cid) {
                    isNearBottom = false
                }
                let resolveClusterId: () -> Int64 = {
                    let liveItems = timelineMemo.items
                    return liveItems.first(where: { $0.contains(messageId: highlightedId) })?.id
                        ?? timelineItems.first(where: { $0.contains(messageId: highlightedId) })?.id
                        ?? highlightedId
                }
                let initialTargetId = resolveClusterId()

                if store.isJumpTargetFarTeleport || reduceMotion {
                    // C++ `tdesktop` `ListWidget::showAroundPosition`: Multi-pass zero-offscreen-row center anchor so LazyVStack lands.
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        scrollProxy.scrollTo(initialTargetId, anchor: .center)
                    }
                    DispatchQueue.main.async {
                        var settleTx = Transaction()
                        settleTx.disablesAnimations = true
                        withTransaction(settleTx) {
                            scrollProxy.scrollTo(resolveClusterId(), anchor: .center)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                            var finalTx = Transaction()
                            finalTx.disablesAnimations = true
                            withTransaction(finalTx) {
                                scrollProxy.scrollTo(resolveClusterId(), anchor: .center)
                            }
                        }
                    }
                } else {
                    DispatchQueue.main.async {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.90)) {
                            scrollProxy.scrollTo(resolveClusterId(), anchor: .center)
                        }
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

    private func isSelectedPhotoOrMediaTimelineItem(_ item: ConversationDisplayItem) -> Bool {
        guard store.isSelectingMessages, !store.selectedMessageIds.isEmpty else { return false }
        guard case .messageCluster(let msgs, _, _, _, _) = item else { return false }
        let isSelected = msgs.contains { store.selectedMessageIds.contains($0.id) }
        guard isSelected else { return false }
        return msgs.contains { msg in
            switch msg.content {
            case .photo, .video, .animation:
                return true
            default:
                return false
            }
        }
    }

    private struct LiveTimelineClusterRow: View {
        @Bindable var store: GramgramStore
        let router: WorkspaceSheetRouter
        let rightClickRegistry: StageBubbleRightClickRegistry?
        let dialog: DialogSummary
        let isMultiAuthor: Bool
        let clusterMessages: [ChatMessage]
        let isFirstInGroup: Bool
        let isLastInGroup: Bool
        let showsDateHeader: String?
        let isLatestOutgoingInChat: Bool
        let connectsSelectionTop: Bool
        let connectsSelectionBottom: Bool
        let onReply: (ChatMessage) -> Void
        let onEdit: (ChatMessage) -> Void
        let onJumpToMessage: (Int64, Int64?) -> Void
        let onOpenComments: (ChatMessage) -> Void

        var body: some View {
            let selectionActive = store.isSelectingMessages
            let selectedIds = selectionActive ? store.selectedMessageIds : []
            let deletingIds = store.deletingMessageIds
            let highlightedId = store.highlightedMessageId
            let translatedMap = store.translatedTextByMessageId

            let isHighlighted = highlightedId.map { targetId in
                clusterMessages.contains { $0.id == targetId }
            } ?? false
            let isSelectedForBatch = selectionActive && clusterMessages.contains { msg in
                selectedIds.contains(msg.id)
            }
            let isDisintegrating = !deletingIds.isEmpty && clusterMessages.contains { msg in
                deletingIds.contains(msg.id)
            }
            let primaryTranslated: String? = translatedMap.isEmpty
                ? nil
                : clusterMessages.first.flatMap { translatedMap[$0.id] }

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
                    isSelectionMode: selectionActive,
                    isSelectedForBatch: isSelectedForBatch,
                    connectsSelectionTop: connectsSelectionTop,
                    connectsSelectionBottom: connectsSelectionBottom,
                    isDisintegrating: isDisintegrating,
                    isRecentlySentEntrance: false,
                    translatedText: primaryTranslated,
                    showCompactTimestamps: store.showCompactTimestamps,
                    chatHandle: dialog.handle,
                    store: store,
                    router: router,
                    rightClickRegistry: rightClickRegistry,
                    onReply: onReply,
                    onEdit: onEdit,
                    onJumpToMessage: onJumpToMessage,
                    onOpenComments: onOpenComments
                )
            )
        }
    }

    private func renderTimelineItem(
        _ item: ConversationDisplayItem,
        dialog: DialogSummary,
        isMultiAuthor: Bool,
        connectsSelectionTop: Bool = false,
        connectsSelectionBottom: Bool = false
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
                LiveTimelineClusterRow(
                    store: store,
                    router: router,
                    rightClickRegistry: rightClickRegistry,
                    dialog: dialog,
                    isMultiAuthor: isMultiAuthor,
                    clusterMessages: clusterMessages,
                    isFirstInGroup: isFirstInGroup,
                    isLastInGroup: isLastInGroup,
                    showsDateHeader: showsDateHeader,
                    isLatestOutgoingInChat: isLatestOutgoingInChat,
                    connectsSelectionTop: connectsSelectionTop,
                    connectsSelectionBottom: connectsSelectionBottom,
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
                        let originId: Int64? = (targetChatId == dialog.id) ? clusterMessages.first?.id : nil
                        Task {
                            await store.jumpToMessage(
                                msgId,
                                in: targetChatId,
                                fromOriginMessageId: originId
                            )
                        }
                    },
                    onOpenComments: { channelPost in
                        activeContextOverlayTarget = nil
                        rightClickRegistry.isOverlayCurrentlyPresented = false
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.0)) {
                            store.openCommentsThread(for: channelPost)
                        }
                    }
                )
            }
        }
    }

    private func markRecentIncomingViewed(in messages: [ChatMessage]) {
        let unreadTailIds = messages.suffix(25).filter { !$0.isOutgoing }.map(\.id)
        if !unreadTailIds.isEmpty {
            store.markActiveChatMessagesViewed(unreadTailIds)
        }
    }

    private func bottomAccessoryAndComposerOverlay(for dialog: DialogSummary, messages: [ChatMessage]) -> some View {
        let hasLatestTailLoaded: Bool = if let lastId = dialog.lastMessageId,
                                           lastId > 0,
                                           let tailLoadedId = messages.last(where: { $0.id > 0 })?.id
        {
            tailLoadedId >= lastId
        } else {
            !store.detachedSliceChatIds.contains(dialog.id)
        }
        let isViewingHistoricalSlice = store.detachedSliceChatIds.contains(dialog.id) && !hasLatestTailLoaded
        let hasReplyReturnTarget = (!isNearBottom || isViewingHistoricalSlice)
            && !(store.replyReturnStackByChatId[dialog.id]?.isEmpty ?? true)
        let showUnreadReactionsCorner = store.isInitialHistorySettled
            && !store.isSelectingMessages
            && dialog.unreadReactionCount > 0
        let showUnreadMentionsCorner = store.isInitialHistorySettled
            && !store.isSelectingMessages
            && dialog.unreadMentionCount > 0
        let showJumpButton = store.isInitialHistorySettled
            && !store.isSelectingMessages
            && (isViewingHistoricalSlice
                || (!isNearBottom && (hasReplyReturnTarget || messages.count > 8 || dialog.unreadCount > 0)))

        return VStack(alignment: .trailing, spacing: 10) {
            if showUnreadReactionsCorner || showUnreadMentionsCorner || showJumpButton {
                VStack(alignment: .trailing, spacing: 8) {
                    if showUnreadReactionsCorner {
                        floatingUnreadReactionsCornerPill(dialog: dialog)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }

                    if showUnreadMentionsCorner {
                        floatingUnreadMentionsCornerPill(dialog: dialog)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }

                    if showJumpButton {
                        floatingJumpToBottomPill(dialog: dialog, hasReplyReturn: hasReplyReturnTarget)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }
                }
                .padding(.trailing, GramgramSpacing.md)
            }

            LiquidGlassComposerBar(
                store: store,
                router: router,
                focusRequestTick: composerFocusTick
            )
        }
    }

    // MARK: - Razor-Sharp High-Contrast Floating Apple Messages Top Chrome Overlay

    private func floatingAppleMessagesHeaderOverlay(for dialog: DialogSummary, showsForumStrip: Bool) -> some View {
        let pinned = store.pinnedMessageInActiveDialog
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)

        return GlassEffectContainer(spacing: 8) {
            VStack(spacing: GramgramSpacing.xs) {
                ZStack {
                    HStack(alignment: .top, spacing: 8) {
                        if !isSidebarVisible {
                            Color.clear
                                .frame(width: 66, height: 32)

                            Button {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                    isSidebarVisible = true
                                }
                            } label: {
                                Image(systemName: "line.3.horizontal.decrease")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(chromeFg)
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .focusEffectDisabled()
                            .adaptiveFunctionalGlass(
                                in: Circle(),
                                interactive: true,
                                reduceTransparency: reduceTransparency,
                                highContrast: contrast == .increased
                            )
                            .help("Show Sidebar (⌃⌘S)")
                        }

                        composeFloatingCircleButton

                        Spacer(minLength: 88)

                        HStack(spacing: 6) {
                            if dialog.isForum {
                                Button {
                                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                        isForumTopicsColumnVisible.toggle()
                                    }
                                } label: {
                                    Image(systemName: "list.bullet.indent")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(
                                            isForumTopicsColumnVisible
                                                ? GramgramPalette.iMessageBlue
                                                : chromeFg
                                        )
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(TactilePressButtonStyle())
                                .focusEffectDisabled()
                                .adaptiveFunctionalGlass(
                                    in: Circle(),
                                    interactive: true,
                                    reduceTransparency: reduceTransparency,
                                    highContrast: contrast == .increased
                                )
                                .help(isForumTopicsColumnVisible ? "Hide Forum Topics Column" : "Show Forum Topics Column")
                            }

                            if dialog.kind.isGroupOrChannel
                                && ((dialog.activeGroupCallId ?? 0) != 0 || store.effectivePermissions(for: dialog.id).canManageVideoChats)
                            {
                                let isLiveVoice = (dialog.activeGroupCallId ?? 0) != 0
                                Button {
                                    store.activeGroupVoiceChatId = dialog.id
                                } label: {
                                    Image(systemName: isLiveVoice ? "waveform.circle.fill" : "waveform")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(isLiveVoice ? Color.green : chromeFg)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(TactilePressButtonStyle())
                                .focusEffectDisabled()
                                .adaptiveFunctionalGlass(
                                    in: Circle(),
                                    interactive: true,
                                    reduceTransparency: reduceTransparency,
                                    highContrast: contrast == .increased
                                )
                                .help(isLiveVoice ? "Join Live Voice Chat" : "Start Voice Chat")
                            }

                            if dialog.kind == .direct {
                                Button {
                                    Task { try? await store.startCall(userId: dialog.peerId, isVideo: false) }
                                } label: {
                                    Image(systemName: "video")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(chromeFg)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(TactilePressButtonStyle())
                                .focusEffectDisabled()
                                .adaptiveFunctionalGlass(
                                    in: Circle(),
                                    interactive: true,
                                    reduceTransparency: reduceTransparency,
                                    highContrast: contrast == .increased
                                )
                                .contextMenu {
                                    Button("Start Voice Call", systemImage: "phone") {
                                        Task { try? await store.startCall(userId: dialog.peerId, isVideo: false) }
                                    }
                                    Button("Start Video Call", systemImage: "video") {
                                        Task { try? await store.startCall(userId: dialog.peerId, isVideo: true) }
                                    }
                                    Divider()
                                    Button("Calls History…", systemImage: "clock") {
                                        router.present(.callsHistory)
                                    }
                                }
                                .help("Call \(dialog.title) (⌥⌘C)")
                                .accessibilityLabel("Call \(dialog.title)")
                            }

                            Button {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                    if !isSidebarVisible {
                                        isSidebarVisible = true
                                    }
                                    if store.sidebarSearchScope == .chat(dialog.id) && store.searchQuery.isEmpty {
                                        store.clearSidebarSearchAndScope()
                                    } else {
                                        store.activateScopedSearchInChat(dialog.id)
                                    }
                                }
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(
                                        (store.sidebarSearchScope == .chat(dialog.id) || store.isInChatSearchVisible)
                                            ? GramgramPalette.iMessageBlue
                                            : chromeFg
                                    )
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .focusEffectDisabled()
                            .adaptiveFunctionalGlass(
                                in: Circle(),
                                interactive: true,
                                reduceTransparency: reduceTransparency,
                                highContrast: contrast == .increased
                            )
                            .help("Find in Conversation (⌘F)")
                            .accessibilityLabel("Find in conversation")

                            Button {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                    store.isInspectorVisible.toggle()
                                }
                            } label: {
                                Image(systemName: store.isInspectorVisible ? "info.circle.fill" : "info.circle")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(
                                        store.isInspectorVisible
                                            ? GramgramPalette.iMessageBlue
                                            : chromeFg
                                    )
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .focusEffectDisabled()
                            .adaptiveFunctionalGlass(
                                in: Circle(),
                                interactive: true,
                                reduceTransparency: reduceTransparency,
                                highContrast: contrast == .increased
                            )
                            .help("Conversation Info (⌥⌘I)")
                            .accessibilityLabel("Toggle Conversation Inspector")
                        }
                    }

                    floatingCenterPeerIdentityBadge(for: dialog)
                }

                if showsForumStrip {
                    ForumTopicsFloatingBar(
                        store: store,
                        isSideColumnVisible: $isForumTopicsColumnVisible
                    )
                }

                if dialog.kind == .savedMessages && store.savedMessagesTopics.count > 1 {
                    SavedMessagesTopicsBarView(store: store)
                }

                if dialog.kind == .savedMessages && !store.savedMessagesTags.isEmpty {
                    SavedMessagesReactionTagsBarView(store: store)
                }

                FloatingGlobalAudioMiniPlayerBar(store: store)

                if let pinned {
                    floatingPinnedMessageBar(pinned)
                }

                ChatActionBarFloatingView(store: store, dialog: dialog)

                TranslateConversationTopBarView(
                    store: store,
                    chatId: dialog.id,
                    messages: store.activeMessages
                )

                if store.isInChatSearchVisible {
                    floatingInChatSearchBar(for: dialog)
                }
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
    }

    private var composeFloatingCircleButton: some View {
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)

        return Button {
            composeTapTrigger &+= 1
            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                if !isSidebarVisible {
                    isSidebarVisible = true
                }
                store.beginComposingNewMessage()
            }
        } label: {
            AnimatedSymbolIcon(
                systemName: "square.and.pencil",
                preset: .composePencilTap,
                trigger: composeTapTrigger,
                size: 14,
                weight: .medium,
                foreground: store.isComposingNewMessage ? GramgramPalette.iMessageBlue : chromeFg
            )
            .frame(width: 32, height: 32)
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .adaptiveFunctionalGlass(
            in: Circle(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .contextMenu {
            Button("New Message", systemImage: "square.and.pencil") {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    if !isSidebarVisible { isSidebarVisible = true }
                    store.beginComposingNewMessage()
                }
            }
            Button("New Group…", systemImage: "person.2") {
                router.present(.createGroupOrChannel(mode: .basicGroup))
            }
            Button("New Channel…", systemImage: "megaphone") {
                router.present(.createGroupOrChannel(mode: .channel))
            }
            Divider()
            Button("Contacts…", systemImage: "person.crop.circle") {
                router.present(.contacts)
            }
            Button("Quick Switcher…", systemImage: "command") {
                store.isQuickSwitcherPresented = true
            }
        }
        .help("New Message (⌘N)")
        .accessibilityLabel("New Message")
    }

    private func floatingCenterPeerIdentityBadge(for dialog: DialogSummary) -> some View {
        let microSubtitle = centerHeaderSubtitle(for: dialog)
        let titleFg = GramgramPalette.floatingChromeIcon(for: colorScheme)
        let chevronFg = GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme)

        return Button {
            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                store.isInspectorVisible.toggle()
            }
        } label: {
            VStack(spacing: -4) {
                PeerAvatarView(
                    dialog: dialog,
                    avatarURL: dialog.avatarLocalURL,
                    size: 36,
                    isDecorative: true
                )
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.26 : 0.08), radius: 3, y: 1)
                .zIndex(2)

                VStack(spacing: 0.5) {
                    HStack(spacing: 3) {
                        Text(dialog.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(titleFg)
                            .lineLimit(1)

                        if dialog.isVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                        }

                        if let customEmojiId = dialog.emojiStatusCustomEmojiId {
                            CustomEmojiInlineIconView(
                                store: store,
                                customEmojiId: customEmojiId,
                                size: 12.5,
                                allowsAnimation: true
                            )
                        } else if dialog.isPremium {
                            TelegramPremiumStarBadge(size: 10.5)
                        }

                        if dialog.isScam || dialog.isFake {
                            Text(dialog.isScam ? "SCAM" : "FAKE")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 0.5)
                                .background(Capsule().fill(GramgramPalette.destructive))
                        }

                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(chevronFg)
                    }

                    if let microSubtitle {
                        Text(microSubtitle)
                            .font(.system(size: 9, weight: .regular))
                            .foregroundStyle(
                                store.activeChatTypingSubtitle != nil
                                    || dialog.presence.isActiveChatAction
                                    || store.selectedForumTopicId != nil
                                    ? GramgramPalette.iMessageBlue
                                    : chevronFg
                            )
                            .lineLimit(1)
                    }
                }
                .padding(.top, 5)
                .padding(.bottom, 3)
                .padding(.horizontal, 9.5)
                .adaptiveFunctionalGlass(
                    in: Capsule(),
                    interactive: true,
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
                .zIndex(1)
            }
            .frame(maxWidth: 268)
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .help("Show Conversation Details (⌥⌘I)")
        .accessibilityLabel("\(dialog.title), show conversation inspector")
    }

    private func centerHeaderSubtitle(for dialog: DialogSummary) -> String? {
        if !store.connectionState.isOnlineAndSynced {
            return store.connectionState.title
        }
        if let liveTyping = store.activeChatTypingSubtitle, !liveTyping.isEmpty {
            return liveTyping
        }
        if dialog.isForum,
           let selectedTopicId = store.selectedForumTopicId,
           let topic = store.activeForumTopics.first(where: { $0.id == selectedTopicId }) {
            return "# \(topic.name)"
        }
        if let monthlyUsers = dialog.formattedBotActiveUsers {
            return monthlyUsers
        }
        if let fullInfoCount = store.activePeerFullInfo?.botActiveUserCount, fullInfoCount > 0 {
            return "\(fullInfoCount.formatted()) monthly users"
        }
        if dialog.kind == .bot {
            return "bot"
        }
        switch dialog.presence {
        case .action(let desc):
            return desc
        case .online:
            return "online"
        case .members(let total, let online):
            return online > 0
                ? "\(GramgramStore.formatCompactCount(total)) members · \(GramgramStore.formatCompactCount(online)) online"
                : "\(GramgramStore.formatCompactCount(total)) members"
        case .subscribers(let count):
            return "\(GramgramStore.formatCompactCount(count)) subscribers"
        default:
            return nil
        }
    }

    // MARK: - Unread Divider

    private func unreadMessagesDivider(count: Int) -> some View {
        HStack(spacing: GramgramSpacing.xs) {
            Rectangle()
                .fill(GramgramPalette.separator)
                .frame(height: 0.5)

            Text(count == 1 ? "1 Unread Message" : "\(GramgramStore.formatCompactCount(count)) Unread Messages")
                .font(GramgramTypography.sectionLabel)
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .fixedSize()

            Rectangle()
                .fill(GramgramPalette.separator)
                .frame(height: 0.5)
        }
        .padding(.vertical, 10)
    }

    // MARK: - Floating Pinned Message & In-Chat Search Bars

    private func floatingPinnedMessageBar(_ pinned: ChatMessage) -> some View {
        let totalPinned = store.pinnedMessagesInActiveDialog.count
        let activeNumber = totalPinned > 0
            ? max(1, totalPinned - (store.activePinnedCycleOffset % totalPinned))
            : 1

        return HStack(spacing: GramgramSpacing.xs) {
            Button {
                if totalPinned > 1 {
                    store.activePinnedCycleOffset &+= 1
                }
                Task { await store.jumpToMessage(pinned.id, in: pinned.chatId) }
            } label: {
                HStack(spacing: GramgramSpacing.xs) {
                    if totalPinned > 1 {
                        let visibleDashes = min(totalPinned, 4)
                        let highlightedDash = (totalPinned - activeNumber) % visibleDashes
                        VStack(spacing: 2) {
                            ForEach(0..<visibleDashes, id: \.self) { idx in
                                Capsule()
                                    .fill(
                                        idx == highlightedDash
                                            ? GramgramPalette.iMessageBlue
                                            : GramgramPalette.iMessageBlue.opacity(0.30)
                                    )
                                    .frame(width: 2.5, height: visibleDashes >= 4 ? 5 : 6.5)
                            }
                        }
                        .padding(.leading, 2)
                    } else {
                        AnimatedSymbolIcon(
                            systemName: "pin.fill",
                            preset: .pinTiltDrop,
                            trigger: pinActionTrigger,
                            size: 11,
                            weight: .semibold,
                            foreground: GramgramPalette.iMessageBlue
                        )
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(totalPinned > 1 ? "Pinned Message #\(activeNumber)" : "Pinned Message")
                            .font(GramgramTypography.sectionLabel)
                            .foregroundStyle(GramgramPalette.iMessageBlue)

                        Text(pinned.text.isEmpty ? (pinned.content.sidebarMediaBadge ?? "Attachment") : pinned.text)
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()

            Button {
                isPinnedMessagesListPresented = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .help("Pinned Messages")
            .sheet(isPresented: $isPinnedMessagesListPresented) {
                PinnedMessagesListSheetView(
                    store: store,
                    chatId: pinned.chatId
                )
            }

            if store.effectivePermissions(for: pinned.chatId).canPinMessages {
                Button {
                    pinActionTrigger &+= 1
                    Task {
                        await store.toggleMessagePin(
                            chatId: pinned.chatId,
                            messageId: pinned.id,
                            isPinned: true
                        )
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .help("Unpin Message")
            }
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, 6)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .glassEffectID("pinned-message-bar", in: detailGlassNamespace)
    }

    private func floatingInChatSearchBar(for dialog: DialogSummary) -> some View {
        let matchCount = store.inChatSearchResults.count
        let totalCount = max(store.inChatSearchTotalCount, matchCount)
        let trimmed = store.inChatSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        return HStack(spacing: GramgramSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))

            TextField("Find in conversation…", text: $store.inChatSearchQuery)
                .textFieldStyle(.plain)
                .font(GramgramTypography.bodyMessage)
                .focused($isSearchFieldFocused)
                .onSubmit {
                    Task { await store.performInChatSearch(store.inChatSearchQuery) }
                }
                .onChange(of: store.inChatSearchQuery) { _, updatedQuery in
                    searchDebounceTask?.cancel()
                    searchDebounceTask = Task {
                        try? await Task.sleep(for: .milliseconds(220))
                        guard !Task.isCancelled else { return }
                        await store.performInChatSearch(updatedQuery)
                    }
                }
                .onKeyPress(.escape) {
                    closeInChatSearch()
                    return .handled
                }

            if !trimmed.isEmpty {
                Text(
                    matchCount == 0
                        ? "0 matches"
                        : "\(store.inChatSearchSelectedIndex + 1) of \(totalCount)"
                )
                .font(GramgramTypography.tabularMeta)
                .contentTransition(.numericText())
                .foregroundStyle(GramgramPalette.secondaryLabel)

                HStack(spacing: GramgramSpacing.xxs) {
                    Button {
                        store.selectPreviousSearchMatch()
                    } label: {
                        Image(systemName: "chevron.up")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .disabled(matchCount == 0)

                    Button {
                        store.selectNextSearchMatch()
                    } label: {
                        Image(systemName: "chevron.down")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .disabled(matchCount == 0)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
            }

            Button {
                isJumpCalendarPresented.toggle()
            } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(
                        isJumpCalendarPresented
                            ? GramgramPalette.iMessageBlue
                            : GramgramPalette.floatingChromeIcon(for: colorScheme)
                    )
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .help("Jump to Date")
            .popover(isPresented: $isJumpCalendarPresented, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Jump to Date")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    DatePicker(
                        "Conversation Date",
                        selection: $jumpCalendarDate,
                        in: ...Date(),
                        displayedComponents: [.date]
                    )
                    .datePickerStyle(.graphical)
                    .labelsHidden()

                    HStack {
                        Spacer()
                        Button("Cancel") {
                            isJumpCalendarPresented = false
                        }
                        .controlSize(.small)

                        Button("Jump") {
                            let targetDate = jumpCalendarDate
                            isJumpCalendarPresented = false
                            Task {
                                await store.jumpToConversationDate(targetDate, in: dialog.id)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .frame(width: 268)
            }

            Button {
                closeInChatSearch()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .help("Close Search")
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, 6)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .glassEffectID("in-chat-search-bar", in: detailGlassNamespace)
        .glassEffectTransition(.materialize)
    }

    private func closeInChatSearch() {
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            store.isInChatSearchVisible = false
            store.inChatSearchQuery = ""
        }
    }

    // MARK: - `tdesktop` `CornerButtons` (`❤️` Reactions, `@` Mentions & `[⌄]` Reply-Return / Jump-to-Bottom)

    private func floatingUnreadReactionsCornerPill(dialog: DialogSummary) -> some View {
        Button {
            Task { await store.jumpToNextUnreadReaction(in: dialog.id) }
        } label: {
            HStack(spacing: 4) {
                Text("\(dialog.unreadReactionCount)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.pink))

                Image(systemName: "heart.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.pink)
                    .frame(width: 24, height: 24)
            }
            .padding(.horizontal, GramgramSpacing.xs)
            .padding(.vertical, 4)
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .help("Jump to Unread Reactions")
    }

    private func floatingUnreadMentionsCornerPill(dialog: DialogSummary) -> some View {
        Button {
            Task { await store.jumpToNextUnreadMention(in: dialog.id) }
        } label: {
            HStack(spacing: 4) {
                Text("\(dialog.unreadMentionCount)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(GramgramPalette.iMessageBlue))

                Image(systemName: "at")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                    .frame(width: 24, height: 24)
            }
            .padding(.horizontal, GramgramSpacing.xs)
            .padding(.vertical, 4)
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .help("Jump to Unread Mentions")
    }

    private func floatingJumpToBottomPill(dialog: DialogSummary, hasReplyReturn: Bool = false) -> some View {
        let compactUnread = dialog.formattedUnreadCount

        return Button {
            Task {
                let didReturnOrSnapSlice = await store.handleBottomCornerJumpAction()
                if !didReturnOrSnapSlice {
                    explicitBottomTrigger &+= 1
                    isNearBottom = true
                    markRecentIncomingViewed(in: store.activeMessages)
                }
            }
        } label: {
            HStack(spacing: GramgramSpacing.xxs) {
                if !hasReplyReturn && dialog.unreadCount > 0 && !compactUnread.isEmpty {
                    Text(compactUnread)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(GramgramPalette.iMessageBlue))
                }

                Image(systemName: hasReplyReturn ? "arrow.turn.right.down" : "chevron.down")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                    .frame(width: 26, height: 26)
            }
            .padding(.horizontal, (!hasReplyReturn && dialog.unreadCount > 0) ? GramgramSpacing.xs : 4)
            .padding(.vertical, 4)
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .help(hasReplyReturn ? "Return to Replied Message" : "Jump to Latest Messages")
        .accessibilityLabel(
            hasReplyReturn
                ? "Return to previous reply position"
                : (dialog.unreadCount > 0
                    ? "Jump to bottom, \(dialog.unreadCount) unread messages"
                    : "Jump to bottom")
        )
    }

    // MARK: - Empty States (`tdesktop` Greeting Sticker Card ``, Saved Messages & Bot `Start` Pill)

    @ViewBuilder
    private func emptyConversationHistoryNotice(for dialog: DialogSummary) -> some View {
        let botBio = store.activePeerFullInfo?.bioOrDescription
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if dialog.kind == .savedMessages || dialog.kind == .bot {
            VStack(spacing: GramgramSpacing.sm) {
                PeerAvatarView(
                    dialog: dialog,
                    avatarURL: dialog.avatarLocalURL,
                    size: 60
                )

                Text(dialog.kind == .savedMessages ? "Saved Messages" : dialog.title)
                    .font(GramgramTypography.headerTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text(
                    dialog.kind == .savedMessages
                        ? "Forward messages, store files, or write notes synced across all your devices."
                        : (botBio.isEmpty ? "Tap Start below to begin interacting with this Telegram bot." : botBio)
                )
                .font(GramgramTypography.bodyMessage)
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

                if dialog.kind == .bot {
                    Button {
                        Task { await store.startBot() }
                    } label: {
                        Text("Start")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 24)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(GramgramPalette.iMessageBlue)
                    .focusEffectDisabled()
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, GramgramSpacing.xxl)
        } else {
            let greetingSticker: StickerItem? = if !store.greetingStickers.isEmpty {
                store.greetingStickers[Int(abs(dialog.id)) % store.greetingStickers.count]
            } else {
                nil
            }

            VStack(spacing: 12) {
                if dialog.kind == .secretChat {
                    VStack(spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: dialog.secretChatState == .closed ? "lock.slash.fill" : "lock.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(dialog.secretChatState == .closed ? GramgramPalette.secondaryLabel : GramgramPalette.onlineIndicator)
                            Text(dialog.secretChatState == .closed ? "Secret chat cancelled" : "End-to-End Encrypted")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                        }

                        Text(
                            dialog.secretChatState == .closed
                                ? "Encryption keys have been discarded."
                                : (dialog.secretChatState == .pending
                                    ? "Waiting for \(dialog.title) to get online…\nTap the greeting below or type to queue."
                                    : "Leaves no trace on servers • Forwarding off.\nSend a message or tap the greeting below.")
                        )
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .multilineTextAlignment(.center)
                    }
                } else {
                    VStack(spacing: 4) {
                        Text("No messages here yet...")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)

                        Text("Send a message or tap the greeting below.")
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .multilineTextAlignment(.center)
                    }
                }

                if dialog.kind == .secretChat && dialog.secretChatState == .closed {
                    EmptyView()
                } else if let sticker = greetingSticker {
                    let stickerFormat: TelegramStickerRenderFormat = switch sticker.format {
                    case .webp: .webp
                    case .webm: .webm
                    case .tgs: .tgs
                    }
                    Button {
                        Task {
                            await store.sendSticker(sticker, chatId: dialog.id)
                        }
                    } label: {
                        StickerBubbleView(
                            stickerFileID: sticker.fileId,
                            stickerSetID: sticker.setId,
                            localStickerURL: store.fileURL(for: sticker.fileId),
                            thumbnailURL: store.fileURL(for: sticker.thumbnailFileId),
                            emoji: sticker.emoji,
                            format: stickerFormat,
                            onRequestDownload: {
                                store.downloadFile(fileId: sticker.fileId, priority: 28)
                            }
                        )
                        .scaleEffect(0.80)
                        .frame(width: 132, height: 132)
                        .allowsHitTesting(false)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .help("Tap to send greeting sticker")
                } else {
                    Button {
                        Task {
                            await store.sendText("👋", chatId: dialog.id)
                        }
                    } label: {
                        Text("👋")
                            .font(.system(size: 76))
                            .frame(width: 112, height: 112)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .help("Tap to say hello")
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(width: dialog.kind == .secretChat ? 268 : 236)
            .adaptiveFunctionalGlass(
                in: RoundedRectangle(cornerRadius: 20, style: .continuous),
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, GramgramSpacing.xxl)
            .task(id: store.greetingStickers.isEmpty) {
                if store.greetingStickers.isEmpty {
                    await store.loadGreetingStickersIfNeeded()
                }
            }
        }
    }

    private var emptySelectionStage: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)

                Text("No Conversation Selected")
                    .font(GramgramTypography.headerTitle)
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Text("Choose a conversation in the sidebar or press ⌘N to start a new message.")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 8) {
                if !isSidebarVisible {
                    Color.clear.frame(width: 66, height: 32)
                }
                composeFloatingCircleButton
            }
            .padding(.leading, GramgramSpacing.md)
            .padding(.top, 10)
        }
    }

    private var finderDropOverlay: some View {
        VStack(spacing: GramgramSpacing.sm) {
            Image(systemName: "arrow.down.doc.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)

            Text("Drop Files to Send")
                .font(GramgramTypography.headerTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            Text("Photos, GIFs, videos, and documents send instantly. Hold Option (⌥) to crop or add a spoiler first.")
                .font(GramgramTypography.captionMeta)
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .padding(GramgramSpacing.xl)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 20),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}

// MARK: - Dedicated Pinned Messages View with Single-Message `Unpin` & `Unpin All`

public struct PinnedMessagesListSheetView: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64

    @State private var pinnedItems: [ChatMessage] = []
    @State private var isLoading = true

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore, chatId: Int64) {
        self.store = store
        self.chatId = chatId
    }

    private var canUnpin: Bool {
        store.effectivePermissions(for: chatId).canPinMessages
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)

                Spacer()

                VStack(spacing: 1) {
                    Text("Pinned Messages")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    if !pinnedItems.isEmpty {
                        Text("\(pinnedItems.count) pinned")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }

                Spacer()

                if canUnpin && pinnedItems.count > 1 {
                    Button("Unpin All", role: .destructive) {
                        Task {
                            await store.unpinAllMessages(in: chatId)
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                pinnedItems.removeAll()
                            }
                            dismiss()
                        }
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .tint(GramgramPalette.destructive)
                    .font(.system(size: 12, weight: .semibold))
                } else {
                    Color.clear.frame(width: 28, height: 28)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.4)

            if isLoading {
                VStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            } else if pinnedItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "pin.slash")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("No Pinned Messages")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(pinnedItems.enumerated()), id: \.element.id) { idx, msg in
                            if idx > 0 {
                                Divider().opacity(0.35).padding(.leading, 58)
                            }
                            HStack(spacing: 10) {
                                Button {
                                    let targetId = msg.id
                                    dismiss()
                                    Task {
                                        await store.jumpToMessage(targetId, in: chatId)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        PeerAvatarView(
                                            peerID: msg.senderUserId ?? msg.senderChatId ?? chatId,
                                            title: msg.senderName,
                                            avatarURL: store.fileURL(for: msg.senderAvatarFileId),
                                            size: 36,
                                            overridePalette: TelegramPeerColor(slot: msg.senderColorSlot),
                                            isDecorative: true
                                        )

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack {
                                                Text(msg.senderName)
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(msg.formattedTimeShort)
                                                    .font(.system(size: 11).monospacedDigit())
                                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                            }

                                            Text(msg.text.isEmpty ? (msg.content.sidebarMediaBadge ?? "Attachment") : msg.text)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if canUnpin {
                                    Button {
                                        let targetId = msg.id
                                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                            pinnedItems.removeAll { $0.id == targetId }
                                        }
                                        Task {
                                            await store.toggleMessagePin(
                                                chatId: chatId,
                                                messageId: targetId,
                                                isPinned: true
                                            )
                                            if pinnedItems.isEmpty {
                                                dismiss()
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "pin.slash")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(GramgramPalette.destructive)
                                            .frame(width: 28, height: 28)
                                            .background(Circle().fill(GramgramPalette.destructive.opacity(0.12)))
                                    }
                                    .buttonStyle(TactilePressButtonStyle())
                                    .help("Unpin This Message")
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                    }
                    .messagesInspectorGroupCard(cornerRadius: 14)
                    .padding(14)
                }
            }
        }
        .frame(width: 440, height: 470)
        .task {
            pinnedItems = await store.fetchAllPinnedMessages(in: chatId)
            isLoading = false
        }
    }
}

// MARK: - `tdesktop` Shimmering Bubble Skeleton Loader (GPU-Composited, Zero Layout Reflow)

private struct TDesktopConversationSkeletonView: View {
    let isGroupOrChannel: Bool
    let isChannel: Bool

    @State private var shimmerPhase: CGFloat = -1.0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct SkeletonRowSpec: Identifiable {
        let id: Int
        let isOutgoing: Bool
        let width: CGFloat
        let height: CGFloat
        let twoLine: Bool
        let showsAvatar: Bool
    }

    private var rows: [SkeletonRowSpec] {
        if isChannel {
            return [
                .init(id: 0, isOutgoing: false, width: 332, height: 118, twoLine: true, showsAvatar: false),
                .init(id: 1, isOutgoing: false, width: 296, height: 74, twoLine: true, showsAvatar: false),
                .init(id: 2, isOutgoing: false, width: 348, height: 146, twoLine: true, showsAvatar: false),
                .init(id: 3, isOutgoing: false, width: 274, height: 66, twoLine: true, showsAvatar: false)
            ]
        }
        return [
            .init(id: 0, isOutgoing: false, width: 214, height: 48, twoLine: true, showsAvatar: false),
            .init(id: 1, isOutgoing: false, width: 268, height: 64, twoLine: true, showsAvatar: true),
            .init(id: 2, isOutgoing: true, width: 186, height: 40, twoLine: false, showsAvatar: false),
            .init(id: 3, isOutgoing: true, width: 244, height: 56, twoLine: true, showsAvatar: false),
            .init(id: 4, isOutgoing: false, width: 236, height: 52, twoLine: true, showsAvatar: true),
            .init(id: 5, isOutgoing: true, width: 164, height: 38, twoLine: false, showsAvatar: false),
            .init(id: 6, isOutgoing: false, width: 284, height: 68, twoLine: true, showsAvatar: true)
        ]
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let incomingBase = isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.048)
        let outgoingBase = GramgramPalette.iMessageBlue.opacity(isDark ? 0.22 : 0.14)
        let lineFill = isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)

        VStack(spacing: 8) {
            Spacer(minLength: 40)

            Capsule()
                .fill(incomingBase)
                .frame(width: 84, height: 18)
                .padding(.bottom, 4)

            ForEach(rows) { spec in
                HStack(alignment: .bottom, spacing: 6) {
                    if spec.isOutgoing {
                        Spacer(minLength: 48)
                    } else if isGroupOrChannel {
                        if spec.showsAvatar {
                            Circle()
                                .fill(incomingBase)
                                .frame(width: 28, height: 28)
                        } else {
                            Color.clear.frame(width: 28, height: 28)
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(lineFill)
                            .frame(width: spec.width * 0.72, height: 10)

                        if spec.twoLine {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(lineFill.opacity(0.75))
                                .frame(width: spec.width * 0.48, height: 9)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .frame(width: spec.width, height: spec.height, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(spec.isOutgoing ? outgoingBase : incomingBase)
                    )

                    if !spec.isOutgoing {
                        Spacer(minLength: 48)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .overlay {
            if !reduceMotion {
                GeometryReader { geo in
                    let w = max(240, geo.size.width)
                    LinearGradient(
                        colors: [
                            .clear,
                            Color.white.opacity(isDark ? 0.075 : 0.32),
                            .clear
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: w * 0.55)
                    .offset(x: shimmerPhase * w * 1.4)
                }
                .blendMode(.plusLighter)
                .clipped()
                .allowsHitTesting(false)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.15).repeatForever(autoreverses: false)) {
                shimmerPhase = 1.25
            }
        }
    }
}
