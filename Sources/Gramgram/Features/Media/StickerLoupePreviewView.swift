import SwiftUI

/// Enlarged `220 × 220pt` Floating Liquid Glass Sticker Preview Loupe (`tdesktop` sticker hold/loupe port),
/// rendering high-resolution static `.webp`, video `.webm`, or gzipped `.tgs` Lottie stickers with their emoji badge
/// and optional Send / View Pack actions.
public struct StickerLoupePreviewView: View {
    public let sticker: StickerItem
    public let primarySlot: FileTransferSlot?
    public let secondarySlot: FileTransferSlot?
    public let localStickerURL: URL?
    public let thumbnailURL: URL?
    public let onSendSticker: (() -> Void)?
    public let onOpenStickerPack: (() -> Void)?
    public let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        sticker: StickerItem,
        primarySlot: FileTransferSlot? = nil,
        secondarySlot: FileTransferSlot? = nil,
        localStickerURL: URL? = nil,
        thumbnailURL: URL? = nil,
        onSendSticker: (() -> Void)? = nil,
        onOpenStickerPack: (() -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.sticker = sticker
        self.primarySlot = primarySlot
        self.secondarySlot = secondarySlot
        self.localStickerURL = localStickerURL
        self.thumbnailURL = thumbnailURL
        self.onSendSticker = onSendSticker
        self.onOpenStickerPack = onOpenStickerPack
        self.onDismiss = onDismiss
    }

    private var resolvedMainURL: URL? {
        localStickerURL ?? primarySlot?.localURL
    }

    private var resolvedThumbURL: URL? {
        thumbnailURL ?? secondarySlot?.localURL
    }

    public var body: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            VStack(spacing: GramgramSpacing.sm) {
                if !sticker.emoji.isEmpty {
                    Text(sticker.emoji)
                        .font(.system(size: 30))
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.vertical, GramgramSpacing.xxs)
                        .functionalGlass(in: Capsule(), variant: .regular)
                }

                ZStack {
                    switch sticker.format {
                    case .tgs:
                        TgsAnimatedStickerView(
                            tgsFileURL: resolvedMainURL,
                            fallbackThumbnailURL: resolvedThumbURL,
                            minithumbnailData: sticker.minithumbnail?.jpegData,
                            emoji: sticker.emoji
                        )
                        .padding(GramgramSpacing.md)

                    case .webm:
                        WebmVideoStickerPlayerView(
                            webmFileURL: localStickerURL,
                            fallbackThumbnailURL: thumbnailURL,
                            minithumbnailData: sticker.minithumbnail?.jpegData,
                            emoji: sticker.emoji,
                            primarySlot: primarySlot,
                            secondarySlot: secondarySlot
                        )
                        .padding(GramgramSpacing.md)

                    case .webp:
                        var bubble = StickerBubbleView(
                            sticker: sticker,
                            localStickerURL: resolvedMainURL,
                            thumbnailURL: resolvedThumbURL
                        )
                        let _ = {
                            bubble.primarySlot = primarySlot
                            bubble.secondarySlot = secondarySlot
                        }()
                        bubble
                    }
                }
                .frame(width: 220, height: 220)
                .functionalGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), variant: .regular)

                HStack(spacing: GramgramSpacing.xs) {
                    if let onSendSticker {
                        Button {
                            onSendSticker()
                            onDismiss()
                        } label: {
                            Label("Send", systemImage: "arrow.up.circle.fill")
                                .font(GramgramTypography.controlLabel)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(GramgramPalette.iMessageBlue)
                    }

                    if sticker.setId != 0, let onOpenStickerPack {
                        Button {
                            onOpenStickerPack()
                        } label: {
                            Label("View Pack", systemImage: "sparkles.rectangle.stack")
                                .font(GramgramTypography.controlLabel)
                        }
                        .buttonStyle(.glass)
                    }

                    Button("Close Preview", systemImage: "xmark") {
                        onDismiss()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .keyboardShortcut(.cancelAction)
                }
            }
            .padding(GramgramSpacing.md)
        }
        .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
    }
}
