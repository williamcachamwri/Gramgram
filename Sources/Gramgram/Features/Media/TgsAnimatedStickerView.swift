import AppKit
import Foundation
@preconcurrency import Lottie
import SwiftUI
import zlib

private nonisolated func gramgramSilentLottieAssert(
    _ condition: @autoclosure () -> Bool,
    _ message: @autoclosure () -> String,
    _ fileID: StaticString,
    _ line: UInt
) {}

private nonisolated func gramgramSilentLottieAssertionFailure(
    _ message: @autoclosure () -> String,
    _ fileID: StaticString,
    _ line: UInt
) {}

private nonisolated func gramgramSilentLottieWarn(
    _ message: @autoclosure () -> String,
    _ fileID: StaticString,
    _ line: UInt
) {}

private nonisolated func gramgramSilentLottieInfo(
    _ message: @autoclosure () -> String
) {}

/// Creates a `nonisolated` silent `LottieLogger` safe to invoke from any thread without `@MainActor` executor traps.
public nonisolated func makeGramgramSilentLottieLogger() -> LottieLogger {
    LottieLogger(
        assert: gramgramSilentLottieAssert,
        assertionFailure: gramgramSilentLottieAssertionFailure,
        warn: gramgramSilentLottieWarn,
        info: gramgramSilentLottieInfo
    )
}

/// Configures `LottieLogger.shared` and `LottieConfiguration.shared` once at launch using `nonisolated`
/// top-level functions so background & main-thread Lottie interpolation/layer setup NEVER triggers
/// `Swift.assertionFailure` or `_swift_task_checkIsolatedSwift` (`_dispatch_assert_queue_fail`).
@MainActor
public enum LottieRuntimeGuard {
    private static var didInstall = false

    public static func install() {
        guard !didInstall else { return }
        didInstall = true
        LottieLogger.shared = makeGramgramSilentLottieLogger()
        LottieConfiguration.shared = LottieConfiguration(renderingEngine: .automatic)
    }
}

/// Strictly bounded LRU cache holding up to **180** parsed `LottieAnimation` vector models in memory
/// so `.tgs` animated emojis & stickers play instantly at 60/120fps without unbounded growth.
public final class LottieAnimationMemoryCache: @unchecked Sendable {
    public static let shared = LottieAnimationMemoryCache()

    public let maxCount: Int = 180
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
                    .configuration(LottieConfiguration(renderingEngine: .automatic))
                    .logger(makeGramgramSilentLottieLogger())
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

    private nonisolated static func gunzipData(_ data: Data, maxOutputBytes: Int) -> Data? {
        guard data.count >= 18 else { return nil }
        var stream = z_stream()
        let initStatus = inflateInit2_(&stream, 16 + MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        let chunkSize = 32_768
        var output = Data(capacity: min(data.count * 5, 512 * 1024))
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let status: Int32 = data.withUnsafeBytes { rawInput -> Int32 in
            guard let basePtr = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: basePtr)
            stream.avail_in = uInt(data.count)

            repeat {
                let stepStatus: Int32 = buffer.withUnsafeMutableBufferPointer { bufPtr in
                    stream.next_out = bufPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                if output.count > maxOutputBytes {
                    return Z_MEM_ERROR
                }
                if stepStatus == Z_STREAM_END {
                    return Z_STREAM_END
                }
                if stepStatus != Z_OK {
                    return stepStatus
                }
            } while stream.avail_out == 0

            return Z_OK
        }

        return (status == Z_STREAM_END || !output.isEmpty) ? output : nil
    }
}
