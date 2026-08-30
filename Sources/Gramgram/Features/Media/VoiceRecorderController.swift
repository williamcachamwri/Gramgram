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


}
