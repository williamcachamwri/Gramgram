import AppKit
import AVKit
import SwiftUI

/// Native Telegram `messageVideo` attachment view with Apple Messages `18pt` continuous proportions (`maxWidth: 320`),
/// off-`@MainActor` poster decoding, determinate download ring, inline `AVPlayerView` playback (PiP + speeds), and Lightbox expansion.
public struct VideoAttachmentView: View {
    public let itemID: String
    public let fileID: Int32?
    public let localVideoURL: URL?
    public let thumbnailURL: URL?
    public let minithumbnailData: Data?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let durationSeconds: Int
    public let fileSizeBytes: Int64?
    public let downloadProgress: Double?
    public let supportsStreaming: Bool
    public let hasSpoiler: Bool
    public let caption: String
    public let senderName: String?
    public let timestamp: Date?
    public let maxBubbleWidth: CGFloat
    public let maxBubbleHeight: CGFloat
    public var fillsMaxBubbleWidth: Bool = false
    public var cornerRadii: MediaBubbleCornerRadii = MediaBubbleCornerRadii(uniform: 18)
    public let onRequestDownload: (() -> Void)?
    public var onRequestThumbnailDownload: (() -> Void)? = nil
    public var onOpenInLightbox: (() -> Void)? = nil

    @State private var isPlayingInline = false
    @State private var pendingPlayAfterDownload = false
    @State private var isSpoilerRevealed = false
    @State private var isHovered = false
    @State private var decodedPosterImage: NSImage?
    @State private var blurredBackdropPoster: NSImage?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        itemID: String = UUID().uuidString,
        fileID: Int32? = nil,
        localVideoURL: URL?,
        thumbnailURL: URL? = nil,
        minithumbnailData: Data? = nil,
        pixelWidth: Int = 1280,
        pixelHeight: Int = 720,
        durationSeconds: Int = 0,
        fileSizeBytes: Int64? = nil,
        downloadProgress: Double? = nil,
        supportsStreaming: Bool = true,
        hasSpoiler: Bool = false,
        caption: String = "",
        senderName: String? = nil,
        timestamp: Date? = nil,
        maxBubbleWidth: CGFloat = 348,
        maxBubbleHeight: CGFloat = 460,
        fillsMaxBubbleWidth: Bool = false,
        cornerRadius: CGFloat = 18,
        topCorners: CGFloat? = nil,
        bottomCorners: CGFloat? = nil,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.itemID = itemID
        self.fileID = fileID
        self.localVideoURL = localVideoURL
        self.thumbnailURL = thumbnailURL
        self.minithumbnailData = minithumbnailData
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.durationSeconds = max(0, durationSeconds)
        self.fileSizeBytes = fileSizeBytes
        self.downloadProgress = downloadProgress
        self.supportsStreaming = supportsStreaming
        self.hasSpoiler = hasSpoiler
        self.caption = caption
        self.senderName = senderName
        self.timestamp = timestamp
        self.maxBubbleWidth = maxBubbleWidth
        self.maxBubbleHeight = maxBubbleHeight
        self.fillsMaxBubbleWidth = fillsMaxBubbleWidth
        self.cornerRadii = MediaBubbleCornerRadii(
            top: topCorners ?? cornerRadius,
            bottom: bottomCorners ?? cornerRadius
        )
        self.onRequestDownload = onRequestDownload
    }

    public func mediaCornerRadii(
        topLeading: CGFloat,
        topTrailing: CGFloat,
        bottomLeading: CGFloat,
        bottomTrailing: CGFloat
    ) -> VideoAttachmentView {
        var copy = self
        copy.cornerRadii = MediaBubbleCornerRadii(
            topLeading: topLeading,
            topTrailing: topTrailing,
            bottomLeading: bottomLeading,
            bottomTrailing: bottomTrailing
        )
        return copy
    }

    public func mediaCornerRadii(top: CGFloat, bottom: CGFloat) -> VideoAttachmentView {
        mediaCornerRadii(topLeading: top, topTrailing: top, bottomLeading: bottom, bottomTrailing: bottom)
    }

    public var fittedSize: CGSize {
        ProgressivePhotoMediaView.fittedBubbleSize(
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            minWidth: min(168, maxBubbleWidth),
            maxWidth: maxBubbleWidth,
            maxHeight: maxBubbleHeight,
            fillsMaxWidth: fillsMaxBubbleWidth
        )
    }

    private var resolvedVideoURL: URL? {
        localVideoURL ?? primarySlot?.localURL
    }

    private var resolvedThumbURL: URL? {
        thumbnailURL ?? secondarySlot?.localURL
    }

    private var resolvedProgress: Double? {
        if let downloadProgress { return downloadProgress }
        if primarySlot?.state.isDownloadingActive == true {
            return primarySlot?.state.progress
        }
        return nil
    }

    private var isLocalFileReady: Bool {
        resolvedVideoURL != nil
    }

    private var canPlayImmediately: Bool {
        isLocalFileReady || (supportsStreaming && (fileID ?? 0) > 0)
    }

    public var body: some View {
        let size = fittedSize
        let isSpoilerMasked = hasSpoiler && !isSpoilerRevealed

        ZStack {
            if isPlayingInline, canPlayImmediately, !isSpoilerMasked {
                InlineMacAVPlayerRepresentable(
                    localURL: resolvedVideoURL,
                    streamFileID: fileID,
                    expectedBytes: fileSizeBytes ?? primarySlot?.state.expectedSize ?? 0
                )
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .topTrailing) {
                        Button("Open in Media Viewer", systemImage: "arrow.up.left.and.arrow.down.right") {
                            isPlayingInline = false
                            openInLightbox()
                        }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .buttonStyle(.plain)
                        .background(Circle().fill(.black.opacity(0.5)))
                        .padding(GramgramSpacing.xs)
                    }
            } else {
                posterSurface(size: size, isSpoilerMasked: isSpoilerMasked)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(cornerRadii.shape)
        .overlay {
            if contrast == .increased {
                cornerRadii.shape
                    .strokeBorder(GramgramPalette.primaryLabel.opacity(0.38), lineWidth: 1)
            }
        }
        .onHover { hovering in
            if isHovered != hovering { isHovered = hovering }
        }
        .onDisappear {
            isPlayingInline = false
            if isHovered { isHovered = false }
        }
        .task(id: resolvedThumbURL) {
            if let thumbURL = resolvedThumbURL {
                if let warm = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 560) {
                    decodedPosterImage = warm
                } else if let img = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: 560), !Task.isCancelled {
                    decodedPosterImage = img
                }
                if let warmBlur = MinithumbnailImageDecoder.cachedBlurredImage(at: thumbURL, radius: 19) {
                    blurredBackdropPoster = warmBlur
                } else if let blurImg = await MinithumbnailImageDecoder.decodeBlurredAsync(at: thumbURL, radius: 19), !Task.isCancelled {
                    blurredBackdropPoster = blurImg
                }
            } else {
                // Automatically download crisp HD video thumbnail immediately on appear (matching `tdesktop`)
                onRequestThumbnailDownload?()
                if decodedPosterImage == nil {
                    if let warmMini = MinithumbnailImageDecoder.cachedBlurredDataImage(minithumbnailData, radius: 12, cacheKey: "vidmini-\(itemID)") {
                        decodedPosterImage = warmMini
                        blurredBackdropPoster = warmMini
                    } else if let mini = await MinithumbnailImageDecoder.decodeBlurredDataAsync(minithumbnailData, radius: 12, cacheKey: "vidmini-\(itemID)"), !Task.isCancelled {
                        decodedPosterImage = mini
                        blurredBackdropPoster = mini
                    }
                }
            }
        }
        .onChange(of: resolvedVideoURL) { _, newURL in
            if pendingPlayAfterDownload, let newURL, FileManager.default.fileExists(atPath: newURL.path) {
                pendingPlayAfterDownload = false
                isPlayingInline = true
            }
        }
        .contextMenu {
            Button("Open in Media Viewer", systemImage: "play.rectangle") {
                isPlayingInline = false
                openInLightbox()
            }
            if let url = resolvedVideoURL, isLocalFileReady {
                Button("Quick Look", systemImage: "eye") {
                    MediaQuickLookCoordinator.shared.presentQuickLook(for: [url])
                }
                Button("Save to Downloads", systemImage: "arrow.down.circle") {
                    let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                        ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
                    try? FileManager.default.copyItem(at: url, to: downloads.appendingPathComponent(url.lastPathComponent))
                }
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            } else {
                Button("Download Video", systemImage: "arrow.down.circle") {
                    onRequestDownload?()
                }
            }
        }
    }

    private func posterSurface(size: CGSize, isSpoilerMasked: Bool) -> some View {
        let thumbURL = resolvedThumbURL
        let warmPoster = decodedPosterImage
            ?? MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 560)
            ?? MinithumbnailImageDecoder.cachedBlurredDataImage(minithumbnailData, radius: 12, cacheKey: "vidmini-\(itemID)")
        let warmBlur = blurredBackdropPoster
            ?? MinithumbnailImageDecoder.cachedBlurredImage(at: thumbURL, radius: 19)
            ?? MinithumbnailImageDecoder.cachedBlurredDataImage(minithumbnailData, radius: 12, cacheKey: "vidmini-\(itemID)")

        return ZStack {
            if let warmPoster {
                let naturalRatio = CGFloat(max(1, pixelWidth)) / CGFloat(max(1, pixelHeight))
                let frameRatio = size.width / max(1, size.height)
                if abs(naturalRatio - frameRatio) > 0.08, let warmBlur {
                    Image(nsImage: warmBlur)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(1.06)
                        .overlay(Color.black.opacity(0.22))
                        .clipped()
                }
                Image(nsImage: isSpoilerMasked ? (warmBlur ?? warmPoster) : warmPoster)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width, height: size.height)
            } else {
                Rectangle()
                    .fill(GramgramPalette.controlBackground)
                    .frame(width: size.width, height: size.height)
            }

            VStack {
                HStack {
                    Text(metadataBadgeString)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, GramgramSpacing.xs)
                        .padding(.vertical, GramgramSpacing.xxs)
                        .background(Capsule().fill(.black.opacity(0.48)))

                    Spacer()

                    if isHovered && canPlayImmediately {
                        Button("Expand Video", systemImage: "arrow.up.left.and.arrow.down.right") {
                            openInLightbox()
                        }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .buttonStyle(.plain)
                        .background(Circle().fill(.black.opacity(0.48)))
                    }
                }
                .padding(GramgramSpacing.sm)
                Spacer()
            }

            Button {
                if isSpoilerMasked {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isSpoilerRevealed = true
                    }
                } else if canPlayImmediately {
                    isPlayingInline = true
                } else {
                    pendingPlayAfterDownload = true
                    onRequestDownload?()
                }
            } label: {
                ZStack {
                    if !canPlayImmediately && (resolvedProgress != nil || pendingPlayAfterDownload) {
                        let progress = min(max(resolvedProgress ?? 0.14, 0.08), 0.98)
                        Circle()
                            .stroke(.white.opacity(0.30), lineWidth: 2.5)
                            .frame(width: 40, height: 40)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 40, height: 40)
                    } else {
                        Image(systemName: isSpoilerMasked ? "eye.slash.fill" : (canPlayImmediately ? "play.fill" : "arrow.down"))
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(x: (!isSpoilerMasked && canPlayImmediately) ? 1.5 : 0)
                    }
                }
                .frame(width: 48, height: 48)
                .modifier(VideoPlayClearGlassModifier(reduceTransparency: reduceTransparency))
            }
            .buttonStyle(TactilePressButtonStyle())
            .accessibilityLabel(canPlayImmediately ? "Play video" : "Download and play video")
        }
    }

    private var metadataBadgeString: String {
        let mins = durationSeconds / 60
        let secs = durationSeconds % 60
        let timePart = String(format: "%d:%02d", mins, secs)
        if let bytes = fileSizeBytes, bytes > 0 {
            let formattedBytes = MediaCompactByteFormatter.string(fromByteCount: bytes)
            return "\(timePart) · \(formattedBytes)"
        }
        return timePart
    }

    private func openInLightbox() {
        if let onOpenInLightbox {
            onOpenInLightbox()
            return
        }
        let item = MediaLightboxItem(
            id: itemID,
            fileID: fileID,
            kind: .video,
            localFileURL: resolvedVideoURL,
            minithumbnailData: minithumbnailData,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            caption: caption,
            senderName: senderName,
            timestamp: timestamp
        )
        MediaLightboxController.shared.present(
            items: [item],
            initialID: item.id,
            slots: primarySlot.map { [$0] } ?? []
        )
    }
}

private struct VideoPlayClearGlassModifier: ViewModifier {
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color.black.opacity(0.75), in: Circle())
        } else {
            #if arch(x86_64)
            content.glassEffect(.regular, in: Circle())
            #else
            content.glassEffect(.regular.interactive(), in: Circle())
            #endif
        }
    }
}

private struct InlineMacAVPlayerRepresentable: NSViewRepresentable {
    let localURL: URL?
    let streamFileID: Int32?
    let expectedBytes: Int64

    final class Coordinator {
        var activeKey: String = ""
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.allowsPictureInPicturePlayback = true
        view.speeds = AVPlaybackSpeed.systemDefaultSpeeds
        bindPlayerIfNeeded(on: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        bindPlayerIfNeeded(on: nsView, coordinator: context.coordinator)
    }

    private func bindPlayerIfNeeded(on view: AVPlayerView, coordinator: Coordinator) {
        let key: String
        if let localURL {
            key = "local:\(localURL.path)"
        } else if let fid = streamFileID, fid > 0 {
            key = "stream:\(fid)"
        } else {
            return
        }
        // Keep active stream playing smoothly instead of restarting from 0:00 if TDLib finishes downloading mid-stream!
        if coordinator.activeKey.hasPrefix("stream:"), view.player?.rate ?? 0 > 0 {
            return
        }
        guard coordinator.activeKey != key else { return }
        coordinator.activeKey = key

        view.player?.pause()
        view.player?.replaceCurrentItem(with: nil)

        if let localURL {
            let player = AVPlayer(url: localURL)
            view.player = player
            player.play()
        } else if let fid = streamFileID, fid > 0,
                  let item = TDLibMediaStreamLoader.shared.makeStreamingPlayerItem(
                      fileId: fid,
                      expectedSize: expectedBytes,
                      mimeType: "video/mp4",
                      fileName: "video.mp4"
                  )
        {
            let player = AVPlayer(playerItem: item)
            player.automaticallyWaitsToMinimizeStalling = true
            view.player = player
            player.play()
        }
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        nsView.player?.pause()
        nsView.player?.replaceCurrentItem(with: nil)
        nsView.player = nil
    }
}
