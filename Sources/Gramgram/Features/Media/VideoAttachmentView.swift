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


}
