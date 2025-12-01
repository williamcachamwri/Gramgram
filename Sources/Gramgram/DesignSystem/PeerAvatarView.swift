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


}
