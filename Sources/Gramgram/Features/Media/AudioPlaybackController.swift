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
    public func toggleStreamingPlayback(
        itemID: String,
        fileId: Int32,
        expectedSize: Int64 = 0,
        mimeType: String = "audio/mpeg",
        fileName: String = "audio.mp3",
        fallbackDuration: TimeInterval = 0,
        title: String = "Audio Track",
        artist: String = "",
        chatId: Int64 = 0,
        messageId: Int64 = 0
    ) {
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

        guard let streamItem = TDLibMediaStreamLoader.shared.makeStreamingPlayerItem(
            fileId: fileId,
            expectedSize: expectedSize,
            mimeType: mimeType,
            fileName: fileName
        ) else {
            return
        }

        stop()
        activeItemID = itemID
        activeTitle = title
        activeArtist = artist
        activeChatId = chatId
        activeMessageId = messageId

        let player = AVPlayer(playerItem: streamItem)
        player.automaticallyWaitsToMinimizeStalling = true
        self.fallbackAVPlayer = player
        self.durationSeconds = max(1, fallbackDuration)
        self.currentTimeSeconds = 0
        self.isPlaying = true

        fallbackEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: streamItem,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleFinishedPlayback()
            }
        }

        player.playImmediately(atRate: Float(playbackSpeed.rawValue))
        Task { [weak self] in
            if let cmDuration = try? await streamItem.asset.load(.duration),
               cmDuration.seconds.isFinite, cmDuration.seconds > 0
            {
                await MainActor.run {
                    if self?.activeItemID == itemID {
                        self?.durationSeconds = cmDuration.seconds
                    }
                }
            }
        }
        startProgressLoop()
        syncNowPlayingCenter()
    }

    /// Scrubs directly to `fraction` (`0.0 ... 1.0`) on the specified item (supports both local files and active streams).
    public func seek(itemID: String, fileURL: URL?, fraction: Double, fallbackDuration: TimeInterval = 0) {
        let clamped = min(max(fraction, 0), 1)
        if activeItemID != itemID {
            guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return }
            startNewPlayback(itemID: itemID, fileURL: fileURL, fallbackDuration: fallbackDuration)
        }

        let targetSeconds = durationSeconds * clamped
        currentTimeSeconds = targetSeconds

        if let player = avAudioPlayer {
            player.currentTime = targetSeconds
        } else if let player = fallbackAVPlayer {
            let cmTime = CMTime(seconds: targetSeconds, preferredTimescale: 600)
            player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    /// Cycles playback speed (`1×` → `1.5×` → `2×` → `1×`) and applies immediately if playing.
    public func cycleSpeed() {
        playbackSpeed = playbackSpeed.next
        let rate = Float(playbackSpeed.rawValue)
        if let player = avAudioPlayer {
            player.enableRate = true
            player.rate = rate
        } else if let player = fallbackAVPlayer, isPlaying {
            player.rate = rate
        }
    }

    /// Stops all audio playback and frees underlying players (`0.0%` idle CPU).
    public func stop() {
        progressTask?.cancel()
        progressTask = nil

        avAudioPlayer?.stop()
        avAudioPlayer = nil

        fallbackAVPlayer?.pause()
        fallbackAVPlayer?.replaceCurrentItem(with: nil)
        fallbackAVPlayer = nil
        if let obs = fallbackEndObserver {
            NotificationCenter.default.removeObserver(obs)
            fallbackEndObserver = nil
        }

        isPlaying = false
        currentTimeSeconds = 0
        durationSeconds = 0
        activeItemID = nil
        activeFileURL = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func setupRemoteMediaKeysIfNeeded() {
        guard !didRegisterRemoteCommands else { return }
        didRegisterRemoteCommands = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.resumeCurrent()
                self?.syncNowPlayingCenter()
            }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pauseCurrent()
                self?.syncNowPlayingCenter()
            }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isPlaying { self.pauseCurrent() } else { self.resumeCurrent() }
                self.syncNowPlayingCenter()
            }
            return .success
        }
    }

    private func syncNowPlayingCenter() {
        guard activeItemID != nil else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: activeTitle.isEmpty ? "Audio" : activeTitle,
            MPMediaItemPropertyArtist: activeArtist,
            MPMediaItemPropertyPlaybackDuration: durationSeconds,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTimeSeconds,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Float(playbackSpeed.rawValue) : 0.0
        ]
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    // MARK: - Internal Engine Management

    private func startNewPlayback(itemID: String, fileURL: URL, fallbackDuration: TimeInterval) {
        stop()
        activeItemID = itemID
        activeFileURL = fileURL

        // Primary path: AVAudioPlayer (`m4a`, `mp3`, `wav`, `aac`, `caf`)
        if let player = try? AVAudioPlayer(contentsOf: fileURL) {
            player.delegate = self
            player.enableRate = true
            player.rate = Float(playbackSpeed.rawValue)
            player.prepareToPlay()
            if player.play() {
                self.avAudioPlayer = player
                self.durationSeconds = player.duration > 0 ? player.duration : max(1, fallbackDuration)
                self.currentTimeSeconds = 0
                self.isPlaying = true
                startProgressLoop()
                return
            }
        }

        // Fallback path: AVPlayer (`org.xiph.ogg-audio` / `.oga` Opus voice notes from TDLib)
        let item = AVPlayerItem(url: fileURL)
        let player = AVPlayer(playerItem: item)
        self.fallbackAVPlayer = player
        self.durationSeconds = max(1, fallbackDuration)
        self.currentTimeSeconds = 0
        self.isPlaying = true

        fallbackEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleFinishedPlayback()
            }
        }

        player.playImmediately(atRate: Float(playbackSpeed.rawValue))
        Task { [weak self] in
            if let cmDuration = try? await item.asset.load(.duration),
               cmDuration.seconds.isFinite, cmDuration.seconds > 0
            {
                await MainActor.run {
                    if self?.activeItemID == itemID {
                        self?.durationSeconds = cmDuration.seconds
                    }
                }
            }
        }
        startProgressLoop()
    }

    private func pauseCurrent() {
        avAudioPlayer?.pause()
        fallbackAVPlayer?.pause()
        isPlaying = false
        progressTask?.cancel()
        progressTask = nil
    }

    private func resumeCurrent() {
        let rate = Float(playbackSpeed.rawValue)
        if let player = avAudioPlayer {
            player.enableRate = true
            player.rate = rate
            player.play()
            isPlaying = true
            startProgressLoop()
        } else if let player = fallbackAVPlayer {
            player.playImmediately(atRate: rate)
            isPlaying = true
            startProgressLoop()
        }
    }

    private func startProgressLoop() {
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.isPlaying else { break }
                if let player = self.avAudioPlayer {
                    self.currentTimeSeconds = player.currentTime
                    if player.duration > 0 {
                        self.durationSeconds = player.duration
                    }
                } else if let player = self.fallbackAVPlayer {
                    let secs = player.currentTime().seconds
                    if secs.isFinite && secs >= 0 {
                        self.currentTimeSeconds = secs
                    }
                }
            }
        }
    }

    private func handleFinishedPlayback() {
        progressTask?.cancel()
        progressTask = nil
        isPlaying = false
        currentTimeSeconds = 0
    }

    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        MainActor.assumeIsolated {
            handleFinishedPlayback()
        }
    }
}
