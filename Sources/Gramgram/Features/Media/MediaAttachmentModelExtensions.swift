import Foundation
import SwiftUI

// MARK: - Zero-Parent-Thrash Per-File `FileTransferSlot` Convenience Initializers for `@desktop-shell`
//
// Every `init(store:...)` initializer retrieves `store.fileSlot(for:)` from `@ObservationIgnored` O(1) storage
// WITHOUT reading `slot.localURL` or `slot.state` during `init`. Those properties are read strictly inside each
// media leaf view's `body`, guaranteeing 0% observation fan-out on `MessageBubbleRowView` and 100% live updates
// even inside `Equatable` message rows!

extension NativeLoopingGifView {
    /// Creates a looping GIF/MP4 player from a TDLib `AnimationAttachment` and optional `TDFileTransferState`.
    public init(
        animation: AnimationAttachment,
        transferState: TDFileTransferState? = nil,
        thumbnailURL: URL? = nil,
        contentMode: ContentMode = .fill,
        showsGifBadge: Bool = true,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.init(
            localFileURL: transferState?.localURL,
            remoteStreamURL: nil,
            minithumbnailData: animation.minithumbnail?.jpegData,
            fallbackThumbnailURL: thumbnailURL,
            contentMode: contentMode,
            isTransparentSticker: false,
            isPaused: false,
            showsGifBadge: showsGifBadge,
            hasSpoiler: animation.hasSpoiler,
            intrinsicPixelSize: CGSize(width: animation.width, height: animation.height),
            maxBubbleWidth: 320,
            maxBubbleHeight: 280,
            cornerRadius: 18,
            onRequestDownload: onRequestDownload
        )
    }

    /// Creates a live looping GIF/MP4 bubble view bound to per-file `FileTransferSlot` with intrinsic `320pt` / `18pt` iMessage sizing.
    public init(
        store: GramgramStore,
        animation: AnimationAttachment,
        contentMode: ContentMode = .fill,
        showsGifBadge: Bool = true
    ) {
        let mainSlot = store.fileSlot(for: animation.fileId)
        let thumbSlot = animation.thumbnailFileId.map { store.fileSlot(for: $0) }
        self.init(
            localFileURL: nil,
            remoteStreamURL: nil,
            minithumbnailData: animation.minithumbnail?.jpegData,
            fallbackThumbnailURL: nil,
            contentMode: contentMode,
            isTransparentSticker: false,
            isPaused: false,
            showsGifBadge: showsGifBadge,
            hasSpoiler: animation.hasSpoiler,
            intrinsicPixelSize: CGSize(width: animation.width, height: animation.height),
            maxBubbleWidth: 320,
            maxBubbleHeight: 280,
            cornerRadius: 18,
            onRequestDownload: {
                store.downloadFile(fileId: animation.fileId, priority: 20)
                if let thumbId = animation.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 16)
                }
            }
        )
        self.primarySlot = mainSlot
        self.secondarySlot = thumbSlot
    }

    /// Creates a looping GIF/MP4 preview cell from a live `@gif` `InlineGifResult`.
    public init(
        inlineGif: InlineGifResult,
        localFileURL: URL? = nil,
        thumbnailURL: URL? = nil,
        contentMode: ContentMode = .fill,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.init(
            localFileURL: localFileURL,
            remoteStreamURL: inlineGif.previewUrl ?? inlineGif.contentUrl,
            minithumbnailData: inlineGif.animation?.minithumbnail?.jpegData,
            fallbackThumbnailURL: thumbnailURL,
            contentMode: contentMode,
            isTransparentSticker: false,
            isPaused: false,
            showsGifBadge: false,
            hasSpoiler: false,
            onRequestDownload: onRequestDownload
        )
    }
}

extension ProgressivePhotoMediaView {
    /// Creates a progressive photo bubble view directly from TDLib `PhotoAttachment` and `TDFileTransferState`.
    public init(
        messageID: Int64,
        photo: PhotoAttachment,
        transferState: TDFileTransferState? = nil,
        previewURL: URL? = nil,
        caption: String = "",
        senderName: String? = nil,
        timestamp: Date? = nil,
        maxBubbleWidth: CGFloat = 320,
        maxBubbleHeight: CGFloat = 280,
        onRequestDownload: (() -> Void)? = nil
    ) {
        let best = photo.bestDisplayVariant
        self.init(
            itemID: "msg-photo-\(messageID)-\(best?.fileId ?? 0)",
            fileID: best?.fileId,
            localFileURL: transferState?.localURL ?? previewURL,
            minithumbnailData: photo.minithumbnail?.jpegData,
            pixelWidth: best?.width ?? photo.minithumbnail?.width ?? 1280,
            pixelHeight: best?.height ?? photo.minithumbnail?.height ?? 960,
            downloadProgress: (transferState?.isDownloadingActive == true) ? transferState?.progress : nil,
            hasSpoiler: photo.hasSpoiler,
            caption: caption,
            senderName: senderName,
            timestamp: timestamp,
            maxBubbleWidth: maxBubbleWidth,
            maxBubbleHeight: maxBubbleHeight,
            cornerRadius: 18,
            onRequestDownload: onRequestDownload
        )
    }

    /// Creates a progressive photo bubble view bound to leaf-observed `FileTransferSlot` with optional selective corner rounding.
    public init(
        store: GramgramStore,
        message: ChatMessage,
        photo: PhotoAttachment,
        maxBubbleWidth: CGFloat = 348,
        maxBubbleHeight: CGFloat = 380,
        fillsMaxBubbleWidth: Bool = false,
        cornerRadius: CGFloat = 18,
        topCorners: CGFloat? = nil,
        bottomCorners: CGFloat? = nil
    ) {
        let best = photo.bestDisplayVariant
        let preview = photo.previewVariant
        let bestSlot = best.map { store.fileSlot(for: $0.fileId) }
        let previewSlot = preview.map { store.fileSlot(for: $0.fileId) }

        self.init(
            itemID: "msg-photo-\(message.id)-\(best?.fileId ?? 0)",
            fileID: best?.fileId,
            localFileURL: nil,
            minithumbnailData: photo.minithumbnail?.jpegData,
            pixelWidth: best?.width ?? photo.minithumbnail?.width ?? 1280,
            pixelHeight: best?.height ?? photo.minithumbnail?.height ?? 960,
            downloadProgress: nil,
            hasSpoiler: photo.hasSpoiler,
            caption: message.text,
            senderName: message.senderName,
            timestamp: message.timestamp,
            maxBubbleWidth: maxBubbleWidth,
            maxBubbleHeight: maxBubbleHeight,
            fillsMaxBubbleWidth: fillsMaxBubbleWidth,
            cornerRadius: cornerRadius,
            topCorners: topCorners,
            bottomCorners: bottomCorners,
            onRequestDownload: {
                if let bestSlot {
                    MediaLightboxController.shared.registerSlots([bestSlot])
                }
                if let previewId = preview?.fileId {
                    store.downloadFile(fileId: previewId, priority: 18)
                }
                if let bestId = best?.fileId {
                    store.downloadFile(fileId: bestId, priority: 24)
                }
            },
            onCustomSelect: {
                MediaLightboxController.shared.present(message: message, store: store)
            }
        )
        self.primarySlot = bestSlot
        self.secondarySlot = previewSlot
    }
}

