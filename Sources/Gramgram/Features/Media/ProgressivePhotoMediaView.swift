import AppKit
import SwiftUI

/// Renders a Telegram photo attachment with Apple iMessage `18pt` continuous proportions (or selective top-only
/// rounding when flush above a caption card): reads warm bitmaps synchronously in O(1) from `MinithumbnailImageDecoder`'s
/// `64 MB` `NSCache` on Frame 0 with zero `FileManager` syscalls in `body`.
public struct ProgressivePhotoMediaView: View {
    public let itemID: String
    public let fileID: Int32?
    public let localFileURL: URL?
    public let minithumbnailData: Data?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let downloadProgress: Double?
    public let hasSpoiler: Bool
    public let caption: String
    public let senderName: String?
    public let timestamp: Date?
    public let maxBubbleWidth: CGFloat
    public let maxBubbleHeight: CGFloat
    public var fillsMaxBubbleWidth: Bool
    public var fillsExactSize: CGSize?
    public var cornerRadii: MediaBubbleCornerRadii
    public let onRequestDownload: (() -> Void)?
    public let onCustomSelect: (() -> Void)?

    @State private var isHovered = false
    @State private var isSpoilerRevealed = false
    @State private var pinnedFullImage: NSImage?
    @State private var pinnedPreviewImage: NSImage?
    @State private var pinnedSpoilerImage: NSImage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        itemID: String = UUID().uuidString,
        fileID: Int32? = nil,
        localFileURL: URL?,
        minithumbnailData: Data? = nil,
        pixelWidth: Int = 1280,
        pixelHeight: Int = 960,
        downloadProgress: Double? = nil,
        hasSpoiler: Bool = false,
        caption: String = "",
        senderName: String? = nil,
        timestamp: Date? = nil,
        maxBubbleWidth: CGFloat = 348,
        maxBubbleHeight: CGFloat = 380,
        fillsMaxBubbleWidth: Bool = false,
        fillsExactSize: CGSize? = nil,
        cornerRadius: CGFloat = 18,
        topLeadingRadius: CGFloat? = nil,
        topTrailingRadius: CGFloat? = nil,
        bottomLeadingRadius: CGFloat? = nil,
        bottomTrailingRadius: CGFloat? = nil,
        topCorners: CGFloat? = nil,
        bottomCorners: CGFloat? = nil,
        onRequestDownload: (() -> Void)? = nil,
        onCustomSelect: (() -> Void)? = nil
    ) {
        self.itemID = itemID
        self.fileID = fileID
        self.localFileURL = localFileURL
        self.minithumbnailData = minithumbnailData
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.downloadProgress = downloadProgress
        self.hasSpoiler = hasSpoiler
        self.caption = caption
        self.senderName = senderName
        self.timestamp = timestamp
        self.maxBubbleWidth = maxBubbleWidth
        self.maxBubbleHeight = maxBubbleHeight
        self.fillsMaxBubbleWidth = fillsMaxBubbleWidth
        self.fillsExactSize = fillsExactSize
        let tl = topLeadingRadius ?? topCorners ?? cornerRadius
        let tr = topTrailingRadius ?? topCorners ?? cornerRadius
        let bl = bottomLeadingRadius ?? bottomCorners ?? cornerRadius
        let br = bottomTrailingRadius ?? bottomCorners ?? cornerRadius
        self.cornerRadii = MediaBubbleCornerRadii(
            topLeading: tl,
            topTrailing: tr,
            bottomLeading: bl,
            bottomTrailing: br
        )
        self.onRequestDownload = onRequestDownload
        self.onCustomSelect = onCustomSelect
    }

    /// Computes proportional single-photo/video bubble dimensions matching `tdesktop` & Apple Messages with 0% crop.
    public static func fittedBubbleSize(
        pixelWidth: Int,
        pixelHeight: Int,
        minWidth: CGFloat = 148,
        maxWidth: CGFloat = 348,
        maxHeight: CGFloat = 460,
        fillsMaxWidth: Bool = false
    ) -> CGSize {
        let ratio = min(max(CGFloat(max(1, pixelWidth)) / CGFloat(max(1, pixelHeight)), 0.24), 3.6)
        if fillsMaxWidth {
            let width = maxWidth
            let height = min(maxHeight, max(120, round(width / ratio)))
            return CGSize(width: round(width), height: height)
        }
        var width = maxWidth
        var height = width / ratio
        if height > maxHeight {
            height = maxHeight
            width = max(minWidth, height * ratio)
        }
        return CGSize(width: round(width), height: round(height))
    }

    public func mediaCornerRadii(
        topLeading: CGFloat,
        topTrailing: CGFloat,
        bottomLeading: CGFloat,
        bottomTrailing: CGFloat
    ) -> ProgressivePhotoMediaView {
        var copy = self
        copy.cornerRadii = MediaBubbleCornerRadii(
            topLeading: topLeading,
            topTrailing: topTrailing,
            bottomLeading: bottomLeading,
            bottomTrailing: bottomTrailing
        )
        return copy
    }

    public func mediaCornerRadii(top: CGFloat, bottom: CGFloat) -> ProgressivePhotoMediaView {
        mediaCornerRadii(topLeading: top, topTrailing: top, bottomLeading: bottom, bottomTrailing: bottom)
    }

    public var fittedDimensions: CGSize {
        if let exact = fillsExactSize {
            return exact
        }
        return Self.fittedBubbleSize(
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            minWidth: min(168, maxBubbleWidth),
            maxWidth: maxBubbleWidth,
            maxHeight: maxBubbleHeight,
            fillsMaxWidth: fillsMaxBubbleWidth
        )
    }

    private var resolvedLocalURL: URL? {
        localFileURL ?? primarySlot?.localURL ?? secondarySlot?.localURL
    }

    private var resolvedProgress: Double? {
        if let downloadProgress { return downloadProgress }
        if primarySlot?.state.isDownloadingActive == true {
            return primarySlot?.state.progress
        }
        return nil
    }

    public var body: some View {
        let size = fittedDimensions
        let targetPixels = max(size.width, size.height) <= 190 ? 320 : 720
        let activeURL = resolvedLocalURL
        let fullImage = pinnedFullImage
            ?? MinithumbnailImageDecoder.cachedImage(at: activeURL, maxPixelSize: targetPixels)
        let previewImage = pinnedPreviewImage
            ?? MinithumbnailImageDecoder.cachedBlurredDataImage(minithumbnailData, radius: 13, cacheKey: "mini-\(itemID)")
        let isSpoilerMasked = hasSpoiler && !isSpoilerRevealed
        let spoilerImage = isSpoilerMasked
            ? (pinnedSpoilerImage ?? MinithumbnailImageDecoder.cachedBlurredImage(at: activeURL, radius: 21) ?? previewImage)
            : nil
        let isAlbumGridCell = (fillsExactSize != nil)
        let imageAspect = CGFloat(max(1, pixelWidth)) / CGFloat(max(1, pixelHeight))
        let frameAspect = size.width / max(1, size.height)
        let needsUncroppedBackdrop = !isAlbumGridCell && abs(frameAspect - imageAspect) > 0.04
        let clipShape = cornerRadii.shape

        ZStack {
            if isSpoilerMasked, let spoilerImage {
                Image(nsImage: spoilerImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(1.04)
                    .clipped()
            } else if let fullImage {
                if isAlbumGridCell {
                    Image(nsImage: fullImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                } else {
                    ZStack {
                        if needsUncroppedBackdrop,
                           let ambient = previewImage ?? MinithumbnailImageDecoder.cachedBlurredImage(at: activeURL, radius: 18)
                        {
                            Image(nsImage: ambient)
                                .resizable()
                                .scaledToFill()
                                .frame(width: size.width, height: size.height)
                                .scaleEffect(1.06)
                                .clipped()
                        } else if needsUncroppedBackdrop {
                            Rectangle()
                                .fill(Color.black.opacity(0.16))
                                .frame(width: size.width, height: size.height)
                        }

                        Image(nsImage: fullImage)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: size.width, height: size.height)
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                }
            } else if let previewImage {
                if isAlbumGridCell {
                    Image(nsImage: previewImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(1.05)
                        .clipped()
                } else {
                    Image(nsImage: previewImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                }
            } else {
                Rectangle()
                    .fill(GramgramPalette.controlBackground)
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        Image(systemName: "photo")
                            .font(.system(size: 22))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
            }

            if fullImage == nil && activeURL == nil {
                downloadRingBadge
            }

            if isSpoilerMasked {
                Label("Spoiler", systemImage: "eye.slash.fill")
                    .font(GramgramTypography.sectionLabel)
                    .foregroundStyle(.white)
                    .padding(.horizontal, GramgramSpacing.sm)
                    .padding(.vertical, GramgramSpacing.xs)
                    .background(Capsule().fill(.black.opacity(0.55)))
            } else if isHovered && fullImage != nil && fillsExactSize == nil {
                VStack {
                    HStack {
                        Spacer()
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(.black.opacity(0.45)))
                            .padding(GramgramSpacing.xs)
                    }
                    Spacer()
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(clipShape)
        .overlay {
            if contrast == .increased && fillsExactSize == nil {
                clipShape.strokeBorder(GramgramPalette.primaryLabel.opacity(0.38), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            guard fullImage != nil, fillsExactSize == nil else {
                if isHovered { isHovered = false }
                return
            }
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .onTapGesture {
            if isSpoilerMasked {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    isSpoilerRevealed = true
                }
            } else if let onCustomSelect {
                onCustomSelect()
            } else {
                openInLightbox()
            }
        }
        .onDisappear {
            if isHovered {
                isHovered = false
            }
        }
        .task(id: "\(activeURL?.path ?? "pending")-\(hasSpoiler && !isSpoilerRevealed)") {
            if let activeURL {
                if hasSpoiler && !isSpoilerRevealed && pinnedSpoilerImage == nil {
                    if let warm = MinithumbnailImageDecoder.cachedBlurredImage(at: activeURL, radius: 21) {
                        pinnedSpoilerImage = warm
                    } else if let sp = await MinithumbnailImageDecoder.decodeBlurredAsync(at: activeURL, radius: 21), !Task.isCancelled {
                        pinnedSpoilerImage = sp
                    }
                }
                if pinnedFullImage == nil {
                    if let warm = MinithumbnailImageDecoder.cachedImage(at: activeURL, maxPixelSize: targetPixels) {
                        pinnedFullImage = warm
                    } else if let decoded = await MinithumbnailImageDecoder.decodeAsync(at: activeURL, maxPixelSize: targetPixels), !Task.isCancelled {
                        pinnedFullImage = decoded
                    }
                }
            } else {
                onRequestDownload?()
                if let minithumbnailData, pinnedPreviewImage == nil {
                    if let warm = MinithumbnailImageDecoder.cachedBlurredDataImage(minithumbnailData, radius: 13, cacheKey: "mini-\(itemID)") {
                        pinnedPreviewImage = warm
                    } else if let mini = await MinithumbnailImageDecoder.decodeBlurredDataAsync(
                        minithumbnailData,
                        radius: 13,
                        cacheKey: "mini-\(itemID)"
                    ), !Task.isCancelled {
                        pinnedPreviewImage = mini
                    }
                }
            }
        }
        .contextMenu {
            Button("Open in Media Viewer", systemImage: "arrow.up.left.and.arrow.down.right") {
                openInLightbox()
            }
            if let url = activeURL {
                Button("Quick Look", systemImage: "eye") {
                    MediaQuickLookCoordinator.shared.presentQuickLook(for: [url])
                }
                Button("Copy Image", systemImage: "doc.on.doc") {
                    if let img = MinithumbnailImageDecoder.cachedImage(at: url, maxPixelSize: targetPixels)
                        ?? MinithumbnailImageDecoder.loadStaticImage(at: url)
                    {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.writeObjects([img])
                    }
                }
                Button("Save to Downloads", systemImage: "arrow.down.circle") {
                    saveDirectlyToDownloads(url: url)
                }
                Button("Show in Finder", systemImage: "folder") {
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption.isEmpty ? "Photo attachment" : "Photo: \(caption)")
        .accessibilityAddTraits(.isButton)
    }

    private var downloadRingBadge: some View {
        let progress = min(max(resolvedProgress ?? 0.12, 0.08), 0.98)
        return ZStack {
            Circle()
                .fill(.black.opacity(0.45))
                .frame(width: 36, height: 36)
            Circle()
                .stroke(.white.opacity(0.28), lineWidth: 2.5)
                .frame(width: 24, height: 24)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 24, height: 24)
        }
    }

    private func openInLightbox() {
        let item = MediaLightboxItem(
            id: itemID,
            fileID: fileID,
            kind: .photo,
            localFileURL: resolvedLocalURL,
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

    private func saveDirectlyToDownloads(url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        let target = downloads.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.copyItem(at: url, to: target)
    }
}
