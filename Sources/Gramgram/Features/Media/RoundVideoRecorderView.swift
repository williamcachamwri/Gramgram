import AppKit
import AVFoundation
import CoreGraphics
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Finalized `1:1` square H.264 `.mp4` Round Video Note artifact ready for `inputMessageVideoNote`.
public struct RecordedRoundVideoNoteArtifact: Sendable {
    public let mp4URL: URL
    public let thumbnailURL: URL?
    public let duration: Int
    public let sideLength: Int
}

/// Real macOS Camera + Microphone circular video-note recorder (`1:1 tdesktop` `RecordVideoMessages` -> `inputMessageVideoNote`).
///
/// Captures to a native QuickTime `.mov` via `AVCaptureMovieFileOutput`, then hardware-transcodes & center-crops
/// off `@MainActor` into a `384×384` (`1:1`) fast-start H.264 `.mp4` + `320×320` JPEG thumbnail.
@MainActor
@Observable
public final class RoundVideoRecorderController: NSObject, AVCaptureFileOutputRecordingDelegate {
    private struct SendableSessionBox: @unchecked Sendable {
        let session: AVCaptureSession
    }

    public enum State: Equatable {
        case idle
        case starting
        case recording(isHandsFreeLocked: Bool)
        case finishing
        case failed(String)
    }

    public private(set) var state: State = .idle
    public private(set) var elapsedSeconds: TimeInterval = 0
    public let captureSession = AVCaptureSession()

    private var movieOutput: AVCaptureMovieFileOutput?
    private var rawMovURL: URL?
    private var startedAt: Date?
    private var timerTask: Task<Void, Never>?
    private var finishContinuation: CheckedContinuation<RecordedRoundVideoNoteArtifact?, Never>?
    private var autoFinishedArtifact: RecordedRoundVideoNoteArtifact?
    public var onAutoFinishAtMaxDuration: ((RecordedRoundVideoNoteArtifact) -> Void)?
    private var wasCancelled = false

    public var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    public var isFinishing: Bool {
        state == .finishing
    }

    public var isLocked: Bool {
        if case .recording(let locked) = state { return locked }
        return false
    }

    public func startCapture() async {
        guard state == .idle else { return }
        state = .starting
        wasCancelled = false
        autoFinishedArtifact = nil

        let camGranted = await Self.requestAccess(for: .video)
        guard camGranted else {
            state = .failed("Camera access is disabled in System Settings → Privacy & Security → Camera.")
            return
        }
        _ = await Self.requestAccess(for: .audio)

        captureSession.beginConfiguration()
        for input in captureSession.inputs {
            captureSession.removeInput(input)
        }
        for output in captureSession.outputs {
            captureSession.removeOutput(output)
        }
        if captureSession.canSetSessionPreset(.hd1280x720) {
            captureSession.sessionPreset = .hd1280x720
        } else if captureSession.canSetSessionPreset(.vga640x480) {
            captureSession.sessionPreset = .vga640x480
        } else if captureSession.canSetSessionPreset(.medium) {
            captureSession.sessionPreset = .medium
        }

        guard let videoDevice = AVCaptureDevice.default(for: .video),
              let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
              captureSession.canAddInput(videoInput)
        else {
            captureSession.commitConfiguration()
            state = .failed("No available Mac camera found.")
            return
        }
        captureSession.addInput(videoInput)

        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
           captureSession.canAddInput(audioInput)
        {
            captureSession.addInput(audioInput)
        }

        let fileOut = AVCaptureMovieFileOutput()
        fileOut.maxRecordedDuration = CMTime(seconds: 60, preferredTimescale: 600)
        guard captureSession.canAddOutput(fileOut) else {
            captureSession.commitConfiguration()
            state = .failed("Unable to configure video note output.")
            return
        }
        captureSession.addOutput(fileOut)
        if let conn = fileOut.connection(with: .video), conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }
        captureSession.commitConfiguration()

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GramgramVideoNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        // `AVCaptureMovieFileOutput` MUST record into a `.mov` QuickTime container first!
        let movURL = tempDir.appendingPathComponent("videonote-raw-\(UUID().uuidString).mov")
        try? FileManager.default.removeItem(at: movURL)

        self.movieOutput = fileOut
        self.rawMovURL = movURL

        let sessionBox = SendableSessionBox(session: captureSession)
        await Task.detached(priority: .userInitiated) {
            sessionBox.session.startRunning()
        }.value

        startedAt = Date()
        elapsedSeconds = 0
        state = .recording(isHandsFreeLocked: false)
        fileOut.startRecording(to: movURL, recordingDelegate: self)

        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, let start = self.startedAt else { break }
                self.elapsedSeconds = min(60.0, Date().timeIntervalSince(start))
            }
        }
    }

    public func lockHandsFree() {
        if case .recording = state {
            state = .recording(isHandsFreeLocked: true)
        }
    }

    public func stopAndFinalize() async -> RecordedRoundVideoNoteArtifact? {
        if let ready = autoFinishedArtifact {
            autoFinishedArtifact = nil
            return ready
        }
        guard isRecording, let fileOut = movieOutput else {
            cancelCapture()
            return nil
        }
        state = .finishing
        timerTask?.cancel()
        timerTask = nil

        return await withCheckedContinuation { cont in
            self.finishContinuation = cont
            if fileOut.isRecording {
                fileOut.stopRecording()
            } else {
                self.finishContinuation = nil
                cont.resume(returning: nil)
            }
        }
    }

    public func cancelCapture() {
        wasCancelled = true
        timerTask?.cancel()
        timerTask = nil
        if movieOutput?.isRecording == true {
            movieOutput?.stopRecording()
        } else {
            stopSessionAsync()
        }
        if let url = rawMovURL {
            try? FileManager.default.removeItem(at: url)
        }
        rawMovURL = nil
        startedAt = nil
        elapsedSeconds = 0
        state = .idle
        if let cont = finishContinuation {
            finishContinuation = nil
            cont.resume(returning: nil)
        }
    }

    private func stopSessionAsync() {
        let sessionBox = SendableSessionBox(session: captureSession)
        if sessionBox.session.isRunning {
            Task.detached(priority: .utility) {
                sessionBox.session.stopRunning()
            }
        }
    }

    nonisolated public func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: (any Error)?
    ) {
        let hitMaxDuration: Bool = if let nsErr = error as NSError?,
                                      nsErr.domain == AVFoundationErrorDomain,
                                      nsErr.code == AVError.maximumDurationReached.rawValue
        {
            true
        } else {
            false
        }
        let fatalErrorMessage: String? = (error != nil && !hitMaxDuration) ? error?.localizedDescription : nil

        Task { @MainActor [weak self] in
            guard let self else { return }
            let dur = max(1, Int((self.startedAt.map { Date().timeIntervalSince($0) } ?? self.elapsedSeconds).rounded()))
            self.stopSessionAsync()
            self.startedAt = nil

            if self.wasCancelled {
                try? FileManager.default.removeItem(at: outputFileURL)
                self.state = .idle
                let cont = self.finishContinuation
                self.finishContinuation = nil
                cont?.resume(returning: nil)
                return
            }

            if let fatalErrorMessage, !FileManager.default.fileExists(atPath: outputFileURL.path) {
                self.state = .failed(fatalErrorMessage)
                let cont = self.finishContinuation
                self.finishContinuation = nil
                cont?.resume(returning: nil)
                return
            }

            self.state = .finishing
            let artifact = await Self.exportSquareMP4VideoNote(
                fromMovURL: outputFileURL,
                fallbackDuration: min(60, dur),
                sideLength: 384
            )
            try? FileManager.default.removeItem(at: outputFileURL)
            self.state = .idle

            if let cont = self.finishContinuation {
                self.finishContinuation = nil
                cont.resume(returning: artifact)
            } else if let artifact {
                self.autoFinishedArtifact = artifact
                self.onAutoFinishAtMaxDuration?(artifact)
            }
        }
    }

    /// Center-crops `fromMovURL` into a `384×384` (`1:1`) fast-start `.mp4` + `320×320` JPEG thumbnail off `@MainActor`.
    private static func exportSquareMP4VideoNote(
        fromMovURL sourceURL: URL,
        fallbackDuration: Int,
        sideLength: Int
    ) async -> RecordedRoundVideoNoteArtifact? {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else { return nil }
        let asset = AVURLAsset(url: sourceURL)
        let side = CGFloat(sideLength)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GramgramVideoNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let outMP4 = tempDir.appendingPathComponent("videonote-\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: outMP4)

        var resolvedDuration = fallbackDuration
        if let cmDur = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(cmDur)
            if secs.isFinite && secs > 0.2 {
                resolvedDuration = max(1, min(60, Int(secs.rounded())))
            }
        }

        var didExportSquareMP4 = false
        if let videoTrack = (try? await asset.loadTracks(withMediaType: .video))?.first,
           let naturalSize = try? await videoTrack.load(.naturalSize),
           let prefTransform = try? await videoTrack.load(.preferredTransform)
        {
            let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(prefTransform)
            let orientedW = max(1, abs(transformedRect.width))
            let orientedH = max(1, abs(transformedRect.height))
            let scale = max(side / orientedW, side / orientedH)

            let normalized = prefTransform.concatenating(
                CGAffineTransform(translationX: -transformedRect.minX, y: -transformedRect.minY)
            )
            let scaledW = orientedW * scale
            let scaledH = orientedH * scale
            let cropTx = normalized
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: (side - scaledW) * 0.5, y: (side - scaledH) * 0.5))

            var layerCfg = AVVideoCompositionLayerInstruction.Configuration(assetTrack: videoTrack)
            layerCfg.setTransform(cropTx, at: .zero)
            let layerInstruction = AVVideoCompositionLayerInstruction(configuration: layerCfg)

            var instCfg = AVVideoCompositionInstruction.Configuration()
            let assetDur = (try? await asset.load(.duration)) ?? CMTime(seconds: Double(resolvedDuration), preferredTimescale: 600)
            instCfg.timeRange = CMTimeRange(start: .zero, duration: assetDur)
            instCfg.layerInstructions = [layerInstruction]
            let instruction = AVVideoCompositionInstruction(configuration: instCfg)

            var compCfg = AVVideoComposition.Configuration()
            compCfg.renderSize = CGSize(width: side, height: side)
            compCfg.frameDuration = CMTime(value: 1, timescale: 30)
            compCfg.instructions = [instruction]
            let composition = AVVideoComposition(configuration: compCfg)

            if let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) {
                exporter.shouldOptimizeForNetworkUse = true
                exporter.videoComposition = composition
                try? await exporter.export(to: outMP4, as: .mp4)
                if let sz = (try? FileManager.default.attributesOfItem(atPath: outMP4.path)[.size] as? Int64),
                   sz > 0
                {
                    didExportSquareMP4 = true
                }
            }
        }

        // Fallback straight `.mp4` passthrough if custom composition wasn't supported by camera pixel format
        if !didExportSquareMP4 {
            try? FileManager.default.removeItem(at: outMP4)
            if let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) {
                exporter.shouldOptimizeForNetworkUse = true
                try? await exporter.export(to: outMP4, as: .mp4)
                if let sz = (try? FileManager.default.attributesOfItem(atPath: outMP4.path)[.size] as? Int64),
                   sz > 0
                {
                    didExportSquareMP4 = true
                }
            }
        }

        let finalVideoURL: URL
        if didExportSquareMP4 {
            finalVideoURL = outMP4
        } else {
            let copyURL = tempDir.appendingPathComponent("videonote-fallback-\(UUID().uuidString).mov")
            try? FileManager.default.copyItem(at: sourceURL, to: copyURL)
            guard FileManager.default.fileExists(atPath: copyURL.path) else { return nil }
            finalVideoURL = copyURL
        }

        // Extract `320×320` JPEG thumbnail for TDLib `inputThumbnail`
        var savedThumbURL: URL?
        let thumbAsset = AVURLAsset(url: finalVideoURL)
        let imgGen = AVAssetImageGenerator(asset: thumbAsset)
        imgGen.appliesPreferredTrackTransform = true
        imgGen.maximumSize = CGSize(width: 320, height: 320)
        if let cgRes = try? await imgGen.image(at: CMTime(seconds: 0.05, preferredTimescale: 600)) {
            let cgImg = cgRes.image
            let jpgURL = tempDir.appendingPathComponent("videonote-thumb-\(UUID().uuidString).jpg")
            if let dest = CGImageDestinationCreateWithURL(jpgURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, cgImg, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
                if CGImageDestinationFinalize(dest) {
                    savedThumbURL = jpgURL
                }
            }
        }

        return RecordedRoundVideoNoteArtifact(
            mp4URL: finalVideoURL,
            thumbnailURL: savedThumbURL,
            duration: resolvedDuration,
            sideLength: sideLength
        )
    }

    private static func requestAccess(for mediaType: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: mediaType)
        default:
            return false
        }
    }
}

private struct RoundCameraPreviewRepresentable: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let host = NSView()
        host.wantsLayer = true
        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        if let conn = previewLayer.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }
        host.layer = previewLayer
        return host
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let layer = nsView.layer as? AVCaptureVideoPreviewLayer {
            if layer.session !== session {
                layer.session = session
            }
            if let conn = layer.connection, conn.isVideoMirroringSupported, !conn.isVideoMirrored {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = true
            }
        }
    }
}

/// Circular Liquid Glass Round Video Note capture card + composer control strip (`1:1 tdesktop` + Apple Messages).
public struct RoundVideoRecorderBarView: View {
    @Bindable var store: GramgramStore
    let chatId: Int64
    let onFinish: () -> Void

    @State private var recorder = RoundVideoRecorderController()
    @State private var actionBroadcastTask: Task<Void, Never>?
    @State private var isSubmittingSend = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var formattedElapsed: String {
        let total = Int(recorder.elapsedSeconds)
        let tenths = Int((recorder.elapsedSeconds * 10).truncatingRemainder(dividingBy: 10))
        return String(format: "%d:%02d.%d", total / 60, total % 60, tenths)
    }

    public var body: some View {
        VStack(spacing: 10) {
            // Circular `216×216pt` live camera mirror bubble floating above the composer bar
            ZStack {
                RoundCameraPreviewRepresentable(session: recorder.captureSession)
                    .frame(width: 216, height: 216)
                    .clipShape(Circle())

                Circle()
                    .stroke(Color.white.opacity(0.22), lineWidth: 3.5)
                    .frame(width: 222, height: 222)

                Circle()
                    .trim(from: 0, to: min(max(recorder.elapsedSeconds / 60.0, 0.015), 1.0))
                    .stroke(
                        GramgramPalette.iMessageBlue,
                        style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 222, height: 222)

                if recorder.state == .starting || recorder.isFinishing || isSubmittingSend {
                    ZStack {
                        Circle()
                            .fill(.black.opacity(0.32))
                            .frame(width: 216, height: 216)
                        ProgressView()
                            .tint(.white)
                    }
                }
            }
            .shadow(color: .black.opacity(0.26), radius: 16, y: 6)

            if case .failed(let errText) = recorder.state {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(errText)
                        .font(.system(size: 12))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(2)
                    Spacer()
                    Button("Close") {
                        recorder.cancelCapture()
                        onFinish()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .adaptiveFunctionalGlass(
                    in: Capsule(),
                    interactive: true,
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
            } else {
                HStack(spacing: 12) {
                    Button(role: .destructive) {
                        actionBroadcastTask?.cancel()
                        recorder.cancelCapture()
                        onFinish()
                    } label: {
                        Label("Cancel", systemImage: "trash")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.destructive)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(isSubmittingSend)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                        Text(isSubmittingSend || recorder.isFinishing ? "Preparing…" : formattedElapsed)
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(GramgramPalette.primaryLabel)
                    }

                    Spacer()

                    Button {
                        recorder.lockHandsFree()
                    } label: {
                        Label(
                            recorder.isLocked ? "Locked" : "Lock",
                            systemImage: recorder.isLocked ? "lock.fill" : "lock.open"
                        )
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(recorder.isLocked || isSubmittingSend || !recorder.isRecording)

                    Button {
                        guard !isSubmittingSend else { return }
                        isSubmittingSend = true
                        actionBroadcastTask?.cancel()
                        Task {
                            if let artifact = await recorder.stopAndFinalize() {
                                await store.sendVideoNote(
                                    url: artifact.mp4URL,
                                    thumbnailURL: artifact.thumbnailURL,
                                    duration: artifact.duration,
                                    length: artifact.sideLength,
                                    chatId: chatId
                                )
                            }
                            isSubmittingSend = false
                            onFinish()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 15, weight: .bold))
                            Text(isSubmittingSend ? "Sending…" : "Send")
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(GramgramPalette.iMessageBlue)
                    .controlSize(.small)
                    .disabled((!recorder.isRecording && !recorder.isFinishing) || isSubmittingSend)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .adaptiveFunctionalGlass(
                    in: Capsule(),
                    interactive: true,
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
            }
        }
        .task {
            recorder.onAutoFinishAtMaxDuration = { artifact in
                guard !isSubmittingSend else { return }
                isSubmittingSend = true
                actionBroadcastTask?.cancel()
                Task {
                    await store.sendVideoNote(
                        url: artifact.mp4URL,
                        thumbnailURL: artifact.thumbnailURL,
                        duration: artifact.duration,
                        length: artifact.sideLength,
                        chatId: chatId
                    )
                    isSubmittingSend = false
                    onFinish()
                }
            }
            await recorder.startCapture()
            actionBroadcastTask = Task {
                while !Task.isCancelled && recorder.isRecording {
                    store.sendVideoNoteRecordingAction(in: chatId)
                    try? await Task.sleep(for: .seconds(4.0))
                }
            }
        }
        .onDisappear {
            actionBroadcastTask?.cancel()
            if recorder.isRecording && !isSubmittingSend {
                recorder.cancelCapture()
            }
        }
    }
}
