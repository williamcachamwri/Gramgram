import AppKit
import SwiftUI

/// Real Telegram Stickers tab displaying Installed Sticker Sets (`getInstalledStickerSets`),
/// Trending Sticker Sets (`getTrendingStickerSets`), and live Emoji-Matched Stickers (`searchStickers`),
/// featuring an enlarged **`220 × 220pt` Floating Glass Sticker Preview Loupe** on hover-hold / right-click
/// and one-click `"View Pack…"` (`store.presentStickerSetPreview`).
public struct StickerPackPanelView: View {
    public let searchQuery: String
    public let actions: EmojiGifStudioActions
    public let onAfterSendSticker: () -> Void

    private enum PackSelection: Hashable {
        case trending
        case pack(Int64)
    }

    @State private var installedSets: [StickerSetSummary] = []
    @State private var trendingSets: [StickerSetSummary] = []
    @State private var emojiMatchedStickers: [StickerItem] = []
    @State private var selectedPack: PackSelection?
    @State private var loupeSticker: StickerItem?
    @State private var isLoading = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let stickerGridColumns = Array(repeating: GridItem(.flexible(minimum: 68, maximum: 88), spacing: 8), count: 4)

    public init(
        searchQuery: String,
        actions: EmojiGifStudioActions,
        onAfterSendSticker: @escaping () -> Void
    ) {
        self.searchQuery = searchQuery
        self.actions = actions
        self.onAfterSendSticker = onAfterSendSticker
    }

    private var iMessageBlue: Color {
        colorScheme == .dark
            ? Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)
            : Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0)
    }


}
