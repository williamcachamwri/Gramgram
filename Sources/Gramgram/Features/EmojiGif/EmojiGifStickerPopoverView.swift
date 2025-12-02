import AppKit
import SwiftUI

/// Native macOS Tahoe Apple Messages–styled Emoji, Emoji → GIF, GIFs, and Stickers popover (`368 × 444pt`)
/// featuring 3 segmented modes, a one-click **`→GIF`** live conversion toggle (`@gif` inline engine + Saved GIFs),
/// oversized Animated Telegram Emojis, System Character Palette launcher (`NSApp.orderFrontCharacterPalette(nil)`),
/// and real TDLib Sticker Sets.
public struct EmojiGifStickerPopoverView: View {
    public let actions: EmojiGifStudioActions
    public let closesAfterSendingMedia: Bool
    public let onDismiss: (() -> Void)?

    @State private var selectedTab: EmojiGifTabMode
    @State private var searchQuery: String = ""
    @State private var isEmojiToGifModeActive: Bool = false
    @FocusState private var isSearchFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Primary initializer binding directly to `GramgramStore` for live TDLib Emoji, Emoji → GIF, Saved GIFs, and Stickers.
    public init(
        store: GramgramStore,
        initialTab: EmojiGifTabMode = .emoji,
        closesAfterSendingMedia: Bool = true,
        onInsertEmojiOverride: ((String) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.actions = .live(store: store, onInsertEmojiOverride: onInsertEmojiOverride)
        self._selectedTab = State(initialValue: initialTab)
        self.closesAfterSendingMedia = closesAfterSendingMedia
        self.onDismiss = onDismiss
    }

    /// Custom actions initializer for standalone or custom composer integrations.
    public init(
        actions: EmojiGifStudioActions,
        initialTab: EmojiGifTabMode = .emoji,
        closesAfterSendingMedia: Bool = true,
        onDismiss: (() -> Void)? = nil
    ) {
        self.actions = actions
        self._selectedTab = State(initialValue: initialTab)
        self.closesAfterSendingMedia = closesAfterSendingMedia
        self.onDismiss = onDismiss
    }


}
