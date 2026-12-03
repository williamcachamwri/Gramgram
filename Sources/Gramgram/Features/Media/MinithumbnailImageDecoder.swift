import Accelerate
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import os

/// Deterministic `O(1)` thread-safe Doubly-Linked-List Cost-LRU cache immune to macOS background App-Nap
/// `NSCache` purges (eliminating the 5–10 minute blank-photo reload bug while enforcing strict byte & count caps).
private final class DeterministicBitmapLRU: @unchecked Sendable {
    private final class Node {
        let key: String
        var image: NSImage
        var cost: Int
        var prev: Node?
        var next: Node?

        init(key: String, image: NSImage, cost: Int) {
            self.key = key
            self.image = image
            self.cost = cost
        }
    }

    private struct Storage {
        var map: [String: Node] = [:]
        var head: Node?
        var tail: Node?
        var totalCost: Int = 0
    }

    private let maxCostBytes: Int
    private let maxCount: Int
    private let lock = OSAllocatedUnfairLock(uncheckedState: Storage())

    init(maxCostBytes: Int, maxCount: Int) {
        self.maxCostBytes = maxCostBytes
        self.maxCount = maxCount
    }

    func object(forKey key: String) -> NSImage? {
        lock.withLock { state in
            guard let node = state.map[key] else { return nil }
            if state.head !== node {
                detach(node, in: &state)
                insertAtHead(node, in: &state)
            }
            return node.image
        }
    }

    func setObject(_ image: NSImage, forKey key: String, cost: Int) {
        let clampedCost = max(cost, 512)
        lock.withLock { state in
            if let existing = state.map[key] {
                state.totalCost -= existing.cost
                existing.image = image
                existing.cost = clampedCost
                state.totalCost += clampedCost
                if state.head !== existing {
                    detach(existing, in: &state)
                    insertAtHead(existing, in: &state)
                }
            } else {
                let node = Node(key: key, image: image, cost: clampedCost)
                state.map[key] = node
                state.totalCost += clampedCost
                insertAtHead(node, in: &state)
            }

            while (state.totalCost > maxCostBytes || state.map.count > maxCount), let victim = state.tail {
                if state.map.count <= 1 { break }
                detach(victim, in: &state)
                state.map.removeValue(forKey: victim.key)
                state.totalCost = max(0, state.totalCost - victim.cost)
            }
        }
    }

    func removeAllObjects() {
        lock.withLock { state in
            // Break doubly-linked list cycles cleanly
            var cur = state.head
            while let node = cur {
                let nxt = node.next
                node.prev = nil
                node.next = nil
                cur = nxt
            }
            state.map.removeAll()
            state.head = nil
            state.tail = nil
            state.totalCost = 0
        }
    }

    private func detach(_ node: Node, in state: inout Storage) {
        let prev = node.prev
        let next = node.next
        if let prev {
            prev.next = next
        } else {
            state.head = next
        }
        if let next {
            next.prev = prev
        } else {
            state.tail = prev
        }
        node.prev = nil
        node.next = nil
    }

    private func insertAtHead(_ node: Node, in state: inout Storage) {
        node.prev = nil
        node.next = state.head
        state.head?.prev = node
        state.head = node
        if state.tail == nil {
            state.tail = node
        }
    }
}

/// 3-Tier `tdesktop`-style off-`@MainActor` image & WebP/JPEG decoder:
/// - **Tier 1 (`pinnedThumbCache`: `16 MB`, `900` entries)**: Inline `minithumbnail`s, blurred spoilers, custom emojis, and `<= 260px` grid tiles — **never** evicted by chat photos or Lightbox!
/// - **Tier 2 (`chatMediaCache`: `96 MB`, `360` entries)**: `320px–720px` chat-bubble photos & video posters — immune to OS background App-Nap purges!
/// - **Tier 3 (`lightboxCache`: `36 MB`, `12` entries)**: Isolated `> 900px` Lightbox bitmaps so inspecting full-res photos evicts **0** chat bubbles!
public enum MinithumbnailImageDecoder {
    /// Default Retina pixel cap for chat-bubble media (`1280px` matching `tdesktop` `Data::PhotoSize::Large` `'y'`).
    public static let defaultChatMaxPixelSize: Int = 1280
    /// Standard pixel cap for compact grid tiles (Shared Media inspector, GIF/Sticker pickers).
    public static let defaultGridTileMaxPixelSize: Int = 280

    private static let pinnedThumbCache = DeterministicBitmapLRU(maxCostBytes: 20 * 1024 * 1024, maxCount: 960)
    private static let chatMediaCache = DeterministicBitmapLRU(maxCostBytes: 128 * 1024 * 1024, maxCount: 380)
    private static let lightboxCache = DeterministicBitmapLRU(maxCostBytes: 48 * 1024 * 1024, maxCount: 16)

    private static func tierCache(forMaxPixels maxPixels: Int) -> DeterministicBitmapLRU {
        if maxPixels <= 280 {
            return pinnedThumbCache
        } else if maxPixels <= 1360 {
            return chatMediaCache
        } else {
            return lightboxCache
        }
    }

    /// Evicts Lightbox and overflow chat bitmaps on demand while keeping compact thumbnails warm.
    public static func purgeMemoryCache() {
        lightboxCache.removeAllObjects()
        chatMediaCache.removeAllObjects()
    }

    /// Purges all 3 decoded bitmap LRU tiers (`pinnedThumbCache`, `chatMediaCache`, `lightboxCache`) when clearing local TDLib storage.
    public static func purgeAllCaches() {
        pinnedThumbCache.removeAllObjects()
        chatMediaCache.removeAllObjects()
        lightboxCache.removeAllObjects()
    }

    // MARK: - O(1) Memory-Only Synchronous Cache Lookups (Zero Disk I/O, Safe in `body`)

    /// Returns an already-decoded `NSImage` from the appropriate tier cache in O(1) without touching disk.
    public static func cachedImage(at url: URL?, maxPixelSize: Int? = nil) -> NSImage? {
        guard let url else { return nil }
        let resolvedMax = effectivePixelCap(maxPixelSize)
        let key = cacheKey(for: url, maxPixelSize: resolvedMax)
        return tierCache(forMaxPixels: resolvedMax).object(forKey: key)
    }

    /// Returns an already-decoded `NSImage` for inline `minithumbnail` bytes from Tier-1 pinned cache in O(1).
    public static func cachedDataImage(_ data: Data?, cacheKey customKey: String? = nil) -> NSImage? {
        guard let data, !data.isEmpty else { return nil }
        let key = customKey ?? "data-\(data.hashValue)-\(data.count)"
        return pinnedThumbCache.object(forKey: key)
    }

    /// Returns a pre-blurred `NSImage` from Tier-1 pinned cache in O(1) so scrolling views never attach live `CAFilter` `.blur(radius:)`.
    public static func cachedBlurredDataImage(_ data: Data?, radius: Int = 15, cacheKey customKey: String? = nil) -> NSImage? {
        guard let data, !data.isEmpty else { return nil }
        let base = customKey ?? "data-\(data.hashValue)-\(data.count)"
        let key = "\(base)-blur\(radius)"
        return pinnedThumbCache.object(forKey: key)
    }

    /// Returns a pre-blurred spoiler/backdrop `NSImage` for a local file URL from Tier-1 pinned cache in O(1).
    public static func cachedBlurredImage(at url: URL?, radius: Int = 21) -> NSImage? {
        guard let url else { return nil }
        let key = "url-blur-\(url.path)-\(radius)"
        return pinnedThumbCache.object(forKey: key)
    }

    // MARK: - Off-`@MainActor` Async Decoding & Downsampling (`120fps` Scroll Path)

    /// Asynchronously decodes and downsamples a local image/sticker file (`.webp`, `.jpg`, `.png`, `.heic`, `.gif`)
    /// on Swift's concurrent thread pool (`kCGImageSourceShouldCacheImmediately: true`) and caches in the appropriate tier.
    @MainActor
    public static func decodeAsync(at url: URL?, maxPixelSize: Int? = nil) async -> NSImage? {
        guard let url else { return nil }
        let resolvedMax = effectivePixelCap(maxPixelSize)
        let tier = tierCache(forMaxPixels: resolvedMax)
        let key = cacheKey(for: url, maxPixelSize: resolvedMax)
        if let hit = tier.object(forKey: key) {
            return hit
        }

        guard let cgImage = await decodeCGImageOffMainActor(url: url, maxPixelSize: resolvedMax) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        tier.setObject(image, forKey: key, cost: uncompressedByteCost(of: cgImage))
        return image
    }

    /// Asynchronously decodes inline TDLib `minithumbnail` JPEG/WebP `Data` off `@MainActor` into Tier-1 pinned cache.
    @MainActor
    public static func decodeDataAsync(_ data: Data?, cacheKey customKey: String? = nil) async -> NSImage? {
        guard let data, !data.isEmpty else { return nil }
        let key = customKey ?? "data-\(data.hashValue)-\(data.count)"
        if let hit = pinnedThumbCache.object(forKey: key) {
            return hit
        }

        guard let cgImage = await decodeCGImageFromDataOffMainActor(data: data) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        pinnedThumbCache.setObject(image, forKey: key, cost: max(uncompressedByteCost(of: cgImage), data.count))
        return image
    }

    /// Asynchronously decodes and pre-blurs inline `minithumbnail` bytes off `@MainActor` via SIMD `vImageTentConvolve_ARGB8888`.
    @MainActor
    public static func decodeBlurredDataAsync(_ data: Data?, radius: Int = 15, cacheKey customKey: String? = nil) async -> NSImage? {
        guard let data, !data.isEmpty else { return nil }
        let base = customKey ?? "data-\(data.hashValue)-\(data.count)"
        let key = "\(base)-blur\(radius)"
        if let hit = pinnedThumbCache.object(forKey: key) {
            return hit
        }
        guard let cgImage = await decodeAndBlurDataOffMainActor(data: data, radius: radius) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        pinnedThumbCache.setObject(image, forKey: key, cost: max(uncompressedByteCost(of: cgImage), data.count))
        return image
    }

    /// Asynchronously decodes a compact `220px` downsampled frame and pre-blurs it via SIMD `vImageTentConvolve_ARGB8888` for zero-`CAFilter` spoilers & ambient backdrops.
    @MainActor
    public static func decodeBlurredAsync(at url: URL?, radius: Int = 21) async -> NSImage? {
        guard let url else { return nil }
        let key = "url-blur-\(url.path)-\(radius)"
        if let hit = pinnedThumbCache.object(forKey: key) {
            return hit
        }
        guard let cgImage = await decodeAndBlurURLOffMainActor(url: url, radius: radius) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        pinnedThumbCache.setObject(image, forKey: key, cost: uncompressedByteCost(of: cgImage))
        return image
    }

    @concurrent
    private static func decodeAndBlurDataOffMainActor(data: Data, radius: Int) async -> CGImage? {
        guard let raw = await decodeCGImageFromDataOffMainActor(data: data) else { return nil }
        return fastBoxTentBlur(raw, kernelRadius: radius) ?? raw
    }

    @concurrent
    private static func decodeAndBlurURLOffMainActor(url: URL, radius: Int) async -> CGImage? {
        guard let raw = await decodeCGImageOffMainActor(url: url, maxPixelSize: 220) else { return nil }
        return fastBoxTentBlur(raw, kernelRadius: radius) ?? raw
    }

    private nonisolated static func fastBoxTentBlur(_ cgImage: CGImage, kernelRadius: Int) -> CGImage? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 1, height > 1 else { return cgImage }

        let bytesPerRow = width * 4
        let byteCount = bytesPerRow * height
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        var srcBytes = [UInt8](repeating: 0, count: byteCount)
        var dstBytes = [UInt8](repeating: 0, count: byteCount)

        let drew = srcBytes.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  )
            else {
                return false
            }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }

        let kSize = UInt32(max(3, (kernelRadius | 1)))
        let convolved = srcBytes.withUnsafeMutableBytes { srcPtr -> Bool in
            dstBytes.withUnsafeMutableBytes { dstPtr -> Bool in
                guard let srcBase = srcPtr.baseAddress, let dstBase = dstPtr.baseAddress else { return false }
                var inBuf = vImage_Buffer(data: srcBase, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: bytesPerRow)
                var outBuf = vImage_Buffer(data: dstBase, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: bytesPerRow)
                let err1 = vImageTentConvolve_ARGB8888(&inBuf, &outBuf, nil, 0, 0, kSize, kSize, nil, vImage_Flags(kvImageEdgeExtend))
                guard err1 == kvImageNoError else { return false }
                let err2 = vImageTentConvolve_ARGB8888(&outBuf, &inBuf, nil, 0, 0, kSize, kSize, nil, vImage_Flags(kvImageEdgeExtend))
                return err2 == kvImageNoError
            }
        }
        guard convolved else { return nil }

        return srcBytes.withUnsafeMutableBytes { ptr -> CGImage? in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  )
            else {
                return nil
            }
            return ctx.makeImage()
        }
    }

    @concurrent
    private static func decodeCGImageOffMainActor(url: URL, maxPixelSize: Int) async -> CGImage? {
        let noSourceCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard FileManager.default.fileExists(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, noSourceCache)
        else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(32, maxPixelSize),
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumb
        }

        let fullOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, fullOptions as CFDictionary)
    }

    @concurrent
    private static func decodeCGImageFromDataOffMainActor(data: Data) async -> CGImage? {
        let noSourceCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, noSourceCache) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 240,
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumb
        }
        return CGImageSourceCreateImageAtIndex(
            source,
            0,
            [kCGImageSourceShouldCache: false, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        )
    }

    // MARK: - Synchronous Helpers (Pasteboard / Lightbox Export / AppKit Layer Fallback)

    /// Decodes raw `Data` synchronously when already on an action handler (e.g. Copy Image) or warm in `NSCache`.
    public static func decode(data: Data?, cacheKey customKey: String? = nil) -> NSImage? {
        guard let data, !data.isEmpty else { return nil }
        let key = customKey ?? "data-\(data.hashValue)-\(data.count)"
        if let cached = pinnedThumbCache.object(forKey: key) {
            return cached
        }
        let noSourceCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, noSourceCache),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, noSourceCache)
        else {
            if let fallback = NSImage(data: data) {
                let estBytes = max(Int(fallback.size.width * fallback.size.height * 4), data.count, 1024)
                pinnedThumbCache.setObject(fallback, forKey: key, cost: estBytes)
                return fallback
            }
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        pinnedThumbCache.setObject(image, forKey: key, cost: max(uncompressedByteCost(of: cgImage), data.count))
        return image
    }

    /// Decodes a Base64-encoded TDLib `minithumbnail` payload into an `NSImage`.
    public static func decode(base64String: String?) -> NSImage? {
        guard let base64String, !base64String.isEmpty else { return nil }
        let key = "b64-\(base64String.hashValue)"
        if let cached = pinnedThumbCache.object(forKey: key) {
            return cached
        }
        guard let data = Data(base64Encoded: base64String, options: .ignoreUnknownCharacters) else {
            return nil
        }
        return decode(data: data, cacheKey: key)
    }

    /// Loads a static or first-frame `NSImage` synchronously when needed by Copy/Save actions.
    public static func loadStaticImage(at url: URL?, maxPixelSize: Int? = nil) -> NSImage? {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        let resolvedMax = effectivePixelCap(maxPixelSize)
        let tier = tierCache(forMaxPixels: resolvedMax)
        let key = cacheKey(for: url, maxPixelSize: resolvedMax)
        if let cached = tier.object(forKey: key) {
            return cached
        }

        let noSourceCache = [kCGImageSourceShouldCache: false] as CFDictionary
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: resolvedMax,
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: true
        ]

        if let source = CGImageSourceCreateWithURL(url as CFURL, noSourceCache),
           let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
               ?? CGImageSourceCreateImageAtIndex(source, 0, noSourceCache)
        {
            let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            tier.setObject(image, forKey: key, cost: uncompressedByteCost(of: cgImage))
            return image
        }
        return nil
    }

    /// Inspects frame count off `@MainActor` when checking animated GIF/WebP files.
    @concurrent
    public static func isMultiFrameAnimatedImageAsync(at url: URL) async -> Bool {
        let noSourceCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, noSourceCache) else { return false }
        return CGImageSourceGetCount(source) > 1
    }

    /// Synchronous frame-count check.
    public static func isMultiFrameAnimatedImage(at url: URL) -> Bool {
        let noSourceCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, noSourceCache) else { return false }
        return CGImageSourceGetCount(source) > 1
    }

    private nonisolated static func effectivePixelCap(_ requested: Int?) -> Int {
        guard let requested, requested > 0 else {
            return defaultChatMaxPixelSize
        }
        return min(requested, 1600)
    }

    private nonisolated static func uncompressedByteCost(of cgImage: CGImage) -> Int {
        max(cgImage.bytesPerRow * cgImage.height, cgImage.width * cgImage.height * 4, 1024)
    }

    private nonisolated static func cacheKey(for url: URL, maxPixelSize: Int) -> String {
        "url-\(url.path)-\(maxPixelSize)"
    }
}
