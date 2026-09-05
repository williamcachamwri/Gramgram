import AppKit
import SwiftUI

/// Categorized native Apple Emoji grid with Frequently Used persistence, live TDLib + Unicode CLDR search,
/// `NSApp.orderFrontCharacterPalette(nil)` integration, discrete SF Symbol micro-animations,
/// and one-click / hover / right-click **Emoji → GIF** studio conversion.
public struct EmojiGridPanelView: View {
    public let searchQuery: String
    public let isEmojiToGifModeActive: Bool
    public let actions: EmojiGifStudioActions
    public let onSwitchToGifTabWithQuery: (String) -> Void
    public let onSwitchToStickersForEmoji: (String) -> Void
    public let onAfterSendMedia: () -> Void

    @State private var selectedCategory: AppleEmojiCategory = .smileys
    @State private var recentEmojis: [String] = AppleEmojiCatalog.loadFrequentlyUsed()
    @State private var remoteEmojiMatches: [String] = []
    @State private var hoveredEntry: AppleEmojiEntry?

    // Active Emoji -> GIF Studio state
    @State private var activeGifEmoji: String?
    @State private var activeGifEmojiName: String = ""
    @State private var emojiGifInlineResults: [InlineGifResult] = []
    @State private var emojiGifSavedMatches: [AnimationAttachment] = []
    @State private var isLoadingEmojiGifs = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let gridColumns = Array(repeating: GridItem(.flexible(minimum: 32, maximum: 44), spacing: 4), count: 8)

    public init(
        searchQuery: String,
        isEmojiToGifModeActive: Bool,
        actions: EmojiGifStudioActions,
        onSwitchToGifTabWithQuery: @escaping (String) -> Void,
        onSwitchToStickersForEmoji: @escaping (String) -> Void,
        onAfterSendMedia: @escaping () -> Void
    ) {
        self.searchQuery = searchQuery
        self.isEmojiToGifModeActive = isEmojiToGifModeActive
        self.actions = actions
        self.onSwitchToGifTabWithQuery = onSwitchToGifTabWithQuery
        self.onSwitchToStickersForEmoji = onSwitchToStickersForEmoji
        self.onAfterSendMedia = onAfterSendMedia
    }


}
