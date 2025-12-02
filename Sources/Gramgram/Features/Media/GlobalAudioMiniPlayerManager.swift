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
    @Bindable public var store: GramgramStore
    @Bindable var controller = GlobalAudioPlayerController.shared
    @Bindable var inlinePlayback = AudioPlaybackController.shared

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(store: GramgramStore) {
        self.store = store
    }

    public var body: some View {
        if inlinePlayback.activeItemID != nil {
            inlineControllerBar
        } else if let track = controller.activeTrack {
            standaloneTrackBar(track)
        }
    }

    private var inlineControllerBar: some View {
        HStack(spacing: 10) {
            Button {
                if let itemID = inlinePlayback.activeItemID {
                    if inlinePlayback.isPlaying {
                        inlinePlayback.seek(itemID: itemID, fileURL: nil, fraction: inlinePlayback.normalizedProgress)
                    }
                }
                // Toggle via direct play/pause
                if let url = inlineActiveURL {
                    inlinePlayback.togglePlayback(
                        itemID: inlinePlayback.activeItemID ?? "",
                        fileURL: url,
                        fallbackDuration: inlinePlayback.durationSeconds,
                        title: inlinePlayback.activeTitle,
                        artist: inlinePlayback.activeArtist,
                        chatId: inlinePlayback.activeChatId,
                        messageId: inlinePlayback.activeMessageId
                    )
                } else {
                    inlinePlayback.stop()
                }
            } label: {
                Image(systemName: inlinePlayback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(TactilePressButtonStyle())

            Button {
                if inlinePlayback.activeMessageId != 0, inlinePlayback.activeChatId != 0 {
                    Task { await store.jumpToMessage(inlinePlayback.activeMessageId, in: inlinePlayback.activeChatId) }
                } else if inlinePlayback.activeChatId != 0 {
                    store.selectedChatId = inlinePlayback.activeChatId
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(inlinePlayback.activeTitle.isEmpty ? "Voice Message" : inlinePlayback.activeTitle)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)

                        if !inlinePlayback.activeArtist.isEmpty {
                            Text("· \(inlinePlayback.activeArtist)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .lineLimit(1)
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.12))
                            Capsule()
                                .fill(GramgramPalette.iMessageBlue)
                                .frame(width: geo.size.width * inlinePlayback.normalizedProgress)
                        }
                    }
                    .frame(height: 3)
                }
            }
            .buttonStyle(.plain)

            Text(formatTime(inlinePlayback.currentTimeSeconds))
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(GramgramPalette.secondaryLabel)

            Button {
                inlinePlayback.cycleSpeed()
            } label: {
                Text(inlinePlayback.playbackSpeed.badgeLabel)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
            }
            .buttonStyle(TactilePressButtonStyle())

            Button {
                inlinePlayback.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(TactilePressButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private var inlineActiveURL: URL? {
        guard let itemID = inlinePlayback.activeItemID else { return nil }
        if let lastDash = itemID.lastIndex(of: "-"),
           let fid = Int32(itemID[itemID.index(after: lastDash)...])
        {
            return store.fileURL(for: fid)
        }
        return nil
    }

    private func standaloneTrackBar(_ track: GlobalAudioPlayerController.ActiveTrack) -> some View {
            HStack(spacing: 10) {
                Button {
                    controller.togglePlayPause()
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(TactilePressButtonStyle())

                Button {
                    if track.messageId != 0 {
                        Task { await store.jumpToMessage(track.messageId, in: track.chatId) }
                    } else if track.chatId != 0 {
                        store.selectedChatId = track.chatId
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(track.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .lineLimit(1)

                            if !track.artist.isEmpty {
                                Text("· \(track.artist)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                    .lineLimit(1)
                            }
                        }

                        GeometryReader { geo in
                            let pct = max(0, min(1, controller.currentTime / max(1, controller.duration)))
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.12))
                                Capsule()
                                    .fill(GramgramPalette.iMessageBlue)
                                    .frame(width: geo.size.width * pct)
                            }
                        }
                        .frame(height: 3)
                    }
                }
                .buttonStyle(.plain)

                Text(formatTime(controller.currentTime))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Button {
                    controller.cyclePlaybackRate()
                } label: {
                    Text(String(format: "%.1gx", controller.playbackRate))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
                }
                .buttonStyle(TactilePressButtonStyle())

                Button {
                    controller.stop()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(TactilePressButtonStyle())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
    }

    private func formatTime(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
