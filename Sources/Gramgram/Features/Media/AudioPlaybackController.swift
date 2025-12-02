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

    public var normalizedProgress: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(currentTimeSeconds / durationSeconds, 0), 1)
    }

    private var avAudioPlayer: AVAudioPlayer?
    private var fallbackAVPlayer: AVPlayer?
    private var fallbackEndObserver: (any NSObjectProtocol)?
    private var progressTask: Task<Void, Never>?
    private var activeFileURL: URL?
    private var didRegisterRemoteCommands = false

    public override init() {
        super.init()
    }

    /// Toggles playback for the given voice/audio item and local file URL.
    public func togglePlayback(
        itemID: String,
        fileURL: URL,
        fallbackDuration: TimeInterval = 0,
        title: String = "Voice Message",
        artist: String = "",
        chatId: Int64 = 0,
        messageId: Int64 = 0
    ) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        setupRemoteMediaKeysIfNeeded()

        if activeItemID == itemID {
            if isPlaying {
                pauseCurrent()
            } else {
                resumeCurrent()
            }
            syncNowPlayingCenter()
            return
        }

        activeTitle = title
        activeArtist = artist
        activeChatId = chatId
        activeMessageId = messageId
        startNewPlayback(itemID: itemID, fileURL: fileURL, fallbackDuration: fallbackDuration)
        syncNowPlayingCenter()
    }

    /// Toggles progressive chunk-streamed playback (`tgstream://file/<fileId>`) for MP3/M4A/AAC tracks
    /// before TDLib finishes downloading 100% of the file (`<150ms` start + arbitrary seeking).

}
