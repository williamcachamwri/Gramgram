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
    public static func stageReadableMediaFile(_ sourceURL: URL) throws -> URL {
        let staged = try GramgramStore.stageUploadFile(sourceURL)
        let stagedPath = staged.path(percentEncoded: false)
        guard stagedPath.isEmpty == false,
              FileManager.default.isReadableFile(atPath: stagedPath)
        else {
            throw MediaStagingError.unreadableSource(sourceURL.lastPathComponent)
        }
        return staged
    }

    /// Packs one or more files into a real `.zip` archive inside `~/Library/Caches/Gramgram/staged-uploads/`
    /// using macOS's `/usr/bin/ditto -c -k --sequesterRsrc` off `@MainActor`.
    public static func packFilesIntoZipArchive(_ urls: [URL]) async throws -> URL {
        guard urls.isEmpty == false else {
            throw MediaStagingError.zipFailed("No attachments selected.")
        }

        let stagedInputs = try urls.map { try stageReadableMediaFile($0) }
        return try await Task.detached(priority: .userInitiated) {
            let stagingRoot = try stagedUploadsDirectory()
            let bundleDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("GramgramZip-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: bundleDir, withIntermediateDirectories: true)
            defer {
                try? FileManager.default.removeItem(at: bundleDir)
            }

            var usedNames: Set<String> = []
            for inputURL in stagedInputs {
                let rawName = inputURL.lastPathComponent.isEmpty ? "file" : inputURL.lastPathComponent
                var targetName = rawName
                var suffix = 2
                while usedNames.contains(targetName.lowercased()) {
                    let stem = (rawName as NSString).deletingPathExtension
                    let ext = (rawName as NSString).pathExtension
                    targetName = ext.isEmpty ? "\(stem) (\(suffix))" : "\(stem) (\(suffix)).\(ext)"
                    suffix += 1
                }
                usedNames.insert(targetName.lowercased())
                try FileManager.default.copyItem(
                    at: inputURL,
                    to: bundleDir.appendingPathComponent(targetName, isDirectory: false)
                )
            }

            let archiveFolder = stagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: archiveFolder, withIntermediateDirectories: true)
            let archiveBaseName: String = if stagedInputs.count == 1 {
                stagedInputs[0].deletingPathExtension().lastPathComponent
            } else {
                "Archive"
            }
            let safeStem = archiveBaseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Archive"
                : archiveBaseName
            let zipURL = archiveFolder.appendingPathComponent("\(safeStem).zip", isDirectory: false)

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = [
                "-c",
                "-k",
                "--sequesterRsrc",
                bundleDir.path(percentEncoded: false),
                zipURL.path(percentEncoded: false)
            ]
            let stderrPipe = Pipe()
            process.standardError = stderrPipe
            try process.run()
            process.waitUntilExit()

            let zipPath = zipURL.path(percentEncoded: false)
            guard process.terminationStatus == 0,
                  zipPath.isEmpty == false,
                  FileManager.default.isReadableFile(atPath: zipPath)
            else {
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? "ditto exited with status \(process.terminationStatus)"
                throw MediaStagingError.zipFailed(errText)
            }
            return zipURL
        }.value
    }

    /// Returns pixel dimensions after applying 90-degree quarter-turn rotations.
    public static func orientedImageSize(for rawPixelSize: CGSize, quarterTurnsClockwise: Int) -> CGSize {
        let turns = ((quarterTurnsClockwise % 4) + 4) % 4
        if turns % 2 == 1 {
            return CGSize(width: rawPixelSize.height, height: rawPixelSize.width)
        }
        return rawPixelSize
    }

    /// Fits the oriented image into `stageBounds` with uniform aspect scaling and centered origin.
    public static func fittedImageRect(orientedImageSize: CGSize, in stageBounds: CGRect) -> CGRect {
        guard orientedImageSize.width > 0,
              orientedImageSize.height > 0,
              stageBounds.width > 0,
              stageBounds.height > 0
        else {
            return stageBounds
        }
        let scale = min(
            stageBounds.width / orientedImageSize.width,
            stageBounds.height / orientedImageSize.height
        )
        let width = orientedImageSize.width * scale
        let height = orientedImageSize.height * scale
        return CGRect(
            x: stageBounds.midX - width * 0.5,
            y: stageBounds.midY - height * 0.5,
            width: width,
            height: height
        )
    }

    /// Maps a normalized crop rect (`[0,1]^2`) onto stage coordinates inside `fittedRect`.
    public static func cropOverlayRect(normalizedCropRect: CGRect, in fittedRect: CGRect) -> CGRect {
        let clamped = clampedNormalizedRect(normalizedCropRect)
        return CGRect(
            x: fittedRect.minX + clamped.minX * fittedRect.width,
            y: fittedRect.minY + clamped.minY * fittedRect.height,
            width: clamped.width * fittedRect.width,
            height: clamped.height * fittedRect.height
        )
    }

    /// Clamps a normalized crop rectangle safely inside `[0, 1] x [0, 1]`.
    public static func clampedNormalizedRect(_ rect: CGRect) -> CGRect {
        let width = min(max(rect.width, minimumNormalizedSpan), 1.0)
        let height = min(max(rect.height, minimumNormalizedSpan), 1.0)
        let minX = min(max(rect.minX, 0.0), 1.0 - width)
        let minY = min(max(rect.minY, 0.0), 1.0 - height)
        return CGRect(x: minX, y: minY, width: width, height: height)
    }

    /// Computes a centered normalized crop rect matching `aspectRatio` for the given oriented image dimensions.
    public static func aspectConstrainedNormalizedRect(
        aspectRatio: MediaCropAspectRatio,
        orientedImageSize: CGSize,
        around currentRect: CGRect
    ) -> CGRect {
        guard let targetRatio = aspectRatio.numericRatio(orientedImageSize: orientedImageSize),
              orientedImageSize.width > 0,
              orientedImageSize.height > 0
        else {
            return clampedNormalizedRect(currentRect)
        }

        let imageRatio = orientedImageSize.width / orientedImageSize.height
        let normalizedRatio = targetRatio / imageRatio
        let center = CGPoint(x: currentRect.midX, y: currentRect.midY)

        var width = currentRect.width
        var height = width / normalizedRatio
        if height > 1.0 {
            height = 1.0
            width = height * normalizedRatio
        }
        if width > 1.0 {
            width = 1.0
            height = width / normalizedRatio
        }
        if width < minimumNormalizedSpan {
            width = minimumNormalizedSpan
            height = min(1.0, width / normalizedRatio)
        }
        if height < minimumNormalizedSpan {
            height = minimumNormalizedSpan
            width = min(1.0, height * normalizedRatio)
        }

        let candidate = CGRect(
            x: center.x - width * 0.5,
            y: center.y - height * 0.5,
            width: width,
            height: height
        )
        return clampedNormalizedRect(candidate)
    }

    /// Inspects whether a local file URL is a static raster image that supports interactive crop and rotation.
    public static func isRasterImageFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard ext != "gif" else { return false }
        if let type = UTType(filenameExtension: ext) {
            return type.conforms(to: .image)
        }
        return ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "bmp"].contains(ext)
    }

    /// Renders a live `NSImage` reflecting `adjustments` for the Compact Card preview.
    public static func renderPreviewCGImage(from sourceURL: URL, adjustments: MediaItemAdjustments) -> CGImage? {
        let outputSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let baseCGImage: CGImage? = {
            if let ciImage = CIImage(contentsOf: sourceURL, options: [.applyOrientationProperty: true]) {
                let ciContext = CIContext(options: [.workingColorSpace: outputSpace, .outputColorSpace: outputSpace])
                if let cg = ciContext.createCGImage(ciImage, from: ciImage.extent, format: .RGBA8, colorSpace: outputSpace) {
                    return cg
                }
            }
            if let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) {
                return CGImageSourceCreateImageAtIndex(src, 0, nil)
            }
            return nil
        }()

        guard let baseImage = baseCGImage else { return nil }
        guard adjustments.hasGeometricTransforms else { return baseImage }

        let rawSize = CGSize(width: baseImage.width, height: baseImage.height)
        let turns = ((adjustments.quarterTurnsClockwise % 4) + 4) % 4
        let orientedSize = orientedImageSize(for: rawSize, quarterTurnsClockwise: turns)
        let orientedWidth = max(1, Int(orientedSize.width.rounded()))
        let orientedHeight = max(1, Int(orientedSize.height.rounded()))

        guard let context = CGContext(
            data: nil,
            width: orientedWidth,
            height: orientedHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: outputSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return baseImage
        }

        context.interpolationQuality = .high
        context.translateBy(x: CGFloat(orientedWidth) * 0.5, y: CGFloat(orientedHeight) * 0.5)
        if adjustments.isFlippedHorizontally {
            context.scaleBy(x: -1.0, y: 1.0)
        }
        let radians = -CGFloat(turns) * (.pi * 0.5)
        context.rotate(by: radians)
        context.draw(
            baseImage,
            in: CGRect(
                x: -rawSize.width * 0.5,
                y: -rawSize.height * 0.5,
                width: rawSize.width,
                height: rawSize.height
            )
        )

        guard let orientedCGImage = context.makeImage() else {
            return baseImage
        }

        let clamped = clampedNormalizedRect(adjustments.normalizedCropRect)
        let pixelCropRect = CGRect(
            x: (clamped.minX * CGFloat(orientedCGImage.width)).rounded(.down),
            y: (clamped.minY * CGFloat(orientedCGImage.height)).rounded(.down),
            width: max(1, (clamped.width * CGFloat(orientedCGImage.width)).rounded()),
            height: max(1, (clamped.height * CGFloat(orientedCGImage.height)).rounded())
        ).intersection(CGRect(x: 0, y: 0, width: orientedCGImage.width, height: orientedCGImage.height))

        return orientedCGImage.cropping(to: pixelCropRect) ?? orientedCGImage
    }

    /// Exports a cropped/rotated/flipped Display P3 or sRGB raster image into `~/Library/Caches/Gramgram/staged-uploads/`
    /// via `CIContext` + `CGImageDestinationCreateWithURL` (`UTType.png`), falling back cleanly to the verified staged
    /// original file whenever unedited or if bitmap conversion fails.
    public static func renderAdjustedImageIfNeeded(
        sourceURL: URL,
        adjustments: MediaItemAdjustments,
        compressAsJPEG: Bool = false
    ) throws -> URL {
        let stagedSource = try stageReadableMediaFile(sourceURL)
        guard isRasterImageFile(stagedSource), adjustments.hasGeometricTransforms else {
            return stagedSource
        }

        guard let finalCGImage = renderPreviewCGImage(from: stagedSource, adjustments: adjustments) else {
            return stagedSource
        }

        let stagingRoot = try stagedUploadsDirectory()
        let editFolder = stagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: editFolder, withIntermediateDirectories: true)

        let baseStem = stagedSource.deletingPathExtension().lastPathComponent
        let safeStem = baseStem.isEmpty ? "image" : baseStem
        let destinationURL = editFolder.appendingPathComponent("\(safeStem).png", isDirectory: false)

        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return stagedSource
        }

        CGImageDestinationAddImage(destination, finalCGImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return stagedSource
        }

        let destPath = destinationURL.path(percentEncoded: false)
        let byteSize = (try? destinationURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard destPath.isEmpty == false,
              FileManager.default.isReadableFile(atPath: destPath),
              byteSize > 0
        else {
            return stagedSource
        }

        return destinationURL
    }
}
