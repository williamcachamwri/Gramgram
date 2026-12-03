import AppKit
import SwiftUI

/// Native Apple Messages (iMessage) + Telegram Desktop message row in the content layer.
public struct MessageBubbleRowView: View, Equatable {
    public let messages: [ChatMessage]
    public let isFirstInGroup: Bool
    public let isLastInGroup: Bool
    public let showsDateHeader: String?
    public let isLatestOutgoingInChat: Bool
    public let isGroupOrChannel: Bool
    public let isForumChat: Bool
    public let selectedForumTopicId: Int64?
    public let isHighlighted: Bool
    public let isSelectionMode: Bool
    public let isSelectedForBatch: Bool
    public let connectsSelectionTop: Bool
    public let connectsSelectionBottom: Bool
    public let isDisintegrating: Bool
    public let isRecentlySentEntrance: Bool
    public let translatedText: String?
    public let showCompactTimestamps: Bool
    public let chatHandle: String
    public let store: GramgramStore
    public let router: WorkspaceSheetRouter
    let rightClickRegistry: StageBubbleRightClickRegistry?
    public let onReply: (ChatMessage) -> Void
    public let onEdit: (ChatMessage) -> Void
    public let onJumpToMessage: (Int64, Int64?) -> Void
    public let onOpenComments: (ChatMessage) -> Void

    @State private var isHovered = false
    @State private var dragOffsetX: CGFloat = 0
    @State private var didTriggerDragReply = false
    @State private var reactionPopTrigger = 0
    @State private var quickForwardTrigger = 0
    @State private var isFailedRetryPopoverPresented = false
    @State private var pendingEphemeralOpenAfterDownload = false
    @State private var jumpHighlightIntensity: Double = 0
    @State private var jumpHighlightFadeTask: Task<Void, Never>?
    @State private var activeReactionActorsPopoverID: String?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        messages: [ChatMessage],
        isFirstInGroup: Bool,
        isLastInGroup: Bool,
        showsDateHeader: String?,
        isLatestOutgoingInChat: Bool,
        isGroupOrChannel: Bool,
        isForumChat: Bool = false,
        selectedForumTopicId: Int64? = nil,
        isHighlighted: Bool,
        isSelectionMode: Bool = false,
        isSelectedForBatch: Bool = false,
        connectsSelectionTop: Bool = false,
        connectsSelectionBottom: Bool = false,
        isDisintegrating: Bool = false,
        isRecentlySentEntrance: Bool = false,
        translatedText: String? = nil,
        showCompactTimestamps: Bool,
        chatHandle: String,
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        onReply: @escaping (ChatMessage) -> Void,
        onEdit: @escaping (ChatMessage) -> Void,
        onJumpToMessage: @escaping (Int64, Int64?) -> Void,
        onOpenComments: @escaping (ChatMessage) -> Void = { _ in }
    ) {
        self.messages = messages
        self.isFirstInGroup = isFirstInGroup
        self.isLastInGroup = isLastInGroup
        self.showsDateHeader = showsDateHeader
        self.isLatestOutgoingInChat = isLatestOutgoingInChat
        self.isGroupOrChannel = isGroupOrChannel
        self.isForumChat = isForumChat
        self.selectedForumTopicId = selectedForumTopicId
        self.isHighlighted = isHighlighted
        self.isSelectionMode = isSelectionMode
        self.isSelectedForBatch = isSelectedForBatch
        self.connectsSelectionTop = connectsSelectionTop
        self.connectsSelectionBottom = connectsSelectionBottom
        self.isDisintegrating = isDisintegrating
        self.isRecentlySentEntrance = isRecentlySentEntrance
        self.translatedText = translatedText
        self.showCompactTimestamps = showCompactTimestamps
        self.chatHandle = chatHandle
        self.store = store
        self.router = router
        self.rightClickRegistry = nil
        self.onReply = onReply
        self.onEdit = onEdit
        self.onJumpToMessage = onJumpToMessage
        self.onOpenComments = onOpenComments
    }

    init(
        messages: [ChatMessage],
        isFirstInGroup: Bool,
        isLastInGroup: Bool,
        showsDateHeader: String?,
        isLatestOutgoingInChat: Bool,
        isGroupOrChannel: Bool,
        isForumChat: Bool = false,
        selectedForumTopicId: Int64? = nil,
        isHighlighted: Bool,
        isSelectionMode: Bool = false,
        isSelectedForBatch: Bool = false,
        connectsSelectionTop: Bool = false,
        connectsSelectionBottom: Bool = false,
        isDisintegrating: Bool = false,
        isRecentlySentEntrance: Bool = false,
        translatedText: String? = nil,
        showCompactTimestamps: Bool,
        chatHandle: String,
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        rightClickRegistry: StageBubbleRightClickRegistry?,
        onReply: @escaping (ChatMessage) -> Void,
        onEdit: @escaping (ChatMessage) -> Void,
        onJumpToMessage: @escaping (Int64, Int64?) -> Void,
        onOpenComments: @escaping (ChatMessage) -> Void
    ) {
        self.messages = messages
        self.isFirstInGroup = isFirstInGroup
        self.isLastInGroup = isLastInGroup
        self.showsDateHeader = showsDateHeader
        self.isLatestOutgoingInChat = isLatestOutgoingInChat
        self.isGroupOrChannel = isGroupOrChannel
        self.isForumChat = isForumChat
        self.selectedForumTopicId = selectedForumTopicId
        self.isHighlighted = isHighlighted
        self.isSelectionMode = isSelectionMode
        self.isSelectedForBatch = isSelectedForBatch
        self.connectsSelectionTop = connectsSelectionTop
        self.connectsSelectionBottom = connectsSelectionBottom
        self.isDisintegrating = isDisintegrating
        self.isRecentlySentEntrance = isRecentlySentEntrance
        self.translatedText = translatedText
        self.showCompactTimestamps = showCompactTimestamps
        self.chatHandle = chatHandle
        self.store = store
        self.router = router
        self.rightClickRegistry = rightClickRegistry
        self.onReply = onReply
        self.onEdit = onEdit
        self.onJumpToMessage = onJumpToMessage
        self.onOpenComments = onOpenComments
    }

    nonisolated public static func == (lhs: MessageBubbleRowView, rhs: MessageBubbleRowView) -> Bool {
        // Fast scalar checks first before touching `messages` array on `x86_64`
        guard lhs.isDisintegrating == rhs.isDisintegrating,
              lhs.isRecentlySentEntrance == rhs.isRecentlySentEntrance,
              lhs.translatedText == rhs.translatedText,
              lhs.isHighlighted == rhs.isHighlighted,
              lhs.isSelectionMode == rhs.isSelectionMode,
              lhs.isSelectedForBatch == rhs.isSelectedForBatch,
              lhs.connectsSelectionTop == rhs.connectsSelectionTop,
              lhs.connectsSelectionBottom == rhs.connectsSelectionBottom,
              lhs.isFirstInGroup == rhs.isFirstInGroup,
              lhs.isLastInGroup == rhs.isLastInGroup,
              lhs.isLatestOutgoingInChat == rhs.isLatestOutgoingInChat,
              lhs.messages.count == rhs.messages.count,
              lhs.messages.first?.stableRenderIdentity == rhs.messages.first?.stableRenderIdentity,
              lhs.showsDateHeader == rhs.showsDateHeader,
              lhs.isGroupOrChannel == rhs.isGroupOrChannel,
              lhs.isForumChat == rhs.isForumChat,
              lhs.selectedForumTopicId == rhs.selectedForumTopicId,
              lhs.showCompactTimestamps == rhs.showCompactTimestamps,
              lhs.chatHandle == rhs.chatHandle
        else {
            return false
        }
        return Self.areMessageClustersVisuallyEqual(lhs.messages, rhs.messages)
    }

    nonisolated private static func areMessageClustersVisuallyEqual(_ lhs: [ChatMessage], _ rhs: [ChatMessage]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for idx in lhs.indices {
            let a = lhs[idx]
            let b = rhs[idx]
            if a == b { continue }
            // When TDLib upgrades an optimistic outgoing message (`tempId -> localTempId`)
            let sameIdentity = (a.stableRenderIdentity == b.stableRenderIdentity)
            let sameVisuals = sameIdentity
                && a.deliveryStatus == b.deliveryStatus
                && a.text == b.text
                && a.formattedText == b.formattedText
                && a.content == b.content
                && a.editedAt == b.editedAt
                && a.isPinned == b.isPinned
                && a.reactions == b.reactions
                && a.replyPreview == b.replyPreview
                && a.viewsCount == b.viewsCount
                && a.replyCommentCount == b.replyCommentCount
                && a.inlineKeyboardRows == b.inlineKeyboardRows
                && a.formattedTimeShort == b.formattedTimeShort
            if !sameVisuals {
                return false
            }
        }
        return true
    }

    private var primaryMessage: ChatMessage {
        messages[0]
    }

    private var tailMessage: ChatMessage {
        messages[messages.count - 1]
    }

    /// Critical TDLib album interaction target (`#103` Item 1): in grouped albums (`[msg0, msg1, .]`), TDLib
    /// stores reactions, `viewsCount`, `replyCommentCount`, `canGetMessageThread`.
    private var interactionMessage: ChatMessage {
        messages.first(where: {
            !$0.reactions.isEmpty || $0.replyCommentCount > 0 || $0.canGetMessageThread
        }) ?? primaryMessage
    }

    private var isMultiItemAlbum: Bool {
        messages.count > 1
    }

    private var isVisualMediaAlbum: Bool {
        guard isMultiItemAlbum else { return false }
        return messages.contains { msg in
            switch msg.content {
            case .photo, .animation, .video:
                return true
            default:
                return false
            }
        }
    }

    private var isFileOrAudioAlbum: Bool {
        isMultiItemAlbum && !isVisualMediaAlbum
    }

    private var isFramelessPayload: Bool {
        !isMultiItemAlbum && primaryMessage.content.rendersFrameless
    }

    private var activeInlineKeyboardRows: [[InlineKeyboardButtonItem]] {
        if !tailMessage.inlineKeyboardRows.isEmpty {
            return tailMessage.inlineKeyboardRows
        }
        return interactionMessage.inlineKeyboardRows
    }

    /// Minimum natural width demanded by `activeInlineKeyboardRows` (`tdesktop` `HistoryLayout::ReplyMarkup`),
    /// so short emoji rows (`[❤️] [🔥] [😂] [😮] [👍]`) stay compact inside `cardWidth` while wide multi-column bot menus expand bo.
    private var estimatedInlineMarkupMinWidth: CGFloat {
        guard !activeInlineKeyboardRows.isEmpty else { return 0 }
        var widestRow: CGFloat = 0
        for row in activeInlineKeyboardRows where !row.isEmpty {
            var rowW: CGFloat = CGFloat(max(0, row.count - 1)) * 4
            for btn in row {
                let glyphCount = max(1, btn.text.count)
                let textWidth = CGFloat(glyphCount) * (glyphCount <= 2 ? 12.0 : 6.9)
                let iconExtra: CGFloat = (btn.iconCustomEmojiId != nil ? 20 : 0)
                    + ((btn.isWebAppAction || btn.opensExternalURL || btn.isCopyAction) ? 15 : 0)
                let btnMin = max(44, 24 + textWidth + iconExtra)
                rowW += btnMin
            }
            if rowW > widestRow {
                widestRow = rowW
            }
        }
        return ceil(widestRow)
    }

    /// Channel posts render comments as an integrated full-width footer row INSIDE the card (`#103` Item 2),
    /// while Bot inline keyboards render below the bubble inside `UnifiedBubbleAndMarkupStackLayout`.
    private var hasAttachedMarkupRows: Bool {
        !activeInlineKeyboardRows.isEmpty
    }

    private var hasChannelCommentsRow: Bool {
        let inter = interactionMessage
        return primaryMessage.isChannelPost && (inter.replyCommentCount > 0 || inter.canGetMessageThread)
    }

    /// Whether reactions render as tucked corner iMessage Tapbacks (`true`) or an inline/below strip (`false`).
    private var usesCornerTapbackOverlay: Bool {
        let reactions = interactionMessage.reactions
        guard !reactions.isEmpty else { return false }
        return !primaryMessage.isChannelPost && reactions.count <= 3
    }

    /// Whether reactions render OUTSIDE below the bubble (non-channel posts with >3 reactions). Channel posts
    /// render reactions INLINE inside the bottom of the card (`#103` Item 2).
    private var showsExteriorReactionStripBelowBubble: Bool {
        let reactions = interactionMessage.reactions
        guard !reactions.isEmpty else { return false }
        return !primaryMessage.isChannelPost && !usesCornerTapbackOverlay
    }

    /// Indicates whether a `tdesktop`-style circular Quick Forward / Share button should appear beside the on
    /// bubble hover.
    private var showsQuickForwardCircleOnHover: Bool {
        guard primaryMessage.canBeForwarded else { return false }
        if isMultiItemAlbum { return true }
        switch primaryMessage.content {
        case .photo, .animation, .video, .sticker, .document, .audio, .voiceNote, .videoNote, .location, .venue, .story:
            return true
        default:
            return primaryMessage.isChannelPost
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let headerTitle = showsDateHeader {
                centeredTimestampHeader(headerTitle)
            }

            if case .serviceEvent(let eventText) = primaryMessage.content, !isMultiItemAlbum {
                serviceEventRow(text: eventText)
            } else {
                messageClusterRow
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("conversation-stage"))
                    } action: { stageFrame in
                        guard let registry = rightClickRegistry else { return }
                        let cid = primaryMessage.id
                        let mids = messages.map(\.id)
                        registry.updateClusterSpan(
                            id: cid,
                            minY: stageFrame.minY,
                            maxY: stageFrame.maxY,
                            messageIds: mids
                        )
                    }
                    .onDisappear {
                        rightClickRegistry?.removeClusterSpan(id: primaryMessage.id)
                    }
            }
        }
    }

    // MARK: - Centered Apple Messages Cluster Timestamp & Service Notice

    private func centeredTimestampHeader(_ title: String) -> some View {
        Text(title)
            .font(GramgramTypography.captionMeta)
            .foregroundStyle(GramgramPalette.secondaryLabel)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func serviceEventRow(text: String) -> some View {
        let actor = primaryMessage.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullNotice: String = {
            guard !actor.isEmpty,
                  !text.localizedCaseInsensitiveContains(actor),
                  let firstChar = text.first
            else { return text }
            let lowered = String(firstChar).lowercased() + text.dropFirst()
            return "\(actor) \(lowered)"
        }()

        return Text(fullNotice)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(GramgramPalette.secondaryLabel)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
            )
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Primary Outgoing / Incoming / Channel Post Row

    private var messageClusterRow: some View {
        let message = primaryMessage
        let tail = tailMessage
        let inter = interactionMessage
        let isOutgoing = message.isOutgoing
        let isFailed = isOutgoing && tail.deliveryStatus == .failed
        let showGroupAvatarColumn = !isOutgoing && isGroupOrChannel && !message.isChannelPost
        let maxBubbleWidth: CGFloat = message.isChannelPost ? 412 : 392
        let topClusterGap: CGFloat = (showsDateHeader != nil) ? 2 : (isFirstInGroup ? 8 : 2)
        let tapbackTopReserve: CGFloat = usesCornerTapbackOverlay ? 12 : 0
        let hasQuickShareSlot = !isSelectionMode && showsQuickForwardCircleOnHover

        return HStack(alignment: .center, spacing: 10) {
            if isSelectionMode {
                selectionCheckmarkButton()
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 2) {
                if isForumChat,
                   selectedForumTopicId == nil,
                   isFirstInGroup,
                   let topicId = message.forumTopicId,
                   topicId != 0
                {
                    let resolvedTopicName = (message.forumTopicName?.isEmpty == false ? message.forumTopicName : nil)
                        ?? store.activeForumTopics.first(where: { $0.id == topicId })?.name
                    if let topicName = resolvedTopicName, !topicName.isEmpty {
                        forumTopicJumpPill(topicId: topicId, topicName: topicName, focusMessageId: message.id)
                            .padding(.leading, showGroupAvatarColumn ? 40 : 4)
                            .padding(.bottom, 2)
                    }
                }

                HStack(alignment: .bottom, spacing: 6) {
                    if isOutgoing {
                        Spacer(minLength: hasQuickShareSlot ? 10 : 48)
                    } else if showGroupAvatarColumn {
                        if isLastInGroup {
                            SenderAvatarLeafView(
                                store: store,
                                peerID: message.senderUserId ?? message.senderChatId ?? message.chatId,
                                title: message.senderName,
                                avatarFileId: message.senderAvatarFileId,
                                colorSlot: message.senderColorSlot,
                                onTap: {
                                    guard !isSelectionMode else { return }
                                    if let uid = message.senderUserId, uid != 0 {
                                        if uid == store.currentUser?.id {
                                            store.isMyProfilePresented = true
                                        } else {
                                            store.inspectedPeerUserId = uid
                                        }
                                    } else if let scId = message.senderChatId, scId != 0, scId != message.chatId {
                                        store.selectedChatId = scId
                                    }
                                }
                            )
                        } else {
                            Color.clear.frame(width: 28, height: 28)
                        }
                    }

                    HStack(alignment: .center, spacing: 8) {
                        if isOutgoing && hasQuickShareSlot {
                            quickForwardHoverCircleButton
                                .opacity(isHovered ? 1 : 0)
                                .scaleEffect(isHovered ? 1 : 0.88)
                                .allowsHitTesting(isHovered)
                        }

                        bubbleAndMarkupStack(
                            message: message,
                            inter: inter,
                            isOutgoing: isOutgoing,
                            maxBubbleWidth: maxBubbleWidth,
                            tapbackTopReserve: tapbackTopReserve
                        )

                        if !isOutgoing && hasQuickShareSlot {
                            quickForwardHoverCircleButton
                                .opacity(isHovered ? 1 : 0)
                                .scaleEffect(isHovered ? 1 : 0.88)
                                .allowsHitTesting(isHovered)
                        }
                    }
                    .onDisappear {
                        if rightClickRegistry?.hoveredMessages?.first?.id == message.id {
                            rightClickRegistry?.hoveredMessages = nil
                        }
                    }
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if store.isUserLiveScrolling || isSelectionMode {
                            if isHovered { isHovered = false }
                            if rightClickRegistry?.hoveredMessages?.first?.id == message.id {
                                rightClickRegistry?.hoveredMessages = nil
                            }
                            return
                        }
                        if hovering {
                            rightClickRegistry?.hoveredMessages = messages
                        } else if rightClickRegistry?.hoveredMessages?.first?.id == message.id {
                            rightClickRegistry?.hoveredMessages = nil
                        }
                        if isHovered != hovering {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                isHovered = hovering
                            }
                        }
                    }

                    if isFailed {
                        Button {
                            isFailedRetryPopoverPresented.toggle()
                        } label: {
                            AnimatedSymbolIcon(
                                systemName: "exclamationmark.circle.fill",
                                preset: .attentionWiggle,
                                trigger: tail.id,
                                size: 19,
                                weight: .semibold,
                                foreground: GramgramPalette.destructive
                            )
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .focusEffectDisabled()
                        .padding(.bottom, 5)
                        .help("Message failed to send — Click to retry or delete")
                        .popover(isPresented: $isFailedRetryPopoverPresented, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 2) {
                                Button {
                                    isFailedRetryPopoverPresented = false
                                    let ids = messages.filter { $0.deliveryStatus == .failed }.map(\.id)
                                    let retryIds = ids.isEmpty ? [tail.id] : ids
                                    Task { await store.resendFailedMessages(chatId: tail.chatId, messageIds: retryIds) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(GramgramPalette.iMessageBlue)
                                            .frame(width: 16)
                                        Text("Try Again")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(GramgramPalette.primaryLabel)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Divider().padding(.vertical, 2)

                                Button {
                                    isFailedRetryPopoverPresented = false
                                    let ids = messages.map(\.id)
                                    Task { await store.deleteMessages(chatId: tail.chatId, messageIds: ids, revoke: false) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(GramgramPalette.destructive)
                                            .frame(width: 16)
                                        Text("Delete Message")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(GramgramPalette.destructive)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(6)
                            .frame(width: 176)
                        }
                    }

                    if !isOutgoing {
                        Spacer(minLength: hasQuickShareSlot ? 10 : 48)
                    }
                }

                if showsExteriorReactionStripBelowBubble {
                    reactionStrip(for: inter)
                        .padding(.leading, showGroupAvatarColumn ? 34 : 0)
                        .padding(.top, 2)
                }

                if isFailed {
                    Text("Not Delivered")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GramgramPalette.destructive)
                        .padding(.trailing, 4)
                        .padding(.top, 1)
                } else if isOutgoing && isLatestOutgoingInChat {
                    latestOutgoingStatusLabel(for: tail.deliveryStatus)
                        .padding(.trailing, 4)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: isOutgoing ? .trailing : .leading)
            .allowsHitTesting(!isSelectionMode)
        }
        .padding(.top, topClusterGap)
        .padding(.vertical, isSelectionMode ? 2 : 0)
        .padding(.horizontal, isSelectionMode ? 6 : 0)
        .background {
            if isSelectedForBatch {
                ConnectedSelectionHighlightShape(
                    topRadius: connectsSelectionTop ? 0 : 15,
                    bottomRadius: connectsSelectionBottom ? 0 : 15
                )
                .fill(GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.22 : 0.14))
                .padding(.top, connectsSelectionTop ? -topClusterGap : 0)
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: connectsSelectionTop)
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: connectsSelectionBottom)
            } else if jumpHighlightIntensity > 0.005 {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        Color.primary.opacity(
                            jumpHighlightIntensity * (colorScheme == .dark ? 0.085 : 0.055)
                        )
                    )
                    .padding(.vertical, -3)
                    .padding(.horizontal, -4)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: isSelectionMode)
        .animation(.spring(response: 0.26, dampingFraction: 0.82), value: isSelectedForBatch)
        .onAppear {
            if isHighlighted {
                triggerSmoothJumpIllumination()
            }
        }
        .onChange(of: isHighlighted) { _, nowHighlighted in
            if nowHighlighted {
                triggerSmoothJumpIllumination()
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            isSelectionMode
                ? TapGesture().onEnded { toggleClusterSelection() }
                : nil
        )
        .telegramOutgoingSendEntrance(
            renderIdentity: message.stableRenderIdentity,
            fallbackMessageId: message.id,
            isOutgoing: isOutgoing
        )
        .telegramParticleDisintegration(
            isDisintegrating: isDisintegrating,
            isOutgoing: isOutgoing,
            seedId: message.stableRenderIdentity
        )
    }

    // MARK: - Unified Pixel-Aligned Bubble + Bot Liquid Glass Markup Stack

    @ViewBuilder
    private func bubbleAndMarkupStack(
        message: ChatMessage,
        inter: ChatMessage,
        isOutgoing: Bool,
        maxBubbleWidth: CGFloat,
        tapbackTopReserve: CGFloat
    ) -> some View {
        let markupMessage = !tailMessage.inlineKeyboardRows.isEmpty ? tailMessage : inter
        let decoratedBubble = bubbleOrMediaContent(
            for: message,
            inter: inter,
            expandsToUnifiedMarkupWidth: hasAttachedMarkupRows
        )
        .overlay(alignment: isOutgoing ? .topLeading : .topTrailing) {
            if usesCornerTapbackOverlay {
                cornerTapbackOverlay(for: inter)
                    .offset(
                        x: isOutgoing ? -10 : 10,
                        y: -11
                    )
                    .zIndex(12)
            }
        }
        .padding(.top, tapbackTopReserve)
        .offset(x: dragOffsetX)
        .overlay(alignment: .trailing) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .offset(x: 26)
                .scaleEffect(min(1.0, abs(dragOffsetX) / 36.0))
                .opacity(abs(dragOffsetX) > 8 ? min(1.0, abs(dragOffsetX) / 32.0) : 0)
                .allowsHitTesting(false)
        }
        .onTapGesture(count: 2) {
            if !isSelectionMode && store.effectivePermissions(for: message.chatId).canSendBasicMessages {
                onReply(inter)
            }
        }
        .gesture(
            (isSelectionMode
                || messages.contains(where: { !$0.text.isEmpty })
                || !store.effectivePermissions(for: message.chatId).canSendBasicMessages)
                ? nil
                : replyDragGesture
        )

        if hasAttachedMarkupRows {
            UnifiedBubbleAndMarkupStackLayout(maxWidth: maxBubbleWidth, spacing: 4) {
                decoratedBubble

                ForEach(Array(activeInlineKeyboardRows.enumerated()), id: \.offset) { _, row in
                    inlineKeyboardRowView(row: row, message: markupMessage)
                }
            }
        } else {
            MaxWidthIntrinsicLayout(maxWidth: maxBubbleWidth) {
                decoratedBubble
            }
        }
    }

    // MARK: - Bot Liquid Glass Inline Keyboard Row (with Custom Emoji Icons & Mini WebApp Badge)

    private func inlineKeyboardRowView(
        row: [InlineKeyboardButtonItem],
        message: ChatMessage
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(row) { button in
                Button {
                    Task { await store.activateInlineKeyboardButton(button, in: message) }
                } label: {
                    HStack(spacing: 5) {
                        if let iconId = button.iconCustomEmojiId {
                            CustomEmojiInlineIconView(
                                store: store,
                                customEmojiId: iconId,
                                size: 16,
                                allowsAnimation: true
                            )
                        }

                        Text(button.text)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                            .lineLimit(1)

                        if button.isWebAppAction {
                            Image(systemName: "macwindow")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                        } else if button.opensExternalURL {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                        } else if button.isCopyAction {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .messagesBotInlineGlassButton(cornerRadius: 11)
            }
        }
    }

    @ViewBuilder
    private func fallbackContextMenuItems(for inter: ChatMessage) -> some View {
        let perms = store.effectivePermissions(for: inter.chatId)
        if perms.canSendBasicMessages {
            Button("Reply", systemImage: "arrowshape.turn.up.left") {
                onReply(inter)
            }
        }
        if inter.canBeEdited && messages.count == 1 {
            Button("Edit", systemImage: "pencil") {
                onEdit(inter)
            }
        }
        if perms.canPinMessages {
            Button(inter.isPinned ? "Unpin" : "Pin", systemImage: inter.isPinned ? "pin.slash" : "pin") {
                Task { await store.toggleMessagePin(chatId: inter.chatId, messageId: inter.id, isPinned: inter.isPinned) }
            }
        }
        if perms.canSendBasicMessages || (inter.canBeEdited && messages.count == 1) || perms.canPinMessages {
            Divider()
        }
        let combinedText = messages.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
        if !combinedText.isEmpty && !perms.hasProtectedContent {
            Button("Copy Text", systemImage: "doc.on.doc") {
                store.copyToPasteboard(combinedText)
            }
        }
        if case .photo(let p, _) = primaryMessage.content,
           primaryMessage.selfDestructSeconds == nil,
           primaryMessage.isExpiredSelfDestruct != true,
           !perms.hasProtectedContent,
           let photoURL = store.fileURL(for: p.bestDisplayVariant?.fileId) ?? store.fileURL(for: p.previewVariant?.fileId)
        {
            Button("Copy Image", systemImage: "photo.on.rectangle") {
                store.copyImageFileToPasteboard(photoURL)
            }
        }
        Button("Copy Message Link", systemImage: "link") {
            Task { await store.copyMessageLink(chatId: inter.chatId, messageId: inter.id) }
        }
        if primaryMessage.canBeForwarded {
            Button("Forward", systemImage: "arrowshape.turn.up.right") {
                store.beginForwarding(messages)
            }
        }
        Button("Select", systemImage: "checkmark.circle") {
            store.beginSelectingMessages(startingWith: inter.id)
        }
        if tailMessage.canBeDeletedForAllUsers || tailMessage.canBeDeletedOnlyForSelf {
            Divider()
            if tailMessage.canBeDeletedForAllUsers {
                Button(
                    tailMessage.isOutgoing ? "Unsend for Everyone" : "Delete for Everyone",
                    systemImage: "arrow.uturn.backward.circle",
                    role: .destructive
                ) {
                    let ids = messages.map(\.id)
                    Task { await store.deleteMessages(chatId: tailMessage.chatId, messageIds: ids, revoke: true) }
                }
            }
            if tailMessage.canBeDeletedOnlyForSelf || tailMessage.canBeDeletedForAllUsers {
                Button("Delete Only for Me", systemImage: "trash", role: .destructive) {
                    let ids = messages.map(\.id)
                    Task { await store.deleteMessages(chatId: tailMessage.chatId, messageIds: ids, revoke: false) }
                }
            }
        }
    }

    private func triggerSmoothJumpIllumination() {
        jumpHighlightFadeTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            jumpHighlightIntensity = 1.0
        }
        jumpHighlightFadeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(480))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 1.35)) {
                jumpHighlightIntensity = 0.0
            }
        }
    }

    private func selectionCheckmarkButton() -> some View {
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                toggleClusterSelection()
            }
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(
                        isSelectedForBatch ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel.opacity(0.55),
                        lineWidth: 1.5
                    )
                    .background(
                        Circle()
                            .fill(isSelectedForBatch ? GramgramPalette.iMessageBlue : Color.clear)
                    )
                    .frame(width: 22, height: 22)

                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .scaleEffect(isSelectedForBatch ? 1.0 : 0.4)
                    .opacity(isSelectedForBatch ? 1.0 : 0.0)
            }
            .scaleEffect(isSelectedForBatch ? 1.04 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.74), value: isSelectedForBatch)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel(isSelectedForBatch ? "Deselect message" : "Select message")
    }

    private func toggleClusterSelection() {
        for msg in messages {
            if isSelectedForBatch {
                if store.selectedMessageIds.contains(msg.id) {
                    store.toggleMessageSelection(msg.id)
                }
            } else {
                if !store.selectedMessageIds.contains(msg.id) {
                    store.toggleMessageSelection(msg.id)
                }
            }
        }
    }

    private func forumTopicJumpPill(topicId: Int64, topicName: String, focusMessageId: Int64) -> some View {
        Button {
            // `tdesktop` `MakeTopicButtonLink` (`history_view_message.cpp:518`): Switch topic slice in < 0.4ms WITHOUT wrapping.
            store.selectForumTopic(topicId, focusMessageId: focusMessageId)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "number")
                    .font(.system(size: 9.5, weight: .bold))
                Text(topicName)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
            }
            .foregroundStyle(GramgramPalette.iMessageBlue)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(GramgramPalette.iMessageBlue.opacity(0.12))
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Filter by topic #\(topicName)")
    }

    private var quickForwardHoverCircleButton: some View {
        Button {
            quickForwardTrigger &+= 1
            store.beginForwarding(messages)
        } label: {
            AnimatedSymbolIcon(
                systemName: "arrowshape.turn.up.right.fill",
                preset: .sendLaunch,
                trigger: quickForwardTrigger,
                size: 12,
                weight: .semibold,
                foreground: GramgramPalette.floatingChromeIcon(for: colorScheme)
            )
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .messagesCircularActionGlass()
        .help("Forward…")
        .accessibilityLabel("Forward message")
    }

    @ViewBuilder
    private func latestOutgoingStatusLabel(for status: DeliveryStatus) -> some View {
        let labelText: String = switch status {
        case .sending: "Sending…"
        case .sent: "Delivered"
        case .read: "Read"
        case .failed: "Not Delivered"
        }

        Text(labelText)
            .font(GramgramTypography.captionMeta)
            .foregroundStyle(GramgramPalette.secondaryLabel)
    }

    // MARK: - All 6 `tdesktop` Media / Album / File Bubble Cases Dispatch (`#100` Item 2 + `#103` Item 2)

    private func showsInsideBubbleSenderHeader(for msg: ChatMessage) -> Bool {
        msg.isChannelPost || (!msg.isOutgoing && isGroupOrChannel && isFirstInGroup)
    }

    @ViewBuilder
    private func bubbleOrMediaContent(
        for message: ChatMessage,
        inter: ChatMessage,
        expandsToUnifiedMarkupWidth: Bool = false
    ) -> some View {
        let hasTopHeaderChrome = showsInsideBubbleSenderHeader(for: message)
            || (message.forwardInfo != nil)
            || (message.replyPreview != nil)
        let hasChannelBottomChrome = message.isChannelPost
            && (!inter.reactions.isEmpty || hasChannelCommentsRow || (inter.viewsCount ?? 0) > 0)

        if isFramelessPayload {
            framelessContentSurface(for: message)
        } else if isVisualMediaAlbum {
            // Case 1 (Standalone Visual Album) vs Case 4 (Captioned / Channel Visual Album)
            let hasCaption = messages.contains { !$0.formattedText.text.isEmpty }
            if !hasCaption && !hasTopHeaderChrome && !hasChannelBottomChrome {
                let maxAllowedAlbumW: CGFloat = message.isChannelPost ? 412 : 392
                let baseStandaloneW: CGFloat = message.isChannelPost ? 396 : 360
                let standaloneAlbumWidth = expandsToUnifiedMarkupWidth
                    ? min(maxAllowedAlbumW, max(baseStandaloneW, estimatedInlineMarkupMinWidth))
                    : baseStandaloneW
                PhotoAlbumGridView(
                    store: store,
                    messages: messages,
                    maxWidth: standaloneAlbumWidth,
                    fillsMaxWidth: true,
                    topCorners: 18,
                    bottomCorners: 18
                )
                .overlay(alignment: .bottomTrailing) {
                    floatingMediaTimestampPill(for: inter)
                        .padding(8)
                }
            } else {
                unifiedVisualAlbumCard(
                    message: message,
                    inter: inter,
                    expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
                )
            }
        } else if isFileOrAudioAlbum {
            // Case 6 (Grouped Files / Audio + Optional Caption)
            unifiedFileOrAudioBatchBubble(
                message: message,
                inter: inter,
                expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
            )
        } else if isSingleVisualMediaPayload(message) {
            let captionText = message.formattedText.text
            if captionText.isEmpty
                && !hasTopHeaderChrome
                && !hasChannelBottomChrome {
                // Case 2 — Single Photo / Video / GIF / Self-Destruct Card ONLY (`📌` pin & `Edited` render directly inside the.
                standaloneVisualMediaSurface(
                    for: message,
                    inter: inter,
                    expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
                )
            } else {
                // Case 3 — Single Photo / Video / GIF + Text (or Channel Header/Footer)
                unifiedSingleVisualMediaCard(
                    message: message,
                    inter: inter,
                    expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
                )
            }
        } else if isSingleDocumentOrAudioWithCaption(message) {
            // Case 6 — Single File / Audio + Text Caption in Unified Card (`308.356pt`)
            unifiedFileOrAudioBatchBubble(
                message: message,
                inter: inter,
                expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
            )
        } else {
            // Text, Link Preview, Case 5 (Single File ONLY), Voice Note, Poll, Location, Contact, Call
            let isFlushMap = hasFlushMapAttachment(message)
            styledIMessageBubble(
                for: message,
                inter: inter,
                mediaFlushPadding: isFlushMap,
                expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
            ) {
                let secondaryFg: Color = message.isOutgoing ? .white.opacity(0.80) : GramgramPalette.secondaryLabel
                singlePayloadBody(for: message, secondaryFg: secondaryFg)
            }
        }
    }

    private func isSingleVisualMediaPayload(_ message: ChatMessage) -> Bool {
        switch message.content {
        case .photo, .animation, .video:
            true
        default:
            false
        }
    }

    private func isSingleDocumentOrAudioWithCaption(_ message: ChatMessage) -> Bool {
        switch message.content {
        case .document(_, let caption), .audio(_, let caption):
            return !caption.text.isEmpty
        default:
            return false
        }
    }

    private func hasFlushMapAttachment(_ message: ChatMessage) -> Bool {
        switch message.content {
        case .location, .venue:
            true
        default:
            false
        }
    }

    private func clusterBubbleClipRadii(
        isOutgoing: Bool,
        isChannelPost: Bool,
        expandsToUnifiedMarkupWidth: Bool
    ) -> RectangleCornerRadii {
        let outerR: CGFloat = 18
        let tightR: CGFloat = 6
        let hasTail = isLastInGroup && !isChannelPost && !expandsToUnifiedMarkupWidth
        let mergesPrev = !isFirstInGroup
        let mergesNext = !isLastInGroup || expandsToUnifiedMarkupWidth
        if isOutgoing {
            return RectangleCornerRadii(
                topLeading: outerR,
                bottomLeading: outerR,
                bottomTrailing: (!hasTail && mergesNext) ? tightR : outerR,
                topTrailing: mergesPrev ? tightR : outerR
            )
        } else {
            return RectangleCornerRadii(
                topLeading: mergesPrev ? tightR : outerR,
                bottomLeading: (!hasTail && mergesNext) ? tightR : outerR,
                bottomTrailing: outerR,
                topTrailing: outerR
            )
        }
    }

    // MARK: - Case 2: Standalone Single Photo / Video / GIF + Frosted Timestamp Pill

    @ViewBuilder
    private func standaloneVisualMediaSurface(
        for message: ChatMessage,
        inter: ChatMessage,
        expandsToUnifiedMarkupWidth: Bool = false
    ) -> some View {
        let baseMaxW: CGFloat = message.isChannelPost ? 392 : 348
        let maxW: CGFloat = expandsToUnifiedMarkupWidth
            ? min(message.isChannelPost ? 412 : 392, max(baseMaxW, estimatedInlineMarkupMinWidth))
            : baseMaxW
        let clusterRadii = clusterBubbleClipRadii(
            isOutgoing: message.isOutgoing,
            isChannelPost: message.isChannelPost,
            expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
        )

        Group {
            if let ttl = message.selfDestructSeconds {
                ephemeralSelfDestructMediaCard(
                    for: message,
                    ttlSeconds: ttl,
                    cardWidth: expandsToUnifiedMarkupWidth ? maxW : 244,
                    topCorners: 0,
                    bottomCorners: 0
                )
            } else {
                switch message.content {
                case .photo(let photo, _):
                    ProgressivePhotoMediaView(
                        store: store,
                        message: message,
                        photo: photo,
                        maxBubbleWidth: maxW,
                        maxBubbleHeight: 460,
                        fillsMaxBubbleWidth: expandsToUnifiedMarkupWidth,
                        topCorners: 0,
                        bottomCorners: 0
                    )

                case .animation(let anim, _):
                    NativeLoopingGifView(
                        store: store,
                        animation: anim,
                        contentMode: .fill,
                        showsGifBadge: true
                    )

                case .video(let video, _):
                    VideoAttachmentView(
                        store: store,
                        message: message,
                        video: video,
                        maxBubbleWidth: maxW,
                        maxBubbleHeight: 460,
                        fillsMaxBubbleWidth: expandsToUnifiedMarkupWidth,
                        topCorners: 0,
                        bottomCorners: 0
                    )

                default:
                    EmptyView()
                }
            }
        }
        .clipShape(UnevenRoundedRectangle(cornerRadii: clusterRadii, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            floatingMediaTimestampPill(for: inter)
                .padding(8)
        }
    }

    // MARK: - Case 3: Single Photo / Video / GIF + Text (`100%` Edge-to-Edge Media, `0pt` Side Void)

    private func unifiedSingleVisualMediaCard(
        message msg: ChatMessage,
        inter: ChatMessage,
        expandsToUnifiedMarkupWidth: Bool
    ) -> some View {
        let maxMediaW: CGFloat = msg.isChannelPost ? 396 : 348
        let minCardW: CGFloat = msg.isChannelPost ? 236 : 188
        let computedMediaWidth: CGFloat = {
            switch msg.content {
            case .photo(let photo, _):
                let best = photo.bestDisplayVariant
                return ProgressivePhotoMediaView.fittedBubbleSize(
                    pixelWidth: best?.width ?? photo.minithumbnail?.width ?? 1280,
                    pixelHeight: best?.height ?? photo.minithumbnail?.height ?? 960,
                    minWidth: 148,
                    maxWidth: maxMediaW,
                    maxHeight: 460
                ).width
            case .video(let video, _):
                return ProgressivePhotoMediaView.fittedBubbleSize(
                    pixelWidth: video.width,
                    pixelHeight: video.height,
                    minWidth: 148,
                    maxWidth: maxMediaW,
                    maxHeight: 460
                ).width
            case .animation(let anim, _):
                return ProgressivePhotoMediaView.fittedBubbleSize(
                    pixelWidth: anim.width,
                    pixelHeight: anim.height,
                    minWidth: 148,
                    maxWidth: 320,
                    maxHeight: 320
                ).width
            default:
                return 320
            }
        }()

        let maxAllowedCardW: CGFloat = msg.isChannelPost ? 412 : 392
        let baseCardWidth = max(minCardW, computedMediaWidth)
        let cardWidth: CGFloat = expandsToUnifiedMarkupWidth
            ? min(maxAllowedCardW, max(baseCardWidth, estimatedInlineMarkupMinWidth))
            : baseCardWidth
        let hasTopHeader = showsInsideBubbleSenderHeader(for: msg) || msg.forwardInfo != nil || msg.replyPreview != nil
        let captionContent = msg.formattedText
        let hasCaption = !captionContent.text.isEmpty
        let showsFooterMeta = hasCaption || msg.isChannelPost
        let secondaryFg: Color = msg.isOutgoing ? .white.opacity(0.82) : GramgramPalette.secondaryLabel

        return VStack(alignment: .leading, spacing: 0) {
            if hasTopHeader {
                BubbleInnerColumnLayout(spacing: 4) {
                    if showsInsideBubbleSenderHeader(for: msg) {
                        senderHeaderLine(for: msg)
                    }
                    if let forwardInfo = msg.forwardInfo {
                        forwardedHeaderLine(forwardInfo, isOutgoing: msg.isOutgoing)
                    }
                    if let reply = msg.replyPreview {
                        replyHeaderButton(reply, isOutgoing: msg.isOutgoing)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 7)
            }

            // 100% Edge-to-Edge Visual Media (`0pt` side void — media width ALWAYS equals `cardWidth`.)
            Group {
                if let ttl = msg.selfDestructSeconds {
                    ephemeralSelfDestructMediaCard(
                        for: msg,
                        ttlSeconds: ttl,
                        cardWidth: cardWidth,
                        topCorners: 0,
                        bottomCorners: 0
                    )
                } else {
                    switch msg.content {
                    case .photo(let photo, _):
                        ProgressivePhotoMediaView(
                            store: store,
                            message: msg,
                            photo: photo,
                            maxBubbleWidth: cardWidth,
                            maxBubbleHeight: 460,
                            fillsMaxBubbleWidth: true,
                            topCorners: 0,
                            bottomCorners: 0
                        )

                    case .video(let video, _):
                        VideoAttachmentView(
                            store: store,
                            message: msg,
                            video: video,
                            maxBubbleWidth: cardWidth,
                            maxBubbleHeight: 460,
                            fillsMaxBubbleWidth: true,
                            topCorners: 0,
                            bottomCorners: 0
                        )

                    case .animation(let anim, _):
                        NativeLoopingGifView(
                            store: store,
                            animation: anim,
                            contentMode: .fill,
                            showsGifBadge: true
                        )
                        .frame(width: cardWidth)

                    default:
                        EmptyView()
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !showsFooterMeta {
                    floatingMediaTimestampPill(for: inter)
                        .padding(8)
                }
            }

            if hasCaption || showsFooterMeta {
                VStack(alignment: .leading, spacing: 6) {
                    if hasCaption {
                        formattedMessageText(
                            captionContent,
                            message: msg,
                            isOutgoing: msg.isOutgoing
                        )
                    }

                    if msg.isChannelPost {
                        channelInlineReactionsAndViewsRow(for: inter, secondaryFg: secondaryFg)
                    } else if store.showCompactTimestamps || inter.editedAt != nil || inter.isPinned {
                        HStack(spacing: 4) {
                            Spacer(minLength: 4)
                            inlineBubbleMetadata(for: inter, secondaryFg: secondaryFg)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, hasChannelCommentsRow ? 8 : 9)
                .frame(width: cardWidth, alignment: .leading)
            }

            if hasChannelCommentsRow {
                integratedChannelCommentsFooterRow(for: inter)
            }
        }
        .frame(width: cardWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(
            UnevenRoundedRectangle(
                cornerRadii: clusterBubbleClipRadii(
                    isOutgoing: msg.isOutgoing,
                    isChannelPost: msg.isChannelPost,
                    expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
                ),
                style: .continuous
            )
        )
        .iMessageBubbleBackground(
            isOutgoing: msg.isOutgoing,
            hasTail: isLastInGroup && !msg.isChannelPost && !expandsToUnifiedMarkupWidth,
            mergesWithPrevious: !isFirstInGroup,
            mergesWithNext: !isLastInGroup || expandsToUnifiedMarkupWidth,
            colorScheme: colorScheme,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Case 4: Media Album + Text (`100%` Full-Bleed `PhotoAlbumGridView`, `0pt` Side Void — & 8)

    private func unifiedVisualAlbumCard(
        message: ChatMessage,
        inter: ChatMessage,
        expandsToUnifiedMarkupWidth: Bool
    ) -> some View {
        let maxAllowedAlbumW: CGFloat = message.isChannelPost ? 412 : 392
        let baseAlbumWidth: CGFloat = message.isChannelPost ? 396 : 360
        let albumWidth: CGFloat = expandsToUnifiedMarkupWidth
            ? min(maxAllowedAlbumW, max(baseAlbumWidth, estimatedInlineMarkupMinWidth))
            : baseAlbumWidth
        let hasTopHeader = showsInsideBubbleSenderHeader(for: message) || message.forwardInfo != nil || message.replyPreview != nil
        let firstCaptionMessage = messages.first { !$0.formattedText.text.isEmpty }
        let hasCaption = (firstCaptionMessage != nil)
        let showsFooterMeta = message.isChannelPost || store.showCompactTimestamps || inter.editedAt != nil || inter.isPinned || !inter.reactions.isEmpty
        let secondaryFg: Color = message.isOutgoing ? .white.opacity(0.82) : GramgramPalette.secondaryLabel

        return VStack(alignment: .leading, spacing: 0) {
            if hasTopHeader {
                BubbleInnerColumnLayout(spacing: 4) {
                    if showsInsideBubbleSenderHeader(for: message) {
                        senderHeaderLine(for: message)
                    }
                    if let forwardInfo = message.forwardInfo {
                        forwardedHeaderLine(forwardInfo, isOutgoing: message.isOutgoing)
                    }
                    if let reply = message.replyPreview {
                        replyHeaderButton(reply, isOutgoing: message.isOutgoing)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 7)
            }

            // 100.0% Full-Bleed `TDesktopGroupedMediaLayouter` Mosaic (`0pt` side margin.)
            PhotoAlbumGridView(
                store: store,
                messages: messages,
                maxWidth: albumWidth,
                fillsMaxWidth: true,
                topCorners: 0,
                bottomCorners: 0
            )

            if hasCaption || showsFooterMeta {
                VStack(alignment: .leading, spacing: 6) {
                    if let captioned = firstCaptionMessage {
                        formattedMessageText(
                            captioned.formattedText,
                            message: captioned,
                            isOutgoing: message.isOutgoing
                        )
                    }

                    if message.isChannelPost {
                        channelInlineReactionsAndViewsRow(for: inter, secondaryFg: secondaryFg)
                    } else if store.showCompactTimestamps || inter.editedAt != nil || inter.isPinned {
                        HStack(spacing: 4) {
                            Spacer(minLength: 4)
                            inlineBubbleMetadata(for: inter, secondaryFg: secondaryFg)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, hasChannelCommentsRow ? 8 : 9)
                .frame(width: albumWidth, alignment: .leading)
            }

            if hasChannelCommentsRow {
                integratedChannelCommentsFooterRow(for: inter)
            }
        }
        .frame(width: albumWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(
            UnevenRoundedRectangle(
                cornerRadii: clusterBubbleClipRadii(
                    isOutgoing: message.isOutgoing,
                    isChannelPost: message.isChannelPost,
                    expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
                ),
                style: .continuous
            )
        )
        .iMessageBubbleBackground(
            isOutgoing: message.isOutgoing,
            hasTail: isLastInGroup && !message.isChannelPost && !expandsToUnifiedMarkupWidth,
            mergesWithPrevious: !isFirstInGroup,
            mergesWithNext: !isLastInGroup || expandsToUnifiedMarkupWidth,
            colorScheme: colorScheme,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Case 6: File(s) + Text / Grouped Files Unified Bubble (`tdesktop` Synchronized Inner Width)

    private func unifiedFileOrAudioBatchBubble(
        message: ChatMessage,
        inter: ChatMessage,
        expandsToUnifiedMarkupWidth: Bool
    ) -> some View {
        let firstCaptionMsg = messages.first { !$0.formattedText.text.isEmpty }
        let maxInnerWidth: CGFloat = message.isChannelPost ? 388 : 368

        return styledIMessageBubble(
            for: message,
            inter: inter,
            mediaFlushPadding: false,
            expandsToUnifiedMarkupWidth: expandsToUnifiedMarkupWidth
        ) {
            TDesktopUnifiedAttachmentAndCaptionLayout(
                maxWidth: maxInnerWidth,
                minWidth: 236,
                attachmentCount: messages.count,
                spacing: 6
            ) {
                ForEach(messages) { itemMsg in
                    Group {
                        switch itemMsg.content {
                        case .document(let doc, _):
                            DocumentAttachmentView(
                                store: store,
                                document: doc,
                                isOutgoing: message.isOutgoing,
                                fillsAvailableWidth: true
                            )

                        case .audio(let audio, _):
                            VoiceNoteAttachmentView(
                                store: store,
                                message: itemMsg,
                                audio: audio,
                                fillsAvailableWidth: true
                            )

                        default:
                            EmptyView()
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(
                                message.isOutgoing
                                    ? Color.white.opacity(0.13)
                                    : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045)
                            )
                    )
                }

                if let captioned = firstCaptionMsg {
                    formattedMessageText(
                        captioned.formattedText,
                        message: captioned,
                        isOutgoing: message.isOutgoing
                    )
                    .padding(.top, 1)
                }
            }
        }
    }

    private func floatingMediaTimestampPill(for inter: ChatMessage) -> some View {
        HStack(spacing: 4) {
            if inter.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8.5, weight: .bold))
            }
            if !inter.formattedViewsCount.isEmpty {
                Label(inter.formattedViewsCount, systemImage: "eye")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
            }
            if inter.editedAt != nil {
                Text("Edited")
                    .font(.system(size: 9.5, weight: .medium))
            }
            if !inter.formattedTimeShort.isEmpty {
                Text(inter.formattedTimeShort)
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
            }
            if inter.isOutgoing {
                TelegramReadCheckmarksView(
                    status: tailMessage.deliveryStatus,
                    size: 9.5,
                    tint: .white
                )
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.52))
        )
        .allowsHitTesting(false)
    }

    // MARK: - `tdesktop` `UnwrappedMedia` Surface (Stickers, `104pt` Animated Emojis, Circular Video Notes, Dice)

    @ViewBuilder
    private func framelessContentSurface(for message: ChatMessage) -> some View {
        let inter = interactionMessage
        let hasSideSurrounding = (message.replyPreview != nil)
            || (message.forwardInfo != nil)
            || (message.viaBotUsername?.isEmpty == false)

        VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: 4) {
            if showsInsideBubbleSenderHeader(for: message) && !hasSideSurrounding {
                senderHeaderLine(for: message)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(colorScheme == .dark ? 0.44 : 0.08))
                    )
                    .fixedSize(horizontal: true, vertical: true)
            }

            HStack(alignment: .top, spacing: 8) {
                if message.isOutgoing && hasSideSurrounding {
                    unwrappedSurroundingContextCard(for: message)
                        .padding(.top, 2)
                }

                unwrappedMediaCoreArtwork(for: message, inter: inter)

                if !message.isOutgoing && hasSideSurrounding {
                    unwrappedSurroundingContextCard(for: message)
                        .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder
    private func unwrappedMediaCoreArtwork(for message: ChatMessage, inter: ChatMessage) -> some View {
        let isStickerOrEmoji: Bool = switch message.content {
        case .sticker, .animatedEmoji: true
        default: false
        }

        Group {
            switch message.content {
            case .sticker(let sticker):
                StickerBubbleView(
                    store: store,
                    sticker: sticker,
                    isAnimatedEmojiOverride: false,
                    timestampText: nil,
                    onInspectStickerSet: {
                        if sticker.setId != 0 {
                            store.presentStickerSetPreview(setId: sticker.setId)
                        }
                    }
                )

            case .animatedEmoji(let sticker, let rawEmoji):
                var emojiView = StickerBubbleView(
                    store: store,
                    sticker: sticker,
                    isAnimatedEmojiOverride: true,
                    timestampText: nil,
                    onInspectStickerSet: {
                        if sticker.setId != 0 {
                            store.presentStickerSetPreview(setId: sticker.setId)
                        }
                    }
                )
                let _ = {
                    emojiView.onClickAnimatedEmoji = {
                        store.triggerAnimatedEmojiOrEffectClick(
                            chatId: message.chatId,
                            messageId: message.id,
                            emoji: rawEmoji.isEmpty ? sticker.emoji : rawEmoji
                        )
                    }
                }()
                emojiView

            case .videoNote(let videoNote):
                RoundVideoNoteView(
                    store: store,
                    message: message,
                    videoNote: videoNote
                )

            case .dice(let emoji, let value):
                DiceAttachmentView(
                    emoji: emoji,
                    value: value,
                    isOutgoing: false
                )

            default:
                EmptyView()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !inter.formattedTimeShort.isEmpty {
                floatingMediaTimestampPill(for: inter)
                    .offset(
                        x: isStickerOrEmoji ? (message.isOutgoing ? 0 : 12) : 0,
                        y: -2
                    )
            }
        }
        .padding(.trailing, (!message.isOutgoing && isStickerOrEmoji) ? 14 : 0)
    }

    /// `tdesktop` `UnwrappedMedia::drawSurrounding` (`history_view_media_unwrapped.cpp:351-392`): Renders a a
    /// snug, intrinsic-width floating translucent pill (`maxWidth: 196pt`) right beside Sticker / VideoNote / Dice so.
    private func unwrappedSurroundingContextCard(for message: ChatMessage) -> some View {
        let pillBg = colorScheme == .dark
            ? Color.black.opacity(0.46)
            : GramgramPalette.incomingBubbleFill(colorScheme: colorScheme, highContrast: contrast == .increased)

        return VStack(alignment: .leading, spacing: 4) {
            if showsInsideBubbleSenderHeader(for: message) {
                senderHeaderLine(for: message)
            }

            if let viaBot = message.viaBotUsername, !viaBot.isEmpty {
                viaBotHeaderLine(viaBot, isOutgoing: false)
            }

            if let forwardInfo = message.forwardInfo {
                forwardedHeaderLine(forwardInfo, isOutgoing: false)
            }

            if let reply = message.replyPreview {
                compactUnwrappedReplyPill(reply)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(pillBg)
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.07),
                            lineWidth: 0.6
                        )
                }
        )
        .frame(maxWidth: 196, alignment: .leading)
        .fixedSize(horizontal: true, vertical: true)
    }

    private func compactUnwrappedReplyPill(_ reply: ReplyPreview) -> some View {
        let thumbSlot = reply.thumbnailFileId.map { store.fileSlot(for: $0) }
        let thumbURL = thumbSlot?.localURL ?? store.fileURL(for: reply.thumbnailFileId)

        return Button {
            if reply.isStoryReply, let posterId = reply.storyPosterChatId, let sid = reply.storyId, sid != 0 {
                Task {
                    await store.openSpecificStory(posterChatId: posterId, storyId: sid)
                }
            } else if reply.messageId != 0 {
                onJumpToMessage(reply.messageId, reply.chatId)
            }
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(GramgramPalette.iMessageBlue)
                    .frame(width: 2.5, height: thumbURL != nil || reply.isStoryReply ? 30 : 26)

                if let thumbURL,
                   let nsImg = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 80) ?? NSImage(contentsOf: thumbURL)
                {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else if reply.isStoryReply {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(GramgramPalette.iMessageBlue.opacity(0.16))
                            .frame(width: 28, height: 28)
                        Image(systemName: "circle.dashed.inset.filled")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3.5) {
                        Text(reply.senderName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .lineLimit(1)

                        if reply.isStoryReply {
                            Image(systemName: "circle.dashed")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(GramgramPalette.iMessageBlue.opacity(0.88))
                        }
                    }

                    Text(reply.quoteText ?? reply.excerpt)
                        .font(.system(size: 11.5))
                        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.88) : GramgramPalette.primaryLabel)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(reply.isStoryReply ? "View replied story" : "Jump to original message")
        .task(id: reply.thumbnailFileId) {
            if let fid = reply.thumbnailFileId, fid != 0, thumbURL == nil {
                store.downloadFile(fileId: fid, priority: 20)
            }
        }
    }

    // MARK: - `tdesktop` Intrinsic-Width Solid iMessage Bubble Surface (`HistoryView::Message::performCountOptimalSize`)

    private func styledIMessageBubble<Content: View>(
        for message: ChatMessage,
        inter: ChatMessage,
        mediaFlushPadding: Bool,
        expandsToUnifiedMarkupWidth: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let secondaryFg: Color = message.isOutgoing ? .white.opacity(0.80) : GramgramPalette.secondaryLabel
        let showsChannelFooter = message.isChannelPost
        let showsStandardInlineMeta = !message.isChannelPost && (store.showCompactTimestamps || inter.editedAt != nil || inter.isPinned)
        let horizontalPad: CGFloat = mediaFlushPadding ? 7 : 12
        let verticalPad: CGFloat = mediaFlushPadding ? 7 : 8
        let bottomPad: CGFloat = hasChannelCommentsRow ? 8 : verticalPad
        let maxAllowedWidth: CGFloat = message.isChannelPost ? 412 : 392

        return TDesktopBubbleEnvelopeLayout(
            horizontalPad: horizontalPad,
            topPad: verticalPad,
            bottomPad: bottomPad,
            maxWidth: maxAllowedWidth,
            hasMetaRow: showsChannelFooter || showsStandardInlineMeta,
            hasCommentsFooter: hasChannelCommentsRow,
            expandsToProposal: expandsToUnifiedMarkupWidth
        ) {
            BubbleInnerColumnLayout(spacing: 5) {
                if showsInsideBubbleSenderHeader(for: message) {
                    senderHeaderLine(for: message)
                }

                if let viaBot = message.viaBotUsername, !viaBot.isEmpty {
                    viaBotHeaderLine(viaBot, isOutgoing: message.isOutgoing)
                }

                if let forwardInfo = message.forwardInfo {
                    forwardedHeaderLine(forwardInfo, isOutgoing: message.isOutgoing)
                }

                if let reply = message.replyPreview {
                    replyHeaderButton(reply, isOutgoing: message.isOutgoing)
                }

                content()
            }

            if showsChannelFooter {
                channelInlineReactionsAndViewsRow(for: inter, secondaryFg: secondaryFg)
            } else if showsStandardInlineMeta {
                HStack(spacing: 5) {
                    Spacer(minLength: 4)
                    inlineBubbleMetadata(for: inter, secondaryFg: secondaryFg)
                }
            }

            if hasChannelCommentsRow {
                integratedChannelCommentsFooterRow(for: inter)
            }
        }
        .clipShape(.rect(cornerRadius: 18))
        .iMessageBubbleBackground(
            isOutgoing: message.isOutgoing,
            hasTail: isLastInGroup && !message.isChannelPost && !expandsToUnifiedMarkupWidth,
            mergesWithPrevious: !isFirstInGroup,
            mergesWithNext: !isLastInGroup || expandsToUnifiedMarkupWidth,
            colorScheme: colorScheme,
            highContrast: contrast == .increased
        )
    }

    private func senderHeaderLine(for message: ChatMessage) -> some View {
        let roleTitle = (message.senderCustomTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let roleKind = message.senderRoleBadgeKind ?? .memberTag

        return BubbleHeaderSpreadLayout(minGap: 10) {
            HStack(spacing: 4) {
                Button {
                    guard !isSelectionMode else { return }
                    if let uid = message.senderUserId, uid != 0 {
                        if uid == store.currentUser?.id {
                            store.isMyProfilePresented = true
                        } else {
                            store.inspectedPeerUserId = uid
                        }
                    } else if let scId = message.senderChatId, scId != 0, scId != message.chatId {
                        store.selectedChatId = scId
                    }
                } label: {
                    Text(message.senderName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(
                            GramgramPalette.senderTitleColor(
                                for: message.senderColorSlot,
                                colorScheme: colorScheme,
                                highContrast: contrast == .increased
                            )
                        )
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()

                if let customEmojiId = message.senderEmojiStatusId {
                    CustomEmojiInlineIconView(
                        store: store,
                        customEmojiId: customEmojiId,
                        size: 13.5,
                        allowsAnimation: true
                    )
                } else if message.senderIsPremium {
                    TelegramPremiumStarBadge(size: 11.5)
                }

                if let viaBot = message.viaBotUsername, !viaBot.isEmpty, !message.isChannelPost {
                    Text("via \(viaBot)")
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }
            }

            if !roleTitle.isEmpty {
                senderRoleCapsulePill(title: roleTitle, kind: roleKind)
            }
        }
    }

    private func senderRoleCapsulePill(title: String, kind: SenderRoleBadgeKind) -> some View {
        let isGreenAdminPill = (kind == .admin || kind == .owner)
        let pillFg: Color = if isGreenAdminPill {
            colorScheme == .dark
                ? Color(red: 0.30, green: 0.85, blue: 0.44)
                : Color(red: 0.16, green: 0.58, blue: 0.25)
        } else {
            GramgramPalette.secondaryLabel
        }
        let pillBg: Color = if isGreenAdminPill {
            colorScheme == .dark
                ? Color(red: 0.22, green: 0.78, blue: 0.38).opacity(0.18)
                : Color(red: 0.20, green: 0.72, blue: 0.34).opacity(0.14)
        } else {
            Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.07)
        }

        return Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(pillFg)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(pillBg))
    }

    private func viaBotHeaderLine(_ viaBot: String, isOutgoing: Bool) -> some View {
        Button {
            store.composerText = "\(viaBot) "
        } label: {
            Text("via \(viaBot)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isOutgoing ? .white.opacity(0.86) : GramgramPalette.iMessageBlue)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    private func forwardedHeaderLine(_ forward: ForwardOriginSummary, isOutgoing: Bool) -> some View {
        Button {
            if let fromChatId = forward.fromChatId, let fromMsgId = forward.fromMessageId {
                onJumpToMessage(fromMsgId, fromChatId)
            } else if let fromChatId = forward.fromChatId {
                store.selectedChatId = fromChatId
            } else if let fromUserId = forward.fromUserId, fromUserId != 0 {
                Task { _ = await store.openPrivateChat(userId: fromUserId) }
            }
        } label: {
            HStack(spacing: GramgramSpacing.xxs) {
                Image(systemName: "arrowshape.turn.up.right.fill")
                    .font(.system(size: 10, weight: .semibold))
                Text("Forwarded from \(forward.senderTitle)")
                    .font(GramgramTypography.sectionLabel)
                    .lineLimit(1)
            }
            .foregroundStyle(isOutgoing ? .white.opacity(0.90) : GramgramPalette.iMessageBlue)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(forward.fromChatId == nil && (forward.fromUserId ?? 0) == 0)
    }

    private func replyHeaderButton(_ reply: ReplyPreview, isOutgoing: Bool) -> some View {
        let barColor: Color = isOutgoing ? .white.opacity(0.92) : GramgramPalette.iMessageBlue
        let titleColor: Color = isOutgoing ? .white : GramgramPalette.iMessageBlue
        let excerptColor: Color = isOutgoing ? .white.opacity(0.90) : GramgramPalette.primaryLabel.opacity(0.86)
        let boxFill: Color = isOutgoing
            ? Color.white.opacity(0.16)
            : GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.14 : 0.09)
        let thumbSlot = reply.thumbnailFileId.map { store.fileSlot(for: $0) }
        let thumbURL = thumbSlot?.localURL ?? store.fileURL(for: reply.thumbnailFileId)

        return Button {
            if reply.isStoryReply, let posterId = reply.storyPosterChatId, let sid = reply.storyId, sid != 0 {
                Task {
                    await store.openSpecificStory(posterChatId: posterId, storyId: sid)
                }
            } else if reply.messageId != 0 {
                onJumpToMessage(reply.messageId, reply.chatId)
            }
        } label: {
            StretchToPlacedColumnWidthLayout {
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(barColor)
                        .frame(width: 3, height: thumbURL != nil || reply.isStoryReply ? 32 : 28)

                    if let thumbURL,
                       let nsImg = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 80) ?? NSImage(contentsOf: thumbURL)
                    {
                        Image(nsImage: nsImg)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 30, height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    } else if reply.isStoryReply {
                        ZStack {
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(isOutgoing ? Color.white.opacity(0.18) : GramgramPalette.iMessageBlue.opacity(0.15))
                                .frame(width: 30, height: 30)
                            Image(systemName: "circle.dashed.inset.filled")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(titleColor)
                        }
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4) {
                            Text(
                                reply.externalSourceChatTitle != nil
                                    ? "\(reply.senderName) · \(reply.externalSourceChatTitle!)"
                                    : reply.senderName
                            )
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(titleColor)
                            .lineLimit(1)

                            if reply.isStoryReply {
                                Image(systemName: "circle.dashed")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(titleColor.opacity(0.88))
                            } else if reply.externalSourceChatTitle != nil {
                                Image(systemName: "arrow.up.forward.square")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(titleColor.opacity(0.86))
                            } else if reply.quoteText != nil {
                                Image(systemName: "quote.opening")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(titleColor.opacity(0.85))
                            }
                        }

                        if let qText = reply.quoteText, let qEntities = reply.quoteEntities, !qEntities.isEmpty {
                            FormattedTextView(
                                content: FormattedTextContent(text: qText, entities: qEntities),
                                isOutgoingBubble: isOutgoing,
                                baseFontSize: 12,
                                lineSpacing: 1,
                                enablesTextSelection: false
                            )
                            .lineLimit(2)
                        } else {
                            Text(reply.quoteText ?? reply.excerpt)
                                .font(.system(size: 12))
                                .foregroundStyle(excerptColor)
                                .lineLimit(reply.quoteText != nil ? 2 : 1)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(boxFill)
            )
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(reply.isStoryReply ? "View replied story" : "Jump to original message")
        .task(id: reply.thumbnailFileId) {
            if let fid = reply.thumbnailFileId, fid != 0, thumbURL == nil {
                store.downloadFile(fileId: fid, priority: 20)
            }
        }
    }

    // MARK: - Single Message Payload Body (Text, Case 5 Single File, Voice, Poll, Location, Contact, Call)

    @ViewBuilder
    private func singlePayloadBody(for message: ChatMessage, secondaryFg: Color) -> some View {
        switch message.content {
        case .text(let formatted, let webPage):
            if let webPage {
                MaxWidthIntrinsicLayout(maxWidth: 340) {
                    VStack(alignment: .leading, spacing: 6) {
                        if message.showLinkPreviewAboveText {
                            webPagePreviewCard(
                                webPage,
                                message: message,
                                isOutgoing: message.isOutgoing,
                                secondaryFg: secondaryFg
                            )
                        }
                        if !formatted.text.isEmpty {
                            formattedMessageText(formatted, message: message, isOutgoing: message.isOutgoing)
                        }
                        if !message.showLinkPreviewAboveText {
                            webPagePreviewCard(
                                webPage,
                                message: message,
                                isOutgoing: message.isOutgoing,
                                secondaryFg: secondaryFg
                            )
                        }
                    }
                }
            } else if !formatted.text.isEmpty {
                formattedMessageText(formatted, message: message, isOutgoing: message.isOutgoing)
            }

        case .voiceNote(let voiceNote, let caption):
            VStack(alignment: .leading, spacing: 6) {
                VoiceNoteAttachmentView(
                    store: store,
                    message: message,
                    voiceNote: voiceNote
                )

                if !caption.text.isEmpty {
                    formattedMessageText(caption, message: message, isOutgoing: message.isOutgoing)
                }
            }

        case .audio(let audio, _):
            VoiceNoteAttachmentView(
                store: store,
                message: message,
                audio: audio
            )

        case .document(let document, _):
            // Case 5 — Single File ONLY (intrinsic `268.320pt` Apple Messages file bubble)
            DocumentAttachmentView(
                store: store,
                document: document,
                isOutgoing: message.isOutgoing
            )

        case .poll(let poll):
            PollAttachmentView(
                store: store,
                chatId: message.chatId,
                messageId: message.id,
                poll: poll,
                isOutgoing: message.isOutgoing
            )

        case .location(let latitude, let longitude, let horizontalAccuracy, let livePeriod, let expiresIn):
            LocationAttachmentView(
                latitude: latitude,
                longitude: longitude,
                horizontalAccuracy: horizontalAccuracy,
                livePeriod: livePeriod,
                expiresIn: expiresIn,
                isOutgoing: message.isOutgoing,
                onStopLiveLocation: (livePeriod > 0 && message.isOutgoing) ? {
                    Task { await store.stopSharingLiveLocation(chatId: message.chatId, messageId: message.id) }
                } : nil
            )

        case .venue(let title, let address, _, let latitude, let longitude):
            LocationAttachmentView(
                latitude: latitude,
                longitude: longitude,
                venueTitle: title,
                venueAddress: address,
                isOutgoing: message.isOutgoing
            )

        case .contact(let phoneNumber, let firstName, let lastName, let userId, _):
            ContactCardAttachmentView(
                phoneNumber: phoneNumber,
                firstName: firstName,
                lastName: lastName,
                userId: userId,
                isOutgoing: message.isOutgoing,
                onOpenChat: userId != 0 ? {
                    Task { _ = await store.openPrivateChat(userId: userId) }
                } : nil
            )

        case .story(let storySenderChatId, let storyId, let caption):
            let resolvedSender = store.dialogsById[storySenderChatId]?.title
                ?? store.usersById[storySenderChatId]?.fullName
                ?? message.senderName
            let cachedStory = store.cachedStoriesByCompositeKey["\(storySenderChatId):\(storyId)"]
                ?? store.storyRings.first(where: { $0.peerChatId == storySenderChatId })?.stories.first(where: { $0.id == storyId })
            let thumbId = cachedStory?.thumbnailFileId ?? cachedStory?.photoFileId
            let thumbSlot = thumbId.map { store.fileSlot(for: $0) }
            SharedStoryAttachmentView(
                senderTitle: resolvedSender,
                storyId: storyId,
                caption: caption,
                thumbnailURL: thumbSlot?.localURL ?? store.fileURL(for: thumbId),
                isOutgoing: message.isOutgoing,
                onOpenSenderChat: storySenderChatId != 0 ? {
                    Task {
                        await store.openSpecificStory(posterChatId: storySenderChatId, storyId: storyId)
                    }
                } : nil
            )
            .task(id: "\(storySenderChatId):\(storyId)") {
                if cachedStory == nil, storySenderChatId != 0, storyId != 0 {
                    _ = await store.fetchAndCacheSingleStory(posterChatId: storySenderChatId, storyId: storyId)
                } else if let thumbId, thumbId != 0, store.fileURL(for: thumbId) == nil {
                    store.downloadFile(fileId: thumbId, priority: 20)
                }
            }

        case .paidMedia(let starCount, let caption):
            GameOrInvoiceAttachmentView(
                kind: .paidMedia(starCount: starCount, caption: caption),
                isOutgoing: message.isOutgoing,
                store: store,
                message: message
            )

        case .game(let title, let description, let photo):
            GameOrInvoiceAttachmentView(
                kind: .game(title: title, description: description, photo: photo),
                isOutgoing: message.isOutgoing,
                store: store,
                message: message
            )

        case .giveaway(let giveaway):
            GiveawayAttachmentView(
                store: store,
                giveaway: giveaway,
                isOutgoing: message.isOutgoing
            )

        case .gift(let gift):
            TelegramGiftAttachmentView(
                store: store,
                gift: gift,
                isOutgoing: message.isOutgoing
            )

        case .checklist(let checklist):
            ChecklistAttachmentView(
                store: store,
                chatId: message.chatId,
                messageId: message.id,
                checklist: checklist,
                isOutgoing: message.isOutgoing
            )

        case .richMessage(let blocks, let isRTL, let isFull):
            RichMessageBlocksAttachmentView(
                store: store,
                message: message,
                blocks: blocks,
                isRTL: isRTL,
                isFull: isFull,
                isOutgoing: message.isOutgoing,
                onEntityAction: { action in
                    handleEntityAction(action)
                }
            )

        case .call(let isVideo, let discardReason, let durationSeconds):
            callBubbleCard(
                message: message,
                isVideo: isVideo,
                discardReason: discardReason,
                durationSeconds: durationSeconds,
                secondaryFg: secondaryFg
            )

        case .unsupported(let typeName):
            HStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "paperclip.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(secondaryFg)
                Text(typeName.replacingOccurrences(of: "message", with: ""))
                    .font(GramgramTypography.controlLabel)
                    .foregroundStyle(message.isOutgoing ? .white : GramgramPalette.primaryLabel)
            }

        case .photo, .animation, .video, .sticker, .animatedEmoji, .videoNote, .dice, .serviceEvent:
            EmptyView()
        }
    }

    @ViewBuilder
    private func formattedMessageText(
        _ content: FormattedTextContent,
        message: ChatMessage,
        isOutgoing: Bool
    ) -> some View {
        let editStamp = Int64(message.editedAt?.timeIntervalSince1970 ?? 0)
        let translated = (message.id == primaryMessage.id) ? translatedText : nil

        if message.isExpiredSelfDestruct == true {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.92) : Color.orange)
                Text(content.text.isEmpty ? "Media has expired" : content.text)
                    .font(.system(size: 13, weight: .medium).italic())
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.92) : GramgramPalette.secondaryLabel)
            }
            .padding(.vertical, 2)
        } else {
        VStack(alignment: .leading, spacing: 6) {
            FormattedTextView(
                content: content,
                isOutgoingBubble: isOutgoing,
                baseFont: GramgramTypography.bodyMessage,
                baseFontSize: 13,
                lineSpacing: 2,
                cacheKey: "\(message.stableRenderIdentity)-\(editStamp)",
                enablesTextSelection: !isSelectionMode,
                onEntityAction: { action in
                    handleEntityAction(action)
                }
            )

            if let translated, !translated.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Divider()
                        .opacity(isOutgoing ? 0.35 : 0.25)

                    HStack(spacing: 4) {
                        Image(systemName: "character.bubble.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Translated")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.82) : GramgramPalette.iMessageBlue)

                    Text(translated)
                        .font(.system(size: 13))
                        .foregroundStyle(isOutgoing ? Color.white.opacity(0.95) : GramgramPalette.primaryLabel)
                        .textSelection(.enabled)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        }
    }

    private func handleEntityAction(_ action: FormattedEntityAction) {
        switch action {
        case .url(let url):
            Task { await store.openTelegramOrExternalURL(url) }
        case .mention(let handle):
            let clean = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            Task { await store.openTelegramUsernameInApp(clean) }
        case .mentionUser(let userID, _):
            Task { _ = await store.openPrivateChat(userId: userID) }
        case .hashtag(let tag), .cashtag(let tag):
            store.activateScopedSearchInChat(primaryMessage.chatId, initialQuery: tag)
        case .botCommand(let command):
            Task { await store.sendText(command, chatId: primaryMessage.chatId) }
        case .email(let email):
            if let mailURL = URL(string: "mailto:\(email)") {
                NSWorkspace.shared.open(mailURL)
            }
        case .phoneNumber(let phone):
            let digits = phone.filter { $0.isNumber || $0 == "+" }
            if let telURL = URL(string: "tel:\(digits)") {
                NSWorkspace.shared.open(telURL)
            }
        }
    }

    @ViewBuilder
    private func ephemeralSelfDestructMediaCard(
        for msg: ChatMessage,
        ttlSeconds: Int,
        cardWidth: CGFloat,
        topCorners: CGFloat,
        bottomCorners: CGFloat
    ) -> some View {
        let isVideo: Bool = if case .video = msg.content { true } else { false }
        let miniData: Data? = switch msg.content {
        case .photo(let p, _): p.minithumbnail?.jpegData
        case .video(let v, _): v.minithumbnail?.jpegData
        default: nil
        }
        let mediaFileId: Int32? = switch msg.content {
        case .photo(let p, _): p.bestDisplayVariant?.fileId ?? p.previewVariant?.fileId
        case .video(let v, _): v.fileId
        default: nil
        }
        let slot = mediaFileId.map { store.fileSlot(for: $0) }
        let resolvedURL = slot?.localURL ?? store.fileURL(for: mediaFileId)
        let blurredPreview = MinithumbnailImageDecoder.cachedBlurredDataImage(
            miniData,
            radius: 15,
            cacheKey: "ephem-\(msg.stableRenderIdentity)"
        ) ?? (miniData.flatMap { NSImage(data: $0) })

        let clip = UnevenRoundedRectangle(
            topLeadingRadius: topCorners,
            bottomLeadingRadius: bottomCorners,
            bottomTrailingRadius: bottomCorners,
            topTrailingRadius: topCorners,
            style: .continuous
        )
        let timerBadge: String = if let activeRem = msg.selfDestructIn, activeRem > 0 {
            "\(max(1, Int(ceil(activeRem))))s"
        } else if ttlSeconds == 0 {
            "View Once"
        } else {
            "\(ttlSeconds)s"
        }

        Button {
            if let url = resolvedURL {
                presentAndStartEphemeralViewer(for: msg, url: url, isVideo: isVideo, mediaFileId: mediaFileId, miniData: miniData, slot: slot, ttlSeconds: ttlSeconds)
            } else if let fid = mediaFileId {
                pendingEphemeralOpenAfterDownload = true
                store.downloadFile(fileId: fid, priority: 32)
            }
        } label: {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.15, blue: 0.19),
                        Color(red: 0.08, green: 0.09, blue: 0.12)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                if let blurredPreview {
                    Image(nsImage: blurredPreview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: cardWidth, height: 220)
                        .overlay(Color.black.opacity(0.34))
                        .clipped()
                }

                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(0.45))
                            .frame(width: 52, height: 52)
                        if pendingEphemeralOpenAfterDownload && resolvedURL == nil {
                            ProgressView().controlSize(.regular).tint(.white)
                        } else {
                            Image(systemName: ttlSeconds == 0 ? "1.circle.fill" : "flame.fill")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }

                    Text("\(isVideo ? "Video" : "Photo") · \(timerBadge)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.black.opacity(0.45)))

                    Text(
                        msg.isOutgoing
                            ? (resolvedURL != nil ? "Timer starts when viewed · Click to preview" : "Self-destructing media sent")
                            : (resolvedURL != nil ? "Click to view" : "Self-destructing media")
                    )
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .frame(width: cardWidth, height: 220)
            .clipShape(clip)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onChange(of: resolvedURL) { _, newURL in
            if pendingEphemeralOpenAfterDownload, let newURL {
                pendingEphemeralOpenAfterDownload = false
                presentAndStartEphemeralViewer(for: msg, url: newURL, isVideo: isVideo, mediaFileId: mediaFileId, miniData: miniData, slot: slot, ttlSeconds: ttlSeconds)
            }
        }
        .task(id: mediaFileId) {
            if let fid = mediaFileId, resolvedURL == nil {
                store.downloadFile(fileId: fid, priority: 32)
            }
        }
    }

    private func presentAndStartEphemeralViewer(
        for msg: ChatMessage,
        url: URL,
        isVideo: Bool,
        mediaFileId: Int32?,
        miniData: Data?,
        slot: FileTransferSlot?,
        ttlSeconds: Int
    ) {
        let itemId = "ephem-\(msg.id)"
        let item = MediaLightboxItem(
            id: itemId,
            fileID: mediaFileId,
            kind: isVideo ? .video : .photo,
            localFileURL: url,
            minithumbnailData: miniData,
            pixelWidth: 1080,
            pixelHeight: 1080,
            caption: msg.text,
            senderName: msg.senderName,
            timestamp: msg.timestamp
        )
        MediaLightboxController.shared.present(
            items: [item],
            initialID: itemId,
            slots: slot.map { [$0] } ?? []
        )
        // Only start local destruction countdown when viewing incoming ephemeral media (or Secret Chat); for outgoing.
        guard !msg.isOutgoing || store.dialogsById[msg.chatId]?.kind == .secretChat else { return }
        let effectiveSeconds = ttlSeconds > 0 ? ttlSeconds : 8
        Task { @MainActor in
            await store.openEphemeralMessageContent(
                chatId: msg.chatId,
                messageId: msg.id,
                fallbackAutoExpireSeconds: effectiveSeconds,
                lightboxItemId: itemId
            )
        }
    }

    // MARK: - Crisp Apple iMessage Link Preview Card

    private func webPagePreviewCard(
        _ preview: WebPagePreview,
        message: ChatMessage,
        isOutgoing: Bool,
        secondaryFg: Color
    ) -> some View {
        let accentFg: Color = isOutgoing ? .white.opacity(0.92) : GramgramPalette.iMessageBlue
        let primaryFg: Color = isOutgoing ? .white : GramgramPalette.primaryLabel
        let siteHeader: String = if !preview.siteName.isEmpty {
            preview.author.isEmpty ? preview.siteName : "\(preview.siteName) · \(preview.author)"
        } else {
            preview.displayUrl.isEmpty ? preview.url : preview.displayUrl
        }
        let hasInstantViewCandidate = preview.instantViewVersion > 0
            || (!preview.summary.isEmpty && preview.summary.count > 90 && !preview.url.contains("/call/"))
        let showLargeBanner: Bool = if message.forceSmallLinkPreviewMedia {
            false
        } else if message.forceLargeLinkPreviewMedia {
            preview.photo != nil
        } else {
            preview.photo != nil && preview.hasLargeMedia
        }

        return VStack(alignment: .leading, spacing: 7) {
            if showLargeBanner, let photo = preview.photo {
                ProgressivePhotoMediaView(
                    store: store,
                    message: message,
                    photo: photo,
                    maxBubbleWidth: 314,
                    maxBubbleHeight: 164,
                    fillsMaxBubbleWidth: true,
                    topCorners: 10,
                    bottomCorners: 10
                )
            }

            HStack(alignment: .top, spacing: 10) {
                Capsule()
                    .fill(accentFg)
                    .frame(width: 2.5)

                VStack(alignment: .leading, spacing: 2.5) {
                    if !siteHeader.isEmpty {
                        Text(siteHeader)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(accentFg)
                            .lineLimit(1)
                    }

                    if !preview.title.isEmpty {
                        Text(preview.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryFg)
                            .lineLimit(2)
                    }

                    if !preview.summary.isEmpty {
                        Text(preview.summary)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(secondaryFg)
                            .lineLimit(showLargeBanner ? 3 : 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !showLargeBanner, let photo = preview.photo {
                    ProgressivePhotoMediaView(
                        store: store,
                        message: message,
                        photo: photo,
                        maxBubbleWidth: 52,
                        maxBubbleHeight: 52,
                        fillsMaxBubbleWidth: true,
                        topCorners: 9,
                        bottomCorners: 9
                    )
                    .frame(width: 52, height: 52)
                    .clipShape(.rect(cornerRadius: 9))
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            if hasInstantViewCandidate {
                Button {
                    router.present(.instantView(url: preview.url))
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("Instant View")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(accentFg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isOutgoing ? Color.white.opacity(0.16) : GramgramPalette.iMessageBlue.opacity(0.11))
                    )
                }
                .buttonStyle(TactilePressButtonStyle())
            }
        }
        .padding(9)
        .frame(maxWidth: 328, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isOutgoing ? Color.white.opacity(0.13) : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
        )
        .contentShape(.rect(cornerRadius: 12))
        .onTapGesture {
            if let url = URL(string: preview.url) {
                Task { await store.openTelegramOrExternalURL(url) }
            }
        }
    }

    private func callBubbleCard(
        message: ChatMessage,
        isVideo: Bool,
        discardReason: String,
        durationSeconds: Int,
        secondaryFg: Color
    ) -> some View {
        let primaryFg: Color = message.isOutgoing ? .white : GramgramPalette.primaryLabel
        let title = isVideo
            ? (message.isOutgoing ? "Outgoing Video Call" : "Incoming Video Call")
            : (message.isOutgoing ? "Outgoing Call" : "Incoming Call")
        let subtitle: String
        if durationSeconds > 0 {
            let mins = durationSeconds / 60
            let secs = durationSeconds % 60
            subtitle = mins > 0 ? "\(mins)m \(secs)s" : "\(secs) sec"
        } else {
            subtitle = discardReason.isEmpty ? "Ended" : discardReason
        }

        return HStack(spacing: 10) {
            Image(systemName: isVideo ? "video.fill" : "phone.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(message.isOutgoing ? GramgramPalette.iMessageBlue : .white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(message.isOutgoing ? Color.white : GramgramPalette.iMessageBlue))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(primaryFg)
                Text(subtitle)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(secondaryFg)
            }

            if let peerUserId = message.senderUserId ?? store.selectedDialog?.peerId {
                Button("Call Back", systemImage: isVideo ? "video" : "phone") {
                    Task { try? await store.startCall(userId: peerUserId, isVideo: isVideo) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .foregroundStyle(primaryFg)
                .padding(.leading, 6)
            }
        }
    }

    // MARK: - Channel Post Inline Reactions + `👁 2.3K 22:13` + Integrated `[Mini-Avatars] 5 comments ›` Footer (`#103` Item 2)

    @ViewBuilder
    private func channelInlineReactionsAndViewsRow(for inter: ChatMessage, secondaryFg: Color) -> some View {
        if inter.reactions.isEmpty {
            HStack(spacing: 5) {
                Spacer(minLength: 0)
                inlineBubbleMetadata(for: inter, secondaryFg: secondaryFg)
            }
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                FlowingReactionWrapLayout(spacing: 4) {
                    ForEach(inter.reactions.prefix(8)) { reaction in
                        reactionCapsuleButton(
                            reaction: reaction,
                            targetMessage: inter,
                            insideBubble: true
                        )
                    }
                }

                Spacer(minLength: 4)

                inlineBubbleMetadata(for: inter, secondaryFg: secondaryFg)
                    .fixedSize()
            }
        }
    }

    private func integratedChannelCommentsFooterRow(for inter: ChatMessage) -> some View {
        let count = inter.replyCommentCount
        let countLabel: String = if count > 0 {
            count == 1 ? "1 comment" : "\(GramgramStore.formatCompactCount(count)) comments"
        } else {
            "Leave a comment"
        }
        let bubbleSurfaceCutout = GramgramPalette.incomingBubbleFill(
            colorScheme: colorScheme,
            highContrast: contrast == .increased
        )

        return VStack(spacing: 0) {
            Rectangle()
                .fill(GramgramPalette.separator.opacity(0.65))
                .frame(height: 0.5)

            Button {
                onOpenComments(inter)
            } label: {
                HStack(spacing: 8) {
                    if !inter.recentReplierPeerIds.isEmpty {
                        ReplierMiniAvatarsClusterView(
                            store: store,
                            peerIds: Array(inter.recentReplierPeerIds.prefix(3)),
                            cutoutColor: bubbleSurfaceCutout
                        )
                    } else {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }

                    Text(countLabel)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
        }
    }

    private func inlineBubbleMetadata(for message: ChatMessage, secondaryFg: Color) -> some View {
        HStack(spacing: 4) {
            if let effEmoji = GramgramStore.builtInEffectEmoji(for: message.effectId) {
                Button {
                    store.triggerAnimatedEmojiOrEffectClick(
                        chatId: message.chatId,
                        messageId: message.id,
                        emoji: effEmoji,
                        sendTDLibClick: false
                    )
                } label: {
                    Text(effEmoji)
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Replay Message Effect")
            }

            if message.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(secondaryFg)
            }

            if message.isChannelPost {
                let compactViews = message.formattedViewsCount
                if !compactViews.isEmpty && compactViews != "0" {
                    Label(compactViews, systemImage: "eye")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(secondaryFg)
                }
            }

            if message.editedAt != nil {
                Text("Edited")
                    .font(.system(size: 10))
                    .foregroundStyle(secondaryFg)
            }

            if (message.isChannelPost || store.showCompactTimestamps) && !message.formattedTimeShort.isEmpty {
                Text(message.formattedTimeShort)
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(secondaryFg)
            }

            if message.isOutgoing && !message.isChannelPost && store.showCompactTimestamps {
                TelegramReadCheckmarksView(
                    status: tailMessage.deliveryStatus,
                    size: 9.5,
                    tint: secondaryFg
                )
            }
        }
    }

    // MARK: - Tightly Anchored iMessage Corner Tapback Pill & Reaction Capsules (Unicode + Custom VIP Emoji)

    private func cornerTapbackOverlay(for inter: ChatMessage) -> some View {
        HStack(spacing: 3) {
            ForEach(inter.reactions) { reaction in
                let popoverKey = "corner-\(inter.id)-\(reaction.id)"
                let popoverBinding = Binding<Bool>(
                    get: { activeReactionActorsPopoverID == popoverKey },
                    set: { shown in
                        if shown {
                            activeReactionActorsPopoverID = popoverKey
                        } else if activeReactionActorsPopoverID == popoverKey {
                            activeReactionActorsPopoverID = nil
                        }
                    }
                )

                Button {
                    if NSEvent.modifierFlags.contains(.option) {
                        triggerReactionToggle(reaction, on: inter)
                    } else {
                        activeReactionActorsPopoverID = popoverKey
                    }
                } label: {
                    HStack(spacing: 2.5) {
                        reactionIconView(for: reaction, size: 13)
                        if reaction.count > 1 {
                            Text(GramgramStore.formatCompactCount(reaction.count))
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(reaction.isSelectedByMe ? .white : GramgramPalette.secondaryLabel)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(
                                reaction.isSelectedByMe
                                    ? GramgramPalette.iMessageBlue
                                    : GramgramPalette.controlBackground
                            )
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                reaction.isSelectedByMe
                                    ? Color.white.opacity(colorScheme == .dark ? 0.22 : 0.65)
                                    : GramgramPalette.separator,
                                lineWidth: 1
                            )
                    }
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.10), radius: 3, y: 1)
                }
                .buttonStyle(TactilePressButtonStyle())
                .popover(isPresented: popoverBinding, arrowEdge: .top) {
                    MessageReactionActorsPopoverView(
                        store: store,
                        message: inter,
                        initialReaction: reaction,
                        onToggleReaction: { rx in
                            triggerReactionToggle(rx, on: inter)
                        },
                        onDismiss: {
                            activeReactionActorsPopoverID = nil
                        }
                    )
                }
                .accessibilityLabel("Reaction \(reaction.emoji), count \(reaction.count)")
            }
        }
    }

    private func reactionStrip(for inter: ChatMessage) -> some View {
        FlowingReactionWrapLayout(spacing: 4) {
            ForEach(inter.reactions.prefix(8)) { reaction in
                reactionCapsuleButton(
                    reaction: reaction,
                    targetMessage: inter,
                    insideBubble: false
                )
            }
        }
    }

    private func reactionCapsuleButton(
        reaction: MessageReaction,
        targetMessage: ChatMessage,
        insideBubble: Bool
    ) -> some View {
        let unselectedFill: Color = insideBubble
            ? Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065)
            : GramgramPalette.incomingBubbleFill(colorScheme: colorScheme, highContrast: contrast == .increased)
        let popoverKey = "pill-\(insideBubble ? "in" : "out")-\(targetMessage.id)-\(reaction.id)"
        let popoverBinding = Binding<Bool>(
            get: { activeReactionActorsPopoverID == popoverKey },
            set: { shown in
                if shown {
                    activeReactionActorsPopoverID = popoverKey
                } else if activeReactionActorsPopoverID == popoverKey {
                    activeReactionActorsPopoverID = nil
                }
            }
        )

        return Button {
            if NSEvent.modifierFlags.contains(.option) {
                triggerReactionToggle(reaction, on: targetMessage)
            } else {
                activeReactionActorsPopoverID = popoverKey
            }
        } label: {
            HStack(spacing: 3.5) {
                reactionIconView(for: reaction, size: 14)

                if reaction.count > 0 {
                    Text(GramgramStore.formatCompactCount(reaction.count))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(reaction.isSelectedByMe ? .white : GramgramPalette.secondaryLabel)
                }
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(reaction.isSelectedByMe ? GramgramPalette.iMessageBlue : unselectedFill)
            )
        }
        .buttonStyle(TactilePressButtonStyle())
        .popover(isPresented: popoverBinding, arrowEdge: .top) {
            MessageReactionActorsPopoverView(
                store: store,
                message: targetMessage,
                initialReaction: reaction,
                onToggleReaction: { rx in
                    triggerReactionToggle(rx, on: targetMessage)
                },
                onDismiss: {
                    activeReactionActorsPopoverID = nil
                }
            )
        }
    }

    @ViewBuilder
    private func reactionIconView(for reaction: MessageReaction, size: CGFloat) -> some View {
        if let customEmojiId = reaction.customEmojiId, customEmojiId != 0 {
            CustomEmojiInlineIconView(
                store: store,
                customEmojiId: customEmojiId,
                size: size + 1,
                allowsAnimation: true,
                fallbackSymbol: reaction.emoji.isEmpty ? "star.fill" : nil
            )
        } else {
            Text(reaction.emoji.isEmpty ? "⭐" : TelegramReactionCatalog.colorPresentationEmoji(reaction.emoji))
                .font(.system(size: size))
        }
    }

    private func triggerReactionToggle(_ reaction: MessageReaction, on message: ChatMessage) {
        reactionPopTrigger &+= 1
        withAnimation(GramgramMotion.resolved(GramgramMotion.symbolPop, reduceMotion: reduceMotion)) {
            if let customEmojiId = reaction.customEmojiId, customEmojiId != 0 {
                store.toggleCustomEmojiReaction(customEmojiId, on: message)
            } else {
                store.toggleReaction(reaction.emoji, on: message)
            }
        }
    }

    // MARK: - Rubber-Band Drag-to-Reply Gesture

    private var replyDragGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard value.translation.width < 0 else {
                    dragOffsetX = 0
                    return
                }
                dragOffsetX = GramgramMotion.rubberband(value.translation.width, dimension: 120)
                if abs(dragOffsetX) > 36 && !didTriggerDragReply {
                    didTriggerDragReply = true
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
            }
            .onEnded { _ in
                if didTriggerDragReply {
                    onReply(interactionMessage)
                }
                didTriggerDragReply = false
                withAnimation(GramgramMotion.resolved(GramgramMotion.momentum, reduceMotion: reduceMotion)) {
                    dragOffsetX = 0
                }
            }
    }
}

/// Wrapping horizontal layout for reaction pills so 4.8 reactions wrap cleanly without overflowing narrow cards.
private struct FlowingReactionWrapLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let maxW = proposal.width ?? 360
        var lineX: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var usedMaxW: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if lineX > 0 && lineX + size.width > maxW {
                usedMaxW = max(usedMaxW, lineX - spacing)
                totalHeight += lineHeight + spacing
                lineX = 0
                lineHeight = 0
            }
            lineX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        usedMaxW = max(usedMaxW, max(0, lineX - spacing))
        totalHeight += lineHeight
        return CGSize(width: usedMaxW, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var cursorX = bounds.minX
        var cursorY = bounds.minY
        var lineHeight: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if cursorX > bounds.minX && cursorX + size.width > bounds.maxX + 0.5 {
                cursorX = bounds.minX
                cursorY += lineHeight + spacing
                lineHeight = 0
            }
            sub.place(
                at: CGPoint(x: cursorX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            cursorX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Overlapping `18×18pt` circular mini-avatars for up to 3 recent channel comment repliers (`#103` Item 2).
private struct ReplierMiniAvatarsClusterView: View {
    let store: GramgramStore
    let peerIds: [Int64]
    let cutoutColor: Color

    var body: some View {
        HStack(spacing: -5) {
            ForEach(Array(peerIds.enumerated()), id: \.offset) { index, peerId in
                ReplierSingleMiniAvatarLeafView(
                    store: store,
                    peerId: peerId,
                    cutoutColor: cutoutColor
                )
                .zIndex(Double(peerIds.count - index))
            }
        }
    }
}

private struct ReplierSingleMiniAvatarLeafView: View {
    let peerId: Int64
    let title: String
    let colorSlot: PeerColorSlot
    let slot: FileTransferSlot?
    let fallbackLocalURL: URL?
    let cutoutColor: Color

    init(store: GramgramStore, peerId: Int64, cutoutColor: Color) {
        self.peerId = peerId
        self.cutoutColor = cutoutColor
        if let user = store.usersById[peerId] {
            self.title = user.fullName
            self.colorSlot = user.colorSlot
            self.slot = user.avatarFileId.map { store.fileSlot(for: $0) }
            self.fallbackLocalURL = nil
        } else if let chat = store.dialogsById[peerId] {
            self.title = chat.title
            self.colorSlot = chat.colorSlot
            self.slot = chat.avatarFileId.map { store.fileSlot(for: $0) }
            self.fallbackLocalURL = chat.avatarLocalURL
        } else {
            self.title = "User"
            self.colorSlot = PeerColorSlot.from(peerId: peerId)
            self.slot = nil
            self.fallbackLocalURL = nil
        }
    }

    var body: some View {
        PeerAvatarView(
            peerID: peerId,
            title: title,
            avatarURL: slot?.localURL ?? fallbackLocalURL,
            size: 18,
            overridePalette: TelegramPeerColor(slot: colorSlot),
            isDecorative: true
        )
        .overlay {
            Circle()
                .strokeBorder(cutoutColor, lineWidth: 1.5)
        }
    }
}

/// `tdesktop`-style unified layout synchronizing a message bubble (`subviews[0]`) and all attached inline
/// keyboard rows (`subviews[1.]`) to the exact same pixel width: `unifiedWidth = min(cappedMaxWidth.
private struct UnifiedBubbleAndMarkupStackLayout: Layout {
    let maxWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let cappedMaxWidth = min(proposal.width ?? maxWidth, maxWidth)

        let unwrappedBubbleWidth = subviews[0].sizeThatFits(.unspecified).width
        let naturalBubbleWidth = min(cappedMaxWidth, unwrappedBubbleWidth)

        var maxMarkupNaturalWidth: CGFloat = 0
        if subviews.count > 1 {
            for index in 1..<subviews.count {
                let rowIdealWidth = subviews[index].sizeThatFits(.unspecified).width
                if rowIdealWidth > maxMarkupNaturalWidth {
                    maxMarkupNaturalWidth = rowIdealWidth
                }
            }
        }

        let unifiedWidth = min(cappedMaxWidth, max(naturalBubbleWidth, maxMarkupNaturalWidth))

        var totalHeight: CGFloat = 0
        for index in subviews.indices {
            let childSize = subviews[index].sizeThatFits(ProposedViewSize(width: unifiedWidth, height: nil))
            totalHeight += childSize.height
            if index > 0 {
                totalHeight += spacing
            }
        }
        return CGSize(width: unifiedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let unifiedWidth = bounds.width
        var cursorY = bounds.minY

        for index in subviews.indices {
            let childSize = subviews[index].sizeThatFits(ProposedViewSize(width: unifiedWidth, height: nil))
            subviews[index].place(
                at: CGPoint(x: bounds.minX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: unifiedWidth, height: childSize.height)
            )
            cursorY += childSize.height + spacing
        }
    }
}

/// `tdesktop`-style unified envelope layout (`HistoryView::Message::performCountOptimalSize` in computing
/// `history_view_message.cpp:1399`) exact intrinsic bubble width from `(mainContent, optionalMetaRow.
private struct TDesktopBubbleEnvelopeLayout: Layout {
    let horizontalPad: CGFloat
    let topPad: CGFloat
    let bottomPad: CGFloat
    let maxWidth: CGFloat
    let hasMetaRow: Bool
    let hasCommentsFooter: Bool
    let expandsToProposal: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let cappedOuterW = min(proposal.width ?? maxWidth, maxWidth)
        let maxInnerW = max(80, cappedOuterW - horizontalPad * 2)

        let mainSize = subviews[0].sizeThatFits(ProposedViewSize(width: maxInnerW, height: nil))
        var requiredInnerW = min(maxInnerW, mainSize.width)

        var metaIdx: Int?
        var commentsIdx: Int?
        if hasMetaRow && subviews.count >= 2 {
            metaIdx = 1
            if hasCommentsFooter && subviews.count >= 3 {
                commentsIdx = 2
            }
        } else if hasCommentsFooter && subviews.count >= 2 {
            commentsIdx = 1
        }

        if let mIdx = metaIdx {
            let metaIdeal = subviews[mIdx].sizeThatFits(.unspecified)
            requiredInnerW = max(requiredInnerW, min(maxInnerW, metaIdeal.width))
        }
        if let cIdx = commentsIdx {
            let commentsIdeal = subviews[cIdx].sizeThatFits(.unspecified)
            let commentsInnerNeed = max(148, commentsIdeal.width - horizontalPad * 2)
            requiredInnerW = max(requiredInnerW, min(maxInnerW, commentsInnerNeed))
        }

        let resolvedInnerW = expandsToProposal ? maxInnerW : requiredInnerW
        let resolvedOuterW = resolvedInnerW + horizontalPad * 2

        let finalMainH = subviews[0].sizeThatFits(ProposedViewSize(width: resolvedInnerW, height: nil)).height
        var totalH = topPad + finalMainH

        if let mIdx = metaIdx {
            let metaH = subviews[mIdx].sizeThatFits(ProposedViewSize(width: resolvedInnerW, height: nil)).height
            totalH += 5 + metaH
        }
        totalH += bottomPad

        if let cIdx = commentsIdx {
            let commentsH = subviews[cIdx].sizeThatFits(ProposedViewSize(width: resolvedOuterW, height: nil)).height
            totalH += commentsH
        }

        return CGSize(width: ceil(resolvedOuterW), height: ceil(totalH))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let outerW = bounds.width
        let innerW = max(40, outerW - horizontalPad * 2)
        let innerX = bounds.minX + horizontalPad
        var cursorY = bounds.minY + topPad

        let mainH = subviews[0].sizeThatFits(ProposedViewSize(width: innerW, height: nil)).height
        subviews[0].place(
            at: CGPoint(x: innerX, y: cursorY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: innerW, height: mainH)
        )
        cursorY += mainH

        var nextIdx = 1
        if hasMetaRow && subviews.count > nextIdx {
            cursorY += 5
            let metaH = subviews[nextIdx].sizeThatFits(ProposedViewSize(width: innerW, height: nil)).height
            subviews[nextIdx].place(
                at: CGPoint(x: innerX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: innerW, height: metaH)
            )
            cursorY += metaH
            nextIdx += 1
        }

        cursorY += bottomPad

        if hasCommentsFooter && subviews.count > nextIdx {
            let commentsH = subviews[nextIdx].sizeThatFits(ProposedViewSize(width: outerW, height: nil)).height
            subviews[nextIdx].place(
                at: CGPoint(x: bounds.minX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: outerW, height: commentsH)
            )
        }
    }
}

/// Synchronizes 1.N audio/document cards and an optional text caption to the exact same inner width rows =
/// (`tdesktop` `Document::countOptimalSize`). Attachment (which set `fillsAvailableWidth true` so their pill background str.
private struct TDesktopUnifiedAttachmentAndCaptionLayout: Layout {
    let maxWidth: CGFloat
    let minWidth: CGFloat
    let attachmentCount: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let cappedMax = min(proposal.width ?? maxWidth, maxWidth)
        var widestNatural: CGFloat = min(minWidth, cappedMax)

        for (idx, sub) in subviews.enumerated() {
            if idx < attachmentCount {
                let ideal = sub.sizeThatFits(.unspecified)
                if ideal.width.isFinite {
                    let attachmentCap = min(cappedMax, 320)
                    widestNatural = max(widestNatural, min(attachmentCap, ideal.width))
                }
            } else {
                let natural = sub.sizeThatFits(ProposedViewSize(width: cappedMax, height: nil))
                widestNatural = max(widestNatural, min(cappedMax, natural.width))
            }
        }

        var totalH: CGFloat = 0
        for (idx, sub) in subviews.enumerated() {
            let sz = sub.sizeThatFits(ProposedViewSize(width: widestNatural, height: nil))
            totalH += sz.height
            if idx > 0 {
                totalH += spacing
            }
        }
        return CGSize(width: ceil(widestNatural), height: ceil(totalH))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let targetW = bounds.width
        var cursorY = bounds.minY
        for (idx, sub) in subviews.enumerated() {
            let h = sub.sizeThatFits(ProposedViewSize(width: targetW, height: nil)).height
            sub.place(
                at: CGPoint(x: bounds.minX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: targetW, height: h)
            )
            cursorY += h + (idx + 1 < subviews.count ? spacing : 0)
        }
    }
}

/// Proposes at most `maxWidth` to its child while returning the child's exact intrinsic fitted size.
private struct MaxWidthIntrinsicLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let cappedWidth = min(proposal.width ?? maxWidth, maxWidth)
        return subview.sizeThatFits(ProposedViewSize(width: cappedWidth, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

/// Dedicated leaf view observing only a single sender avatar `FileTransferSlot` so `MessageBubbleRowView`
/// never re-evaluates during background media downloads.
private struct SenderAvatarLeafView: View {
    let slot: FileTransferSlot?
    let peerID: Int64
    let title: String
    let colorSlot: PeerColorSlot
    let onTap: () -> Void

    init(
        store: GramgramStore,
        peerID: Int64,
        title: String,
        avatarFileId: Int32?,
        colorSlot: PeerColorSlot,
        onTap: @escaping () -> Void
    ) {
        self.slot = avatarFileId.map { store.fileSlot(for: $0) }
        self.peerID = peerID
        self.title = title
        self.colorSlot = colorSlot
        self.onTap = onTap
    }

    var body: some View {
        PeerAvatarView(
            peerID: peerID,
            title: title,
            avatarURL: slot?.localURL,
            size: 28,
            overridePalette: TelegramPeerColor(slot: colorSlot),
            isDecorative: true
        )
        .onTapGesture(perform: onTap)
    }
}

/// Synchronizes bubble inner children (`senderHeaderLine`, `replyHeaderButton`, `content`) to the exact at
/// widest natural child during `sizeThatFits`, then places every child the full resolved inner width during `placeSubviews`.
private struct BubbleInnerColumnLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let childProposal = ProposedViewSize(width: proposal.width, height: nil)
        var maxNaturalW: CGFloat = 0
        var totalH: CGFloat = 0

        for (idx, sub) in subviews.enumerated() {
            let sz = sub.sizeThatFits(childProposal)
            if sz.width.isFinite {
                maxNaturalW = max(maxNaturalW, sz.width)
            }
            totalH += sz.height
            if idx > 0 {
                totalH += spacing
            }
        }
        if let capW = proposal.width, capW.isFinite {
            maxNaturalW = min(maxNaturalW, capW)
        }
        return CGSize(width: ceil(maxNaturalW), height: ceil(totalH))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var cursorY = bounds.minY
        let targetW = bounds.width
        for (idx, sub) in subviews.enumerated() {
            let childH = sub.sizeThatFits(ProposedViewSize(width: targetW, height: nil)).height
            sub.place(
                at: CGPoint(x: bounds.minX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: targetW, height: childH)
            )
            cursorY += childH + (idx + 1 < subviews.count ? spacing : 0)
        }
    }
}

/// Spreads `[senderNameCluster]` on the left and `[roleBadgeCapsule]` flush on the right (``) without a to
/// using greedy `Spacer` that would inflate short bubbles out `maxWidth`.
private struct BubbleHeaderSpreadLayout: Layout {
    let minGap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let left = subviews[0].sizeThatFits(.unspecified)
        let right = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified) : .zero
        let naturalW = left.width + (right.width > 0 ? minGap + right.width : 0)
        let cappedW = min(proposal.width ?? naturalW, naturalW)
        let maxH = max(left.height, right.height)
        return CGSize(width: ceil(cappedW), height: ceil(maxH))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let rightSize = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified) : .zero
        if subviews.count > 1 {
            subviews[1].place(
                at: CGPoint(x: bounds.maxX, y: bounds.midY),
                anchor: .trailing,
                proposal: ProposedViewSize(rightSize)
            )
        }
        let availableLeftW = max(24, bounds.width - (rightSize.width > 0 ? rightSize.width + minGap : 0))
        let leftSize = subviews[0].sizeThatFits(ProposedViewSize(width: availableLeftW, height: nil))
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: min(leftSize.width, availableLeftW), height: leftSize.height)
        )
    }
}

/// Reports capped natural content width (`<= 252pt` `tdesktop` `HistoryView::Reply`) during column width
/// measurement (`proposal.height == nil`) so short `"ok"` replies don't stretch to `392pt`.
private struct StretchToPlacedColumnWidthLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        if proposal.height != nil, let placedW = proposal.width, placedW.isFinite {
            let child = first.sizeThatFits(ProposedViewSize(width: placedW, height: nil))
            return CGSize(width: max(child.width, placedW), height: child.height)
        }
        let cappedMeasureW = min(proposal.width ?? 252, 252)
        return first.sizeThatFits(ProposedViewSize(width: cappedMeasureW, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let child = first.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        first.place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: min(bounds.width, child.width), height: child.height)
        )
    }
}

/// 120fps `Animatable` selection highlight shape (``).
private struct ConnectedSelectionHighlightShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: max(0, topRadius),
            bottomLeadingRadius: max(0, bottomRadius),
            bottomTrailingRadius: max(0, bottomRadius),
            topTrailingRadius: max(0, topRadius),
            style: .continuous
        )
        .path(in: rect)
    }
}
