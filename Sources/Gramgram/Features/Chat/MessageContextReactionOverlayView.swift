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


}
