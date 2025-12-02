import AppKit
import AVFoundation
import CryptoKit
import ImageIO
import SwiftUI

/// Global LRU pool capping active concurrent `AVQueuePlayer` + `AVPlayerLooper` instances across the entire
/// process to **4** (matching `tdesktop`'s `Media::Clip::Manager`), automatically suspending older visible
/// animations to their static Frame-0 poster so IOSurfaces and Mach ports never accumulate.
@MainActor
public final class MediaPlayerPool {
    public static let shared = MediaPlayerPool()

    public let maxConcurrentPlayers: Int = 4

    fileprivate struct Lease {
        let id: ObjectIdentifier
        weak var host: LoopingAnimationHostNSView?
    }

    private var activeLeases: [Lease] = []

    private init() {}

    public var activePlayerCount: Int {
        pruneDeallocated()
        return activeLeases.count
    }

    fileprivate func acquireLease(for host: LoopingAnimationHostNSView) {
        pruneDeallocated()
        let targetID = ObjectIdentifier(host)
        if let existingIdx = activeLeases.firstIndex(where: { $0.id == targetID }) {
            let entry = activeLeases.remove(at: existingIdx)
            activeLeases.append(entry)
            return
        }

        while activeLeases.count >= maxConcurrentPlayers {
            let oldest = activeLeases.removeFirst()
            oldest.host?.suspendFromPoolEviction()
        }

        activeLeases.append(Lease(id: targetID, host: host))
    }

    fileprivate func releaseLease(for host: LoopingAnimationHostNSView) {
        let targetID = ObjectIdentifier(host)
        activeLeases.removeAll { $0.id == targetID || $0.host == nil }
    }

    public func suspendAll() {
        let current = activeLeases
        activeLeases.removeAll()
        for entry in current {
            entry.host?.suspendFromPoolEviction()
        }
    }

    private func pruneDeallocated() {
        activeLeases.removeAll { $0.host == nil }
    }
}

/// Hardware-accelerated, zero-idle-CPU silent looping animation player for Telegram MP4 animations (`messageAnimation`),
/// `@gif` inline query previews, animated `.gif` / `.webp` files, and video stickers.
///
/// Governed by `MediaPlayerPool.shared` (max 4 simultaneous `AVQueuePlayer`s) and tears down `AVPlayerItem` +
/// `IOSurface` buffers immediately in `.onDisappear` (`player.pause(); player.replaceCurrentItem(with: nil)`).
public struct NativeLoopingGifView: View {
    public let localFileURL: URL?
    public let remoteStreamURL: URL?
    public let minithumbnailData: Data?
    public let fallbackThumbnailURL: URL?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let contentMode: ContentMode
    public let isTransparentSticker: Bool
    public let isPaused: Bool
    public let showsGifBadge: Bool
    public let hasSpoiler: Bool
    public let intrinsicPixelSize: CGSize?
    public let maxBubbleWidth: CGFloat
    public let maxBubbleHeight: CGFloat
    public let cornerRadius: CGFloat
    public let onRequestDownload: (() -> Void)?

    @State private var isVisibleOnScreen = false
    @State private var isHovered = false
    @State private var isSpoilerRevealed = false
    @State private var cachedRemoteGifURL: URL?
    @State private var asyncBackdropImage: NSImage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        localFileURL: URL?,
        remoteStreamURL: URL? = nil,
        minithumbnailData: Data? = nil,
        fallbackThumbnailURL: URL? = nil,
        contentMode: ContentMode = .fill,
        isTransparentSticker: Bool = false,
        isPaused: Bool = false,
        showsGifBadge: Bool = false,
        hasSpoiler: Bool = false,
        intrinsicPixelSize: CGSize? = nil,
        maxBubbleWidth: CGFloat = 320,
        maxBubbleHeight: CGFloat = 280,
        cornerRadius: CGFloat = 0,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.localFileURL = localFileURL
        self.remoteStreamURL = remoteStreamURL
        self.minithumbnailData = minithumbnailData
        self.fallbackThumbnailURL = fallbackThumbnailURL
        self.contentMode = contentMode
        self.isTransparentSticker = isTransparentSticker
        self.isPaused = isPaused
        self.showsGifBadge = showsGifBadge
        self.hasSpoiler = hasSpoiler
        self.intrinsicPixelSize = intrinsicPixelSize
        self.maxBubbleWidth = maxBubbleWidth
        self.maxBubbleHeight = maxBubbleHeight
        self.cornerRadius = cornerRadius
        self.onRequestDownload = onRequestDownload
    }

    private var fittedIntrinsicSize: CGSize? {
        guard let px = intrinsicPixelSize, px.width > 0, px.height > 0 else { return nil }
        let ratio = min(max(px.width / px.height, 0.48), 2.35)

}
}
