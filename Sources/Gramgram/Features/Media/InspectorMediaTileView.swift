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
        var resolvedFileID: Int32?
        var resolvedKind: MediaLightboxKind = .photo
        var resolvedMini: Data?
        var resolvedDuration: Int?
        var mainSlot: FileTransferSlot?
        var thumbSlot: FileTransferSlot?
        var thumbDownloadID: Int32?

        switch message.content {
        case .photo(let photo, _):
            let best = photo.bestDisplayVariant
            let preview = photo.previewVariant
            resolvedFileID = best?.fileId
            resolvedKind = .photo
            resolvedMini = photo.minithumbnail?.jpegData
            mainSlot = preview.map { store.fileSlot(for: $0.fileId) } ?? best.map { store.fileSlot(for: $0.fileId) }
            thumbSlot = best.map { store.fileSlot(for: $0.fileId) }
            thumbDownloadID = preview?.fileId ?? best?.fileId

        case .video(let video, _):
            resolvedFileID = video.fileId
            resolvedKind = .video
            resolvedMini = video.minithumbnail?.jpegData
            resolvedDuration = video.durationSeconds
            mainSlot = video.thumbnailFileId.map { store.fileSlot(for: $0) }
            thumbSlot = store.fileSlot(for: video.fileId)
            thumbDownloadID = video.thumbnailFileId

        case .animation(let anim, _):
            resolvedFileID = anim.fileId
            resolvedKind = .animation
            resolvedMini = anim.minithumbnail?.jpegData
            resolvedDuration = anim.durationSeconds
            mainSlot = store.fileSlot(for: anim.fileId)
            thumbSlot = anim.thumbnailFileId.map { store.fileSlot(for: $0) }
            thumbDownloadID = anim.thumbnailFileId ?? anim.fileId

        default:
            break
        }

        let capturedMainID = resolvedFileID
        let capturedThumbID = thumbDownloadID

        self.init(
            itemID: targetItemID,
            fileID: resolvedFileID,
            kind: resolvedKind,
            minithumbnailData: resolvedMini,
            durationSeconds: resolvedDuration,
            tileAspectRatio: tileAspectRatio,
            cornerRadius: cornerRadius,
            autoPlayGif: autoPlayGif,
            primarySlot: mainSlot,
            secondarySlot: thumbSlot,
            onRequestDownload: {
                if let capturedThumbID, capturedThumbID > 0 {
                    store.downloadFile(fileId: capturedThumbID, priority: 18)
                }
                if autoPlayGif, let capturedMainID, capturedMainID > 0 {
                    store.downloadFile(fileId: capturedMainID, priority: 16)
                }
            },
            onSelectTile: {
                let sourceList = galleryMessages.isEmpty ? [message] : galleryMessages
                Self.presentGalleryInLightbox(messages: sourceList, selectedMessage: message, store: store)
            }
        )
    }

    private var bestStaticURL: URL? {
        if kind == .animation {
            return secondarySlot?.localURL ?? primarySlot?.localURL
        }
        return primarySlot?.localURL ?? secondarySlot?.localURL
    }

    public var body: some View {
        Color.clear
            .aspectRatio(tileAspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    ZStack(alignment: .bottomLeading) {
                        tileVisualLayer(size: geo.size)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()

                        badgeOverlay
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                if isHovered {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                if isHovered != hovering { isHovered = hovering }
            }
            .onTapGesture {
                onSelectTile?()
            }
            .onDisappear {
                if isHovered { isHovered = false }
            }
            .task(id: bestStaticURL ?? URL(fileURLWithPath: "/insp-pending-\(itemID)")) {
                if bestStaticURL == nil {
                    onRequestDownload?()
                }
                if let url = bestStaticURL, !(kind == .animation && autoPlayGif) {
                    guard MinithumbnailImageDecoder.cachedImage(at: url, maxPixelSize: 240) == nil else { return }
                    let decoded = await MinithumbnailImageDecoder.decodeAsync(at: url, maxPixelSize: 240)
                    guard !Task.isCancelled, decoded != nil else { return }
                    decodeTick &+= 1
                } else if let minithumbnailData,
                          MinithumbnailImageDecoder.cachedDataImage(minithumbnailData, cacheKey: "insp-mini-\(itemID)") == nil
                {
                    let mini = await MinithumbnailImageDecoder.decodeDataAsync(
                        minithumbnailData,
                        cacheKey: "insp-mini-\(itemID)"
                    )
                    guard !Task.isCancelled, mini != nil else { return }
                    decodeTick &+= 1
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(accessibilityTileLabel)
    }

    @ViewBuilder
    private func tileVisualLayer(size: CGSize) -> some View {
        let _ = decodeTick
        if kind == .animation && autoPlayGif {
            var gifView = NativeLoopingGifView(
                localFileURL: nil,
                minithumbnailData: minithumbnailData,
                fallbackThumbnailURL: nil,
                contentMode: .fill,
                showsGifBadge: false,
                onRequestDownload: onRequestDownload
            )
            let _ = {
                gifView.primarySlot = primarySlot
                gifView.secondarySlot = secondarySlot
            }()
            gifView
                .frame(width: size.width, height: size.height)
                .clipped()
        } else if let warm = MinithumbnailImageDecoder.cachedImage(at: bestStaticURL, maxPixelSize: 240) {
            Image(nsImage: warm)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        } else if let mini = MinithumbnailImageDecoder.cachedDataImage(minithumbnailData, cacheKey: "insp-mini-\(itemID)") {
            Image(nsImage: mini)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 8)
                .clipped()
        } else {
            GramgramPalette.controlBackground
                .overlay {
                    Image(systemName: kind == .video ? "video" : "photo")
                        .font(.system(size: 14))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
        }
    }

    @ViewBuilder
    private var badgeOverlay: some View {
        if kind == .video, let secs = durationSeconds {
            HStack(spacing: 3) {
                Image(systemName: "play.fill")
                    .font(.system(size: 8, weight: .bold))
                Text(String(format: "%d:%02d", max(0, secs) / 60, max(0, secs) % 60))
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(.black.opacity(0.55)))
            .padding(4)
            .allowsHitTesting(false)
        } else if kind == .animation && !autoPlayGif {
            Text("GIF")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(.black.opacity(0.55)))
                .padding(4)
                .allowsHitTesting(false)
        }
    }

    private var accessibilityTileLabel: String {
        switch kind {
        case .photo: "Shared photo"
        case .video: "Shared video"
        case .animation: "Shared GIF"
        }
    }

    private static func presentGalleryInLightbox(
        messages: [ChatMessage],
        selectedMessage: ChatMessage,
        store: GramgramStore
    ) {
        var slots: [FileTransferSlot] = []
        var lightboxItems: [MediaLightboxItem] = []

        for msg in messages {
            let itemID = "insp-\(msg.id)"
            switch msg.content {
            case .photo(let photo, let caption):
                let best = photo.bestDisplayVariant
                if let bestId = best?.fileId {
                    let s = store.fileSlot(for: bestId)
                    slots.append(s)
                    if msg.id == selectedMessage.id {
                        store.downloadFile(fileId: bestId, priority: 28)
                    }
                    lightboxItems.append(
                        MediaLightboxItem(
                            id: itemID,
                            fileID: bestId,
                            kind: .photo,
                            localFileURL: s.localURL ?? store.fileURL(for: photo.previewVariant?.fileId),
                            minithumbnailData: photo.minithumbnail?.jpegData,
                            pixelWidth: best?.width ?? 1280,
                            pixelHeight: best?.height ?? 960,
                            caption: caption.text,
                            senderName: msg.senderName,
                            timestamp: msg.timestamp
                        )
                    )
                }
            case .video(let video, let caption):
                let s = store.fileSlot(for: video.fileId)
                slots.append(s)
                if msg.id == selectedMessage.id {
                    store.downloadFile(fileId: video.fileId, priority: 28)
                }
                lightboxItems.append(
                    MediaLightboxItem(
                        id: itemID,
                        fileID: video.fileId,
                        kind: .video,
                        localFileURL: s.localURL,
                        minithumbnailData: video.minithumbnail?.jpegData,
                        pixelWidth: video.width,
                        pixelHeight: video.height,
                        caption: caption.text,
                        senderName: msg.senderName,
                        timestamp: msg.timestamp
                    )
                )
            case .animation(let anim, let caption):
                let s = store.fileSlot(for: anim.fileId)
                slots.append(s)
                if msg.id == selectedMessage.id {
                    store.downloadFile(fileId: anim.fileId, priority: 26)
                }
                lightboxItems.append(
                    MediaLightboxItem(
                        id: itemID,
                        fileID: anim.fileId,
                        kind: .animation,
                        localFileURL: s.localURL,
                        minithumbnailData: anim.minithumbnail?.jpegData,
                        pixelWidth: anim.width,
                        pixelHeight: anim.height,
                        caption: caption.text,
                        senderName: msg.senderName,
                        timestamp: msg.timestamp
                    )
                )
            default:
                break
            }
        }

        if !lightboxItems.isEmpty {
            MediaLightboxController.shared.present(
                items: lightboxItems,
                initialID: "insp-\(selectedMessage.id)",
                slots: slots
            )
        }
    }
}
