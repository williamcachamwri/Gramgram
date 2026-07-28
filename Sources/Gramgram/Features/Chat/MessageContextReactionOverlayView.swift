import AppKit
import SwiftUI

/// Snapshot of a right-clicked (or double-clicked) message cluster and its anchor point
/// inside ConversationDetailView's `"conversation-stage"` coordinate space.
public struct MessageContextOverlayTarget: Identifiable, Equatable {
    public let id: Int64
    public let messages: [ChatMessage]
    public let anchorPoint: CGPoint
    public let isForumChat: Bool

    public init(
        messages: [ChatMessage],
        anchorPoint: CGPoint,
        isForumChat: Bool
    ) {
        self.id = messages.first?.id ?? messages.last?.id ?? 0
        self.messages = messages
        self.anchorPoint = anchorPoint
        self.isForumChat = isForumChat
    }
}

/// Custom Apple Messages + Telegram Desktop floating Liquid Glass right-click overlay:
/// - **Top**: `MessageReactionPickerOverlayView` targeting `interactionMessage` (supporting both allowed Unicode
///   reactions AND Custom/VIP Emoji Reactions via `store.fetchAvailableReactions` + `store.toggleCustomEmojiReaction`),
///   morphing smoothly into the 8-column `ExpandedReactionEmojiGridView` when `⌄` is clicked.
/// - **Bottom**: `224pt` floating Liquid Glass action menu card (`cornerRadius: 14`) with `Reply`,
///   `View in Topic`, `Edit`, `Pin`, `Copy Text`, `Copy Message Link`, `Forward`, `Select`, and `Delete`.
public struct MessageContextReactionOverlayView: View {
    public let target: MessageContextOverlayTarget
    @Bindable public var store: GramgramStore
    public let onReply: (ChatMessage) -> Void
    public let onEdit: (ChatMessage) -> Void
    public let onDismiss: () -> Void

    @State private var isReactionGridExpanded = false
    @State private var isConfirmingDeleteSubmenu = false
    @State private var isShowingActorsSubmenu = false
    @State private var interactionActors: [MessageInteractionActorItem] = []
    @State private var isLoadingActors = false
    @State private var capturedSelectedQuote: String?
    @State private var hoveredActionID: String?
    @State private var hasAppeared = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        target: MessageContextOverlayTarget,
        store: GramgramStore,
        onReply: @escaping (ChatMessage) -> Void,
        onEdit: @escaping (ChatMessage) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.target = target
        self.store = store
        self.onReply = onReply
        self.onEdit = onEdit
        self.onDismiss = onDismiss
    }

    private var primaryMessage: ChatMessage {
        target.messages[0]
    }

    private var tailMessage: ChatMessage {
        target.messages[target.messages.count - 1]
    }

    /// Root captioned/interactive message in multi-photo albums (`messages[0]`), where TDLib attaches
    /// reactions, comment threads, and views (`#103` Item 1).
    private var interactionMessage: ChatMessage {
        target.messages.first(where: {
            !$0.reactions.isEmpty || $0.replyCommentCount > 0 || $0.canGetMessageThread
        }) ?? primaryMessage
    }

    private var isOutgoing: Bool {
        primaryMessage.isOutgoing
    }

    private var combinedCopyText: String {
        target.messages
            .map(\.text)
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private var primaryLocalMediaURL: URL? {
        switch primaryMessage.content {
        case .photo(let photo, _):
            store.fileURL(for: photo.bestDisplayVariant?.fileId)
                ?? store.fileURL(for: photo.previewVariant?.fileId)
        case .animation(let anim, _):
            store.fileURL(for: anim.fileId)
        case .video(let video, _):
            store.fileURL(for: video.fileId)
        case .videoNote(let vn):
            store.fileURL(for: vn.fileId)
        case .voiceNote(let vn, _):
            store.fileURL(for: vn.fileId)
        case .audio(let audio, _):
            store.fileURL(for: audio.fileId)
        case .document(let doc, _):
            store.fileURL(for: doc.fileId)
        case .sticker(let sticker), .animatedEmoji(let sticker, _):
            store.fileURL(for: sticker.fileId)
        default:
            nil
        }
    }

    public var body: some View {
        GeometryReader { geo in
            let layout = computeOverlayPlacement(in: geo.size)

            ZStack(alignment: .topLeading) {
                // Full-stage transparent click/right-click catcher to dismiss cleanly
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onDismiss()
                    }
                    .overlay {
                        BackdropRightClickDismissCatcher(onRightClick: onDismiss)
                    }

                VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 8) {
                    MessageReactionPickerOverlayView(
                        store: store,
                        message: interactionMessage,
                        isExpanded: $isReactionGridExpanded,
                        onAfterSelectReaction: { _ in
                            onDismiss()
                        }
                    )

                    if !isReactionGridExpanded {
                        actionMenuCard
                            .transition(
                                .opacity.combined(
                                    with: .scale(scale: 0.95, anchor: isOutgoing ? .topTrailing : .topLeading)
                                )
                            )
                    }
                }
                .frame(width: layout.width, alignment: isOutgoing ? .trailing : .leading)
                .scaleEffect(
                    hasAppeared ? 1.0 : 0.90,
                    anchor: isOutgoing ? .topTrailing : .topLeading
                )
                .opacity(hasAppeared ? 1.0 : 0.0)
                .offset(x: layout.origin.x, y: layout.origin.y)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear {
            if let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
                let selRange = textView.selectedRange()
                if selRange.length > 0, let swiftRange = Range(selRange, in: textView.string) {
                    let candidate = String(textView.string[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !candidate.isEmpty && combinedCopyText.contains(candidate) {
                        capturedSelectedQuote = String(candidate.prefix(1024))
                    }
                }
            }
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    hasAppeared = true
                }
            }
        }
        .task(id: interactionMessage.id) {
            let dialogKind = store.dialogsById[interactionMessage.chatId]?.kind
            let canQueryActors = !interactionMessage.reactions.isEmpty
                || (interactionMessage.isOutgoing && (dialogKind == .basicGroup || dialogKind == .supergroup))
            guard canQueryActors else { return }
            isLoadingActors = true
            interactionActors = await store.fetchMessageViewersAndReactors(
                chatId: interactionMessage.chatId,
                messageId: interactionMessage.id,
                isOutgoing: interactionMessage.isOutgoing
            )
            isLoadingActors = false
        }
        .onKeyPress(.escape) {
            if isReactionGridExpanded {
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    isReactionGridExpanded = false
                }
            } else {
                onDismiss()
            }
            return .handled
        }
    }

    // MARK: - Clamped Stage Placement

    private func computeOverlayPlacement(in stageSize: CGSize) -> (origin: CGPoint, width: CGFloat) {
        let containerWidth: CGFloat = isReactionGridExpanded ? 316 : 292
        let estimatedMenuHeight: CGFloat = isReactionGridExpanded ? 364 : estimatedCollapsedHeight
        let sideMargin: CGFloat = 14
        let topMargin: CGFloat = 62
        let bottomMargin: CGFloat = 18

        let rawX: CGFloat = isOutgoing
            ? (target.anchorPoint.x - containerWidth + 24)
            : (target.anchorPoint.x - 24)

        let rawY: CGFloat = target.anchorPoint.y - 46

        let maxX = max(sideMargin, stageSize.width - containerWidth - sideMargin)
        let maxY = max(topMargin, stageSize.height - estimatedMenuHeight - bottomMargin)

        let clampedX = min(max(rawX, sideMargin), maxX)
        let clampedY = min(max(rawY, topMargin), maxY)
        return (CGPoint(x: clampedX, y: clampedY), containerWidth)
    }

    private var estimatedCollapsedHeight: CGFloat {
        if isConfirmingDeleteSubmenu {
            return 46 + 8 + 138
        }
        var rowCount = 5 // Reply, Pin, Copy Link, Select, Delete
        if showsViewInTopicRow { rowCount += 1 }
        if interactionMessage.canBeEdited && target.messages.count == 1 { rowCount += 1 }
        if !combinedCopyText.isEmpty { rowCount += 1 }
        if primaryMessage.canBeForwarded { rowCount += 1 }
        if case .animation = primaryMessage.content { rowCount += 1 }
        if case .sticker(let st) = primaryMessage.content, st.setId != 0 { rowCount += 1 }
        if case .photo = primaryMessage.content, primaryLocalMediaURL != nil { rowCount += 2 }
        if primaryLocalMediaURL != nil { rowCount += 1 }
        return 46 + 8 + CGFloat(rowCount) * 31 + 22
    }

    private var showsViewInTopicRow: Bool {
        target.isForumChat
            && store.selectedForumTopicId == nil
            && primaryMessage.forumTopicId != nil
    }


}
