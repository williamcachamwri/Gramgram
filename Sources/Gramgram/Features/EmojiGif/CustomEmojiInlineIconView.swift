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
    private static func resolveBestStaticURL(
        store: GramgramStore,
        customEmojiId: Int64,
        sticker: StickerItem?
    ) -> URL? {
        if let direct = store.customEmojiThumbnailURL(for: customEmojiId) {
            return direct
        }
        guard let sticker else { return nil }
        if let thumbId = sticker.thumbnailFileId, let u = store.fileURL(for: thumbId) {
            return u
        }
        if sticker.format == .webp, let u = store.fileURL(for: sticker.fileId) {
            return u
        }
        return nil
    }

    private static func makePointSizedCopy(from source: NSImage, pointSize: CGFloat) -> NSImage {
        if let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return NSImage(cgImage: cg, size: NSSize(width: pointSize, height: pointSize))
        }
        let copy = (source.copy() as? NSImage) ?? source
        copy.size = NSSize(width: pointSize, height: pointSize)
        return copy
    }

    public var body: some View {
        let _ = store.customEmojiRenderVersion
        let _ = decodeTick
        let sticker = store.customEmojiStickers[customEmojiId]
        let mainSlot = sticker.flatMap { $0.fileId != 0 ? store.fileSlot(for: $0.fileId) : nil }
        let thumbSlot = sticker?.thumbnailFileId.flatMap { $0 != 0 ? store.fileSlot(for: $0) : nil }
        let thumbURL = thumbSlot?.localURL
            ?? Self.resolveBestStaticURL(store: store, customEmojiId: customEmojiId, sticker: sticker)
        let mainURL = mainSlot?.localURL
            ?? sticker.flatMap { store.fileURL(for: $0.fileId) }
        let targetPx = max(32, Int((size * 2.5).rounded()))
        let warmStatic = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: targetPx)
            ?? MinithumbnailImageDecoder.cachedDataImage(
                sticker?.minithumbnail?.jpegData,
                cacheKey: "ce-mini-\(customEmojiId)"
            )
        let warmFallbackCG = warmStatic?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let spriteBucket = size <= 24 ? 56 : 88
        let isPausedNow = !allowsAnimation || store.isUserLiveScrolling

        Group {
            if canAnimateNow, let sticker, sticker.format == .tgs, let tgsURL = mainURL {
                TgsAnimatedStickerView(
                    tgsFileURL: tgsURL,
                    fallbackThumbnailURL: thumbURL,
                    minithumbnailData: sticker.minithumbnail?.jpegData,
                    emoji: sticker.emoji
                )
            } else if canAnimateNow, let sticker, sticker.format == .webm, (mainURL != nil || thumbURL != nil) {
                WebmVideoStickerPlayerView(
                    webmFileURL: mainURL,
                    fallbackThumbnailURL: thumbURL,
                    minithumbnailData: sticker.minithumbnail?.jpegData,
                    emoji: sticker.emoji
                )
            } else if let warmStatic {
                Image(nsImage: warmStatic)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else if let fallbackSymbol, !fallbackSymbol.isEmpty {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.82, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
            } else if let emoji = sticker?.emoji, !emoji.isEmpty {
                Text(emoji)
                    .font(.system(size: size * 0.84))
            } else {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(GramgramPalette.iMessageBlue.opacity(0.16))
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .allowsHitTesting(false)
        .task(id: "\(customEmojiId)-\(sticker?.fileId ?? 0)-\(store.customEmojiRenderVersion)") {
            guard customEmojiId != 0 else { return }
            if sticker == nil || thumbURL == nil {
                store.ensureCustomEmojisLoaded([customEmojiId])
            }
            if allowsAnimation, mainURL == nil, let sticker, sticker.fileId != 0 {
                store.downloadFile(fileId: sticker.fileId, priority: 24)
            }
            if let thumbURL {
                guard MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: targetPx) == nil else {
                    return
                }
                let decoded = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: targetPx)
                guard !Task.isCancelled, decoded != nil else { return }
                decodeTick &+= 1
            } else if let miniData = sticker?.minithumbnail?.jpegData,
                      MinithumbnailImageDecoder.cachedDataImage(miniData, cacheKey: "ce-mini-\(customEmojiId)") == nil
            {
                let mini = await MinithumbnailImageDecoder.decodeDataAsync(
                    miniData,
                    cacheKey: "ce-mini-\(customEmojiId)"
                )
                guard !Task.isCancelled, mini != nil else { return }
                decodeTick &+= 1
            }
        }
    }
}
