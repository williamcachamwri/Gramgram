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

}
