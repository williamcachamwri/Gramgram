import AppKit
import CoreGraphics
import Foundation
@preconcurrency import Lottie
import QuartzCore
import SwiftUI

/// Pre-rasterized RGBA sprite ring (`56×56px` @2x Retina) shared across every visible instance of a Custom
/// Telegram Premium Emoji (`tdesktop` `Data::CustomEmojiManager` + `Ui::CustomEmoji::Internal`).
public struct CustomEmojiSpriteRing: Sendable {
    public let frames: [CGImage]
    public let frameDuration: Double

    public init(frames: [CGImage], frameDuration: Double) {
        self.frames = frames
        self.frameDuration = max(0.025, min(frameDuration, 0.12))
    }
}

/// Global `@MainActor` 30fps synchronized sprite driver for Telegram Premium Custom Emojis (`.tgs` & `.webm`).
@MainActor
public final class CustomEmojiSharedAnimator {
    public static let shared = CustomEmojiSharedAnimator()

    public let maxCachedRings: Int = 240

    private final class WeakHostBox {
        weak var host: CustomEmojiSpriteHostNSView?
        init(_ host: CustomEmojiSpriteHostNSView) {
            self.host = host
        }
    }

    private struct PendingDecodeJob {
        let key: String
        let fileURL: URL
        let format: StickerFormatKind
        let pixelBucket: Int
    }

    private var ringsByKey: [String: CustomEmojiSpriteRing] = [:]
    private var lruKeys: [String] = []
    private var inFlightKeys: Set<String> = []
    private var activeDecodeCount: Int = 0
    private let maxConcurrentDecodes: Int = 2
    private var pendingDecodeJobs: [PendingDecodeJob] = []
    private var subscribersByKey: [String: [WeakHostBox]] = [:]
    private var tickTimer: Timer?
    private var isAppActive: Bool = true

    private init() {
        LottieRuntimeGuard.install()
        let nc = NotificationCenter.default
        nc.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isAppActive = true
                self?.updateTimerState()
            }
        }
        nc.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isAppActive = false
                self?.updateTimerState()
            }
        }
    }

    public static func cacheKey(fileURL: URL, format: StickerFormatKind, pixelBucket: Int = 56) -> String {
        "\(format.rawValue):\(pixelBucket):\(fileURL.path)"
    }

    public func cachedRing(forKey key: String) -> CustomEmojiSpriteRing? {
        guard let ring = ringsByKey[key] else { return nil }
        if let idx = lruKeys.firstIndex(of: key) {
            lruKeys.remove(at: idx)
            lruKeys.append(key)
        }
        return ring
    }

    fileprivate func subscribe(_ host: CustomEmojiSpriteHostNSView, key: String, fileURL: URL, format: StickerFormatKind, pixelBucket: Int) {
        var list = subscribersByKey[key] ?? []
        list.removeAll { $0.host == nil || $0.host === host }
        list.append(WeakHostBox(host))
        subscribersByKey[key] = list

        if let ring = cachedRing(forKey: key), !ring.frames.isEmpty {
            let idx = currentFrameIndex(for: ring)
            host.applySpriteFrame(ring.frames[idx])
        } else {
            ensureDecoded(key: key, fileURL: fileURL, format: format, pixelBucket: pixelBucket)
        }
        updateTimerState()
    }

    fileprivate func unsubscribe(_ host: CustomEmojiSpriteHostNSView, key: String) {
        guard var list = subscribersByKey[key] else { return }
        list.removeAll { $0.host == nil || $0.host === host }
        if list.isEmpty {
            subscribersByKey.removeValue(forKey: key)
        } else {
            subscribersByKey[key] = list
        }
        updateTimerState()
    }

    fileprivate func subscriberPauseChanged() {
        updateTimerState()
    }

    private func currentFrameIndex(for ring: CustomEmojiSpriteRing) -> Int {
        guard ring.frames.count > 1 else { return 0 }
        let t = CACurrentMediaTime()
        return Int(t / ring.frameDuration) % ring.frames.count
    }

    private func storeRing(_ ring: CustomEmojiSpriteRing, forKey key: String) {
        if ringsByKey[key] != nil {
            ringsByKey[key] = ring
            if let idx = lruKeys.firstIndex(of: key) {
                lruKeys.remove(at: idx)
            }
            lruKeys.append(key)
            return
        }
        while lruKeys.count >= maxCachedRings {
            let evicted = lruKeys.removeFirst()
            ringsByKey.removeValue(forKey: evicted)
        }
        ringsByKey[key] = ring
        lruKeys.append(key)
    }

    private func ensureDecoded(key: String, fileURL: URL, format: StickerFormatKind, pixelBucket: Int) {
        guard ringsByKey[key] == nil, !inFlightKeys.contains(key) else { return }
        inFlightKeys.insert(key)
        pendingDecodeJobs.append(
            PendingDecodeJob(key: key, fileURL: fileURL, format: format, pixelBucket: pixelBucket)
        )
        pumpDecodeQueueIfNeeded()
    }

    private func pumpDecodeQueueIfNeeded() {
        while activeDecodeCount < maxConcurrentDecodes, !pendingDecodeJobs.isEmpty {
            let job = pendingDecodeJobs.removeFirst()
            // Skip if no subscriber still cares about this custom emoji in a fast-moving large chat
            let stillWanted = subscribersByKey[job.key]?.contains(where: { $0.host?.window != nil }) ?? false
            if !stillWanted {
                inFlightKeys.remove(job.key)
                continue
            }
            activeDecodeCount += 1

            Task(priority: .utility) { [weak self] in
                let decoded: CustomEmojiSpriteRing? = switch job.format {
                case .webm:
                    await Self.decodeWebmRingOffMain(url: job.fileURL, pixelSize: job.pixelBucket)
                case .tgs:
                    await Self.bakeTgsRingOffMain(url: job.fileURL, pixelSize: job.pixelBucket)
                case .webp:
                    await Self.decodeStaticWebpRingOffMain(url: job.fileURL, pixelSize: job.pixelBucket)
                }

                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.activeDecodeCount = max(0, self.activeDecodeCount - 1)
                    self.inFlightKeys.remove(job.key)
                    if let decoded, !decoded.frames.isEmpty {
                        self.storeRing(decoded, forKey: job.key)
                        if let list = self.subscribersByKey[job.key] {
                            let frame = decoded.frames[self.currentFrameIndex(for: decoded)]
                            CATransaction.begin()
                            CATransaction.setDisableActions(true)
                            for box in list {
                                box.host?.applySpriteFrame(frame)
                            }
                            CATransaction.commit()
                        }
                        self.updateTimerState()
                    }
                    self.pumpDecodeQueueIfNeeded()
                }
            }
        }
    }

    private func hasAnyActivePlayingSubscriber() -> Bool {
        guard isAppActive else { return false }
        for (key, boxes) in subscribersByKey {
            guard let ring = ringsByKey[key], ring.frames.count > 1 else { continue }
            for box in boxes {
                if let host = box.host, host.window != nil, !host.isPaused {
                    return true
                }
            }
        }
        return false
    }

    private func updateTimerState() {
        if hasAnyActivePlayingSubscriber() {
            guard tickTimer == nil else { return }
            let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.stepAllSubscribers()
                }
            }
            timer.tolerance = 0.004
            RunLoop.main.add(timer, forMode: .common)
            tickTimer = timer
        } else {
            tickTimer?.invalidate()
            tickTimer = nil
        }
    }

    private func stepAllSubscribers() {
        let now = CACurrentMediaTime()
        var anyAlive = false
        var deadKeys: [String] = []

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for (key, var boxes) in subscribersByKey {
            boxes.removeAll { $0.host == nil }
            if boxes.isEmpty {
                deadKeys.append(key)
                continue
            }
            subscribersByKey[key] = boxes

            guard let ring = ringsByKey[key], ring.frames.count > 1 else { continue }
            let idx = Int(now / ring.frameDuration) % ring.frames.count
            let cgFrame = ring.frames[idx]

            for box in boxes {
                guard let host = box.host, host.window != nil, !host.isPaused else { continue }
                anyAlive = true
                host.applySpriteFrame(cgFrame)
            }
        }

        CATransaction.commit()

        for dead in deadKeys {
            subscribersByKey.removeValue(forKey: dead)
        }
        if !anyAlive {
            tickTimer?.invalidate()
            tickTimer = nil
        }
    }

    // MARK: - Off-MainActor Sprite Decoders (`.webm`, `.tgs`, `.webp`)

    @concurrent
    private static func decodeWebmRingOffMain(url: URL, pixelSize: Int) async -> CustomEmojiSpriteRing? {
        guard let res = await WebmStickerDecoder.decodeSpriteFramesInMemoryAsync(
            webmURL: url,
            maxDimension: pixelSize,
            maxFrames: 36
        ), !res.frames.isEmpty else {
            return nil
        }
        return CustomEmojiSpriteRing(frames: res.frames, frameDuration: res.frameDelay)
    }

    @concurrent
    private static func decodeStaticWebpRingOffMain(url: URL, pixelSize: Int) async -> CustomEmojiSpriteRing? {
        guard let nsImg = await MinithumbnailImageDecoder.decodeAsync(at: url, maxPixelSize: pixelSize),
              let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            return nil
        }
        return CustomEmojiSpriteRing(frames: [cg], frameDuration: 1.0)
    }

    @concurrent
    private static func bakeTgsRingOffMain(url: URL, pixelSize: Int) async -> CustomEmojiSpriteRing? {
        // Phase 1 (`@concurrent` off `@MainActor`): heavy `zlib` gunzip + JSON `LottieAnimation` value-type parsing (95% of.
        guard let animation = await TgsGzipDecoder.decodeLottieAnimationAsync(at: url),
              !Task.isCancelled
        else {
            return nil
        }

        // Phase 2 (`@MainActor` micro-sliced): rasterize `CALayer` (`LottieAnimationLayer`)
        return await bakeTgsAnimationRingChunkedOnMain(animation: animation, pixelSize: pixelSize)
    }

    @MainActor
    private static func bakeTgsAnimationRingChunkedOnMain(
        animation: LottieAnimation,
        pixelSize: Int
    ) async -> CustomEmojiSpriteRing? {
        let animBounds = animation.bounds
        guard animBounds.width > 0, animBounds.height > 0 else { return nil }

        let totalRawFrames = max(1.0, animation.endFrame - animation.startFrame)
        let rawFps = max(15.0, min(animation.framerate, 60.0))
        let durationSec = max(0.15, totalRawFrames / rawFps)
        let targetFps = min(24.0, rawFps)
        let sampleCount = max(1, min(24, Int((durationSec * targetFps).rounded())))
        let frameDelay = durationSec / Double(sampleCount)

        let silentLogger = makeGramgramSilentLottieLogger()
        let renderLayer = LottieAnimationLayer(
            animation: animation,
            configuration: LottieConfiguration(renderingEngine: .mainThread),
            logger: silentLogger
        )
        // Anchor at the top-left with a zero origin so `render(in:)` draws the animation exactly at (0, 0).
        renderLayer.anchorPoint = .zero
        renderLayer.bounds = CGRect(origin: .zero, size: animBounds.size)
        renderLayer.position = .zero
        renderLayer.masksToBounds = false
        // Lottie positions its inner layers in `layoutSublayers`; without an explicit pass they stay
        // centered on (0, 0) and only one quadrant of the artwork gets rendered.
        renderLayer.setNeedsLayout()
        renderLayer.layoutIfNeeded()
        // Seen on recent systems: the root layer keeps position (0, 0), so only the bottom-right quadrant
        // lands in the bitmap. Pin it to the center of the animation.
        for sub in renderLayer.sublayers ?? [] {
            sub.bounds = CGRect(origin: .zero, size: animBounds.size)
            sub.position = CGPoint(x: animBounds.midX, y: animBounds.midY)
        }

        let dim = max(32, min(pixelSize, 72))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let bytesPerRow = dim * 4

        guard let ctx = CGContext(
            data: nil,
            width: dim,
            height: dim,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        let scale = min(CGFloat(dim) / animBounds.width, CGFloat(dim) / animBounds.height)
        let drawW = animBounds.width * scale
        let drawH = animBounds.height * scale
        let offsetX = (CGFloat(dim) - drawW) * 0.5
        let offsetY = (CGFloat(dim) - drawH) * 0.5

        var baked: [CGImage] = []
        baked.reserveCapacity(sampleCount)

        let chunkSize = 8
        var frameIdx = 0
        while frameIdx < sampleCount {
            if Task.isCancelled { return nil }
            let sliceEnd = min(frameIdx + chunkSize, sampleCount)
            autoreleasepool {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for i in frameIdx..<sliceEnd {
                    let progress = sampleCount > 1 ? Double(i) / Double(sampleCount) : 0.0
                    let frameNum = animation.startFrame + AnimationFrameTime(progress * totalRawFrames)
                    renderLayer.currentFrame = frameNum
                    renderLayer.layoutIfNeeded()
                    renderLayer.displayIfNeeded()

                    ctx.clear(CGRect(x: 0, y: 0, width: dim, height: dim))
                    ctx.saveGState()
                    ctx.translateBy(x: offsetX, y: CGFloat(dim) - offsetY)
                    ctx.scaleBy(x: scale, y: -scale)
                    renderLayer.render(in: ctx)
                    ctx.restoreGState()

                    if let cg = ctx.makeImage() {
                        baked.append(cg)
                    }
                }
                CATransaction.commit()
            }
            frameIdx = sliceEnd
            if frameIdx < sampleCount {
                await Task.yield()
            }
        }

        guard !baked.isEmpty else { return nil }
        return CustomEmojiSpriteRing(frames: baked, frameDuration: frameDelay)
    }
}

/// Zero-overhead `NSView` whose `CALayer.contents` is updated directly on GPU pointer swap by without
/// `CustomEmojiSharedAnimator` invalidating SwiftUI `View.body`.
public final class CustomEmojiSpriteHostNSView: NSView {
    private var subscribedKey: String?
    fileprivate var isPaused: Bool = false
    private var currentAssignedImage: CGImage?
    private var fallbackImage: CGImage?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // Frames go to a dedicated sublayer that is re-fitted to the view's bounds on every layout pass,
        // so the sprite can never sit offset from (or spill out of) the emoji's frame.
        layer?.masksToBounds = true
        spriteLayer.contentsGravity = .resizeAspect
        spriteLayer.magnificationFilter = .trilinear
        spriteLayer.minificationFilter = .trilinear
        spriteLayer.anchorPoint = .zero
        spriteLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(spriteLayer)
    }

    private let spriteLayer = CALayer()

    public override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        spriteLayer.bounds = CGRect(origin: .zero, size: bounds.size)
        spriteLayer.position = .zero
        spriteLayer.contentsScale = window?.backingScaleFactor ?? 2
        CATransaction.commit()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    public func configure(
        fileURL: URL?,
        format: StickerFormatKind,
        pixelBucket: Int,
        fallbackCGImage: CGImage?,
        isPaused: Bool
    ) {
        self.fallbackImage = fallbackCGImage
        let pauseChanged = (self.isPaused != isPaused)
        self.isPaused = isPaused

        guard let fileURL else {
            detachSubscription()
            if let fallbackCGImage {
                applySpriteFrame(fallbackCGImage)
            }
            return
        }

        let nextKey = CustomEmojiSharedAnimator.cacheKey(
            fileURL: fileURL,
            format: format,
            pixelBucket: pixelBucket
        )

        if subscribedKey != nextKey {
            detachSubscription()
            if let fallbackCGImage, currentAssignedImage == nil {
                applySpriteFrame(fallbackCGImage)
            }
            subscribedKey = nextKey
            if window != nil {
                CustomEmojiSharedAnimator.shared.subscribe(
                    self,
                    key: nextKey,
                    fileURL: fileURL,
                    format: format,
                    pixelBucket: pixelBucket
                )
            }
        } else if pauseChanged {
            CustomEmojiSharedAnimator.shared.subscriberPauseChanged()
        }
    }

    fileprivate func applySpriteFrame(_ cgImage: CGImage) {
        guard currentAssignedImage !== cgImage else { return }
        currentAssignedImage = cgImage
        spriteLayer.contents = cgImage
    }

    private func detachSubscription() {
        if let oldKey = subscribedKey {
            subscribedKey = nil
            CustomEmojiSharedAnimator.shared.unsubscribe(self, key: oldKey)
        }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            if let key = subscribedKey {
                CustomEmojiSharedAnimator.shared.unsubscribe(self, key: key)
            }
        } else if let key = subscribedKey {
            // Re-subscribe when moved back into a live window
            let parts = key.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            if parts.count == 3,
               let fmt = StickerFormatKind(rawValue: String(parts[0])),
               let px = Int(parts[1])
            {
                let path = String(parts[2])
                CustomEmojiSharedAnimator.shared.subscribe(
                    self,
                    key: key,
                    fileURL: URL(fileURLWithPath: path),
                    format: fmt,
                    pixelBucket: px
                )
            }
        }
    }

    deinit {
        if let key = subscribedKey, Thread.isMainThread {
            MainActor.assumeIsolated {
                CustomEmojiSharedAnimator.shared.unsubscribe(self, key: key)
            }
        }
    }
}

/// SwiftUI wrapper around `CustomEmojiSpriteHostNSView`.
public struct CustomEmojiSpriteRepresentable: NSViewRepresentable {
    public let fileURL: URL?
    public let format: StickerFormatKind
    public let pixelBucket: Int
    public let fallbackCGImage: CGImage?
    public let isPaused: Bool

    public init(
        fileURL: URL?,
        format: StickerFormatKind,
        pixelBucket: Int = 56,
        fallbackCGImage: CGImage? = nil,
        isPaused: Bool = false
    ) {
        self.fileURL = fileURL
        self.format = format
        self.pixelBucket = pixelBucket
        self.fallbackCGImage = fallbackCGImage
        self.isPaused = isPaused
    }

    /// Takes exactly the proposed size so the emoji fills its frame instead of the view's fitting size.
    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: CustomEmojiSpriteHostNSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 16, height: proposal.height ?? 16)
    }

    public func makeNSView(context: Context) -> CustomEmojiSpriteHostNSView {
        let v = CustomEmojiSpriteHostNSView()
        v.configure(
            fileURL: fileURL,
            format: format,
            pixelBucket: pixelBucket,
            fallbackCGImage: fallbackCGImage,
            isPaused: isPaused
        )
        return v
    }

    public func updateNSView(_ nsView: CustomEmojiSpriteHostNSView, context: Context) {
        nsView.configure(
            fileURL: fileURL,
            format: format,
            pixelBucket: pixelBucket,
            fallbackCGImage: fallbackCGImage,
            isPaused: isPaused
        )
    }

    public static func dismantleNSView(_ nsView: CustomEmojiSpriteHostNSView, coordinator: ()) {
        nsView.configure(
            fileURL: nil,
            format: .webp,
            pixelBucket: 56,
            fallbackCGImage: nil,
            isPaused: true
        )
    }
}
