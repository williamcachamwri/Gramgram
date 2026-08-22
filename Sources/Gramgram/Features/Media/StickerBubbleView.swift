import AppKit
import SwiftUI

/// Sticker format variants produced by TDLib (`stickerFormatWebp`, `stickerFormatWebm`, `stickerFormatTgs`).
public enum TelegramStickerRenderFormat: String, Hashable, Codable, Sendable {
    case webp
    case webm
    case tgs
    case mp4
}

/// Crisp, frameless rendering for static `.webp` stickers (`164 × 164pt`), animated `.webm`/`.mp4` video stickers,
/// gzipped `.tgs` Lottie stickers, and compact Animated Telegram Emojis (`104 × 104pt`) — strictly bounded with
/// `4pt` vertical breathing room and `.fixedSize()` so animated emojis never clip under the composer and anchor
/// tightly to Tapback reaction pills.
public struct StickerBubbleView: View {
    public let stickerFileID: Int32?
    public let stickerSetID: Int64
    public let localStickerURL: URL?
    public let thumbnailURL: URL?
    public let minithumbnailData: Data?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let emoji: String
    public let format: TelegramStickerRenderFormat
    public let isAnimatedEmoji: Bool
    public let timestampText: String?
    public let onRequestDownload: (() -> Void)?
    public let onInspectStickerSet: (() -> Void)?
    public var onSendAgain: (() -> Void)? = nil

    @State private var isHovered = false
    @State private var isEnlargedPopoverPresented = false
    @State private var decodeTick: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        stickerFileID: Int32? = nil,
        stickerSetID: Int64 = 0,
        localStickerURL: URL?,
        thumbnailURL: URL? = nil,
        minithumbnailData: Data? = nil,
        emoji: String = "",
        format: TelegramStickerRenderFormat = .webp,
        isAnimatedEmoji: Bool = false,
        timestampText: String? = nil,
        onRequestDownload: (() -> Void)? = nil,
        onInspectStickerSet: (() -> Void)? = nil,
        onSendAgain: (() -> Void)? = nil
    ) {
        self.stickerFileID = stickerFileID
        self.stickerSetID = stickerSetID
        self.localStickerURL = localStickerURL
        self.thumbnailURL = thumbnailURL
        self.minithumbnailData = minithumbnailData
        self.emoji = emoji
        self.format = format
        self.isAnimatedEmoji = isAnimatedEmoji
        self.timestampText = timestampText
        self.onRequestDownload = onRequestDownload
        self.onInspectStickerSet = onInspectStickerSet
        self.onSendAgain = onSendAgain
    }


}
