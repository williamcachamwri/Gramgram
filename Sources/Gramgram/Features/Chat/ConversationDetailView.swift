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

}
