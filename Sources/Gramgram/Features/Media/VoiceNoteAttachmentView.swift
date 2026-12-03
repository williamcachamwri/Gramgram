import SwiftUI

/// Sleek, compact Apple Messages & Telegram Desktop–styled Voice Note (`messageVoiceNote`) and
/// Music/Audio track (`messageAudio`) player calibrated for `#0A84FF` / `#007AFF` outgoing iMessage Blue bubbles
/// and `#262629` / `#E9E9EB` incoming bubbles.
///
/// - **Music / Audio Tracks (`audioTitle != nil`)**: Crisp `38pt` circular `#0A84FF` play/pause button, bold `13pt`
///   track title/filename on top, compact `MM:SS · Size` (`01:09 · 1.9 MB`, `00:00 · 45 B`) subtitle when idle
///   (zero fake waveform!), expanding to a slim interactive scrub bar + `1x` speed pill while playing.
/// - **Voice Notes (`audioTitle == nil`)**: Crisp `38pt` circular `#0A84FF` play/pause button, compact **34-bar**
///   scrubbable `Canvas` waveform, `0:14` duration, unlistened dot, and crisp `1x` speed pill.
public struct VoiceNoteAttachmentView: View {
    public let itemID: String
    public let fileID: Int32?
    public let localFileURL: URL?
    public var primarySlot: FileTransferSlot? = nil
    public let durationSeconds: Int
    public let resolvedBars: [Double]
    public let downloadProgress: Double?
    public let isOutgoing: Bool
    public let isUnlistened: Bool
    public let audioTitle: String?
    public let audioPerformer: String?
    public var audioByteSize: Int64? = nil
    public var audioMimeType: String = "audio/mpeg"
    public var fillsAvailableWidth: Bool = false
    public var chatId: Int64 = 0
    public var messageId: Int64 = 0
    public var speechTranscript: String? = nil
    public var isTranscribing: Bool = false
    public var liveTranscriptReader: (@MainActor () -> (transcript: String?, isTranscribing: Bool))? = nil
    public var onToggleTranscribe: (() -> Void)? = nil
    public let onRequestDownload: (() -> Void)?

    @Bindable private var playback = AudioPlaybackController.shared
    @State private var scrubOverrideFraction: Double?
    @State private var pendingAutoPlayAfterDownload = false
    @State private var tapBounceCounter = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        itemID: String,
        fileID: Int32? = nil,
        localFileURL: URL?,
        durationSeconds: Int,
        waveformSamples: [Double] = [],
        rawTelegramWaveform: Data? = nil,
        downloadProgress: Double? = nil,
        isOutgoing: Bool = false,
        isUnlistened: Bool = false,
        audioTitle: String? = nil,
        audioPerformer: String? = nil,
        audioByteSize: Int64? = nil,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.itemID = itemID
        self.fileID = fileID
        self.localFileURL = localFileURL
        self.durationSeconds = max(0, durationSeconds)
        if audioTitle != nil {
            self.resolvedBars = []
        } else {
            self.resolvedBars = Self.precomputeWaveformBars(
                samples: waveformSamples,
                raw5Bit: rawTelegramWaveform,
                seedKey: itemID
            )
        }
        self.downloadProgress = downloadProgress
        self.isOutgoing = isOutgoing
        self.isUnlistened = isUnlistened
        self.audioTitle = audioTitle
        self.audioPerformer = audioPerformer
        self.audioByteSize = audioByteSize
        self.onRequestDownload = onRequestDownload
    }

    private var iMessageBlue: Color {
        GramgramPalette.iMessageBlue
    }

    private var isAudioTrack: Bool {
        if let audioTitle, !audioTitle.isEmpty {
            return true
        }
        return false
    }

    private var isActiveItem: Bool {
        playback.activeItemID == itemID
    }

    private var isCurrentlyPlaying: Bool {
        isActiveItem && playback.isPlaying
    }

    private var displayFraction: Double {
        if let scrubOverrideFraction {
            return scrubOverrideFraction
        }
        return isActiveItem ? playback.normalizedProgress : 0
    }

    private var resolvedLocalURL: URL? {
        localFileURL ?? primarySlot?.localURL
    }

    private var resolvedTotalBytes: Int64 {
        if let slot = primarySlot, slot.state.expectedSize > 0 {
            return slot.state.expectedSize
        }
        return audioByteSize ?? 0
    }

    private var resolvedDownloadedBytes: Int64 {
        if let slot = primarySlot, slot.state.downloadedSize > 0 {
            return slot.state.downloadedSize
        }
        return 0
    }

    private var resolvedProgress: Double? {
        if let downloadProgress { return downloadProgress }
        if primarySlot?.state.isDownloadingActive == true {
            return primarySlot?.state.progress
        }
        return nil
    }

    private var primaryForeground: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryForeground: Color {
        isOutgoing ? .white.opacity(0.82) : GramgramPalette.secondaryLabel
    }

    private var speedPillLabel: String {
        switch playback.playbackSpeed {
        case .normal: "1x"
        case .fast: "1.5x"
        case .double: "2x"
        }
    }

    public var body: some View {
        let liveSpeech = liveTranscriptReader?()
        let activeTranscript = liveSpeech?.transcript ?? speechTranscript
        let activeTranscribing = liveSpeech?.isTranscribing ?? isTranscribing
        let maxW: CGFloat = isAudioTrack ? 336 : 284
        let coreStack = VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                playOrDownloadButton

                if isAudioTrack {
                    audioTrackContentColumn
                } else {
                    voiceNoteContentColumn(transcript: activeTranscript, transcribing: activeTranscribing)
                }
            }

            if let activeTranscript, !activeTranscript.isEmpty {
                Text(activeTranscript)
                    .font(.system(size: 12.5))
                    .foregroundStyle(primaryForeground.opacity(0.94))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }

        Group {
            if fillsAvailableWidth {
                coreStack
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                IntrinsicMaxWidthBubbleLayout(maxWidth: maxW) {
                    coreStack
                }
            }
        }
        .onChange(of: resolvedLocalURL) { _, newURL in
            if pendingAutoPlayAfterDownload, let newURL, FileManager.default.fileExists(atPath: newURL.path) {
                pendingAutoPlayAfterDownload = false
                playback.togglePlayback(
                    itemID: itemID,
                    fileURL: newURL,
                    fallbackDuration: TimeInterval(max(durationSeconds, 1)),
                    title: isAudioTrack ? audioTrackHeadline : "Voice Message",
                    artist: audioPerformer ?? "",
                    chatId: chatId,
                    messageId: messageId
                )
            }
        }
    }

    // MARK: - Music / Audio Track Layout (`messageAudio`)

    private var audioTrackHeadline: String {
        let title = (audioTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let performer = (audioPerformer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !performer.isEmpty && !title.isEmpty {
            return "\(performer) – \(title)"
        }
        return title.isEmpty ? "Audio Track" : title
    }

    private var audioTrackIdleSubtitle: String {
        let timePart = Self.formatPaddedMMSS(durationSeconds)
        let total = resolvedTotalBytes
        if primarySlot?.state.isDownloadingActive == true, total > 0 {
            let dlLabel = MediaCompactByteFormatter.string(fromByteCount: resolvedDownloadedBytes)
            let totalLabel = MediaCompactByteFormatter.string(fromByteCount: total)
            return "\(timePart) · \(dlLabel) / \(totalLabel)"
        }
        if total > 0 {
            return "\(timePart) · \(MediaCompactByteFormatter.string(fromByteCount: total))"
        }
        return timePart
    }

    private var audioTrackContentColumn: some View {
        VStack(alignment: .leading, spacing: (isActiveItem || scrubOverrideFraction != nil) ? 5 : 2) {
            Text(audioTrackHeadline)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(primaryForeground)
                .lineLimit(1)
                .truncationMode(.middle)

            if isActiveItem || scrubOverrideFraction != nil {
                slimAudioScrubBar
                    .frame(minWidth: 184, maxWidth: .infinity)
                    .frame(height: 10)

                HStack(spacing: 6) {
                    Text(formattedActiveAudioTimeLabel)
                        .font(.system(size: 11, weight: .regular).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(secondaryForeground)

                    Spacer(minLength: 6)

                    speedPillButton
                }
                .frame(minWidth: 184, maxWidth: .infinity)
            } else {
                Text(audioTrackIdleSubtitle)
                    .font(.system(size: 11, weight: .regular).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(secondaryForeground)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: fillsAvailableWidth ? .infinity : nil, alignment: .leading)
    }

    private var slimAudioScrubBar: some View {
        let currentFrac = displayFraction
        let activeTint: Color = isOutgoing ? .white : iMessageBlue
        let trackTint: Color = isOutgoing ? .white.opacity(0.32) : Color.primary.opacity(0.18)

        return GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let filledWidth = max(4, width * CGFloat(currentFrac))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackTint)
                    .frame(height: 4)

                Capsule()
                    .fill(activeTint)
                    .frame(width: min(filledWidth, width), height: 4)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        scrubOverrideFraction = min(max(Double(value.location.x / width), 0), 1)
                    }
                    .onEnded { value in
                        let frac = min(max(Double(value.location.x / width), 0), 1)
                        scrubOverrideFraction = nil
                        commitScrub(fraction: frac)
                    }
            )
        }
    }

    // MARK: - Voice Note Layout (`messageVoiceNote`)

    private func voiceNoteContentColumn(transcript: String?, transcribing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            scrubbableWaveformCanvas
                .frame(width: 164, height: 18)

            HStack(spacing: 5) {
                Text(formattedVoiceTimeLabel)
                    .font(.system(size: 11, weight: .regular).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(secondaryForeground)

                if isUnlistened && !isActiveItem {
                    Circle()
                        .fill(isOutgoing ? Color.white : iMessageBlue)
                        .frame(width: 6, height: 6)
                }

                Spacer(minLength: 3)

                Button {
                    playback.toggleVoiceClarity()
                } label: {
                    Image(systemName: playback.isVoiceClarityEnabled ? "waveform.badge.magnifyingglass" : "waveform.path")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(playback.isVoiceClarityEnabled ? (isOutgoing ? .white : iMessageBlue) : primaryForeground.opacity(0.8))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(
                                    playback.isVoiceClarityEnabled
                                        ? (isOutgoing ? Color.white.opacity(0.32) : iMessageBlue.opacity(0.16))
                                        : (isOutgoing ? Color.white.opacity(0.18) : Color.primary.opacity(0.07))
                                )
                        )
                }
                .buttonStyle(TactilePressButtonStyle())
                .help(playback.isVoiceClarityEnabled ? "Disable Voice Clarity EQ" : "Enable Voice Clarity Filter")

                if let onToggleTranscribe {
                    Button(action: onToggleTranscribe) {
                        Group {
                            if transcribing {
                                ProgressView().controlSize(.mini)
                            } else if transcript != nil {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 9.5, weight: .bold))
                            } else {
                                Text("→A")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            }
                        }
                        .foregroundStyle(primaryForeground)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isOutgoing ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                        )
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .help(transcript != nil ? "Hide Transcript" : "Voice-to-Text (recognizeSpeech)")
                }

                speedPillButton
            }
            .frame(width: 178)
        }
    }

    private var speedPillButton: some View {
        Button {
            playback.cycleSpeed()
        } label: {
            Text(speedPillLabel)
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(primaryForeground)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(
                    Capsule()
                        .fill(isOutgoing ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                )
        }
        .buttonStyle(TactilePressButtonStyle())
        .accessibilityLabel("Playback speed \(speedPillLabel)")
    }

    // MARK: - Shared 38pt Circular Play / Download Button

    private var playOrDownloadButton: some View {
        let activeURL = resolvedLocalURL
        let isReadyOnDisk = activeURL != nil
        let circleFill: Color = isOutgoing ? .white : iMessageBlue
        let glyphTint: Color = isOutgoing ? iMessageBlue : .white

        return Button {
            tapBounceCounter += 1
            if let url = activeURL, FileManager.default.fileExists(atPath: url.path) {
                playback.togglePlayback(
                    itemID: itemID,
                    fileURL: url,
                    fallbackDuration: TimeInterval(max(durationSeconds, 1)),
                    title: isAudioTrack ? audioTrackHeadline : "Voice Message",
                    artist: audioPerformer ?? "",
                    chatId: chatId,
                    messageId: messageId
                )
            } else if isAudioTrack, let fid = fileID, fid > 0 {
                // 1:1 `tdesktop` instant MP3/M4A chunk streaming (`<150ms` start without waiting for 100% download!)
                playback.toggleStreamingPlayback(
                    itemID: itemID,
                    fileId: fid,
                    expectedSize: resolvedTotalBytes,
                    mimeType: audioMimeType,
                    fileName: audioTitle ?? "audio.mp3",
                    fallbackDuration: TimeInterval(max(durationSeconds, 1)),
                    title: audioTrackHeadline,
                    artist: audioPerformer ?? "",
                    chatId: chatId,
                    messageId: messageId
                )
            } else {
                pendingAutoPlayAfterDownload = true
                onRequestDownload?()
            }
        } label: {
            ZStack {
                Circle()
                    .fill(circleFill)
                    .frame(width: 38, height: 38)

                if !isReadyOnDisk && (resolvedProgress != nil || pendingAutoPlayAfterDownload) {
                    let frac = min(max(resolvedProgress ?? 0.18, 0.10), 0.96)
                    Circle()
                        .stroke(glyphTint.opacity(0.28), lineWidth: 2.2)
                        .frame(width: 26, height: 26)
                    Circle()
                        .trim(from: 0, to: frac)
                        .stroke(
                            glyphTint,
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 26, height: 26)
                } else {
                    Image(systemName: isCurrentlyPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(glyphTint)
                        .offset(x: isCurrentlyPlaying ? 0 : 1.2)
                        .contentTransition(.symbolEffect(.replace.downUp))
                        .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: tapBounceCounter)
                }
            }
            .frame(width: 38, height: 38)
        }
        .buttonStyle(TactilePressButtonStyle())
        .accessibilityLabel(
            isCurrentlyPlaying
                ? (isAudioTrack ? "Pause audio track" : "Pause voice message")
                : (isAudioTrack ? "Play audio track" : "Play voice message")
        )
    }

    // MARK: - 34-Bar Scrubbable Voice Waveform Canvas

    private var scrubbableWaveformCanvas: some View {
        let bars = resolvedBars
        let currentFrac = displayFraction
        let activeTint = iMessageBlue

        return GeometryReader { proxy in
            Canvas { context, size in
                let count = max(bars.count, 1)
                let barWidth: CGFloat = 2.5
                let gap = max(1.5, (size.width - CGFloat(count) * barWidth) / CGFloat(max(count - 1, 1)))

                for (index, amplitude) in bars.enumerated() {
                    let x = CGFloat(index) * (barWidth + gap)
                    guard x + barWidth <= size.width + 1 else { break }
                    let barHeight = max(3.5, size.height * CGFloat(amplitude))
                    let y = (size.height - barHeight) * 0.5
                    let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)

                    let barPosition = Double(index) / Double(max(count - 1, 1))
                    let isPlayed = (isActiveItem || scrubOverrideFraction != nil) && barPosition <= currentFrac
                    let color: Color = if isOutgoing {
                        isPlayed ? .white : .white.opacity(0.42)
                    } else {
                        isPlayed ? activeTint : Color.primary.opacity(0.28)
                    }
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.25), with: .color(color))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let width = max(proxy.size.width, 1)
                        scrubOverrideFraction = min(max(Double(value.location.x / width), 0), 1)
                    }
                    .onEnded { value in
                        let width = max(proxy.size.width, 1)
                        let frac = min(max(Double(value.location.x / width), 0), 1)
                        scrubOverrideFraction = nil
                        commitScrub(fraction: frac)
                    }
            )
        }
    }

    private func commitScrub(fraction: Double) {
        if isActiveItem {
            playback.seek(
                itemID: itemID,
                fileURL: resolvedLocalURL,
                fraction: fraction,
                fallbackDuration: TimeInterval(max(durationSeconds, 1))
            )
        } else if let url = resolvedLocalURL, FileManager.default.fileExists(atPath: url.path) {
            playback.seek(
                itemID: itemID,
                fileURL: url,
                fraction: fraction,
                fallbackDuration: TimeInterval(max(durationSeconds, 1))
            )
        } else if isAudioTrack, let fid = fileID, fid > 0 {
            playback.toggleStreamingPlayback(
                itemID: itemID,
                fileId: fid,
                expectedSize: resolvedTotalBytes,
                mimeType: audioMimeType,
                fileName: audioTitle ?? "audio.mp3",
                fallbackDuration: TimeInterval(max(durationSeconds, 1)),
                title: audioTrackHeadline,
                artist: audioPerformer ?? "",
                chatId: chatId,
                messageId: messageId
            )
            playback.seek(
                itemID: itemID,
                fileURL: nil,
                fraction: fraction,
                fallbackDuration: TimeInterval(max(durationSeconds, 1))
            )
        } else {
            pendingAutoPlayAfterDownload = true
            onRequestDownload?()
        }
    }

    private var formattedVoiceTimeLabel: String {
        let total = isActiveItem && playback.durationSeconds > 0
            ? Int(playback.durationSeconds.rounded())
            : durationSeconds
        if isActiveItem || scrubOverrideFraction != nil {
            let safeTotal = max(1, total)
            let elapsed = Int((Double(safeTotal) * displayFraction).rounded(.down))
            return "\(Self.formatCompactMMSS(elapsed)) / \(Self.formatCompactMMSS(safeTotal))"
        }
        return Self.formatCompactMMSS(total)
    }

    private var formattedActiveAudioTimeLabel: String {
        let total = max(1, isActiveItem && playback.durationSeconds > 0 ? Int(playback.durationSeconds.rounded()) : durationSeconds)
        let elapsed = Int((Double(total) * displayFraction).rounded(.down))
        return "\(Self.formatPaddedMMSS(elapsed)) / \(Self.formatPaddedMMSS(total))"
    }

    private static func formatCompactMMSS(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        if clamped >= 3_600 {
            return String(format: "%d:%02d:%02d", clamped / 3_600, (clamped % 3_600) / 60, clamped % 60)
        }
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }

    private static func formatPaddedMMSS(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        if clamped >= 3_600 {
            return String(format: "%d:%02d:%02d", clamped / 3_600, (clamped % 3_600) / 60, clamped % 60)
        }
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    private static func precomputeWaveformBars(
        samples: [Double],
        raw5Bit: Data?,
        seedKey: String
    ) -> [Double] {
        let barCount = 34
        if !samples.isEmpty {
            return VoiceRecorderController.resampleWaveform(samples, targetCount: barCount)
        }
        let decoded = VoiceRecorderController.decodeTelegram5BitWaveform(raw5Bit, targetCount: barCount)
        if !decoded.isEmpty {
            return decoded
        }
        var bars: [Double] = []
        bars.reserveCapacity(barCount)
        var seed = UInt64(bitPattern: Int64(seedKey.hashValue))
        for _ in 0..<barCount {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let norm = Double((seed >> 33) % 68) / 100.0 + 0.18
            bars.append(min(max(norm, 0.18), 0.90))
        }
        return bars
    }
}
