import AVFoundation
import Foundation
import MediaPlayer
import Observation

/// Discrete voice/audio playback speed presets (`1×`, `1.5×`, `2×`).
public enum VoicePlaybackSpeed: Double, CaseIterable, Sendable {
    case normal = 1.0
    case fast = 1.5
    case double = 2.0

    public var badgeLabel: String {
        switch self {
        case .normal: "1×"
        case .fast: "1.5×"
        case .double: "2×"
        }
    }

    public var next: VoicePlaybackSpeed {
        switch self {
        case .normal: .fast
        case .fast: .double
        case .double: .normal
        }
    }
}

/// Real `AVAudioPlayer` (with `AVPlayer` Opus/Ogg fallback) controller driving interactive scrubbing
/// and `1× / 1.5× / 2×` variable-rate voice note playback across Gramgram.
@MainActor
@Observable
public final class AudioPlaybackController: NSObject, AVAudioPlayerDelegate {
    public static let shared = AudioPlaybackController()

    public private(set) var activeItemID: String?
    public private(set) var activeTitle: String = ""
    public private(set) var activeArtist: String = ""
    public private(set) var activeChatId: Int64 = 0
    public private(set) var activeMessageId: Int64 = 0
    public private(set) var isPlaying: Bool = false
    public private(set) var currentTimeSeconds: TimeInterval = 0
    public private(set) var durationSeconds: TimeInterval = 0
    public private(set) var playbackSpeed: VoicePlaybackSpeed = .normal


}
