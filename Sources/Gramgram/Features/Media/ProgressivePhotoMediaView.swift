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


}
