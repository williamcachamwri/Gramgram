import AppKit
import SwiftUI

/// Native Apple Messages (iMessage) + Telegram Desktop message row in the content layer.
///
/// Key guarantees:
/// - **Zero `NSViewRepresentable`s and zero `.onGeometryChange` observers per row**: stationary hover registers
///   the active cluster for `StageRightClickMonitorRepresentable`, with live-scroll hover suppression (`store.isUserLiveScrolling`).
/// - **All 6 `tdesktop` Media / Album / File Bubble Cases** (`#100` Item 2 + `#103` Items 1 & 2):
///   1. Grouped Photos/Videos ONLY (`TDesktopGroupedMediaLayouter` mosaic, `18pt` outer corners, floating timestamp pill),
///   2. Single Photo/Video ONLY (`fittedBubbleSize`, `18pt` outer corners, floating timestamp pill),
///   3. Single Photo/Video + Text (unified `cardWidth`, `100%` edge-to-edge media with `bottomCorners: 0`, `0pt` side void),
///   4. Media Album + Text (unified `albumWidth`, `100%` full-bleed `PhotoAlbumGridView`, inline reactions + `👁 2.3K 22:13` + integrated `[mini-avatars] 5 comments ›` footer),
///   5. Single File ONLY (intrinsic `268...320pt` Apple Messages file bubble),
///   6. File(s) + Text / Grouped Files (unified `308...356pt` bubble stacking `1..N` inset file/audio rows + caption).
/// - **`interactionMessage` Resolution (`#103` Item 1)**: resolves reactions, `viewsCount`, `replyCommentCount`,
///   `canGetMessageThread`, and `recentReplierPeerIds` from the album's captioned root message (`messages[0]`) so
///   grouped albums never hide reactions or comments.
/// - **Conforms to `Equatable`** (`nonisolated static func ==`) so unchanged rows skip body evaluation in O(1).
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
        return lhs.messages == rhs.messages
    }

    private var primaryMessage: ChatMessage {
        messages[0]
    }

    private var tailMessage: ChatMessage {
        messages[messages.count - 1]
    }

    /// Critical TDLib album interaction target (`#103` Item 1): in grouped albums (`[msg0, msg1, ...]`),
    /// TDLib stores reactions, `viewsCount`, `replyCommentCount`, `canGetMessageThread`, and `recentReplierPeerIds`
    /// on `messages[0]` (`primaryMessage`) while `tailMessage` has empty interaction fields.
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
    /// so short emoji rows (`[❤️] [🔥] [😂] [😮] [👍]`) stay compact inside `cardWidth` while wide multi-column
    /// bot menus expand both the bubble and its edge-to-edge visual media symmetrically (`0pt` side gap).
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

    /// Whether reactions render OUTSIDE below the bubble (non-channel posts with >3 reactions).
    /// Channel posts render reactions INLINE inside the bottom of the card (`#103` Item 2).
    private var showsExteriorReactionStripBelowBubble: Bool {
        let reactions = interactionMessage.reactions
        guard !reactions.isEmpty else { return false }
        return !primaryMessage.isChannelPost && !usesCornerTapbackOverlay
    }

    /// Indicates whether a `tdesktop`-style circular Quick Forward button should appear beside the bubble on hover.
    private var showsQuickForwardCircleOnHover: Bool {
        guard primaryMessage.canBeForwarded else { return false }
        if isMultiItemAlbum { return true }
        switch primaryMessage.content {
        case .photo, .animation, .video, .document, .audio, .voiceNote, .videoNote, .location, .venue:
            return true
        default:
            return false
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


}
