import SwiftUI

/// 1:1 Apple Messages (iMessage) macOS Tahoe floating Liquid Glass sidebar supporting:
/// - **Full Mode (`240...360pt`, Image 6)**: Traffic-light top bar + minimalist Filter Menu (`All Messages`,
///   `Unread`, `Groups`, `Channels`, TDLib `chatFolders` with compact `14.1K` counts, `Archived Chats`),
///   rounded `"Search"` pill, and `Equatable` conversation rows.
/// - **Compact Avatar-Only Rail Mode (`76pt`, Image 7)**: Smoothly hides Search/filter/text and renders centered
///   `44pt` circular `PeerAvatarView`s with a `56 × 56pt` `#0A84FF` squircle (`cornerRadius: 14`) on the active chat.
public struct SidebarColumnView: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter
    public var isCompactMode: Bool

    @State private var filterAnimationTrigger = 0
    @State private var lastPaginatedTailKey: String = ""
    @State private var lastPaginatedSearchTailKey: String = ""
    @State private var isSenderFilterPopoverPresented = false

    @FocusState private var isSidebarSearchFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        isCompactMode: Bool = false
    ) {
        self.store = store
        self.router = router
        self.isCompactMode = isCompactMode
    }

    private var trimmedSearchQuery: String {
        store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasActiveNonDefaultFilter: Bool {
        store.selectedChatList != .main || store.sidebarQuickFilter != .all
    }


}
