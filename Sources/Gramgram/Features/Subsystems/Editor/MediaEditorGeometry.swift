import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Payload used to present `PreSendMediaEditorSheet` cleanly via `.sheet(item:)` without split boolean state.
public struct MediaEditPayload: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let chatId: Int64
    public let fileURLs: [URL]
    public let initialCaption: String
    public let replyToMessageId: Int64?

    public init(
        id: UUID = UUID(),
        chatId: Int64,
        fileURLs: [URL],
        initialCaption: String = "",
        replyToMessageId: Int64? = nil
    ) {
        self.id = id
        self.chatId = chatId
        self.fileURLs = fileURLs
        self.initialCaption = initialCaption
        self.replyToMessageId = replyToMessageId
    }
}

/// Aspect-ratio constraints matching `tdesktop/Telegram/SourceFiles/editor/editor_crop.cpp`.
public enum MediaCropAspectRatio: String, CaseIterable, Identifiable, Sendable {
    case free
    case original
    case square
    case fourThree
    case sixteenNine
    case threeFour

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .free: "Free"
        case .original: "Original"
        case .square: "1 : 1"
        case .fourThree: "4 : 3"
        case .sixteenNine: "16 : 9"
        case .threeFour: "3 : 4"
        }
    }

    public var symbolName: String {
        switch self {
        case .free: "crop"
        case .original: "photo"
        case .square: "square"
        case .fourThree: "rectangle"
        case .sixteenNine: "rectangle.ratio.16.to.9"
        case .threeFour: "rectangle.portrait"
        }
    }

    /// Resolves numeric width/height ratio (`nil` for unconstrained freeform crop).
    public func numericRatio(orientedImageSize: CGSize) -> CGFloat? {
        switch self {
        case .free:
            return nil
        case .original:
            guard orientedImageSize.height > 0 else { return nil }
            return orientedImageSize.width / orientedImageSize.height
        case .square:
            return 1.0
        case .fourThree:
            return 4.0 / 3.0
        case .sixteenNine:
            return 16.0 / 9.0
        case .threeFour:
            return 3.0 / 4.0
        }
    }
}

/// Immutable per-file edit adjustments shared between the live preview canvas and the CoreImage/CoreGraphics export pipeline.
public struct MediaItemAdjustments: Hashable, Sendable {
    /// Clockwise 90-degree increments in `0..<4`.
    public var quarterTurnsClockwise: Int
    public var isFlippedHorizontally: Bool
    public var aspectRatio: MediaCropAspectRatio
    /// Normalized crop rectangle within `[0, 1] x [0, 1]` of the oriented image bounds.
    public var normalizedCropRect: CGRect

    public init(
        quarterTurnsClockwise: Int = 0,
        isFlippedHorizontally: Bool = false,
        aspectRatio: MediaCropAspectRatio = .free,
        normalizedCropRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    ) {
        self.quarterTurnsClockwise = ((quarterTurnsClockwise % 4) + 4) % 4
        self.isFlippedHorizontally = isFlippedHorizontally
        self.aspectRatio = aspectRatio
        self.normalizedCropRect = MediaEditorGeometry.clampedNormalizedRect(normalizedCropRect)
    }

    public var hasGeometricTransforms: Bool {
        quarterTurnsClockwise != 0
            || isFlippedHorizontally
            || abs(normalizedCropRect.minX) > 0.001
            || abs(normalizedCropRect.minY) > 0.001
            || abs(normalizedCropRect.width - 1.0) > 0.001
            || abs(normalizedCropRect.height - 1.0) > 0.001
    }
}

/// Errors thrown during local media staging or archive packaging.
public enum MediaStagingError: LocalizedError, Sendable {
    case unreadableSource(String)
    case zipFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableSource(let name):
            "Unable to read local file “\(name)”."
        case .zipFailed(let reason):
            "Unable to pack ZIP archive: \(reason)"
        }
    }
}

/// Centralized geometry, local staging, ZIP archiving, and Display P3 CoreImage/ImageIO export engine
/// shared between `PreSendMediaEditorSheet` preview and final TDLib file upload.
public enum MediaEditorGeometry {
    private static let minimumNormalizedSpan: CGFloat = 0.12

    /// Shared `~/Library/Caches/Gramgram/staged-uploads/` directory matching `GramgramStore+Messaging`.
    public static func stagedUploadsDirectory() throws -> URL {
        let cachesRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = cachesRoot
            .appendingPathComponent("Gramgram", isDirectory: true)
            .appendingPathComponent("staged-uploads", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Immediately stages a picked, dropped, or security-scoped file URL into `~/Library/Caches/Gramgram/staged-uploads/`
    /// (normalizing macOS `\u{202F}` screenshot filenames via `GramgramStore.stageUploadFile`) and verifies a non-empty readable path.

}
