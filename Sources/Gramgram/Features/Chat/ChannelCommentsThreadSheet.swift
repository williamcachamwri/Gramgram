import AppKit
import SwiftUI

/// Inline `tdesktop`-style channel discussion comments stage (`Window::SectionShow::Way::Forward`)
/// rendered directly inside the center conversation viewport with Liquid Glass floating chrome.
struct ChannelCommentsInlineStageView: View {
    fileprivate struct CommentsTimelineKey: Equatable {
        let postId: Int64
        let version: UInt64
        let count: Int
        let firstId: Int64
        let lastId: Int64
    }

    @MainActor
    private final class CommentsTimelineMemoBox {
        var lastKey: CommentsTimelineKey?
        var items: [ConversationDisplayItem] = []

        func resolve(for key: CommentsTimelineKey, messages: [ChatMessage]) -> [ConversationDisplayItem] {
            if lastKey == key {
                return items
            }
            let built = ConversationTimelineBuilder.build(from: messages)
            lastKey = key
            items = built
            return built
        }
    }

    @Bindable var store: GramgramStore
    let router: WorkspaceSheetRouter
    let channelDialog: DialogSummary
    let channelPost: ChatMessage

    @State private var commentDraft = ""
    @State private var isCommentPickerPresented = false
    @State private var headerOverlayHeight: CGFloat = 82
    @State private var bottomOverlayHeight: CGFloat = 64
    @State private var isNearBottom = true
    @State private var highlightedCommentId: Int64?
    @State private var timelineMemo = CommentsTimelineMemoBox()
    @State private var rightClickRegistry = StageBubbleRightClickRegistry()
    @State private var activeContextOverlayTarget: MessageContextOverlayTarget?
    @FocusState private var isCommentFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var liveChannelPost: ChatMessage {
        if let current = store.activeCommentsChannelPost, current.id == channelPost.id {
            return current
        }
        return channelPost
    }

    var body: some View {
        let comments = store.activeCommentsThreadMessages
        let key = CommentsTimelineKey(
            postId: channelPost.id,
            version: store.activeCommentsMessagesVersion,
            count: comments.count,
            firstId: comments.first?.id ?? 0,
            lastId: comments.last?.id ?? 0
        )
        let timelineItems = timelineMemo.resolve(for: key, messages: comments)

        ZStack {
            GramgramPalette.conversationCanvas(
                colorScheme: colorScheme,
                highContrast: contrast == .increased
            )
            .ignoresSafeArea()

            commentsScrollTimeline(
                comments: comments,
                timelineItems: timelineItems,
                topClearance: headerOverlayHeight + 14,
                bottomClearance: bottomOverlayHeight + 18
            )

            StageRightClickMonitorRepresentable(
                store: store,
                registry: rightClickRegistry,
                isSelectionMode: false,
                onRightClickCluster: { targetMessages, stagePoint, screenPoint, _, selectedQuote in
                    rightClickRegistry.isOverlayCurrentlyPresented = true
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        activeContextOverlayTarget = MessageContextOverlayTarget(
                            messages: targetMessages,
                            anchorPoint: stagePoint,
                            anchorScreenPoint: screenPoint,
                            isForumChat: false,
                            preselectedQuoteText: selectedQuote
                        )
                    }
                }
            )
            .allowsHitTesting(false)
            .zIndex(1)
        }
        .overlay(alignment: .top) {
            floatingCommentsHeaderOverlay(commentCount: max(liveChannelPost.replyCommentCount, comments.count))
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
            floatingCommentsBottomOverlay(comments: comments)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { measuredHeight in
                    if measuredHeight > 20 && abs(bottomOverlayHeight - measuredHeight) > 1.5 {
                        DispatchQueue.main.async {
                            if abs(bottomOverlayHeight - measuredHeight) > 1.5 {
                                bottomOverlayHeight = measuredHeight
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
                        beginCommentReply(to: targetMsg, quote: overlayTarget.preselectedQuoteText)
                    },
                    onEdit: { targetMsg in
                        store.beginEditing(targetMsg)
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
        .gesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .local)
                .onEnded { value in
                    if value.startLocation.x < 44
                        && value.translation.width > 68
                        && abs(value.translation.height) < 54
                    {
                        navigateBackToChannel()
                    }
                }
        )
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !files.isEmpty else { return false }
            sendCommentFiles(files)
            return true
        }
        .onKeyPress(.escape) {
            if activeContextOverlayTarget != nil {
                rightClickRegistry.isOverlayCurrentlyPresented = false
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    activeContextOverlayTarget = nil
                }
                return .handled
            }
            if store.activeCommentsReplyTarget != nil {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.activeCommentsReplyTarget = nil
                }
                return .handled
            }
            navigateBackToChannel()
            return .handled
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isCommentFocused = true
            }
        }
        .onDisappear {
            rightClickRegistry.isOverlayCurrentlyPresented = false
            rightClickRegistry.clearAll()
        }
    }

    // MARK: - Navigation & Reply Helpers

    private func navigateBackToChannel() {
        rightClickRegistry.isOverlayCurrentlyPresented = false
        activeContextOverlayTarget = nil
        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
            store.closeCommentsThread()
        }
    }

    private func beginCommentReply(to target: ChatMessage, quote: String? = nil) {
        let excerptText = target.text.isEmpty
            ? (target.content.sidebarMediaBadge ?? "Comment")
            : target.text
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            store.activeCommentsReplyTarget = ReplyPreview(
                chatId: target.chatId,
                messageId: target.id,
                senderName: target.senderName,
                excerpt: excerptText,
                quoteText: quote,
                mediaBadge: target.content.sidebarMediaBadge
            )
            isCommentFocused = true
        }
    }

    // MARK: - Top Floating Liquid Glass Header

    private func floatingCommentsHeaderOverlay(commentCount: Int) -> some View {
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)
        let subFg = GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme)
        let subtitleText: String = if store.isCommentsThreadLoading && store.activeCommentsThreadMessages.isEmpty {
            "Loading discussion…"
        } else if commentCount == 0 {
            "\(channelDialog.title) · Start discussion"
        } else {
            "\(GramgramStore.formatCompactCount(commentCount)) comment\(commentCount == 1 ? "" : "s") · \(channelDialog.title)"
        }

        return ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    GramgramPalette.conversationCanvas(
                        colorScheme: colorScheme,
                        highContrast: contrast == .increased
                    ).opacity(colorScheme == .dark ? 0.84 : 0.88),
                    GramgramPalette.conversationCanvas(
                        colorScheme: colorScheme,
                        highContrast: contrast == .increased
                    ).opacity(0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 82)
            .allowsHitTesting(false)

            ZStack(alignment: .top) {
                HStack(spacing: 8) {
                    Button {
                        navigateBackToChannel()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("Back")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(chromeFg)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .adaptiveFunctionalGlass(
                        in: Capsule(),
                        interactive: true,
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )
                    .help("Back to \(channelDialog.title) (Esc)")
                    .accessibilityLabel("Back to \(channelDialog.title)")

                    Spacer(minLength: 0)

                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            store.isInspectorVisible.toggle()
                        }
                    } label: {
                        Image(systemName: store.isInspectorVisible ? "info.circle.fill" : "info.circle")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(store.isInspectorVisible ? GramgramPalette.iMessageBlue : chromeFg)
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
                    .help("Channel Info (⌥⌘I)")
                    .accessibilityLabel("Toggle Channel Inspector")
                }

                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        store.isInspectorVisible.toggle()
                    }
                } label: {
                    VStack(spacing: -4) {
                        PeerAvatarView(
                            dialog: channelDialog,
                            avatarURL: channelDialog.avatarLocalURL,
                            size: 36,
                            isDecorative: true
                        )
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.26 : 0.08), radius: 3, y: 1)
                        .zIndex(2)

                        VStack(spacing: 0.5) {
                            HStack(spacing: 4) {
                                Image(systemName: "bubble.left.and.bubble.right.fill")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)

                                Text("Comments")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(chromeFg)
                                    .lineLimit(1)
                            }

                            Text(subtitleText)
                                .font(.system(size: 9.5, weight: .regular))
                                .foregroundStyle(subFg)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                        .padding(.bottom, 4)
                        .adaptiveFunctionalGlass(
                            in: Capsule(),
                            interactive: true,
                            reduceTransparency: reduceTransparency,
                            highContrast: contrast == .increased
                        )
                    }
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .frame(maxWidth: 320)
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
    }

    // MARK: - Scrollable Root Post + Discussion Replies Timeline

    private func commentsScrollTimeline(
        comments: [ChatMessage],
        timelineItems: [ConversationDisplayItem],
        topClearance: CGFloat,
        bottomClearance: CGFloat
    ) -> some View {
        let tailId = comments.last?.id

        return ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear
                        .frame(height: topClearance)
                        .id("comments-top-anchor")

                    rootChannelPostHeaderCard
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.bottom, 10)

                    discussionSeparatorPill(comments: comments)
                        .padding(.bottom, 10)

                    if store.canLoadOlderCommentsThread {
                        HStack(spacing: 6) {
                            if store.isLoadingOlderCommentsThread {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Button {
                                Task { await store.loadOlderCommentsInActiveThread() }
                            } label: {
                                Text(store.isLoadingOlderCommentsThread ? "Loading earlier comments…" : "Load earlier comments")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 8)
                        .onAppear {
                            Task { await store.loadOlderCommentsInActiveThread() }
                        }
                    }

                    if store.isCommentsThreadLoading && comments.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Loading discussion…")
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else if !timelineItems.isEmpty {
                        ForEach(timelineItems) { item in
                            renderCommentTimelineItem(item, scrollProxy: scrollProxy)
                                .padding(.horizontal, GramgramSpacing.md)
                        }
                    }

                    Color.clear
                        .frame(height: bottomClearance)
                        .id("comments-bottom-anchor")
                }
            }
            .defaultScrollAnchor(comments.count > 4 ? .bottom : .top)
            .onScrollGeometryChange(for: Bool.self) { geo in
                let remaining = geo.contentSize.height - (geo.contentOffset.y + geo.containerSize.height)
                return remaining < 120
            } action: { _, nearBottom in
                if isNearBottom != nearBottom {
                    isNearBottom = nearBottom
                }
            }
            .onChange(of: store.outgoingSendScrollTrigger) { _, _ in
                isNearBottom = true
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) {
                    scrollProxy.scrollTo("comments-bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: tailId) { oldTail, nextTail in
                guard oldTail != nextTail, nextTail != nil, isNearBottom else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    scrollProxy.scrollTo("comments-bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private var rootChannelPostHeaderCard: some View {
        let post = liveChannelPost
        var rawCluster: [ChatMessage] = [post]
        if post.mediaAlbumId != 0 {
            let siblings = store.activeMessages.filter {
                $0.chatId == post.chatId && $0.mediaAlbumId == post.mediaAlbumId
            }
            if !siblings.isEmpty {
                rawCluster = siblings
            }
        }
        let headerCluster: [ChatMessage] = rawCluster.map { item in
            var copy = item
            copy.canGetMessageThread = false
            copy.replyCommentCount = 0
            copy.replyThreadCount = nil
            copy.isFirstInGroup = true
            copy.isLastInGroup = true
            copy.showsDateHeader = nil
            return copy
        }
        let primaryTranslated = store.translatedTextByMessageId.isEmpty
            ? nil
            : headerCluster.first.flatMap { store.translatedTextByMessageId[$0.id] }

        return EquatableView(
            content: MessageBubbleRowView(
                messages: headerCluster,
                isFirstInGroup: true,
                isLastInGroup: true,
                showsDateHeader: nil,
                isLatestOutgoingInChat: false,
                isGroupOrChannel: true,
                isForumChat: false,
                selectedForumTopicId: nil,
                isHighlighted: false,
                isSelectionMode: false,
                isSelectedForBatch: false,
                connectsSelectionTop: false,
                connectsSelectionBottom: false,
                isDisintegrating: false,
                isRecentlySentEntrance: false,
                translatedText: primaryTranslated,
                showCompactTimestamps: store.showCompactTimestamps,
                chatHandle: channelDialog.handle,
                store: store,
                router: router,
                rightClickRegistry: rightClickRegistry,
                onReply: { _ in
                    isCommentFocused = true
                },
                onEdit: { target in
                    store.beginEditing(target)
                },
                onJumpToMessage: { _, _ in },
                onOpenComments: { _ in }
            )
        )
    }

    private func discussionSeparatorPill(comments: [ChatMessage]) -> some View {
        let labelText: String = if store.isCommentsThreadLoading && comments.isEmpty {
            "Discussion"
        } else if comments.isEmpty {
            "No comments yet — be the first to reply"
        } else {
            "Discussion started"
        }

        return HStack {
            Spacer(minLength: 0)
            Text(labelText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
                )
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func renderCommentTimelineItem(
        _ item: ConversationDisplayItem,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        switch item {
        case .unreadDivider:
            EmptyView()

        case .messageCluster(
            let clusterMessages,
            let isFirstInGroup,
            let isLastInGroup,
            let showsDateHeader,
            let isLatestOutgoingInChat
        ):
            let deletingIds = store.deletingMessageIds
            let isDisintegrating = !deletingIds.isEmpty && clusterMessages.contains { deletingIds.contains($0.id) }
            let isHighlighted = highlightedCommentId.map { targetId in
                clusterMessages.contains { $0.id == targetId }
            } ?? false
            let primaryTranslated = store.translatedTextByMessageId.isEmpty
                ? nil
                : clusterMessages.first.flatMap { store.translatedTextByMessageId[$0.id] }

            EquatableView(
                content: MessageBubbleRowView(
                    messages: clusterMessages,
                    isFirstInGroup: isFirstInGroup,
                    isLastInGroup: isLastInGroup,
                    showsDateHeader: showsDateHeader,
                    isLatestOutgoingInChat: isLatestOutgoingInChat,
                    isGroupOrChannel: true,
                    isForumChat: false,
                    selectedForumTopicId: nil,
                    isHighlighted: isHighlighted,
                    isSelectionMode: false,
                    isSelectedForBatch: false,
                    connectsSelectionTop: false,
                    connectsSelectionBottom: false,
                    isDisintegrating: isDisintegrating,
                    isRecentlySentEntrance: false,
                    translatedText: primaryTranslated,
                    showCompactTimestamps: store.showCompactTimestamps,
                    chatHandle: channelDialog.handle,
                    store: store,
                    router: router,
                    rightClickRegistry: rightClickRegistry,
                    onReply: { target in
                        beginCommentReply(to: target)
                    },
                    onEdit: { target in
                        store.beginEditing(target)
                    },
                    onJumpToMessage: { msgId, _ in
                        if let targetClusterId = timelineMemo.items.first(where: { $0.contains(messageId: msgId) })?.id {
                            highlightedCommentId = msgId
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                scrollProxy.scrollTo(targetClusterId, anchor: .center)
                            }
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(1200))
                                if highlightedCommentId == msgId {
                                    highlightedCommentId = nil
                                }
                            }
                        }
                    },
                    onOpenComments: { _ in }
                )
            )
        }
    }

    // MARK: - Bottom Floating Liquid Glass Reply Banner + Comment Composer

    private func floatingCommentsBottomOverlay(comments: [ChatMessage]) -> some View {
        let trimmed = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .trailing, spacing: 8) {
            if !isNearBottom && comments.count > 6 {
                ScrollViewReader { _ in
                    Button {
                        store.outgoingSendScrollTrigger &+= 1
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .adaptiveFunctionalGlass(
                        in: Circle(),
                        interactive: true,
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )
                    .padding(.trailing, 4)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }

            VStack(spacing: 6) {
                if let replyTarget = store.activeCommentsReplyTarget {
                    HStack(spacing: 10) {
                        Capsule()
                            .fill(GramgramPalette.iMessageBlue)
                            .frame(width: 3, height: 28)

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Reply to \(replyTarget.senderName)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .lineLimit(1)

                            Text(replyTarget.quoteText ?? replyTarget.excerpt)
                                .font(.system(size: 11.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)

                        Button {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.activeCommentsReplyTarget = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .adaptiveFunctionalGlass(
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous),
                        interactive: true,
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                HStack(alignment: .bottom, spacing: 8) {
                    Button {
                        pickCommentAttachments()
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .help("Attach Photos, Videos or Files")
                    .accessibilityLabel("Attach file")

                    TextField("", text: $commentDraft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(GramgramTypography.bodyMessage)
                        .lineLimit(1...6)
                        .focused($isCommentFocused)
                        .padding(.vertical, 3)
                        .overlay(alignment: .leading) {
                            if commentDraft.isEmpty {
                                Text("Write a comment…")
                                    .font(GramgramTypography.bodyMessage)
                                    .foregroundStyle(GramgramPalette.composerPlaceholder(for: colorScheme))
                                    .allowsHitTesting(false)
                            }
                        }
                        .onKeyPress(.return, phases: .down) { press in
                            if press.modifiers.contains(.shift) {
                                return .ignored
                            }
                            submitComment(silently: press.modifiers.contains(.option))
                            return .handled
                        }

                    Button {
                        isCommentPickerPresented.toggle()
                    } label: {
                        Image(systemName: "face.smiling")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(
                                isCommentPickerPresented
                                    ? GramgramPalette.iMessageBlue
                                    : GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme)
                            )
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .help("Emoji, GIFs and Stickers")
                    .accessibilityLabel("Open emoji, GIF and sticker picker")
                    .popover(isPresented: $isCommentPickerPresented, arrowEdge: .top) {
                        EmojiGifStickerPopoverView(
                            actions: commentPickerActions,
                            initialTab: .emoji,
                            closesAfterSendingMedia: true,
                            onDismiss: { isCommentPickerPresented = false }
                        )
                    }

                    Button {
                        submitComment()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(
                                trimmed.isEmpty
                                    ? GramgramPalette.secondaryLabel.opacity(0.42)
                                    : GramgramPalette.iMessageBlue
                            )
                            .scaleEffect(trimmed.isEmpty ? 0.94 : 1.0)
                            .animation(.spring(duration: 0.18, bounce: 0.15), value: trimmed.isEmpty)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .disabled(trimmed.isEmpty)
                    .contextMenu {
                        Button {
                            submitComment(silently: true)
                        } label: {
                            Label("Send Without Sound", systemImage: "bell.slash.fill")
                        }
                        .disabled(trimmed.isEmpty)
                    }
                    .help("Send Comment (Return) · ⌥Return or right-click to send without sound")
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .padding(.vertical, 6)
                .adaptiveFunctionalGlass(
                    in: RoundedRectangle(cornerRadius: 19, style: .continuous),
                    interactive: true,
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
            }
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.bottom, 10)
    }

    private var commentPickerActions: EmojiGifStudioActions {
        var actions = EmojiGifStudioActions.live(
            store: store,
            onInsertEmojiOverride: { emoji in commentDraft += emoji }
        )
        actions.sendSticker = { sticker in await store.sendCommentSticker(sticker) }
        actions.sendSavedAnimation = { animation in await store.sendCommentAnimation(animation) }
        actions.sendInlineGif = { gif in await store.sendCommentInlineGif(gif) }
        actions.sendAnimatedEmoji = { emoji in await store.sendCommentReplyOptimistic(text: emoji) }
        return actions
    }

    private func pickCommentAttachments() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Choose photos, videos or files to send as comments"
        panel.begin { response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            sendCommentFiles(panel.urls)
        }
    }

    private func sendCommentFiles(_ urls: [URL]) {
        let caption = commentDraft
        commentDraft = ""
        Task { await store.sendCommentFiles(urls, caption: caption) }
    }

    private func submitComment(silently: Bool = false) {
        let trimmed = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        commentDraft = ""
        store.sendCommentReplyOptimistic(text: trimmed, silently: silently)
        isCommentFocused = true
    }
}
