import AppKit
import AVFoundation
import SwiftUI

/// Iconic frameless circular Telegram Video Note (`messageVideoNote`) with silent looping preview when idle,
/// click-to-unmute playback, live circular perimeter progress ring, and `1× / 1.5× / 2×` speed control.
public struct RoundVideoNoteView: View {
    public let itemID: String
    public let fileID: Int32?
    public let localVideoURL: URL?
    public let thumbnailURL: URL?
    public let minithumbnailData: Data?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let durationSeconds: Int
    public let downloadProgress: Double?
    public let isUnviewed: Bool
    public let diameter: CGFloat
    public var messageId: Int64 = 0
    public var liveTranscriptReader: (@MainActor () -> (transcript: String?, isTranscribing: Bool))? = nil
    public var onToggleTranscribe: (() -> Void)? = nil
    public var onPlaybackEnded: (@MainActor @Sendable () -> Void)? = nil
    public let onRequestDownload: (() -> Void)?

    @State private var isActiveUnmuted = false
    @State private var activePlayer: AVPlayer?
    @State private var activeProgress: Double = 0
    @State private var activeSpeed: VoicePlaybackSpeed = .normal
    @State private var progressObserverTask: Task<Void, Never>?
    @State private var endObserver: (any NSObjectProtocol)?
    @State private var pendingUnmuteAfterDownload = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        itemID: String = UUID().uuidString,
        fileID: Int32? = nil,
        localVideoURL: URL?,
        thumbnailURL: URL? = nil,
        minithumbnailData: Data? = nil,
        durationSeconds: Int,
        downloadProgress: Double? = nil,
        isUnviewed: Bool = false,
        diameter: CGFloat = 208,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.itemID = itemID
        self.fileID = fileID
        self.localVideoURL = localVideoURL
        self.thumbnailURL = thumbnailURL
        self.minithumbnailData = minithumbnailData
        self.durationSeconds = max(1, durationSeconds)
        self.downloadProgress = downloadProgress
        self.isUnviewed = isUnviewed
        self.diameter = diameter
        self.onRequestDownload = onRequestDownload
    }

    private var resolvedVideoURL: URL? {
        localVideoURL ?? primarySlot?.localURL
    }

    private var resolvedThumbURL: URL? {
        thumbnailURL ?? secondarySlot?.localURL
    }

    private var resolvedProgress: Double? {
        if let downloadProgress { return downloadProgress }
        if primarySlot?.state.isDownloadingActive == true {
            return primarySlot?.state.progress
        }
        return nil
    }

    private var isReadyOnDisk: Bool {
        resolvedVideoURL != nil
    }

    public var body: some View {
        let liveSpeech = liveTranscriptReader?()
        let activeTranscript = liveSpeech?.transcript
        let activeTranscribing = liveSpeech?.isTranscribing ?? false

        VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                ZStack {
                    if isActiveUnmuted, let activePlayer {
                        RoundActivePlayerLayerRepresentable(player: activePlayer)
                            .frame(width: diameter, height: diameter)
                            .clipShape(Circle())
                    } else {
                        var previewGif = NativeLoopingGifView(
                            localFileURL: resolvedVideoURL,
                            minithumbnailData: minithumbnailData,
                            fallbackThumbnailURL: resolvedThumbURL,
                            contentMode: .fill,
                            onRequestDownload: onRequestDownload
                        )
                        let _ = {
                            previewGif.primarySlot = primarySlot
                            previewGif.secondarySlot = secondarySlot
                        }()
                        previewGif
                            .frame(width: diameter, height: diameter)
                            .clipShape(Circle())
                    }

                    // Perimeter ring (consistent 3pt stroke width on track and progress)
                    Circle()
                        .stroke(Color.primary.opacity(0.14), lineWidth: 3)
                        .frame(width: diameter + 4, height: diameter + 4)

                    if isActiveUnmuted {
                        Circle()
                            .trim(from: 0, to: min(max(activeProgress, 0.02), 1.0))
                            .stroke(
                                GramgramPalette.iMessageBlue,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: diameter + 4, height: diameter + 4)
                    } else if !isReadyOnDisk, let progress = resolvedProgress {
                        Circle()
                            .trim(from: 0, to: min(max(progress, 0.08), 0.98))
                            .stroke(
                                GramgramPalette.iMessageBlue,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: diameter + 4, height: diameter + 4)
                    }
                }
                .contentShape(Circle())
                .onTapGesture {
                    handleTap()
                }

                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: isActiveUnmuted ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(timeBadgeText)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .contentTransition(.numericText())
                        if isUnviewed && !isActiveUnmuted {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .modifier(RoundBadgeGlassModifier(reduceTransparency: reduceTransparency))

                    if let onToggleTranscribe {
                        Button(action: onToggleTranscribe) {
                            Group {
                                if activeTranscribing {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(.white)
                                } else {
                                    Text(activeTranscript != nil ? "⌃" : "→A")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .modifier(RoundBadgeGlassModifier(reduceTransparency: reduceTransparency))
                        }
                        .buttonStyle(.plain)
                        .help(activeTranscript != nil ? "Hide Transcript" : "Video-to-Text (recognizeSpeech)")
                    }

                    if isActiveUnmuted {
                        Button {
                            activeSpeed = activeSpeed.next
                            activePlayer?.currentItem?.audioTimePitchAlgorithm = .timeDomain
                            activePlayer?.rate = Float(activeSpeed.rawValue)
                        } label: {
                            Text(activeSpeed.badgeLabel)
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .modifier(RoundBadgeGlassModifier(reduceTransparency: reduceTransparency))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Video note speed \(activeSpeed.badgeLabel)")
                    }
                }
                .padding(.bottom, 12)
            }
            .frame(width: diameter + 8, height: diameter + 8)

            if let activeTranscript, !activeTranscript.isEmpty {
                Text(activeTranscript)
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: diameter + 16, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("GramgramAutoPlayVideoNote"))) { note in
            guard messageId != 0,
                  let targetId = note.userInfo?["messageId"] as? Int64,
                  targetId == messageId
            else { return }
            if let url = resolvedVideoURL, isReadyOnDisk {
                startActiveUnmutedPlayback(url: url)
            } else {
                pendingUnmuteAfterDownload = true
                onRequestDownload?()
            }
        }
        .onDisappear {
            stopActivePlayback()
        }
        .onChange(of: resolvedVideoURL) { _, newURL in
            if pendingUnmuteAfterDownload, let newURL, FileManager.default.fileExists(atPath: newURL.path) {
                pendingUnmuteAfterDownload = false
                startActiveUnmutedPlayback(url: newURL)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Circular video message, \(durationSeconds) seconds")
        .accessibilityAddTraits(.isButton)
    }

    private var timeBadgeText: String {
        let displaySeconds: Int = if isActiveUnmuted {
            max(0, durationSeconds - Int((Double(durationSeconds) * activeProgress).rounded(.down)))
        } else {
            durationSeconds
        }
        return String(format: "%d:%02d", displaySeconds / 60, displaySeconds % 60)
    }

    private func handleTap() {
        if isActiveUnmuted {
            stopActivePlayback()
        } else if let url = resolvedVideoURL, isReadyOnDisk {
            startActiveUnmutedPlayback(url: url)
        } else {
            pendingUnmuteAfterDownload = true
            onRequestDownload?()
        }
    }

    private func startActiveUnmutedPlayback(url: URL) {
        AudioPlaybackController.shared.stop()
        stopActivePlayback()

        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        let player = AVPlayer(playerItem: item)
        player.isMuted = false
        self.activePlayer = player
        self.activeProgress = 0
        self.isActiveUnmuted = true
        let finishCallback = onPlaybackEnded

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                stopActivePlayback()
                finishCallback?()
            }
        }

        player.playImmediately(atRate: Float(activeSpeed.rawValue))
        let fallbackTotal = Double(max(durationSeconds, 1))
        progressObserverTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { break }
                let current = player.currentTime().seconds
                let total = (item.duration.seconds.isFinite && item.duration.seconds > 0)
                    ? item.duration.seconds
                    : fallbackTotal
                if current.isFinite && total > 0 {
                    activeProgress = min(max(current / total, 0), 1)
                }
            }
        }
    }

    private func stopActivePlayback() {
        progressObserverTask?.cancel()
        progressObserverTask = nil
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        activePlayer?.pause()
        activePlayer?.replaceCurrentItem(with: nil)
        activePlayer = nil
        isActiveUnmuted = false
        activeProgress = 0
    }
}

private struct RoundBadgeGlassModifier: ViewModifier {
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color.black.opacity(0.75), in: Capsule())
        } else {
            content.glassEffect(.regular, in: Capsule())
        }
    }
}

private struct RoundActivePlayerLayerRepresentable: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> RoundPlayerHostNSView {
        let view = RoundPlayerHostNSView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ nsView: RoundPlayerHostNSView, context: Context) {
        if nsView.playerLayer.player !== player {
            nsView.playerLayer.player = player
        }
    }

    static func dismantleNSView(_ nsView: RoundPlayerHostNSView, coordinator: ()) {
        nsView.playerLayer.player?.pause()
        nsView.playerLayer.player?.replaceCurrentItem(with: nil)
        nsView.playerLayer.player = nil
    }
}

@MainActor
private final class RoundPlayerHostNSView: NSView {
    let playerLayer = AVPlayerLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(playerLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}
