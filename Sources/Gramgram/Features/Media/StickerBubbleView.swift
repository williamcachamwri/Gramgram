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
    public var onClickAnimatedEmoji: (() -> Void)? = nil

    @State private var isHovered = false
    @State private var isEnlargedPopoverPresented = false
    @State private var clickBounceScale: CGFloat = 1.0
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

    private var dimension: CGFloat {
        isAnimatedEmoji ? 104 : 164
    }

    private var resolvedStickerURL: URL? {
        localStickerURL ?? primarySlot?.localURL
    }

    private var resolvedThumbURL: URL? {
        thumbnailURL ?? secondarySlot?.localURL
    }

    private var primaryStaticSourceURL: URL? {
        format == .tgs ? (resolvedThumbURL ?? resolvedStickerURL) : (resolvedStickerURL ?? resolvedThumbURL)
    }

    private var synthesizedItem: StickerItem {
        let kind: StickerFormatKind = switch format {
        case .webp: .webp
        case .webm, .mp4: .webm
        case .tgs: .tgs
        }
        return StickerItem(
            setId: stickerSetID,
            fileId: stickerFileID ?? 0,
            width: 512,
            height: 512,
            emoji: emoji,
            format: kind,
            isAnimatedEmoji: isAnimatedEmoji
        )
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            stickerArtwork
                .frame(width: dimension, height: dimension)
                .clipped()
                .scaleEffect(isHovered && !reduceMotion ? 1.03 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.88), value: isHovered)

            if let timestampText, isHovered {
                Text(timestampText)
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, GramgramSpacing.xs)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.black.opacity(0.42)))
                    .padding(GramgramSpacing.xxs)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: dimension, height: dimension)
        .padding(.vertical, 4)
        .fixedSize()
        .contentShape(Rectangle())
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .onAppear {
            if resolvedStickerURL == nil {
                onRequestDownload?()
            }
        }
        .onDisappear {
            if isHovered { isHovered = false }
        }
        .task(id: primaryStaticSourceURL ?? URL(fileURLWithPath: "/pending-\(stickerFileID ?? 0)")) {
            if resolvedStickerURL == nil {
                onRequestDownload?()
            }
            guard format == .webp else { return }
            let targetPixels = isAnimatedEmoji ? 208 : 320
            if let sourceURL = primaryStaticSourceURL {
                guard MinithumbnailImageDecoder.cachedImage(at: sourceURL, maxPixelSize: targetPixels) == nil else { return }
                let decoded = await MinithumbnailImageDecoder.decodeAsync(at: sourceURL, maxPixelSize: targetPixels)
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
        .scaleEffect(clickBounceScale)
        .onTapGesture {
            if isAnimatedEmoji, let onClickAnimatedEmoji {
                if !reduceMotion {
                    withAnimation(.spring(response: 0.18, dampingFraction: 0.45)) {
                        clickBounceScale = 1.18
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.68)) {
                            clickBounceScale = 1.0
                        }
                    }
                }
                onClickAnimatedEmoji()
            } else if stickerSetID != 0, let onInspectStickerSet {
                onInspectStickerSet()
            } else {
                isEnlargedPopoverPresented = true
            }
        }
        .popover(isPresented: $isEnlargedPopoverPresented, arrowEdge: .top) {
            StickerLoupePreviewView(
                sticker: synthesizedItem,
                primarySlot: primarySlot,
                secondarySlot: secondarySlot,
                localStickerURL: resolvedStickerURL,
                thumbnailURL: resolvedThumbURL,
                onSendSticker: onSendAgain,
                onOpenStickerPack: stickerSetID != 0 ? {
                    isEnlargedPopoverPresented = false
                    onInspectStickerSet?()
                } : nil,
                onDismiss: {
                    isEnlargedPopoverPresented = false
                }
            )
        }
        .contextMenu {
            if stickerSetID != 0, let onInspectStickerSet {
                Button("View Sticker Pack…", systemImage: "sparkles.rectangle.stack") {
                    onInspectStickerSet()
                }
            }
            Button("Enlarge Sticker Preview", systemImage: "arrow.up.left.and.arrow.down.right") {
                isEnlargedPopoverPresented = true
            }
            if let onSendAgain {
                Button("Send Sticker Again", systemImage: "paperplane") {
                    onSendAgain()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isAnimatedEmoji
                ? "Animated emoji \(emoji)"
                : (emoji.isEmpty ? "Sticker" : "Sticker \(emoji)")
        )
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var stickerArtwork: some View {
        let _ = decodeTick
        let targetPixels = isAnimatedEmoji ? 208 : 320
        switch format {
        case .webp:
            let warmImage = MinithumbnailImageDecoder.cachedImage(at: primaryStaticSourceURL, maxPixelSize: targetPixels)

            if let warmImage {
                Image(nsImage: warmImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: dimension, height: dimension)
            } else if isAnimatedEmoji && !emoji.isEmpty {
                oversizedNativeEmojiFallback
            } else if let preview = MinithumbnailImageDecoder.cachedDataImage(minithumbnailData) {
                Image(nsImage: preview)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: dimension, height: dimension)
                    .blur(radius: 6)
            } else {
                stickerLoadingPlaceholder
            }

        case .tgs:
            if resolvedStickerURL != nil || resolvedThumbURL != nil {
                TgsAnimatedStickerView(
                    tgsFileURL: resolvedStickerURL,
                    fallbackThumbnailURL: resolvedThumbURL,
                    minithumbnailData: minithumbnailData,
                    emoji: emoji
                )
                .frame(width: dimension, height: dimension)
            } else if !emoji.isEmpty {
                oversizedNativeEmojiFallback
            } else {
                stickerLoadingPlaceholder
            }

        case .webm:
            if resolvedStickerURL != nil || resolvedThumbURL != nil || primarySlot != nil || secondarySlot != nil {
                WebmVideoStickerPlayerView(
                    webmFileURL: localStickerURL,
                    fallbackThumbnailURL: thumbnailURL,
                    minithumbnailData: minithumbnailData,
                    emoji: emoji,
                    primarySlot: primarySlot,
                    secondarySlot: secondarySlot,
                    onRequestDownload: onRequestDownload
                )
                .frame(width: dimension, height: dimension)
            } else if isAnimatedEmoji && !emoji.isEmpty {
                oversizedNativeEmojiFallback
            } else {
                stickerLoadingPlaceholder
            }

        case .mp4:
            if resolvedStickerURL != nil || resolvedThumbURL != nil || primarySlot != nil || secondarySlot != nil {
                var gifView = NativeLoopingGifView(
                    localFileURL: resolvedStickerURL,
                    minithumbnailData: minithumbnailData,
                    fallbackThumbnailURL: resolvedThumbURL,
                    contentMode: .fit,
                    isTransparentSticker: true,
                    maxBubbleWidth: dimension,
                    maxBubbleHeight: dimension,
                    onRequestDownload: onRequestDownload
                )
                let _ = {
                    gifView.primarySlot = primarySlot
                    gifView.secondarySlot = secondarySlot
                }()
                gifView
                    .frame(width: dimension, height: dimension)
            } else if isAnimatedEmoji && !emoji.isEmpty {
                oversizedNativeEmojiFallback
            } else {
                stickerLoadingPlaceholder
            }
        }
    }

    private var oversizedNativeEmojiFallback: some View {
        Text(emoji)
            .font(.system(size: isAnimatedEmoji ? 66 : 76))
            .frame(width: dimension, height: dimension)
    }

    private var stickerLoadingPlaceholder: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.primary.opacity(0.04))
            .frame(width: dimension, height: dimension)
            .overlay {
                ProgressView()
                    .controlSize(.small)
            }
    }
}
