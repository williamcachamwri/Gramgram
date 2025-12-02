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
    public static func cachedInlineImage(
        store: GramgramStore,
        customEmojiId: Int64,
        pointSize: CGFloat
    ) -> NSImage? {
        guard customEmojiId != 0 else { return nil }
        let clampedPt = max(12, min(pointSize, 40))
        let sizedKey = "\(customEmojiId)-\(Int((clampedPt * 2).rounded()))" as NSString
        if let hit = sizedInlineCache.object(forKey: sizedKey) {
            return hit
        }

        let sticker = store.customEmojiStickers[customEmojiId]
        let thumbURL = resolveBestStaticURL(store: store, customEmojiId: customEmojiId, sticker: sticker)
        let targetPx = max(36, Int((clampedPt * 2.5).rounded()))

        if sticker == nil || thumbURL == nil {
            let missingId = customEmojiId
            Task { @MainActor in
                store.ensureCustomEmojisLoaded([missingId])
            }
        }

        if let thumbURL {
            if let decoded = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: targetPx) {
                let sized = makePointSizedCopy(from: decoded, pointSize: clampedPt)
                let approxCost = max(targetPx * targetPx * 4, 1024)
                sizedInlineCache.setObject(sized, forKey: sizedKey, cost: approxCost)
                return sized
            }

            let flightKey = "\(thumbURL.path)-\(targetPx)"
            if !inFlightInlineKeys.contains(flightKey) {
                inFlightInlineKeys.insert(flightKey)
                Task { @MainActor in
                    defer { inFlightInlineKeys.remove(flightKey) }
                    if let asyncDecoded = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: targetPx) {
                        let sized = makePointSizedCopy(from: asyncDecoded, pointSize: clampedPt)
                        let approxCost = max(targetPx * targetPx * 4, 1024)
                        sizedInlineCache.setObject(sized, forKey: sizedKey, cost: approxCost)
                        store.scheduleCustomEmojiRenderVersionBump()
                    }
                }
            }
        }

        if let miniData = sticker?.minithumbnail?.jpegData,
           let mini = MinithumbnailImageDecoder.cachedDataImage(miniData, cacheKey: "ce-mini-\(customEmojiId)")
               ?? MinithumbnailImageDecoder.decode(data: miniData, cacheKey: "ce-mini-\(customEmojiId)")
        {
            return makePointSizedCopy(from: mini, pointSize: clampedPt)
        }

        return nil
    }

    @MainActor

}
