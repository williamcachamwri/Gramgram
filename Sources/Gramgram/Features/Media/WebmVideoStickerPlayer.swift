import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

/// Global coordinator capping simultaneously animating stickers (`.webm` & `.tgs`) across chat and pickers
/// to **6** active slots in LRU order so CPU and memory remain ultra-low during 120fps scrolling.
@MainActor
public final class StickerAnimationBudget {
    public static let shared = StickerAnimationBudget()

    public let maxActiveAnimations: Int = 6

    private struct Entry {
        let tokenID: UUID
        let onEvict: @MainActor () -> Void
    }

    private var activeEntries: [Entry] = []

    private init() {}

    public func requestSlot(tokenID: UUID, onEvict: @escaping @MainActor () -> Void) {
        if let idx = activeEntries.firstIndex(where: { $0.tokenID == tokenID }) {
            let existing = activeEntries.remove(at: idx)
            activeEntries.append(existing)
            return
        }
        while activeEntries.count >= maxActiveAnimations {
            let oldest = activeEntries.removeFirst()
            oldest.onEvict()
        }
        activeEntries.append(Entry(tokenID: tokenID, onEvict: onEvict))
    }

    public func releaseSlot(tokenID: UUID) {
        activeEntries.removeAll { $0.tokenID == tokenID }
    }
}

/// Decoded compact `.webm` sticker clip (`maxPixelSize: 220`, max `48` frames) cached on disk as an animated GIF/APNG.
public struct WebmDecodedClipResult: Sendable, Equatable {
    public let cachedAnimatedImageURL: URL?
    public let firstFrameSize: CGSize
}

/// Native macOS `.webm` (Matroska EBML + VP9 + `BlockAdditions` Alpha) video sticker decoder & disk cacher.
///
/// 1. Checks `~/Library/Caches/Gramgram/webm-cache/<hash>.gif` in O(1).
/// 2. Parses Matroska EBML `TrackEntry` + `SimpleBlock` (`0xA3`) & `BlockGroup` (`0xA0` + `BlockAdditions` `0x75A1` alpha)
///    off `@MainActor` and decodes via `VideoToolbox` (`VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)`
///    + `VTDecompressionSession`) into a downsampled (`maxPixelSize: 220`) transparent animated `.gif` in `Caches`.
/// 3. Falls back cleanly to `ffmpeg` CLI if installed when a discrete-GPU Mac lacks hardware/supplemental VP9 in VideoToolbox.
public enum WebmStickerDecoder {
    private static let cacheSubdirectory = "Gramgram/webm-cache"
    private nonisolated(unsafe) static let resolvedURLCache: NSCache<NSString, NSURL> = {
        let c = NSCache<NSString, NSURL>()
        c.countLimit = 96
        return c
    }()

    /// O(1) memory-only lookup returning a previously decoded animated `.gif` URL without disk syscalls.
    public static func cachedAnimatedURL(for webmURL: URL?) -> URL? {
        guard let webmURL else { return nil }
        return resolvedURLCache.object(forKey: webmURL.path as NSString) as URL?
    }

    @concurrent
    public static func resolvePlayableAnimatedAssetAsync(webmURL: URL) async -> WebmDecodedClipResult? {
        if let warm = resolvedURLCache.object(forKey: webmURL.path as NSString) as URL? {
            return WebmDecodedClipResult(cachedAnimatedImageURL: warm, firstFrameSize: CGSize(width: 220, height: 220))
        }
        guard !Task.isCancelled, FileManager.default.fileExists(atPath: webmURL.path) else {
            return nil
        }

        let cacheURL = diskCacheFileURL(for: webmURL)
        if FileManager.default.fileExists(atPath: cacheURL.path) {
            resolvedURLCache.setObject(cacheURL as NSURL, forKey: webmURL.path as NSString)
            return WebmDecodedClipResult(
                cachedAnimatedImageURL: cacheURL,
                firstFrameSize: CGSize(width: 220, height: 220)
            )
        }

        guard !Task.isCancelled else { return nil }

        // Attempt 1: Native VideoToolbox EBML + VP9 (+ Alpha BlockAdditions) decode
        if let decodedFrames = decodeViaVideoToolbox(webmURL: webmURL, maxDimension: 220, maxFrames: 48),
           !decodedFrames.frames.isEmpty,
           writeAnimatedGIF(frames: decodedFrames.frames, frameDelay: decodedFrames.frameDelay, to: cacheURL)
        {
            resolvedURLCache.setObject(cacheURL as NSURL, forKey: webmURL.path as NSString)
            return WebmDecodedClipResult(
                cachedAnimatedImageURL: cacheURL,
                firstFrameSize: CGSize(width: decodedFrames.width, height: decodedFrames.height)
            )
        }

        guard !Task.isCancelled else { return nil }

        // Attempt 2: Optional `ffmpeg` CLI fallback (if present in standard macOS paths)
        if transcodeViaFFmpegIfInstalled(webmURL: webmURL, outputGifURL: cacheURL) {
            resolvedURLCache.setObject(cacheURL as NSURL, forKey: webmURL.path as NSString)
            return WebmDecodedClipResult(
                cachedAnimatedImageURL: cacheURL,
                firstFrameSize: CGSize(width: 220, height: 220)
            )
        }

        return nil
    }


}
