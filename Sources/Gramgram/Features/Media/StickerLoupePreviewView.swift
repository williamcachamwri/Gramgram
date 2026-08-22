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


}
