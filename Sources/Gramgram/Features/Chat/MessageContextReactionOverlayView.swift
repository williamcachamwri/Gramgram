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

}
