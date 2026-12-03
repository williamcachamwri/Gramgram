import Foundation
import SwiftUI

/// Selective 4-corner continuous radii for standalone (`18pt` all around) vs captioned (`18pt` top, `0pt`
/// bottom) media cards.
public struct MediaBubbleCornerRadii: Equatable, Hashable, Sendable {
    public var topLeading: CGFloat
    public var topTrailing: CGFloat
    public var bottomLeading: CGFloat
    public var bottomTrailing: CGFloat

    public init(
        topLeading: CGFloat = 18,
        topTrailing: CGFloat = 18,
        bottomLeading: CGFloat = 18,
        bottomTrailing: CGFloat = 18
    ) {
        self.topLeading = max(0, topLeading)
        self.topTrailing = max(0, topTrailing)
        self.bottomLeading = max(0, bottomLeading)
        self.bottomTrailing = max(0, bottomTrailing)
    }

    public init(uniform radius: CGFloat) {
        let clamped = max(0, radius)
        self.init(topLeading: clamped, topTrailing: clamped, bottomLeading: clamped, bottomTrailing: clamped)
    }

    public init(top: CGFloat, bottom: CGFloat) {
        self.init(topLeading: top, topTrailing: top, bottomLeading: bottom, bottomTrailing: bottom)
    }

    public var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topLeading,
            bottomLeadingRadius: bottomLeading,
            bottomTrailingRadius: bottomTrailing,
            topTrailingRadius: topTrailing,
            style: .continuous
        )
    }
}

/// Media item kind displayed inside `MediaLightboxWindowView` and `PhotoAlbumGridView`.
public enum MediaLightboxKind: String, Hashable, Codable, Sendable {
    case photo
    case animation
    case video
}

/// Value-type media payload displayed in the zoomable Lightbox viewer or multi-photo/video album mosaic.
public struct MediaLightboxItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var fileID: Int32?
    public var thumbnailFileID: Int32?
    public var kind: MediaLightboxKind
    public var localFileURL: URL?
    public var minithumbnailData: Data?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var durationSeconds: Int?
    public var hasSpoiler: Bool
    public var caption: String
    public var senderName: String?
    public var timestamp: Date?

    public init(
        id: String,
        fileID: Int32? = nil,
        thumbnailFileID: Int32? = nil,
        kind: MediaLightboxKind = .photo,
        localFileURL: URL? = nil,
        minithumbnailData: Data? = nil,
        pixelWidth: Int = 1280,
        pixelHeight: Int = 960,
        durationSeconds: Int? = nil,
        hasSpoiler: Bool = false,
        caption: String = "",
        senderName: String? = nil,
        timestamp: Date? = nil
    ) {
        self.id = id
        self.fileID = fileID
        self.thumbnailFileID = thumbnailFileID
        self.kind = kind
        self.localFileURL = localFileURL
        self.minithumbnailData = minithumbnailData
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.durationSeconds = durationSeconds
        self.hasSpoiler = hasSpoiler
        self.caption = caption
        self.senderName = senderName
        self.timestamp = timestamp
    }
}
