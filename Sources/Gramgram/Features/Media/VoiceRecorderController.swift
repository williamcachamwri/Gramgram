import AVFoundation
import Foundation
import Observation

/// Completed voice recording payload ready for TDLib `sendVoiceNote` (`inputMessageVoiceNote`).
public struct RecordedVoicePayload: Hashable, Sendable {
    public let fileURL: URL
    public let durationSeconds: Int
    public let normalizedWaveform: [Double]
    public let telegramWaveform5Bit: Data

    public init(
        fileURL: URL,
        durationSeconds: Int,
        normalizedWaveform: [Double],
        telegramWaveform5Bit: Data
    ) {
        self.fileURL = fileURL
        self.durationSeconds = max(1, durationSeconds)
        self.normalizedWaveform = normalizedWaveform
        self.telegramWaveform5Bit = telegramWaveform5Bit
    }
}

/// Real macOS microphone voice-note capture controller using `AVAudioRecorder` (`.m4a` AAC, 44.1 kHz mono)
/// with 20Hz live decibel metering waveform bars, cancel cleanup, and TDLib 5-bit waveform packing.
@MainActor
@Observable
public final class VoiceRecorderController: NSObject {
    public enum State: Equatable, Sendable {
        case idle
        case requestingPermission
        case recording
        case failed(String)
    }

    public private(set) var state: State = .idle
    public private(set) var elapsedSeconds: TimeInterval = 0
    public private(set) var liveWaveformBars: [Double] = Array(repeating: 0.10, count: 40)

    public var isRecording: Bool {
        state == .recording
    }

    private var audioRecorder: AVAudioRecorder?
    private var meteringTask: Task<Void, Never>?
    private var activeRecordingURL: URL?
    private var recordingStartedAt: Date?
    private var allCapturedSamples: [Double] = []

    public override init() {
        super.init()
    }

    /// Requests macOS microphone permission if needed and begins capturing a real `.m4a` AAC voice note.
    public func startRecording() async {
        guard state != .recording, state != .requestingPermission else { return }

        state = .requestingPermission
        let granted = await Self.ensureMicrophoneAuthorization()
        guard granted else {
            state = .failed("Microphone access denied in System Settings → Privacy & Security → Microphone.")
            return
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GramgramVoiceNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let targetURL = tempDir.appendingPathComponent("voice-\(UUID().uuidString).m4a")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        do {
            let recorder = try AVAudioRecorder(url: targetURL, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord(), recorder.record() else {
                state = .failed("Unable to start macOS audio input device.")
                return
            }

            self.audioRecorder = recorder
            self.activeRecordingURL = targetURL
            self.recordingStartedAt = Date()
            self.elapsedSeconds = 0
            self.allCapturedSamples.removeAll(keepingCapacity: true)
            self.liveWaveformBars = Array(repeating: 0.10, count: 40)
            self.state = .recording
            startMeteringLoop()
        } catch {
            state = .failed("Microphone error: \(error.localizedDescription)")
        }
    }

    /// Stops active recording, finalizes the `.m4a` file on disk, and returns the `RecordedVoicePayload` for TDLib.
    public func finishRecording() -> RecordedVoicePayload? {
        guard state == .recording, let recorder = audioRecorder, let url = activeRecordingURL else {
            cancelRecording()
            return nil
        }

        let measuredDuration = max(
            recorder.currentTime,
            recordingStartedAt.map { Date().timeIntervalSince($0) } ?? 1.0
        )
        meteringTask?.cancel()
        meteringTask = nil
        recorder.stop()
        audioRecorder = nil
        activeRecordingURL = nil
        recordingStartedAt = nil
        state = .idle
        elapsedSeconds = 0

        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }

        let resampled64 = Self.resampleWaveform(allCapturedSamples, targetCount: 64)
        let packed5Bit = Self.encodeTelegram5BitWaveform(resampled64)
        allCapturedSamples.removeAll()

        return RecordedVoicePayload(
            fileURL: url,
            durationSeconds: max(1, Int(measuredDuration.rounded())),
            normalizedWaveform: resampled64,
            telegramWaveform5Bit: packed5Bit
        )
    }

    /// Cancels the in-progress recording and deletes the temporary `.m4a` file immediately.
    public func cancelRecording() {
        meteringTask?.cancel()
        meteringTask = nil
        audioRecorder?.stop()
        audioRecorder = nil

        if let url = activeRecordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        activeRecordingURL = nil
        recordingStartedAt = nil
        allCapturedSamples.removeAll()
        elapsedSeconds = 0
        state = .idle
    }

    public func clearError() {
        if case .failed = state {
            state = .idle
        }
    }

    // MARK: - Live Metering & Waveform Encoding

    private func startMeteringLoop() {
        meteringTask?.cancel()
        meteringTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { break }
                guard let self, self.state == .recording, let recorder = self.audioRecorder else { break }

                recorder.updateMeters()
                let powerDB = recorder.averagePower(forChannel: 0)
                let normalized = Self.normalizedLevel(fromDecibels: powerDB)
                self.allCapturedSamples.append(normalized)

                var bars = self.liveWaveformBars
                if bars.count >= 40 {
                    bars.removeFirst()
                }
                bars.append(normalized)
                self.liveWaveformBars = bars

                if let started = self.recordingStartedAt {
                    self.elapsedSeconds = Date().timeIntervalSince(started)
                } else {
                    self.elapsedSeconds = recorder.currentTime
                }
            }
        }
    }

    private static func normalizedLevel(fromDecibels db: Float) -> Double {
        let minDb: Float = -55.0
        if db <= minDb || !db.isFinite {
            return 0.08
        }
        let clamped = min(max(db, minDb), 0.0)
        let linear = Double((clamped - minDb) / abs(minDb))
        return min(max(pow(linear, 1.35), 0.08), 1.0)
    }

    private static func ensureMicrophoneAuthorization() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    public static func resampleWaveform(_ samples: [Double], targetCount: Int) -> [Double] {
        guard targetCount > 0 else { return [] }
        guard !samples.isEmpty else {
            return Array(repeating: 0.18, count: targetCount)
        }
        if samples.count == targetCount {
            return samples
        }

        var result: [Double] = []
        result.reserveCapacity(targetCount)
        let step = Double(samples.count) / Double(targetCount)
        for index in 0..<targetCount {
            let start = Int(Double(index) * step)
            let end = max(start + 1, min(samples.count, Int(Double(index + 1) * step)))
            let slice = samples[start..<end]
            let peak = slice.max() ?? 0.12
            result.append(min(max(peak, 0.08), 1.0))
        }
        return result
    }

    /// Encodes normalized `[0.0...1.0]` samples into Telegram/TDLib's standard packed 5-bit bitstream (`0...31` per bar).
    public static func encodeTelegram5BitWaveform(_ normalizedSamples: [Double]) -> Data {
        guard !normalizedSamples.isEmpty else { return Data() }
        let totalBits = normalizedSamples.count * 5
        let byteCount = (totalBits + 7) / 8
        var bytes = [UInt8](repeating: 0, count: byteCount)

        for (index, sample) in normalizedSamples.enumerated() {
            let quantized = UInt16(min(max(Int((sample * 31.0).rounded()), 0), 31))
            let bitOffset = index * 5
            let byteIndex = bitOffset / 8
            let shift = bitOffset % 8

            bytes[byteIndex] |= UInt8((quantized << shift) & 0xFF)
            if shift > 3, byteIndex + 1 < byteCount {
                bytes[byteIndex + 1] |= UInt8((quantized >> (8 - shift)) & 0xFF)
            }
        }
        return Data(bytes)
    }

    /// Decodes TDLib's packed 5-bit `voiceNote.waveform` `Data` into normalized `[0.08...1.0]` bar heights.
    public static func decodeTelegram5BitWaveform(_ data: Data?, targetCount: Int = 44) -> [Double] {
        guard let data, !data.isEmpty else {
            return []
        }
        let bytes = [UInt8](data)
        let sampleCount = (bytes.count * 8) / 5
        guard sampleCount > 0 else { return [] }

        var decoded: [Double] = []
        decoded.reserveCapacity(sampleCount)

        for index in 0..<sampleCount {
            let bitOffset = index * 5
            let byteIndex = bitOffset / 8
            let shift = bitOffset % 8
            guard byteIndex < bytes.count else { break }

            var raw = UInt16(bytes[byteIndex]) >> shift
            if shift > 3, byteIndex + 1 < bytes.count {
                raw |= UInt16(bytes[byteIndex + 1]) << (8 - shift)
            }
            let fiveBitValue = Double(raw & 0x1F) / 31.0
            decoded.append(min(max(fiveBitValue, 0.10), 1.0))
        }
        return resampleWaveform(decoded, targetCount: targetCount)
    }
}
