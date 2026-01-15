import AppKit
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
        store.countLimit = 220
        store.totalCostLimit = 24 * 1024 * 1024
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

    @concurrent
    private static func decodeDownsampledCGImage(at url: URL, maxPixelSize: Int) async -> CGImage? {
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

    /// Returns `true` when `rawTitle` has no letters or ideographs (e.g. a phone number like `+84 91 5987746` or `9070`).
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
/// authentic `peerId % 7` fallback monograms, specialized Saved/Replies/Archive icons, and online badges.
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


}
