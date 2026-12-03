import AppKit
import AVFoundation
import ImageIO
import SwiftUI

/// Specialized non-user Telegram system avatar treatments.
public enum PeerAvatarSpecialKind: String, Hashable, Codable, Sendable {
    case none
    case savedMessages
    case replies
    case archivedChats
    case deletedAccount
}

/// Fast, memory-bounded Retina avatar thumbnail cache preventing scroll flicker in virtualized chat lists.
@MainActor
public final class PeerAvatarImageCache {
    public static let shared = PeerAvatarImageCache()

    private let cache: NSCache<NSString, NSImage> = {
        let store = NSCache<NSString, NSImage>()
        store.countLimit = 1400
        store.totalCostLimit = 64 * 1024 * 1024
        return store
    }()

    private let minithumbCache: NSCache<NSNumber, NSImage> = {
        let store = NSCache<NSNumber, NSImage>()
        store.countLimit = 600
        store.totalCostLimit = 8 * 1024 * 1024
        return store
    }()

    private init() {}

    public static func pixelBucket(for pointSize: CGFloat) -> Int {
        let targetPixels = Int(ceil(pointSize * 2.0))
        return switch targetPixels {
        case ..<65: 64
        case ..<129: 128
        case ..<257: 256
        default: 512
        }
    }

    private func makeKey(url: URL, bucket: Int) -> NSString {
        "\(url.path)|\(bucket)" as NSString
    }

    public func cachedImage(for url: URL, pointSize: CGFloat) -> NSImage? {
        let bucket = Self.pixelBucket(for: pointSize)
        return cache.object(forKey: makeKey(url: url, bucket: bucket))
    }

    /// `tdesktop` `0.0ms` Frame-0 avatar cache hit: Returns in-RAM `NSImage` immediately, or for compact TDLib
    /// `photo.small` JPEGs (`<= 96pt`) already on local SSD.
    public func cachedOrImmediateSmallAvatar(for url: URL, pointSize: CGFloat) -> NSImage? {
        let bucket = Self.pixelBucket(for: pointSize)
        let key = makeKey(url: url, bucket: bucket)
        if let existing = cache.object(forKey: key) {
            return existing
        }
        guard pointSize <= 96 else { return nil }
        guard let cgImage = Self.decodeDownsampledCGImageSync(at: url, maxPixelSize: bucket) else {
            return nil
        }
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        let estimatedBytes = cgImage.bytesPerRow * cgImage.height
        cache.setObject(nsImage, forKey: key, cost: max(estimatedBytes, 1024))
        return nsImage
    }

    public func cachedMinithumbnail(peerID: Int64, data: Data) -> NSImage? {
        if peerID != 0, let hit = minithumbCache.object(forKey: NSNumber(value: peerID)) {
            return hit
        }
        guard let decoded = NSImage(data: data) else { return nil }
        if peerID != 0 {
            minithumbCache.setObject(decoded, forKey: NSNumber(value: peerID), cost: max(data.count * 4, 512))
        }
        return decoded
    }

    public func loadThumbnail(from url: URL, pointSize: CGFloat) async -> NSImage? {
        let bucket = Self.pixelBucket(for: pointSize)
        let key = makeKey(url: url, bucket: bucket)
        if let existing = cache.object(forKey: key) {
            return existing
        }

        guard let cgImage = await Self.decodeDownsampledCGImage(at: url, maxPixelSize: bucket) else {
            return nil
        }

        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        let estimatedBytes = cgImage.bytesPerRow * cgImage.height
        cache.setObject(nsImage, forKey: key, cost: max(estimatedBytes, 1024))
        return nsImage
    }

    nonisolated private static func decodeDownsampledCGImageSync(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
    }

    @concurrent
    private static func decodeDownsampledCGImage(at url: URL, maxPixelSize: Int) async -> CGImage? {
        decodeDownsampledCGImageSync(at: url, maxPixelSize: maxPixelSize)
    }
}

/// Pure monogram extraction utility handling Latin, Cyrillic, CJK, and emoji grapheme clusters cleanly.
public enum PeerAvatarMonogram {
    /// Produces a 1–2 grapheme monogram from a peer display title.
    public static func initials(from rawTitle: String) -> String {
        let trimmed = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@#"))
        guard trimmed.isEmpty == false else { return "?" }

        let words = trimmed
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }

        if words.count >= 2,
           let firstChar = firstMeaningfulGrapheme(in: words[0]),
           let lastChar = firstMeaningfulGrapheme(in: words[words.count - 1]) {
            if containsNonASCIIPictographOrCJK(firstChar) {
                return String(firstChar).uppercased()
            }
            return "\(firstChar)\(lastChar)".uppercased()
        }

        if let first = firstMeaningfulGrapheme(in: trimmed) {
            if containsNonASCIIPictographOrCJK(first) {
                return String(first)
            }
            let chars = Array(trimmed)
            if chars.count >= 2, chars[1].isLetter || chars[1].isNumber {
                return String(chars[0...1]).uppercased()
            }
            return String(first).uppercased()
        }

        return String(trimmed.prefix(1)).uppercased()
    }

    /// Returns `true` when `rawTitle` has no letters or ideographs (e.g. a phone number like `+84 91 5987746`
    /// or `9070`).
    public static func prefersSilhouetteIcon(for rawTitle: String) -> Bool {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        for ch in trimmed {
            if ch.isLetter || containsNonASCIIPictographOrCJK(ch) {
                return false
            }
        }
        return true
    }

    private static func firstMeaningfulGrapheme(in word: String) -> Character? {
        word.first(where: { $0.isLetter || $0.isNumber }) ?? word.first
    }

    private static func containsNonASCIIPictographOrCJK(_ character: Character) -> Bool {
        for scalar in character.unicodeScalars {
            if scalar.properties.isEmojiPresentation || scalar.value >= 0x2E80 {
                return true
            }
        }
        return false
    }
}

/// Crisp circular Telegram peer avatar rendering downloaded TDLib avatar `URL`s, `minithumbnail` previews,
/// `peerId % 7` fallback monograms, specialized Saved/Replies/Archive icons, and online badges.
public struct PeerAvatarView: View {
    public let peerID: Int64
    public let title: String
    public let avatarURL: URL?
    public let minithumbnailData: Data?
    public let size: CGFloat
    public let isOnline: Bool
    public let specialKind: PeerAvatarSpecialKind
    public let overridePalette: TelegramPeerColor?
    public let customSymbolName: String?
    public let badgeCutoutColor: Color
    public let isDecorative: Bool

    @State private var loadedImage: NSImage?
    @State private var loadedURL: URL?

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Creates a real TDLib peer avatar view.
    public init(
        peerID: Int64 = 0,
        title: String,
        avatarURL: URL? = nil,
        minithumbnailData: Data? = nil,
        size: CGFloat = 36,
        isOnline: Bool = false,
        specialKind: PeerAvatarSpecialKind = .none,
        overridePalette: TelegramPeerColor? = nil,
        customSymbolName: String? = nil,
        badgeCutoutColor: Color = GramgramPalette.windowBackground,
        isDecorative: Bool = true
    ) {
        self.peerID = peerID
        self.title = title
        self.avatarURL = avatarURL
        self.minithumbnailData = minithumbnailData
        self.size = size
        self.isOnline = isOnline
        self.specialKind = specialKind
        self.overridePalette = overridePalette
        self.customSymbolName = customSymbolName
        self.badgeCutoutColor = badgeCutoutColor
        self.isDecorative = isDecorative
    }

    /// Convenience initializer constructing a `PeerAvatarView` directly from a TDLib `DialogSummary`.
    public init(
        dialog: DialogSummary,
        avatarURL: URL? = nil,
        size: CGFloat = 36,
        badgeCutoutColor: Color = GramgramPalette.windowBackground,
        isDecorative: Bool = true
    ) {
        let special: PeerAvatarSpecialKind = switch dialog.kind {
        case .savedMessages: .savedMessages
        case .replies: .replies
        default: .none
        }
        self.init(
            peerID: dialog.peerId,
            title: dialog.title,
            avatarURL: avatarURL ?? dialog.avatarLocalURL,
            minithumbnailData: dialog.avatarMinithumbnail?.jpegData,
            size: size,
            isOnline: dialog.presence.isOnlineIndicatorVisible,
            specialKind: special,
            overridePalette: TelegramPeerColor(slot: dialog.colorSlot),
            badgeCutoutColor: badgeCutoutColor,
            isDecorative: isDecorative
        )
    }

    /// Convenience constructor for the Sidebar's Archived Chats row icon.
    public static func archivedChats(
        size: CGFloat = 36,
        isDecorative: Bool = true
    ) -> PeerAvatarView {
        PeerAvatarView(
            peerID: 0,
            title: "Archived Chats",
            size: size,
            specialKind: .archivedChats,
            isDecorative: isDecorative
        )
    }

    private var resolvedSpecialKind: PeerAvatarSpecialKind {
        if specialKind != .none {
            return specialKind
        }
        // Automatic Telegram Replies chat recognition (`1271266957` / `708513`)
        let normalizedID = peerID == .min ? 0 : abs(peerID)
        if normalizedID == 1_271_266_957 || normalizedID == 708_513 {
            return .replies
        }
        return .none
    }

    public var body: some View {
        let highContrast = contrast == .increased
        let effectiveImage: NSImage? = if let avatarURL {
            if loadedURL == avatarURL, let loadedImage {
                loadedImage
            } else {
                PeerAvatarImageCache.shared.cachedOrImmediateSmallAvatar(for: avatarURL, pointSize: size)
            }
        } else {
            nil
        }

        ZStack(alignment: .bottomTrailing) {
            avatarCircle(effectiveImage: effectiveImage, highContrast: highContrast)
                .frame(width: size, height: size)

            if isOnline && resolvedSpecialKind == .none {
                onlineBadge(highContrast: highContrast)
            }
        }
        .task(id: AvatarLoadTaskID(url: avatarURL, bucket: PeerAvatarImageCache.pixelBucket(for: size))) {
            guard let avatarURL else {
                loadedImage = nil
                loadedURL = nil
                return
            }
            if let syncHit = PeerAvatarImageCache.shared.cachedOrImmediateSmallAvatar(for: avatarURL, pointSize: size) {
                if loadedURL != avatarURL {
                    loadedImage = syncHit
                    loadedURL = avatarURL
                }
                return
            }
            if let decoded = await PeerAvatarImageCache.shared.loadThumbnail(from: avatarURL, pointSize: size) {
                withAnimation(GramgramMotion.resolved(.easeOut(duration: 0.14), reduceMotion: reduceMotion)) {
                    loadedImage = decoded
                    loadedURL = avatarURL
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(isDecorative)
        .accessibilityLabel(accessibilitySummary)
    }

    @ViewBuilder
    private func avatarCircle(effectiveImage: NSImage?, highContrast: Bool) -> some View {
        let kind = resolvedSpecialKind

        ZStack {
            if kind != .none {
                specializedBackground(for: kind, highContrast: highContrast)
            } else if let effectiveImage {
                Image(nsImage: effectiveImage)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFill()
            } else if let minithumbnailData,
                      let miniImage = PeerAvatarImageCache.shared.cachedMinithumbnail(peerID: peerID, data: minithumbnailData)
            {
                Image(nsImage: miniImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .blur(radius: max(2, size * 0.06))
            } else {
                monogramFallback(highContrast: highContrast)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle()
                .strokeBorder(
                    highContrast ? GramgramPalette.primaryLabel.opacity(0.35) : Color.primary.opacity(0.08),
                    lineWidth: highContrast ? 1.0 : 0.5
                )
        }
    }

    @ViewBuilder
    private func specializedBackground(for kind: PeerAvatarSpecialKind, highContrast: Bool) -> some View {
        let config: (stops: [Color], symbol: String) = switch kind {
        case .savedMessages:
            (
                TelegramPeerColor.blue.monogramGradientStops(highContrast: highContrast),
                "bookmark.fill"
            )
        case .replies:
            (
                TelegramPeerColor.cyan.monogramGradientStops(highContrast: highContrast),
                "arrowshape.turn.up.left.fill"
            )
        case .archivedChats:
            (
                highContrast
                    ? [Color(red: 0.36, green: 0.40, blue: 0.46), Color(red: 0.24, green: 0.28, blue: 0.34)]
                    : [Color(red: 0.54, green: 0.59, blue: 0.66), Color(red: 0.39, green: 0.44, blue: 0.51)],
                "archivebox.fill"
            )
        case .deletedAccount:
            (
                TelegramPeerColor.violet.monogramGradientStops(highContrast: highContrast),
                "person.slash.fill"
            )
        case .none:
            (
                TelegramPeerColor.blue.monogramGradientStops(highContrast: highContrast),
                "person.fill"
            )
        }

        Circle()
            .fill(
                LinearGradient(
                    colors: config.stops,
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                Image(systemName: config.symbol)
                    .font(.system(size: round(size * 0.42), weight: .semibold))
                    .foregroundStyle(.white)
            }
    }

    private func monogramFallback(highContrast: Bool) -> some View {
        let usesAppleSilhouette = customSymbolName == nil && PeerAvatarMonogram.prefersSilhouetteIcon(for: title)
        let peerColor = overridePalette ?? TelegramPeerColor(peerID: peerID)
        let stops: [Color] = if usesAppleSilhouette {
            highContrast
                ? [Color(red: 0.36, green: 0.36, blue: 0.41), Color(red: 0.28, green: 0.28, blue: 0.33)]
                : [Color(red: 0.44, green: 0.44, blue: 0.50), Color(red: 0.35, green: 0.35, blue: 0.40)]
        } else {
            peerColor.monogramGradientStops(highContrast: highContrast)
        }
        let monogram = PeerAvatarMonogram.initials(from: title)

        return Circle()
            .fill(
                LinearGradient(
                    colors: stops,
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                if let customSymbolName {
                    Image(systemName: customSymbolName)
                        .font(.system(size: round(size * 0.42), weight: .semibold))
                        .foregroundStyle(.white)
                } else if usesAppleSilhouette {
                    Image(systemName: "person.fill")
                        .font(.system(size: round(size * 0.50), weight: .semibold))
                        .foregroundStyle(.white)
                        .offset(y: size * 0.06)
                } else {
                    Text(monogram)
                        .font(.system(size: round(size * 0.38), weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            }
    }

    private func onlineBadge(highContrast: Bool) -> some View {
        let dotDiameter = min(14, max(8, round(size * 0.28)))
        let cutoutWidth = max(1.5, round(size * 0.055))

        return Circle()
            .fill(GramgramPalette.onlineIndicator)
            .frame(width: dotDiameter, height: dotDiameter)
            .overlay {
                Circle()
                    .strokeBorder(badgeCutoutColor, lineWidth: cutoutWidth)
            }
            .overlay {
                if highContrast {
                    Circle()
                        .strokeBorder(GramgramPalette.primaryLabel.opacity(0.6), lineWidth: 0.75)
                }
            }
    }

    private var accessibilitySummary: String {
        switch resolvedSpecialKind {
        case .savedMessages:
            return "Saved Messages"
        case .replies:
            return "Replies"
        case .archivedChats:
            return "Archived Chats"
        case .deletedAccount:
            return "Deleted Account"
        case .none:
            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = cleanTitle.isEmpty ? "Contact" : cleanTitle
            return isOnline ? "\(base), online" : base
        }
    }
}

private struct AvatarLoadTaskID: Equatable {
    let url: URL?
    let bucket: Int
}

/// Seamless muted `AVPlayerLooper` circular video avatar (`chatPhoto.animation` / `profilePhoto.animation` `.mp4`).
public struct LoopingVideoProfileAvatarView: NSViewRepresentable {
    public let videoURL: URL

    public init(videoURL: URL) {
        self.videoURL = videoURL
    }

    public final class LoopingAvatarContainerNSView: NSView {
        var currentURL: URL?
        var queuePlayer: AVQueuePlayer?
        var playerLooper: AVPlayerLooper?
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            nil
        }

        public override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }

        func configure(with url: URL) {
            guard currentURL != url else { return }
            currentURL = url
            queuePlayer?.pause()
            playerLooper?.disableLooping()

            let item = AVPlayerItem(url: url)
            let qp = AVQueuePlayer(playerItem: item)
            qp.isMuted = true
            qp.preventsDisplaySleepDuringVideoPlayback = false
            let looper = AVPlayerLooper(player: qp, templateItem: item)
            playerLayer.player = qp
            self.queuePlayer = qp
            self.playerLooper = looper
            qp.play()
        }

        deinit {
            queuePlayer?.pause()
        }
    }

    public func makeNSView(context: Context) -> LoopingAvatarContainerNSView {
        let view = LoopingAvatarContainerNSView()
        view.configure(with: videoURL)
        return view
    }

    public func updateNSView(_ nsView: LoopingAvatarContainerNSView, context: Context) {
        nsView.configure(with: videoURL)
    }
}
