import AppKit
import SwiftUI

/// High-speed inline & badge renderer for Telegram Custom Emojis (`textEntityTypeCustomEmoji`,
/// `emojiStatusCustomEmojiId`, `InlineKeyboardButtonItem.iconCustomEmojiId`, and custom emoji reactions).
///
/// - Synchronously resolves downsampled bitmaps in `O(1)` from `MinithumbnailImageDecoder` on Frame 0.
/// - Optionally animates `.tgs` (`Lottie` `.coreAnimation`) or `.webm` stickers when `allowsAnimation && !store.isUserLiveScrolling`.
/// - Provides `CustomEmojiInlineIconView.cachedInlineImage(store:customEmojiId:pointSize:)` for `EnvironmentValues.customEmojiImageLookup`
///   inside `FormattedTextView`.
public struct CustomEmojiInlineIconView: View {
    public let store: GramgramStore
    public let customEmojiId: Int64
    public let size: CGFloat
    public let allowsAnimation: Bool
    public let fallbackSymbol: String?

    @State private var decodeTick: Int = 0

    private nonisolated(unsafe) static let sizedInlineCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 600
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()

    @MainActor
    private static var inFlightInlineKeys: Set<String> = []

    public init(
        store: GramgramStore,
        customEmojiId: Int64,
        size: CGFloat = 16,
        allowsAnimation: Bool = true,
        fallbackSymbol: String? = nil
    ) {
        self.store = store
        self.customEmojiId = customEmojiId
        self.size = max(10, size)
        self.allowsAnimation = allowsAnimation
        self.fallbackSymbol = fallbackSymbol
    }

    /// Synchronous `O(1)` inline image lookup for `FormattedTextView`'s `CustomEmojiImageLookup` environment hook.
    /// Triggers coalesced `store.ensureCustomEmojisLoaded` + off-`@MainActor` decode on cold cache misses and
    /// increments `store.customEmojiRenderVersion` when ready so inline text paragraphs refresh automatically.
    @MainActor

}
