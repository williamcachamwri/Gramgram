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


}
