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

