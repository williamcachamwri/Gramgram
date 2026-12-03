import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

/// Global coordinator capping simultaneously animating full-size stickers (`.webm` & `.tgs`) across chat and pickers
/// to **18** active slots in LRU order so CPU and memory remain ultra-low during 120fps scrolling.
@MainActor
public final class StickerAnimationBudget {
    public static let shared = StickerAnimationBudget()

    public let maxActiveAnimations: Int = 18

    private struct Entry {
        let tokenID: UUID
        let onEvict: @MainActor () -> Void
    }

    private var activeEntries: [Entry] = []

    private init() {}

    public func requestSlot(tokenID: UUID, onEvict: @escaping @MainActor () -> Void) {
        if let idx = activeEntries.firstIndex(where: { $0.tokenID == tokenID }) {
            let existing = activeEntries.remove(at: idx)
            activeEntries.append(existing)
            return
        }
        while activeEntries.count >= maxActiveAnimations {
            let oldest = activeEntries.removeFirst()
            oldest.onEvict()
        }
        activeEntries.append(Entry(tokenID: tokenID, onEvict: onEvict))
    }

    public func releaseSlot(tokenID: UUID) {
        activeEntries.removeAll { $0.tokenID == tokenID }
    }
}

/// Decoded compact `.webm` sticker clip (`maxPixelSize: 220`, max `48` frames) cached on disk as an animated GIF/APNG.
public struct WebmDecodedClipResult: Sendable, Equatable {
    public let cachedAnimatedImageURL: URL?
    public let firstFrameSize: CGSize
}

/// Native macOS `.webm` (Matroska EBML + VP9 + `BlockAdditions` Alpha) video sticker decoder & disk cacher.
///
/// 1. Checks `~/Library/Caches/Gramgram/webm-cache/<hash>.gif` in O(1).
/// 2. Parses Matroska EBML `TrackEntry` + `SimpleBlock` (`0xA3`) & `BlockGroup` (`0xA0` + `BlockAdditions` `0x75A1` alpha)
///    off `@MainActor` and decodes via `VideoToolbox` (`VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)`
///    + `VTDecompressionSession`) into a downsampled (`maxPixelSize: 220`) transparent animated `.gif` in `Caches`.
/// 3. Falls back cleanly to `ffmpeg` CLI if installed when a discrete-GPU Mac lacks hardware/supplemental VP9 in VideoToolbox.
public enum WebmStickerDecoder {
    private static let cacheSubdirectory = "Gramgram/webm-cache"
    private nonisolated(unsafe) static let resolvedURLCache: NSCache<NSString, NSURL> = {
        let c = NSCache<NSString, NSURL>()
        c.countLimit = 96
        return c
    }()

    /// O(1) memory-only lookup returning a previously decoded animated `.gif` URL without disk syscalls.
    public static func cachedAnimatedURL(for webmURL: URL?) -> URL? {
        guard let webmURL else { return nil }
        return resolvedURLCache.object(forKey: webmURL.path as NSString) as URL?
    }

    /// Decodes compact RGBA `.webm` VP9+Alpha frames directly in RAM with **zero disk GIF encoding**
    /// (`1:1 tdesktop` `Data::CustomEmojiManager` sprite ring for 120fps Premium Custom Emojis).
    @concurrent
    public static func decodeSpriteFramesInMemoryAsync(
        webmURL: URL,
        maxDimension: Int = 56,
        maxFrames: Int = 36
    ) async -> (frames: [CGImage], frameDelay: Double)? {
        guard !Task.isCancelled, FileManager.default.fileExists(atPath: webmURL.path) else {
            return nil
        }
        guard let decoded = decodeViaVideoToolbox(
            webmURL: webmURL,
            maxDimension: maxDimension,
            maxFrames: maxFrames
        ), !decoded.frames.isEmpty else {
            return nil
        }
        return (decoded.frames, max(0.025, min(decoded.frameDelay, 0.10)))
    }

    @concurrent
    public static func resolvePlayableAnimatedAssetAsync(webmURL: URL) async -> WebmDecodedClipResult? {
        if let warm = resolvedURLCache.object(forKey: webmURL.path as NSString) as URL? {
            return WebmDecodedClipResult(cachedAnimatedImageURL: warm, firstFrameSize: CGSize(width: 220, height: 220))
        }
        guard !Task.isCancelled, FileManager.default.fileExists(atPath: webmURL.path) else {
            return nil
        }

        let cacheURL = diskCacheFileURL(for: webmURL)
        if FileManager.default.fileExists(atPath: cacheURL.path) {
            resolvedURLCache.setObject(cacheURL as NSURL, forKey: webmURL.path as NSString)
            return WebmDecodedClipResult(
                cachedAnimatedImageURL: cacheURL,
                firstFrameSize: CGSize(width: 220, height: 220)
            )
        }

        guard !Task.isCancelled else { return nil }

        // Attempt 1: Native VideoToolbox EBML + VP9 (+ Alpha BlockAdditions) decode
        if let decodedFrames = decodeViaVideoToolbox(webmURL: webmURL, maxDimension: 220, maxFrames: 48),
           !decodedFrames.frames.isEmpty,
           writeAnimatedGIF(frames: decodedFrames.frames, frameDelay: decodedFrames.frameDelay, to: cacheURL)
        {
            resolvedURLCache.setObject(cacheURL as NSURL, forKey: webmURL.path as NSString)
            return WebmDecodedClipResult(
                cachedAnimatedImageURL: cacheURL,
                firstFrameSize: CGSize(width: decodedFrames.width, height: decodedFrames.height)
            )
        }

        guard !Task.isCancelled else { return nil }

        // Attempt 2: Optional `ffmpeg` CLI fallback (if present in standard macOS paths)
        if transcodeViaFFmpegIfInstalled(webmURL: webmURL, outputGifURL: cacheURL) {
            resolvedURLCache.setObject(cacheURL as NSURL, forKey: webmURL.path as NSString)
            return WebmDecodedClipResult(
                cachedAnimatedImageURL: cacheURL,
                firstFrameSize: CGSize(width: 220, height: 220)
            )
        }

        return nil
    }

    private nonisolated static func diskCacheFileURL(for sourceURL: URL) -> URL {
        let cachesRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = cachesRoot.appendingPathComponent(cacheSubdirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let attrs = try? FileManager.default.attributesOfItem(atPath: sourceURL.path)
        let byteSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let digest = SHA256.hash(data: Data("\(sourceURL.path):\(byteSize):v1".utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent("\(hex).gif")
    }

    // MARK: - Minimal Matroska / WebM EBML Demuxer + VideoToolbox VP9 Decoder

    private struct RawWebmPacket {
        let ptsMs: Int64
        let vp9Payload: Data
        let alphaPayload: Data?
    }

    private final class DecodedFrameCollector: @unchecked Sendable {
        var pixelBuffers: [CVPixelBuffer] = []
    }

    private nonisolated static func decodeViaVideoToolbox(
        webmURL: URL,
        maxDimension: Int,
        maxFrames: Int
    ) -> (frames: [CGImage], frameDelay: Double, width: Int, height: Int)? {
        VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)

        guard let data = try? Data(contentsOf: webmURL), data.count > 32 else {
            return nil
        }

        let parsed = parseMatroskaVP9(data: data)
        guard !parsed.packets.isEmpty, parsed.width > 0, parsed.height > 0 else {
            return nil
        }

        let vpcC = parsed.codecPrivate.flatMap { raw -> Data? in
            if raw.count >= 8 {
                var full = Data([0x01, 0x00, 0x00, 0x00])
                full.append(raw)
                return full
            }
            return nil
        } ?? Data([0x01, 0x00, 0x00, 0x00, 0x00, 0x1F, 0x82, 0x01, 0x01, 0x01, 0x00, 0x00])

        let atoms: [CFString: Any] = ["vpcC" as CFString: vpcC as CFData]
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: atoms as CFDictionary
        ]

        var colorFormatDesc: CMVideoFormatDescription?
        let fmtStatus = CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: kCMVideoCodecType_VP9,
            width: parsed.width,
            height: parsed.height,
            extensions: extensions as CFDictionary,
            formatDescriptionOut: &colorFormatDesc
        )
        guard fmtStatus == noErr, let colorFormatDesc else {
            return nil
        }

        let scale = min(1.0, Double(maxDimension) / Double(max(parsed.width, parsed.height)))
        let outW = max(32, Int((Double(parsed.width) * scale).rounded()))
        let outH = max(32, Int((Double(parsed.height) * scale).rounded()))

        let destAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: outW,
            kCVPixelBufferHeightKey: outH
        ]

        var colorSession: VTDecompressionSession?
        let sessionStatus = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: colorFormatDesc,
            decoderSpecification: nil,
            imageBufferAttributes: destAttrs as CFDictionary,
            outputCallback: nil,
            decompressionSessionOut: &colorSession
        )
        guard sessionStatus == noErr, let colorSession else {
            return nil
        }
        defer { VTDecompressionSessionInvalidate(colorSession) }

        let hasAlphaStream = parsed.packets.contains { $0.alphaPayload != nil }
        var alphaSession: VTDecompressionSession?
        if hasAlphaStream {
            let alphaAttrs: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelBufferWidthKey: outW,
                kCVPixelBufferHeightKey: outH
            ]
            _ = VTDecompressionSessionCreate(
                allocator: kCFAllocatorDefault,
                formatDescription: colorFormatDesc,
                decoderSpecification: nil,
                imageBufferAttributes: alphaAttrs as CFDictionary,
                outputCallback: nil,
                decompressionSessionOut: &alphaSession
            )
        }
        defer {
            if let alphaSession {
                VTDecompressionSessionInvalidate(alphaSession)
            }
        }

        let step = max(1, parsed.packets.count / maxFrames)
        var renderedImages: [CGImage] = []
        renderedImages.reserveCapacity(min(parsed.packets.count, maxFrames))

        for (index, pkt) in parsed.packets.enumerated() {
            let colorBox = DecodedFrameCollector()
            decodeSingleVP9Packet(
                pkt.vp9Payload,
                ptsMs: pkt.ptsMs,
                formatDesc: colorFormatDesc,
                session: colorSession,
                collector: colorBox
            )
            VTDecompressionSessionWaitForAsynchronousFrames(colorSession)

            var alphaBuffer: CVPixelBuffer?
            if let alphaSession, let alphaData = pkt.alphaPayload {
                let alphaBox = DecodedFrameCollector()
                decodeSingleVP9Packet(
                    alphaData,
                    ptsMs: pkt.ptsMs,
                    formatDesc: colorFormatDesc,
                    session: alphaSession,
                    collector: alphaBox
                )
                VTDecompressionSessionWaitForAsynchronousFrames(alphaSession)
                alphaBuffer = alphaBox.pixelBuffers.first
            }

            if index % step == 0,
               let colorBuf = colorBox.pixelBuffers.first,
               let cgImage = makeCGImage(colorBGRA: colorBuf, alphaPlaneBuffer: alphaBuffer)
            {
                renderedImages.append(cgImage)
                if renderedImages.count >= maxFrames {
                    break
                }
            }
        }

        guard !renderedImages.isEmpty else { return nil }
        let baseDelay = parsed.defaultFrameDurationSec > 0 ? parsed.defaultFrameDurationSec : 0.04
        return (renderedImages, baseDelay * Double(step), outW, outH)
    }

    private nonisolated static func decodeSingleVP9Packet(
        _ payload: Data,
        ptsMs: Int64,
        formatDesc: CMVideoFormatDescription,
        session: VTDecompressionSession,
        collector: DecodedFrameCollector
    ) {
        var blockBuffer: CMBlockBuffer?
        payload.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            let status = CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: payload.count,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: payload.count,
                flags: 0,
                blockBufferOut: &blockBuffer
            )
            if status == kCMBlockBufferNoErr, let blockBuffer {
                CMBlockBufferReplaceDataBytes(
                    with: base,
                    blockBuffer: blockBuffer,
                    offsetIntoDestination: 0,
                    dataLength: payload.count
                )
            }
        }
        guard let blockBuffer else { return }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 40, timescale: 1000),
            presentationTimeStamp: CMTime(value: max(0, ptsMs), timescale: 1000),
            decodeTimeStamp: .invalid
        )
        var sampleSize = payload.count
        var sampleBuffer: CMSampleBuffer?
        let sbStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDesc,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard sbStatus == noErr, let sampleBuffer else { return }

        var infoFlags = VTDecodeInfoFlags()
        _ = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sampleBuffer,
            flags: [],
            infoFlagsOut: &infoFlags
        ) { status, _, imageBuffer, _, _ in
            if status == noErr, let imageBuffer {
                collector.pixelBuffers.append(imageBuffer)
            }
        }
    }

    private nonisolated static func makeCGImage(
        colorBGRA: CVPixelBuffer,
        alphaPlaneBuffer: CVPixelBuffer?
    ) -> CGImage? {
        CVPixelBufferLockBaseAddress(colorBGRA, [])
        defer { CVPixelBufferUnlockBaseAddress(colorBGRA, []) }

        let width = CVPixelBufferGetWidth(colorBGRA)
        let height = CVPixelBufferGetHeight(colorBGRA)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(colorBGRA)
        guard width > 0, height > 0, let colorBase = CVPixelBufferGetBaseAddress(colorBGRA) else {
            return nil
        }

        let byteCount = bytesPerRow * height
        var pixelCopy = Data(bytes: colorBase, count: byteCount)

        if let alphaPlaneBuffer {
            CVPixelBufferLockBaseAddress(alphaPlaneBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(alphaPlaneBuffer, .readOnly) }

            let alphaW = CVPixelBufferGetWidthOfPlane(alphaPlaneBuffer, 0)
            let alphaH = CVPixelBufferGetHeightOfPlane(alphaPlaneBuffer, 0)
            let alphaStride = CVPixelBufferGetBytesPerRowOfPlane(alphaPlaneBuffer, 0)
            if alphaW == width, alphaH == height,
               let alphaBase = CVPixelBufferGetBaseAddressOfPlane(alphaPlaneBuffer, 0)
            {
                let alphaPtr = alphaBase.assumingMemoryBound(to: UInt8.self)
                pixelCopy.withUnsafeMutableBytes { rawOut in
                    guard let outPtr = rawOut.bindMemory(to: UInt8.self).baseAddress else { return }
                    for y in 0..<height {
                        let dstRow = outPtr + y * bytesPerRow
                        let srcRow = alphaPtr + y * alphaStride
                        for x in 0..<width {
                            let a = srcRow[x]
                            let px = x * 4
                            // Premultiply BGRA for CoreGraphics premultipliedFirst
                            dstRow[px + 0] = UInt8((UInt16(dstRow[px + 0]) * UInt16(a)) / 255)
                            dstRow[px + 1] = UInt8((UInt16(dstRow[px + 1]) * UInt16(a)) / 255)
                            dstRow[px + 2] = UInt8((UInt16(dstRow[px + 2]) * UInt16(a)) / 255)
                            dstRow[px + 3] = a
                        }
                    }
                }
            }
        }

        guard let provider = CGDataProvider(data: pixelCopy as CFData) else { return nil }
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private nonisolated static func writeAnimatedGIF(
        frames: [CGImage],
        frameDelay: Double,
        to destinationURL: URL
    ) -> Bool {
        let tempURL = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".gif")
        guard let dest = CGImageDestinationCreateWithURL(
            tempURL as CFURL,
            UTType.gif.identifier as CFString,
            frames.count,
            nil
        ) else {
            return false
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)

        let clampedDelay = min(max(frameDelay, 0.025), 0.15)
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: clampedDelay,
                kCGImagePropertyGIFUnclampedDelayTime: clampedDelay
            ]
        ]
        for cg in frames {
            CGImageDestinationAddImage(dest, cg, frameProps as CFDictionary)
        }
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }
        try? FileManager.default.removeItem(at: destinationURL)
        try? FileManager.default.moveItem(at: tempURL, to: destinationURL)
        return FileManager.default.fileExists(atPath: destinationURL.path)
    }

    private nonisolated static func transcodeViaFFmpegIfInstalled(webmURL: URL, outputGifURL: URL) -> Bool {
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        guard let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return false
        }
        let tempURL = outputGifURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".gif")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = [
            "-y", "-loglevel", "error",
            "-c:v", "libvpx-vp9",
            "-i", webmURL.path,
            "-vf", "fps=20,scale=220:220:force_original_aspect_ratio=decrease:flags=lanczos,split[s0][s1];[s0]palettegen=reserve_transparent=1[p];[s1][p]paletteuse=alpha_threshold=128",
            "-loop", "0",
            tempURL.path
        ]
        do {
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus == 0, FileManager.default.fileExists(atPath: tempURL.path) {
                try? FileManager.default.removeItem(at: outputGifURL)
                try? FileManager.default.moveItem(at: tempURL, to: outputGifURL)
                return FileManager.default.fileExists(atPath: outputGifURL.path)
            }
        } catch {}
        try? FileManager.default.removeItem(at: tempURL)
        return false
    }

    // MARK: - EBML Binary Reader

    private nonisolated static func parseMatroskaVP9(
        data: Data
    ) -> (width: Int32, height: Int32, codecPrivate: Data?, defaultFrameDurationSec: Double, packets: [RawWebmPacket]) {
        let bytes = [UInt8](data)
        var width: Int32 = 512
        var height: Int32 = 512
        var codecPrivate: Data?
        var timecodeScaleNs: UInt64 = 1_000_000
        var defaultDurationNs: UInt64 = 40_000_000
        var clusterTimecode: Int64 = 0
        var packets: [RawWebmPacket] = []

        let containers: Set<UInt32> = [0x1A45DFA3, 0x18538067, 0x1549A966, 0x1654AE6B, 0xAE, 0xE0, 0x1F43B675]

        func readVintID(_ pos: inout Int, end: Int) -> UInt32? {
            guard pos < end else { return nil }
            let first = bytes[pos]
            for w in 1...4 {
                let mask = UInt8(1 << (8 - w))
                if (first & mask) != 0 {
                    guard pos + w <= end else { return nil }
                    var v: UInt32 = 0
                    for i in 0..<w { v = (v << 8) | UInt32(bytes[pos + i]) }
                    pos += w
                    return v
                }
            }
            pos += 1
            return nil
        }

        func readVintSize(_ pos: inout Int, end: Int) -> Int? {
            guard pos < end else { return nil }
            let first = bytes[pos]
            for w in 1...8 {
                let mask = UInt8(1 << (8 - w))
                if (first & mask) != 0 {
                    guard pos + w <= end else { return nil }
                    var v = UInt64(first & (mask - 1))
                    for i in 1..<w { v = (v << 8) | UInt64(bytes[pos + i]) }
                    pos += w
                    let allOnes: UInt64 = (w == 8) ? 0x00FF_FFFF_FFFF_FFFF : ((1 << (7 * w)) - 1)
                    if v == allOnes { return -1 }
                    return Int(v)
                }
            }
            pos += 1
            return nil
        }

        func readUInt(_ start: Int, len: Int) -> UInt64 {
            var v: UInt64 = 0
            for i in 0..<max(0, min(len, 8)) {
                v = (v << 8) | UInt64(bytes[start + i])
            }
            return v
        }

        func parseBlockHeader(_ start: Int, _ elemEnd: Int) -> (track: Int, relTs: Int16, flags: UInt8, payloadOffset: Int)? {
            var p = start
            guard let track = readVintSize(&p, end: elemEnd), p + 3 <= elemEnd else { return nil }
            let rel = Int16(bitPattern: (UInt16(bytes[p]) << 8) | UInt16(bytes[p + 1]))
            let flags = bytes[p + 2]
            p += 3
            return (track, rel, flags, p)
        }

        func parseBlockGroup(_ start: Int, _ end: Int) {
            var pos = start
            var mainPayload: Data?
            var relTs: Int16 = 0
            var alphaPayload: Data?

            while pos < end {
                guard let eid = readVintID(&pos, end: end),
                      let sz = readVintSize(&pos, end: end) else { break }
                let elemEnd = sz < 0 ? end : min(end, pos + sz)
                if eid == 0xA1 {
                    if let hdr = parseBlockHeader(pos, elemEnd), hdr.track == 1, hdr.payloadOffset < elemEnd {
                        relTs = hdr.relTs
                        mainPayload = Data(bytes[hdr.payloadOffset..<elemEnd])
                    }
                } else if eid == 0x75A1 {
                    var bp = pos
                    while bp < elemEnd {
                        guard let beid = readVintID(&bp, end: elemEnd),
                              let bsz = readVintSize(&bp, end: elemEnd) else { break }
                        let bend = bsz < 0 ? elemEnd : min(elemEnd, bp + bsz)
                        if beid == 0xA6 {
                            var mp = bp
                            var addID: UInt64 = 1
                            var addData: Data?
                            while mp < bend {
                                guard let meid = readVintID(&mp, end: bend),
                                      let msz = readVintSize(&mp, end: bend) else { break }
                                let mend = msz < 0 ? bend : min(bend, mp + msz)
                                if meid == 0xEE {
                                    addID = readUInt(mp, len: mend - mp)
                                } else if meid == 0xA5 {
                                    addData = Data(bytes[mp..<mend])
                                }
                                mp = mend
                            }
                            if addID == 1, let addData {
                                alphaPayload = addData
                            }
                        }
                        bp = bend
                    }
                }
                pos = elemEnd
            }

            if let mainPayload {
                let pts = (clusterTimecode + Int64(relTs)) * Int64(timecodeScaleNs) / 1_000_000
                packets.append(RawWebmPacket(ptsMs: max(0, pts), vp9Payload: mainPayload, alphaPayload: alphaPayload))
            }
        }

        func walk(_ start: Int, _ end: Int) {
            var pos = start
            while pos < end - 1 {
                guard let eid = readVintID(&pos, end: end),
                      let sz = readVintSize(&pos, end: end) else { break }
                let elemEnd = sz < 0 ? end : min(end, pos + sz)
                if containers.contains(eid) {
                    walk(pos, elemEnd)
                } else {
                    switch eid {
                    case 0x2AD7B1:
                        timecodeScaleNs = readUInt(pos, len: elemEnd - pos)
                    case 0x23E383:
                        defaultDurationNs = readUInt(pos, len: elemEnd - pos)
                    case 0xB0:
                        width = Int32(readUInt(pos, len: elemEnd - pos))
                    case 0xBA:
                        height = Int32(readUInt(pos, len: elemEnd - pos))
                    case 0x63A2:
                        codecPrivate = Data(bytes[pos..<elemEnd])
                    case 0xE7:
                        clusterTimecode = Int64(readUInt(pos, len: elemEnd - pos))
                    case 0xA3:
                        if let hdr = parseBlockHeader(pos, elemEnd), hdr.track == 1, hdr.payloadOffset < elemEnd {
                            let lacing = (hdr.flags >> 1) & 0x03
                            if lacing == 0 {
                                let pts = (clusterTimecode + Int64(hdr.relTs)) * Int64(timecodeScaleNs) / 1_000_000
                                packets.append(
                                    RawWebmPacket(
                                        ptsMs: max(0, pts),
                                        vp9Payload: Data(bytes[hdr.payloadOffset..<elemEnd]),
                                        alphaPayload: nil
                                    )
                                )
                            }
                        }
                    case 0xA0:
                        parseBlockGroup(pos, elemEnd)
                    default:
                        break
                    }
                }
                pos = elemEnd
            }
        }

        walk(0, bytes.count)
        let frameSec = Double(defaultDurationNs) / 1_000_000_000.0
        return (width, height, codecPrivate, frameSec, packets)
    }
}

/// Transparent SwiftUI player for Telegram `.webm` video stickers (`stickerFormatWebm`).
///
/// Displays the crisp `.webp` sticker poster immediately on Frame 0, decodes `.webm` via `WebmStickerDecoder`
/// into a cached animated sequence governed by `StickerAnimationBudget.shared` (max 6 active stickers),
/// and pauses/releases offscreen (`0.0%` idle CPU).
public struct WebmVideoStickerPlayerView: View {
    public let webmFileURL: URL?
    public let fallbackThumbnailURL: URL?
    public let minithumbnailData: Data?
    public let emoji: String
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let onRequestDownload: (() -> Void)?

    @State private var budgetToken = UUID()
    @State private var evictionRelay = StickerEvictionRelay()
    @State private var cachedAnimatedURL: URL?
    @State private var isThumbAnimatedWebP = false
    @State private var decodeTick: Int = 0
    @State private var isVisible = false
    @State private var isBudgetAllowed = false
    @State private var isHovered = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        webmFileURL: URL? = nil,
        fallbackThumbnailURL: URL? = nil,
        minithumbnailData: Data? = nil,
        emoji: String = "",
        primarySlot: FileTransferSlot? = nil,
        secondarySlot: FileTransferSlot? = nil,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.webmFileURL = webmFileURL
        self.fallbackThumbnailURL = fallbackThumbnailURL
        self.minithumbnailData = minithumbnailData
        self.emoji = emoji
        self.primarySlot = primarySlot
        self.secondarySlot = secondarySlot
        self.onRequestDownload = onRequestDownload
    }

    private var resolvedWebmURL: URL? {
        webmFileURL ?? primarySlot?.localURL
    }

    private var resolvedThumbURL: URL? {
        fallbackThumbnailURL ?? secondarySlot?.localURL
    }

    private var activeAnimatedFileURL: URL? {
        if let cachedAnimatedURL {
            return cachedAnimatedURL
        }
        if let memHit = WebmStickerDecoder.cachedAnimatedURL(for: resolvedWebmURL) {
            return memHit
        }
        if isThumbAnimatedWebP, let thumb = resolvedThumbURL {
            return thumb
        }
        return nil
    }

    private var shouldPlayAnimation: Bool {
        guard isVisible, isBudgetAllowed, !evictionRelay.isEvicted else { return false }
        if reduceMotion {
            return isHovered
        }
        return true
    }

    public var body: some View {
        let _ = decodeTick
        let warmPoster = MinithumbnailImageDecoder.cachedImage(at: resolvedThumbURL, maxPixelSize: 220)
            ?? MinithumbnailImageDecoder.cachedDataImage(minithumbnailData)

        ZStack {
            if let animURL = activeAnimatedFileURL, shouldPlayAnimation {
                NativeLoopingGifView(
                    localFileURL: animURL,
                    fallbackThumbnailURL: resolvedThumbURL,
                    contentMode: .fit,
                    isTransparentSticker: true,
                    isPaused: !shouldPlayAnimation,
                    maxBubbleWidth: 220,
                    maxBubbleHeight: 220
                )
                .allowsHitTesting(false)
            } else if let warmPoster {
                Image(nsImage: warmPoster)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(isHovered && !reduceMotion ? 1.04 : 1.0)
                    .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isHovered)
            } else if !emoji.isEmpty {
                Text(emoji)
                    .font(.system(size: 56))
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .onHover { hovering in
            isHovered = hovering
            if hovering && isVisible && (!isBudgetAllowed || evictionRelay.isEvicted) {
                claimAnimationSlot()
            }
        }
        .onAppear {
            isVisible = true
            claimAnimationSlot()
            if resolvedWebmURL == nil {
                onRequestDownload?()
            }
        }
        .onDisappear {
            isVisible = false
            isBudgetAllowed = false
            if isHovered { isHovered = false }
            StickerAnimationBudget.shared.releaseSlot(tokenID: budgetToken)
        }
        .task(id: resolvedThumbURL) {
            if let thumb = resolvedThumbURL {
                let needsDecode = MinithumbnailImageDecoder.cachedImage(at: thumb, maxPixelSize: 220) == nil
                if needsDecode {
                    let decoded = await MinithumbnailImageDecoder.decodeAsync(at: thumb, maxPixelSize: 220)
                    guard !Task.isCancelled else { return }
                    if decoded != nil { decodeTick &+= 1 }
                }
                let animated = await MinithumbnailImageDecoder.isMultiFrameAnimatedImageAsync(at: thumb)
                guard !Task.isCancelled else { return }
                if isThumbAnimatedWebP != animated {
                    isThumbAnimatedWebP = animated
                }
            } else if let minithumbnailData,
                      MinithumbnailImageDecoder.cachedDataImage(minithumbnailData) == nil
            {
                let mini = await MinithumbnailImageDecoder.decodeDataAsync(minithumbnailData)
                guard !Task.isCancelled, mini != nil else { return }
                decodeTick &+= 1
            }
        }
        .task(id: resolvedWebmURL) {
            guard let webm = resolvedWebmURL else { return }
            if let memHit = WebmStickerDecoder.cachedAnimatedURL(for: webm) {
                if cachedAnimatedURL != memHit { cachedAnimatedURL = memHit }
                return
            }
            let result = await WebmStickerDecoder.resolvePlayableAnimatedAssetAsync(webmURL: webm)
            guard !Task.isCancelled, let url = result?.cachedAnimatedImageURL else { return }
            cachedAnimatedURL = url
        }
    }

    private func claimAnimationSlot() {
        isBudgetAllowed = true
        let relay = evictionRelay
        relay.isEvicted = false
        StickerAnimationBudget.shared.requestSlot(tokenID: budgetToken) { [weak relay] in
            relay?.isEvicted = true
        }
    }
}

@MainActor
@Observable
public final class StickerEvictionRelay {
    public var isEvicted: Bool = false
    public init() {}
}
