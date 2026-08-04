import AVFoundation
import MediaPlayer
import Observation
import SwiftUI

// MARK: - 1. Global Audio & Voice Playback Controller + macOS `MPNowPlayingInfoCenter` (#8)

@Observable
@MainActor
public final class GlobalAudioPlayerController {
    public static let shared = GlobalAudioPlayerController()

    public struct ActiveTrack: Equatable, Sendable {
        public let id: String
        public let chatId: Int64
        public let messageId: Int64
        public let title: String
        public let artist: String
        public let isVoiceNote: Bool
        public let localURL: URL
        public let duration: Double
    }

    public private(set) var activeTrack: ActiveTrack?
    public private(set) var isPlaying: Bool = false
    public private(set) var currentTime: Double = 0
    public private(set) var duration: Double = 1
    public private(set) var playbackRate: Float = 1.0

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var didSetupRemoteCommands = false

    private init() {}

    public func playOrToggle(track: ActiveTrack) {
        setupRemoteTransportControlsIfNeeded()

        if activeTrack?.id == track.id, let player {
            if isPlaying {
                player.pause()
                isPlaying = false
            } else {
                player.playImmediately(atRate: playbackRate)
                isPlaying = true
            }
            syncNowPlayingInfo()
            return
        }

        stop()

        let item = AVPlayerItem(url: track.localURL)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer
        self.activeTrack = track
        self.duration = max(1, track.duration)
        self.currentTime = 0
        self.isPlaying = true

        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let secs = max(0, CMTimeGetSeconds(time))
                if secs.isFinite {
                    self.currentTime = secs
                }
                if let itemDur = self.player?.currentItem?.duration {
                    let d = CMTimeGetSeconds(itemDur)
                    if d.isFinite && d > 0.5 {
                        self.duration = d
                    }
                }
                self.syncNowPlayingInfo()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPlaying = false
                self.currentTime = 0
                self.player?.seek(to: .zero)
                self.syncNowPlayingInfo()
            }
        }

        newPlayer.playImmediately(atRate: playbackRate)
        syncNowPlayingInfo()
    }

    public func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
        syncNowPlayingInfo()
    }

    public func cyclePlaybackRate() {
        let rates: [Float] = [1.0, 1.5, 2.0]
        let nextIdx = ((rates.firstIndex(of: playbackRate) ?? 0) + 1) % rates.count
        playbackRate = rates[nextIdx]
        if isPlaying {
            player?.rate = playbackRate
        }
        syncNowPlayingInfo()
    }

    public func seek(to fraction: Double) {
        guard let player else { return }
        let clamped = max(0, min(1, fraction))
        let targetSecs = duration * clamped
        currentTime = targetSecs
        player.seek(to: CMTime(seconds: targetSecs, preferredTimescale: 600))
        syncNowPlayingInfo()
    }

    public func stop() {
        if let player, let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player?.pause()
        player = nil
        isPlaying = false
        currentTime = 0
        activeTrack = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func setupRemoteTransportControlsIfNeeded() {
        guard !didSetupRemoteCommands else { return }
        didSetupRemoteCommands = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
    }

    private func syncNowPlayingInfo() {
        guard let track = activeTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        _ = info
    }
}

// MARK: - 2. Floating Apple Messages Liquid Glass Mini-Player Bar (#8)

public struct FloatingGlobalAudioMiniPlayerBar: View {

}
