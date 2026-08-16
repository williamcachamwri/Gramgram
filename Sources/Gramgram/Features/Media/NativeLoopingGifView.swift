import AppKit
import AVFoundation
import CryptoKit
import ImageIO
import SwiftUI

/// Global LRU pool capping active concurrent `AVQueuePlayer` + `AVPlayerLooper` instances across the entire
/// process to **4** (matching `tdesktop`'s `Media::Clip::Manager`), automatically suspending older visible
/// animations to their static Frame-0 poster so IOSurfaces and Mach ports never accumulate.
@MainActor
public final class MediaPlayerPool {
    public static let shared = MediaPlayerPool()

    public let maxConcurrentPlayers: Int = 4

    fileprivate struct Lease {
        let id: ObjectIdentifier
        weak var host: LoopingAnimationHostNSView?
    }

    private var activeLeases: [Lease] = []

    private init() {}

    public var activePlayerCount: Int {
        pruneDeallocated()
        return activeLeases.count
    }

    fileprivate func acquireLease(for host: LoopingAnimationHostNSView) {
        pruneDeallocated()
        let targetID = ObjectIdentifier(host)
        if let existingIdx = activeLeases.firstIndex(where: { $0.id == targetID }) {
            let entry = activeLeases.remove(at: existingIdx)
            activeLeases.append(entry)
            return
        }

        while activeLeases.count >= maxConcurrentPlayers {
            let oldest = activeLeases.removeFirst()
            oldest.host?.suspendFromPoolEviction()
        }

        activeLeases.append(Lease(id: targetID, host: host))
    }

    fileprivate func releaseLease(for host: LoopingAnimationHostNSView) {
        let targetID = ObjectIdentifier(host)
        activeLeases.removeAll { $0.id == targetID || $0.host == nil }
    }

    public func suspendAll() {
        let current = activeLeases
        activeLeases.removeAll()
        for entry in current {
            entry.host?.suspendFromPoolEviction()
        }
    }

    private func pruneDeallocated() {
        activeLeases.removeAll { $0.host == nil }
    }
}

/// Hardware-accelerated, zero-idle-CPU silent looping animation player for Telegram MP4 animations (`messageAnimation`),
/// `@gif` inline query previews, animated `.gif` / `.webp` files, and video stickers.
///
/// Governed by `MediaPlayerPool.shared` (max 4 simultaneous `AVQueuePlayer`s) and tears down `AVPlayerItem` +
/// `IOSurface` buffers immediately in `.onDisappear` (`player.pause(); player.replaceCurrentItem(with: nil)`).
public struct NativeLoopingGifView: View {
    public let localFileURL: URL?
    public let remoteStreamURL: URL?
    public let minithumbnailData: Data?
    public let fallbackThumbnailURL: URL?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let contentMode: ContentMode
    public let isTransparentSticker: Bool
    public let isPaused: Bool
    public let showsGifBadge: Bool
    public let hasSpoiler: Bool
    public let intrinsicPixelSize: CGSize?
    public let maxBubbleWidth: CGFloat
    public let maxBubbleHeight: CGFloat
    public let cornerRadius: CGFloat
    public let onRequestDownload: (() -> Void)?

    @State private var isVisibleOnScreen = false
    @State private var isHovered = false
    @State private var isSpoilerRevealed = false
    @State private var cachedRemoteGifURL: URL?
    @State private var asyncBackdropImage: NSImage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        localFileURL: URL?,
        remoteStreamURL: URL? = nil,
        minithumbnailData: Data? = nil,
        fallbackThumbnailURL: URL? = nil,
        contentMode: ContentMode = .fill,
        isTransparentSticker: Bool = false,
        isPaused: Bool = false,
        showsGifBadge: Bool = false,
        hasSpoiler: Bool = false,
        intrinsicPixelSize: CGSize? = nil,
        maxBubbleWidth: CGFloat = 320,
        maxBubbleHeight: CGFloat = 280,
        cornerRadius: CGFloat = 0,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.localFileURL = localFileURL
        self.remoteStreamURL = remoteStreamURL
        self.minithumbnailData = minithumbnailData
        self.fallbackThumbnailURL = fallbackThumbnailURL
        self.contentMode = contentMode
        self.isTransparentSticker = isTransparentSticker
        self.isPaused = isPaused
        self.showsGifBadge = showsGifBadge
        self.hasSpoiler = hasSpoiler
        self.intrinsicPixelSize = intrinsicPixelSize
        self.maxBubbleWidth = maxBubbleWidth
        self.maxBubbleHeight = maxBubbleHeight
        self.cornerRadius = cornerRadius
        self.onRequestDownload = onRequestDownload
    }

    private var fittedIntrinsicSize: CGSize? {
        guard let px = intrinsicPixelSize, px.width > 0, px.height > 0 else { return nil }
        let ratio = min(max(px.width / px.height, 0.48), 2.35)
        var width = min(maxBubbleWidth, max(168, px.width))
        var height = width / ratio
        if height > maxBubbleHeight {
            height = maxBubbleHeight
            width = max(144, height * ratio)
        }
        return CGSize(width: round(width), height: round(height))
    }

    private var resolvedLocalFileURL: URL? {
        localFileURL ?? primarySlot?.localURL
    }

    private var resolvedFallbackThumbnailURL: URL? {
        fallbackThumbnailURL ?? secondarySlot?.localURL
    }

    private var effectiveMediaURL: URL? {
        if let url = resolvedLocalFileURL {
            return url
        }
        if let cachedRemoteGifURL {
            return cachedRemoteGifURL
        }
        if let remoteStreamURL, remoteStreamURL.pathExtension.lowercased() != "gif" {
            return remoteStreamURL
        }
        return nil
    }

    private var shouldAnimateNow: Bool {
        guard isVisibleOnScreen, !isPaused else { return false }
        if hasSpoiler && !isSpoilerRevealed {
            return false
        }
        if reduceMotion {
            return isHovered
        }
        return true
    }

    public var body: some View {
        let baseContent = ZStack(alignment: .topLeading) {
            if !isTransparentSticker {
                placeholderBackdrop
            }

            LoopingAnimationRepresentable(
                mediaURL: effectiveMediaURL,
                fallbackThumbnailURL: resolvedFallbackThumbnailURL,
                minithumbnailData: minithumbnailData,
                contentMode: contentMode,
                isTransparentSticker: isTransparentSticker,
                isPlaying: shouldAnimateNow,
                isHovered: isHovered
            )
            .blur(radius: (hasSpoiler && !isSpoilerRevealed) ? 18 : 0)

            if effectiveMediaURL == nil {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if hasSpoiler && !isSpoilerRevealed {
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isSpoilerRevealed = true
                    }
                } label: {
                    Label("Spoiler", systemImage: "eye.slash.fill")
                        .font(GramgramTypography.sectionLabel)
                        .foregroundStyle(.white)
                        .padding(.horizontal, GramgramSpacing.sm)
                        .padding(.vertical, GramgramSpacing.xs)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reveal spoiler animation")
            } else if showsGifBadge || (reduceMotion && !isHovered && !isTransparentSticker) {
                Text("GIF")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, GramgramSpacing.xs)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.black.opacity(0.46)))
                    .padding(GramgramSpacing.xs)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .onAppear {
            isVisibleOnScreen = true
            if resolvedLocalFileURL == nil {
                onRequestDownload?()
            }
        }
        .onDisappear {
            isVisibleOnScreen = false
            if isHovered { isHovered = false }
            asyncBackdropImage = nil
        }
        .task(id: resolvedFallbackThumbnailURL) {
            guard !isTransparentSticker else { return }
            if let thumbURL = resolvedFallbackThumbnailURL {
                guard MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 320) == nil else { return }
                let img = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: 320)
                guard !Task.isCancelled else { return }
                asyncBackdropImage = img
            } else if asyncBackdropImage == nil,
                      MinithumbnailImageDecoder.cachedDataImage(minithumbnailData) == nil
            {
                let mini = await MinithumbnailImageDecoder.decodeDataAsync(minithumbnailData)
                guard !Task.isCancelled else { return }
                asyncBackdropImage = mini
            }
        }
        .task(id: remoteStreamURL) {
            guard resolvedLocalFileURL == nil,
                  let remoteStreamURL,
                  !remoteStreamURL.isFileURL,
                  remoteStreamURL.pathExtension.lowercased() == "gif"
            else {
                return
            }
            let downloaded = await RemoteGifDiskCache.fetchIfNeeded(remoteURL: remoteStreamURL)
            guard !Task.isCancelled, let downloaded else { return }
            cachedRemoteGifURL = downloaded
        }
        .onChange(of: resolvedLocalFileURL) { _, newValue in
            if newValue == nil, isVisibleOnScreen {
                onRequestDownload?()
            }
        }

        if let fitted = fittedIntrinsicSize {
            let clipRadius = cornerRadius > 0 ? cornerRadius : 18
            baseContent
                .frame(width: fitted.width, height: fitted.height)
                .clipShape(RoundedRectangle(cornerRadius: clipRadius, style: .continuous))
                .overlay {
                    if contrast == .increased {
                        RoundedRectangle(cornerRadius: clipRadius, style: .continuous)
                            .strokeBorder(GramgramPalette.primaryLabel.opacity(0.35), lineWidth: 1)
                    }
                }
        } else if cornerRadius > 0 {
            baseContent
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            baseContent
        }
    }

    @ViewBuilder
    private var placeholderBackdrop: some View {
        let thumbURL = resolvedFallbackThumbnailURL
        let warmImage = asyncBackdropImage
            ?? MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 320)
            ?? MinithumbnailImageDecoder.cachedDataImage(minithumbnailData)

        if let warmImage {
            Image(nsImage: warmImage)
                .resizable()
                .aspectRatio(contentMode: contentMode)
                .blur(radius: thumbURL == nil ? 10 : 0)
        } else {
            GramgramPalette.controlBackground
        }
    }
}

// MARK: - Lightweight Disk Cache for Remote `.gif` Inline Previews

private enum RemoteGifDiskCache {
    static func fetchIfNeeded(remoteURL: URL) async -> URL? {
        let digest = SHA256.hash(data: Data(remoteURL.absoluteString.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GramgramRemoteGifCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("\(hex).gif")
        if FileManager.default.fileExists(atPath: target.path) {
            return target
        }
        guard let (data, response) = try? await URLSession.shared.data(from: remoteURL),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty
        else {
            return nil
        }
        try? data.write(to: target, options: .atomic)
        return target
    }
}

// MARK: - AppKit Hardware-Accelerated Layer Host (Bounded by `MediaPlayerPool`)

private struct LoopingAnimationRepresentable: NSViewRepresentable {
    let mediaURL: URL?
    let fallbackThumbnailURL: URL?
    let minithumbnailData: Data?
    let contentMode: ContentMode
    let isTransparentSticker: Bool
    let isPlaying: Bool
    let isHovered: Bool

    func makeNSView(context: Context) -> LoopingAnimationHostNSView {
        let view = LoopingAnimationHostNSView()
        view.configure(
            url: mediaURL,
            fallbackThumbnailURL: fallbackThumbnailURL,
            minithumbnailData: minithumbnailData,
            contentMode: contentMode,
            isTransparentSticker: isTransparentSticker,
            isPlaying: isPlaying,
            isHovered: isHovered
        )
        return view
    }

    func updateNSView(_ nsView: LoopingAnimationHostNSView, context: Context) {
        nsView.configure(
            url: mediaURL,
            fallbackThumbnailURL: fallbackThumbnailURL,
            minithumbnailData: minithumbnailData,
            contentMode: contentMode,
            isTransparentSticker: isTransparentSticker,
            isPlaying: isPlaying,
            isHovered: isHovered
        )
    }

    static func dismantleNSView(_ nsView: LoopingAnimationHostNSView, coordinator: ()) {
        nsView.tearDownAllPlayback()
    }
}

@MainActor
fileprivate final class LoopingAnimationHostNSView: NSView {
    private final class StopToken: @unchecked Sendable {
        var isCancelled = false
    }

    private let imageLayer = CALayer()
    private let playerLayer = AVPlayerLayer()
    private let legacyGifImageView = NSImageView()

    private var queuePlayer: AVQueuePlayer?
    private var playerLooper: AVPlayerLooper?
    private var assetLoadTask: Task<Void, Never>?
    private var activeGifStopToken: StopToken?

    private var currentURL: URL?
    private var currentFallbackURL: URL?
    private var currentMiniData: Data?
    private var currentIsTransparentSticker = false
    private var wantsPlaying: Bool = false
    private var wasHovered: Bool = false
    private var evictedByPool: Bool = false
    private var activeBackend: PlaybackBackend = .none
    private var windowOcclusionObserver: (any NSObjectProtocol)?

    private enum PlaybackBackend {
        case none
        case avVideoCandidate
        case cgImageAnimation
        case nsImageFallback
        case staticFrame
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.clear.cgColor

        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.backgroundColor = NSColor.clear.cgColor
        imageLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(imageLayer)

        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = NSColor.clear.cgColor
        playerLayer.actions = ["bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(playerLayer)

        legacyGifImageView.imageScaling = .scaleProportionallyUpOrDown
        legacyGifImageView.animates = false
        legacyGifImageView.isHidden = true
        legacyGifImageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(legacyGifImageView)
        NSLayoutConstraint.activate([
            legacyGifImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            legacyGifImageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            legacyGifImageView.topAnchor.constraint(equalTo: topAnchor),
            legacyGifImageView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let token = windowOcclusionObserver {
            NotificationCenter.default.removeObserver(token)
            windowOcclusionObserver = nil
        }
        if let window {
            windowOcclusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncPlaybackRunningState()
                }
            }
        } else {
            releaseAVPlayerResources()
            stopGifAnimationOnly()
        }
        syncPlaybackRunningState()
    }

    func configure(
        url: URL?,
        fallbackThumbnailURL: URL?,
        minithumbnailData: Data?,
        contentMode: ContentMode,
        isTransparentSticker: Bool,
        isPlaying: Bool,
        isHovered: Bool
    ) {
        let gravity: CALayerContentsGravity = contentMode == .fill ? .resizeAspectFill : .resizeAspect
        let videoGravity: AVLayerVideoGravity = contentMode == .fill ? .resizeAspectFill : .resizeAspect
        if imageLayer.contentsGravity != gravity {
            imageLayer.contentsGravity = gravity
        }
        if playerLayer.videoGravity != videoGravity {
            playerLayer.videoGravity = videoGravity
        }

        let hoveredRisingEdge = isHovered && !wasHovered
        wasHovered = isHovered
        if hoveredRisingEdge && evictedByPool {
            evictedByPool = false
        }
        if !isPlaying {
            evictedByPool = false
        }
        wantsPlaying = isPlaying

        if currentURL != url || currentFallbackURL != fallbackThumbnailURL {
            currentURL = url
            currentFallbackURL = fallbackThumbnailURL
            currentMiniData = minithumbnailData
            currentIsTransparentSticker = isTransparentSticker
            evictedByPool = false
            loadMediaSource(
                url: url,
                fallbackThumbnailURL: fallbackThumbnailURL,
                minithumbnailData: minithumbnailData,
                isTransparentSticker: isTransparentSticker
            )
        } else {
            syncPlaybackRunningState()
        }
    }

    func suspendFromPoolEviction() {
        evictedByPool = true
        releaseAVPlayerResources()
    }

    private func loadMediaSource(
        url: URL?,
        fallbackThumbnailURL: URL?,
        minithumbnailData: Data?,
        isTransparentSticker: Bool
    ) {
        stopCurrentSourceOnly()

        if let cachedThumb = MinithumbnailImageDecoder.cachedImage(at: fallbackThumbnailURL, maxPixelSize: 320)
            ?? MinithumbnailImageDecoder.cachedDataImage(minithumbnailData)
        {
            imageLayer.isHidden = false
            imageLayer.contents = cachedThumb.cgImage(forProposedRect: nil, context: nil, hints: nil)
        } else if isTransparentSticker {
            imageLayer.contents = nil
        }

        guard let url else {
            activeBackend = .none
            assetLoadTask = Task { [weak self] in
                var fallback = await MinithumbnailImageDecoder.decodeAsync(at: fallbackThumbnailURL, maxPixelSize: 320)
                if fallback == nil {
                    fallback = await MinithumbnailImageDecoder.decodeDataAsync(minithumbnailData)
                }
                guard !Task.isCancelled, let fallback else { return }
                await MainActor.run {
                    guard let self, self.currentURL == nil else { return }
                    self.imageLayer.isHidden = false
                    self.imageLayer.contents = fallback.cgImage(forProposedRect: nil, context: nil, hints: nil)
                }
            }
            return
        }

        if url.isFileURL {
            let ext = url.pathExtension.lowercased()
            let isRasterContainer = (ext == "gif" || ext == "webp" || ext == "png" || ext == "jpg" || ext == "jpeg")
            if isRasterContainer {
                assetLoadTask = Task { [weak self] in
                    let isAnimated = await MinithumbnailImageDecoder.isMultiFrameAnimatedImageAsync(at: url)
                    let firstFrame = await MinithumbnailImageDecoder.decodeAsync(at: url, maxPixelSize: 360)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        guard let self, self.currentURL == url else { return }
                        self.playerLayer.isHidden = true
                        if let firstFrame {
                            self.imageLayer.isHidden = false
                            self.imageLayer.contents = firstFrame.cgImage(forProposedRect: nil, context: nil, hints: nil)
                        }
                        if isAnimated {
                            self.activeBackend = .cgImageAnimation
                            self.syncPlaybackRunningState()
                        } else {
                            self.legacyGifImageView.isHidden = true
                            self.activeBackend = .staticFrame
                        }
                    }
                }
                return
            }
        }

        // Video/MP4/WebM path: decode lightweight poster first, then let `MediaPlayerPool` govern live `AVQueuePlayer`
        assetLoadTask = Task { [weak self] in
            var poster = await MinithumbnailImageDecoder.decodeAsync(at: fallbackThumbnailURL, maxPixelSize: 320)
            if poster == nil {
                poster = await MinithumbnailImageDecoder.decodeDataAsync(minithumbnailData)
            }
            let asset = AVURLAsset(url: url)
            let isPlayable = (try? await asset.load(.isPlayable)) ?? false
            guard !Task.isCancelled else { return }

            if isPlayable {
                await MainActor.run {
                    guard let self, self.currentURL == url else { return }
                    if let poster {
                        self.imageLayer.isHidden = false
                        self.imageLayer.contents = poster.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    }
                    self.activeBackend = .avVideoCandidate
                    self.syncPlaybackRunningState()
                }
                return
            }

            let isAnimatedRaster = url.isFileURL
                ? await MinithumbnailImageDecoder.isMultiFrameAnimatedImageAsync(at: url)
                : false
            let decodedStatic: NSImage? = if let mainDecoded = url.isFileURL
                ? await MinithumbnailImageDecoder.decodeAsync(at: url, maxPixelSize: 360)
                : nil
            {
                mainDecoded
            } else {
                poster
            }
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard let self, self.currentURL == url else { return }
                self.playerLayer.isHidden = true
                if let decodedStatic {
                    self.imageLayer.isHidden = false
                    self.imageLayer.contents = decodedStatic.cgImage(forProposedRect: nil, context: nil, hints: nil)
                }
                if isAnimatedRaster {
                    self.activeBackend = .cgImageAnimation
                    self.syncPlaybackRunningState()
                } else {
                    self.activeBackend = .staticFrame
                }
            }
        }
    }

    private func ensureAVQueueLooperStarted() {
        guard let url = currentURL else { return }
        MediaPlayerPool.shared.acquireLease(for: self)

        if let existing = queuePlayer {
            playerLayer.isHidden = false
            if existing.timeControlStatus != .playing {
                existing.play()
            }
            return
        }

        let asset = AVURLAsset(url: url)
        let templateItem = AVPlayerItem(asset: asset)
        templateItem.preferredForwardBufferDuration = 2.0
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        player.automaticallyWaitsToMinimizeStalling = true

        let looper = AVPlayerLooper(player: player, templateItem: templateItem)
        self.queuePlayer = player
        self.playerLooper = looper
        self.playerLayer.player = player
        self.playerLayer.isHidden = false
        self.legacyGifImageView.isHidden = true
        player.play()
    }

    private func releaseAVPlayerResources() {
        MediaPlayerPool.shared.releaseLease(for: self)
        playerLooper?.disableLooping()
        playerLooper = nil

        if let player = queuePlayer {
            player.pause()
            player.replaceCurrentItem(with: nil)
            player.removeAllItems()
        }
        queuePlayer = nil
        playerLayer.player = nil
        playerLayer.isHidden = true
    }

    private func stopGifAnimationOnly() {
        activeGifStopToken?.isCancelled = true
        activeGifStopToken = nil
        legacyGifImageView.animates = false
    }

    private func startCGImageAnimationIfNeeded() {
        guard activeGifStopToken == nil, let url = currentURL, url.isFileURL else { return }
        let token = StopToken()
        activeGifStopToken = token

        let status = CGAnimateImageAtURLWithBlock(url as CFURL, nil) { [weak self] _, cgImage, stopPointer in
            if token.isCancelled {
                stopPointer.pointee = true
                return
            }
            MainActor.assumeIsolated {
                guard let self, !token.isCancelled else {
                    stopPointer.pointee = true
                    return
                }
                self.imageLayer.contents = cgImage
            }
        }

        if status != 0 {
            token.isCancelled = true
            activeGifStopToken = nil
            if let image = NSImage(contentsOf: url) {
                activeBackend = .nsImageFallback
                imageLayer.isHidden = true
                legacyGifImageView.image = image
                legacyGifImageView.isHidden = false
                legacyGifImageView.animates = wantsPlaying
            }
        }
    }

    private func syncPlaybackRunningState() {
        let isWindowVisible = window.map { $0.occlusionState.contains(.visible) } ?? false
        let effectivePlay = wantsPlaying && window != nil && isWindowVisible && !evictedByPool

        switch activeBackend {
        case .avVideoCandidate:
            if effectivePlay {
                ensureAVQueueLooperStarted()
            } else {
                releaseAVPlayerResources()
            }
        case .cgImageAnimation:
            if effectivePlay {
                startCGImageAnimationIfNeeded()
            } else {
                stopGifAnimationOnly()
            }
        case .nsImageFallback:
            legacyGifImageView.animates = effectivePlay
            if !effectivePlay {
                legacyGifImageView.image = nil
                legacyGifImageView.isHidden = true
            }
        case .staticFrame, .none:
            releaseAVPlayerResources()
        }
    }

    private func stopCurrentSourceOnly() {
        assetLoadTask?.cancel()
        assetLoadTask = nil

        stopGifAnimationOnly()
        legacyGifImageView.image = nil
        legacyGifImageView.isHidden = true

        releaseAVPlayerResources()
        activeBackend = .none
    }

    func tearDownAllPlayback() {
        if let token = windowOcclusionObserver {
            NotificationCenter.default.removeObserver(token)
            windowOcclusionObserver = nil
        }
        stopCurrentSourceOnly()
        imageLayer.contents = nil
    }
}
