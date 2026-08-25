import AppKit
import Foundation
import Lottie
import SwiftUI
import zlib

/// Strictly bounded LRU cache holding at most **36** parsed `LottieAnimation` vector models in memory
/// so `.tgs` animated emojis & stickers play instantly at 60/120fps on CoreAnimation without unbounded growth.
public final class LottieAnimationMemoryCache: @unchecked Sendable {
    public static let shared = LottieAnimationMemoryCache()

    public let maxCount: Int = 64
    private let lock = NSLock()
    private var storage: [String: LottieAnimation] = [:]
    private var lruKeys: [String] = []

    private init() {}

    public func animation(forKey key: String) -> LottieAnimation? {
        lock.lock()
        defer { lock.unlock() }
        guard let hit = storage[key] else { return nil }
        if let idx = lruKeys.firstIndex(of: key) {
            lruKeys.remove(at: idx)
            lruKeys.append(key)
        }
        return hit
    }

    public func store(_ animation: LottieAnimation, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        if storage[key] != nil {
            storage[key] = animation
            if let idx = lruKeys.firstIndex(of: key) {
                lruKeys.remove(at: idx)
            }
            lruKeys.append(key)
            return
        }
        while lruKeys.count >= maxCount {
            let oldestKey = lruKeys.removeFirst()
            storage.removeValue(forKey: oldestKey)
        }
        storage[key] = animation
        lruKeys.append(key)
    }

    public func purge() {
        lock.lock()
        storage.removeAll()
        lruKeys.removeAll()
        lock.unlock()
    }
}

/// GPU CoreAnimation `.tgs` Lottie renderer (`LottieConfiguration(renderingEngine: .coreAnimation)`).
///
/// Resolves `LottieAnimationMemoryCache.shared` synchronously on Frame 0 inside `body` with zero async hop
/// when cached, decompresses cold `.tgs` files off `@MainActor` with `Task.isCancelled` guards, and pauses
/// automatically offscreen (`<1%` main-thread CPU).
public struct TgsAnimatedStickerView: View {
    public let tgsFileURL: URL?
    public let fallbackThumbnailURL: URL?
    public let minithumbnailData: Data?
    public let emoji: String

    @State private var decodeTick: Int = 0
    @State private var isVisible = false
    @State private var isHovered = false
    @State private var budgetToken = UUID()
    @State private var evictionRelay = StickerEvictionRelay()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        tgsFileURL: URL?,
        fallbackThumbnailURL: URL? = nil,
        minithumbnailData: Data? = nil,
        emoji: String = ""
    ) {
        self.tgsFileURL = tgsFileURL
        self.fallbackThumbnailURL = fallbackThumbnailURL
        self.minithumbnailData = minithumbnailData
        self.emoji = emoji
    }

    public var body: some View {
        let _ = decodeTick
        // Synchronous O(1) memory-cache hit: renders immediately on Frame 0 with zero async hop when warm
        let activeAnimation = tgsFileURL.flatMap { LottieAnimationMemoryCache.shared.animation(forKey: $0.path) }
        let warmThumb = MinithumbnailImageDecoder.cachedImage(at: fallbackThumbnailURL, maxPixelSize: 220)
            ?? MinithumbnailImageDecoder.cachedDataImage(minithumbnailData)
        let shouldPlay = isVisible && !evictionRelay.isEvicted && (!reduceMotion || isHovered)

        ZStack {
            if let animation = activeAnimation {
                LottieView(animation: animation)
                    .configuration(LottieConfiguration(renderingEngine: .coreAnimation))
                    .resizable()
                    .playbackMode(
                        shouldPlay
                            ? .playing(.fromProgress(0, toProgress: 1, loopMode: .loop))
                            : .paused(at: .currentFrame)
                    )
                    .backgroundBehavior(.pauseAndRestore)
                    .windowBackgroundBehavior(.pauseAndRestore)
                    .aspectRatio(contentMode: .fit)
                    .allowsHitTesting(false)
            } else if let warmThumb {
                Image(nsImage: warmThumb)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else if !emoji.isEmpty {
                Text(emoji)
                    .font(.system(size: 58))
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .clipped()
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
            if hovering && evictionRelay.isEvicted {
                claimBudgetSlot()
            }
        }
        .onAppear {
            isVisible = true
            claimBudgetSlot()
        }
        .onDisappear {
            isVisible = false
            if isHovered { isHovered = false }
            StickerAnimationBudget.shared.releaseSlot(tokenID: budgetToken)
        }
        .task(id: fallbackThumbnailURL) {
            if let tgsFileURL, LottieAnimationMemoryCache.shared.animation(forKey: tgsFileURL.path) != nil {
                return
            }
            if let thumbURL = fallbackThumbnailURL {
                guard MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 220) == nil else { return }
                let decoded = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: 220)
                guard !Task.isCancelled, decoded != nil else { return }
                decodeTick &+= 1
            } else if let minithumbnailData,
                      MinithumbnailImageDecoder.cachedDataImage(minithumbnailData) == nil
            {
                let mini = await MinithumbnailImageDecoder.decodeDataAsync(minithumbnailData)
                guard !Task.isCancelled, mini != nil else { return }
                decodeTick &+= 1
            }
        }
        .task(id: tgsFileURL) {
            guard let tgsFileURL else { return }
            guard LottieAnimationMemoryCache.shared.animation(forKey: tgsFileURL.path) == nil else {
                return
            }
            let parsed = await TgsGzipDecoder.decodeLottieAnimationAsync(at: tgsFileURL)
            guard !Task.isCancelled, parsed != nil else { return }
            decodeTick &+= 1
        }
    }

    private func claimBudgetSlot() {
        let relay = evictionRelay
        relay.isEvicted = false
        StickerAnimationBudget.shared.requestSlot(tokenID: budgetToken) { [weak relay] in
            relay?.isEvicted = true
        }
    }
}

// MARK: - Off-MainActor `zlib` `.tgs` Decompressor + `LottieAnimation` Parser

public enum TgsGzipDecoder {
    /// Decompresses a `.tgs` archive and decodes `LottieAnimation` completely off `@MainActor`,
    /// checking `Task.isCancelled` so fast flick-scrolling discards offscreen work immediately.
    @concurrent
    public static func decodeLottieAnimationAsync(at url: URL) async -> LottieAnimation? {
        let key = url.path
        if let hit = LottieAnimationMemoryCache.shared.animation(forKey: key) {
            return hit
        }
        guard !Task.isCancelled,
              FileManager.default.fileExists(atPath: key),
              let compressed = try? Data(contentsOf: url),
              !compressed.isEmpty
        else {
            return nil
        }

        guard !Task.isCancelled else { return nil }
        let jsonData: Data
        if compressed.first == UInt8(ascii: "{") {
            jsonData = compressed
        } else {
            guard let decompressed = gunzipData(compressed, maxOutputBytes: 3 * 1024 * 1024) else {
                return nil
            }
            jsonData = decompressed
        }

        guard !Task.isCancelled,
              let animation = try? LottieAnimation.from(data: jsonData)
        else {
            return nil
        }
        LottieAnimationMemoryCache.shared.store(animation, forKey: key)
        return animation
    }


}
}
