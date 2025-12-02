import AppKit
import SwiftUI

/// Strictly clipped `1:1` square (or fixed-aspect) media tile for `ChatInspectorColumnView`'s **Media** and **GIFs** tabs.
///
/// Eliminates horizontal/vertical photo overflow inside `LazyVGrid` by driving layout strictly through
/// `.aspectRatio(tileAspectRatio, contentMode: .fit)` + `GeometryReader` + `.scaledToFill()` + `.clipped()`.
/// Observes per-file `FileTransferSlot` in leaf `body` and decodes thumbnails off `@MainActor` via `MinithumbnailImageDecoder`.
public struct InspectorMediaTileView: View {
    public let itemID: String
    public let fileID: Int32?
    public let kind: MediaLightboxKind
    public let minithumbnailData: Data?
    public let durationSeconds: Int?
    public let tileAspectRatio: CGFloat
    public let cornerRadius: CGFloat
    public let autoPlayGif: Bool
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let onRequestDownload: (() -> Void)?
    public let onSelectTile: (() -> Void)?

    @State private var decodeTick: Int = 0
    @State private var isHovered = false

    public init(
        itemID: String,
        fileID: Int32? = nil,
        kind: MediaLightboxKind = .photo,
        minithumbnailData: Data? = nil,
        durationSeconds: Int? = nil,
        tileAspectRatio: CGFloat = 1.0,
        cornerRadius: CGFloat = 4,
        autoPlayGif: Bool = false,
        primarySlot: FileTransferSlot? = nil,
        secondarySlot: FileTransferSlot? = nil,
        onRequestDownload: (() -> Void)? = nil,
        onSelectTile: (() -> Void)? = nil
    ) {
        self.itemID = itemID
        self.fileID = fileID
        self.kind = kind
        self.minithumbnailData = minithumbnailData
        self.durationSeconds = durationSeconds
        self.tileAspectRatio = max(0.4, tileAspectRatio)
        self.cornerRadius = cornerRadius
        self.autoPlayGif = autoPlayGif
        self.primarySlot = primarySlot
        self.secondarySlot = secondarySlot
        self.onRequestDownload = onRequestDownload
        self.onSelectTile = onSelectTile
    }

    /// Convenience initializer binding a shared-media `ChatMessage` (`.photo`, `.video`, or `.animation`) directly to `GramgramStore`.
    public init(
        store: GramgramStore,
        message: ChatMessage,
        galleryMessages: [ChatMessage] = [],
        tileAspectRatio: CGFloat = 1.0,
        cornerRadius: CGFloat = 4,
        autoPlayGif: Bool = false
    ) {
        let targetItemID = "insp-\(message.id)"

}
}
