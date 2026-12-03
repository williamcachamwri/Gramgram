import AppKit
import SwiftUI

/// Genuine behind-window macOS `NSVisualEffectView` clipped to continuous `28pt` corners so the floating
/// call pill blurs live desktop wallpaper behind the window without any WindowServer black shadow border.
private struct CallPillBehindWindowBlurView: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
        nsView.layer?.masksToBounds = true
    }
}

/// AppKit drag handle placed strictly behind the top caller/waveform header row inside the floating so the
/// `NSPanel` dragging top half moves the window via `performDrag(with:)` while the 5 bottom buttons receive instant first-m.
private struct CallHeaderWindowDragRegion: NSViewRepresentable {
    final class DragNSView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragNSView {
        DragNSView()
    }

    func updateNSView(_ nsView: DragNSView, context: Context) {}
}

/// macOS Tahoe Liquid Glass Call Pill porting `tdesktop/Telegram/SourceFiles/calls/` (`calls_panel.cpp`, /
/// `calls_emoji_fingerprint.cpp`, `calls_signal_bars.cpp`) to native Apple Continuity FaceTime call HUD design.
public struct ActiveCallOverlayView: View {
    @Bindable public var store: GramgramStore
    public let hostedInFloatingPanel: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @State private var committedDragOffset: CGSize = .zero
    @State private var activeDragTranslation: CGSize = .zero
    @State private var isDraggingInline: Bool = false
    @State private var locallyDismissedCallIds: Set<Int32> = []
    @State private var isEncryptionPopoverPresented: Bool = false
    @State private var isMorePopoverPresented: Bool = false
    @State private var isAddParticipantsPresented: Bool = false
    @State private var participantSearchQuery: String = ""
    @State private var selectedInviteUserIds: Set<Int64> = []
    @State private var isSpeakerOutputEnabled: Bool = true
    @State private var muteBounceTrigger: Int = 0
    @State private var videoBounceTrigger: Int = 0
    @State private var localMedia = CallLocalMedia.shared
    @State private var mediaController = CallMediaController.shared

    public init(store: GramgramStore, hostedInFloatingPanel: Bool = false) {
        self.store = store
        self.hostedInFloatingPanel = hostedInFloatingPanel
    }

    private var activeVisibleCall: ActiveCallSession? {
        guard let call = store.activeCall else { return nil }
        if locallyDismissedCallIds.contains(call.id) || FloatingCallPanelController.shared.isCallDismissed(call.id) {
            return nil
        }
        if !hostedInFloatingPanel && FloatingCallPanelController.shared.isPanelVisible {
            return nil
        }
        return call
    }

    public var body: some View {
        if let call = activeVisibleCall {
            callPillCard(for: call)
                .padding(hostedInFloatingPanel ? FloatingCallPanelController.shadowMargin : 8)
                .offset(
                    x: hostedInFloatingPanel ? 0 : committedDragOffset.width + activeDragTranslation.width,
                    y: hostedInFloatingPanel ? 0 : committedDragOffset.height + activeDragTranslation.height
                )
                .scaleEffect(isDraggingInline && !reduceMotion ? 1.015 : 1.0)
                .gesture(
                    hostedInFloatingPanel ? nil : inlineFluidDragGesture
                )
                .task(id: call.avatarFileId) {
                    if let fileId = call.avatarFileId, store.fileURL(for: fileId) == nil {
                        store.downloadFile(fileId: fileId)
                    }
                }
                .task(id: TerminalStateWatchKey(callId: call.id, isTerminal: isTerminalState(call.state))) {
                    guard isTerminalState(call.state) else { return }
                    try? await Task.sleep(for: .seconds(2.4))
                    hangUpAndCloseImmediately(callId: call.id)
                }
        }
    }

    // MARK: - Call Pill (`348 × 124pt`, `28pt` Continuous Capsule-Rect)

    private var isLocalCameraOrScreenOn: Bool {
        localMedia.isCameraOn || mediaController.isOutgoingCameraActive || mediaController.isOutgoingScreenShare
    }

    private func isExpanded(_ call: ActiveCallSession) -> Bool {
        call.isVideo
            || isLocalCameraOrScreenOn
            || mediaController.isRemoteVideoActive
            || mediaController.hasRemoteVideoFrame
    }

    @ViewBuilder
    private func callPillCard(for call: ActiveCallSession) -> some View {
        let expanded = isExpanded(call)
        Group {
            if expanded {
                faceTimeCard(for: call)
            } else {
                compactCallPill(for: call)
            }
        }
        .onAppear { syncPanelSize(for: call) }
        .onChange(of: expanded) { _, _ in syncPanelSize(for: call) }
        .onChange(of: isSpeakerOutputEnabled) { _, enabled in
            mediaController.setSpeakerMuted(!enabled)
        }
    }

    private func syncPanelSize(for call: ActiveCallSession) {
        guard hostedInFloatingPanel else { return }
        FloatingCallPanelController.shared.updateExpanded(isExpanded(call))
    }

    private func compactCallPill(for call: ActiveCallSession) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let highContrast = contrast == .increased

        return GlassEffectContainer(spacing: GramgramSpacing.sm) {
            VStack(spacing: GramgramSpacing.md) {
                topCallerAndWaveformRow(for: call)
                    .popover(isPresented: $isEncryptionPopoverPresented, arrowEdge: .bottom) {
                        encryptionKeyPopover(for: call)
                    }
                    .background {
                        if hostedInFloatingPanel {
                            CallHeaderWindowDragRegion()
                        }
                    }

                bottomFiveCircularButtonsRow(for: call)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(width: 348, height: 124)
            .background {
                if reduceTransparency {
                    shape.fill(Color(red: 0.10, green: 0.11, blue: 0.22))
                } else {
                    ZStack {
                        if hostedInFloatingPanel {
                            CallPillBehindWindowBlurView(cornerRadius: 28)
                        }
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.11, green: 0.11, blue: 0.28).opacity(0.60),
                                    Color(red: 0.07, green: 0.08, blue: 0.20).opacity(0.68)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .modifier(CallPillGlassSurface(cornerRadius: 28, reduceTransparency: reduceTransparency))
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(highContrast ? 0.45 : 0.24),
                            Color.white.opacity(highContrast ? 0.22 : 0.10)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.0
                )
            }
            .shadow(color: Color.black.opacity(0.38), radius: 16, x: 0, y: 8)
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Top Row: 44pt Avatar + Device Badge, Bold 15pt Name + 13pt Status, Dotted Audio Meter

    private func topCallerAndWaveformRow(for call: ActiveCallSession) -> some View {
        HStack(alignment: .center, spacing: GramgramSpacing.sm) {
            ZStack(alignment: .bottomTrailing) {
                PeerAvatarView(
                    peerID: call.userId,
                    title: call.peerTitle,
                    avatarURL: store.fileURL(for: call.avatarFileId),
                    size: 44
                )

                Circle()
                    .fill(Color.black)
                    .frame(width: 18, height: 18)
                    .overlay {
                        Image(systemName: call.emojis.isEmpty ? "iphone" : "lock.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(call.emojis.isEmpty ? Color.white : SubsystemTahoeStyle.callAcceptGreen)
                    }
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                    }
                    .offset(x: 2, y: 2)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(call.peerTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)

                callStatusSubtitle(for: call)
            }

            Spacer(minLength: GramgramSpacing.xs)

            dottedAudioLevelMeter(for: call)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func callStatusSubtitle(for call: ActiveCallSession) -> some View {
        if case .ready = call.state, let startedAt = call.startedAt {
            HStack(spacing: 6) {
                if CallMediaEngine.isAvailable && mediaController.transportState == .connecting {
                    Text("connecting…")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Color(red: 0.76, green: 0.78, blue: 0.98))
                } else if CallMediaEngine.isAvailable && mediaController.transportState == .reconnecting {
                    Text("reconnecting…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.orange.opacity(0.95))
                } else {
                    TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
                        let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
                        let mins = elapsed / 60
                        let secs = elapsed % 60
                        Text(String(format: "%02d:%02d", mins, secs))
                            .font(.system(size: 13, weight: .regular).monospacedDigit())
                            .contentTransition(.numericText())
                            .foregroundStyle(Color(red: 0.76, green: 0.78, blue: 0.98))
                    }
                }

                if CallMediaEngine.isAvailable {
                    signalBarsIndicator(bars: mediaController.signalBars)
                }

                if call.emojis.isEmpty == false {
                    Text(call.emojis.joined())
                        .font(.system(size: 12))
                        .help("End-to-End Encryption Key: \(call.emojis.joined(separator: " "))")
                }

                if CallMediaEngine.isAvailable && mediaController.isRemoteAudioMuted {
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .help("\(call.peerTitle)'s microphone is muted")
                } else if !CallMediaEngine.isAvailable {
                    Text("· no audio yet")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.orange.opacity(0.92))
                        .help("Call signalling works, but this build doesn't include the audio engine, so no sound is transmitted.")
                }
            }
        } else {
            Text(conversationalPhaseSubtitle(for: call))
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color(red: 0.76, green: 0.78, blue: 0.98))
                .lineLimit(1)
        }
    }

    private func signalBarsIndicator(bars: Int) -> some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(1...4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(index <= bars ? Color.white.opacity(0.92) : Color.white.opacity(0.28))
                    .frame(width: 2.3, height: CGFloat(3 + index * 2))
            }
        }
        .frame(height: 12)
        .help("Connection quality: \(bars)/4")
        .accessibilityLabel("Signal \(bars) of 4 bars")
    }

    private func conversationalPhaseSubtitle(for call: ActiveCallSession) -> String {
        switch call.state {
        case .pending(_, let isReceived):
            if !call.isOutgoing {
                return call.isVideo ? "incoming video call…" : "incoming Telegram call…"
            }
            return isReceived ? "ringing…" : "calling…"
        case .exchangingKeys:
            return "securing end-to-end keys…"
        case .ready:
            return "connected"
        case .hangingUp:
            return "ending call…"
        case .discarded(let reason):
            return reason.isEmpty ? "call ended" : reason.lowercased()
        case .error(let message):
            return message.lowercased()
        }
    }

    @ViewBuilder
    private func dottedAudioLevelMeter(for call: ActiveCallSession) -> some View {
        let dotColor = Color(red: 0.93, green: 0.96, blue: 0.44)
        let isHeadless = ProcessInfo.processInfo.environment["GRAMGRAM_HEADLESS_CAPTURE"] == "1"
        let shouldAnimate = !call.isMuted && !reduceMotion && !isHeadless && isLiveOrDialing(call.state)

        if shouldAnimate {
            TimelineView(.periodic(from: .now, by: 0.14)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate * 6.0
                let liveBoost = CallMediaEngine.isAvailable ? Double(min(max(mediaController.micAudioLevel * 2.2, 0), 1)) : 0.45
                HStack(spacing: 2.2) {
                    ForEach(0..<18, id: \.self) { idx in
                        let idleWave = 0.24 + 0.18 * abs(sin(phase + Double(idx) * 0.42))
                        let activeWave = liveBoost * (0.45 + 0.55 * abs(sin(phase * 1.4 + Double(idx) * 0.55)))
                        let opacity = min(1.0, idleWave + activeWave)
                        Circle()
                            .fill(dotColor.opacity(opacity))
                            .frame(width: 2.6, height: 2.6)
                    }
                }
            }
            .accessibilityHidden(true)
        } else {
            HStack(spacing: 2.2) {
                ForEach(0..<18, id: \.self) { _ in
                    Circle()
                        .fill(dotColor.opacity(call.isMuted ? 0.32 : 0.85))
                        .frame(width: 2.6, height: 2.6)
                }
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: - Bottom Row: 5 Evenly Spaced `40pt` Circular Buttons (All 4 Left Buttons Share Identical 40x40 Circles.)

    private func bottomFiveCircularButtonsRow(for call: ActiveCallSession) -> some View {
        let isIncomingPending = !call.isOutgoing && isPendingState(call.state)

        return HStack(spacing: 0) {
            // 1. Add Participants to Ongoing Call (`person.badge.plus` — Unigram / FaceTime style)
            circularCallGlassButton(
                symbol: "person.badge.plus",
                accessibilityTitle: "Add People to Call",
                isProminentWhite: isAddParticipantsPresented
            ) {
                if store.contacts.isEmpty {
                    Task { await store.loadContacts() }
                }
                participantSearchQuery = ""
                selectedInviteUserIds.removeAll()
                isAddParticipantsPresented.toggle()
            }
            .popover(isPresented: $isAddParticipantsPresented, arrowEdge: .bottom) {
                addParticipantsPopover(for: call)
            }

            Spacer(minLength: 0)

            // 2. Video (`video.fill`)
            circularCallGlassButton(
                symbol: isLocalCameraOrScreenOn ? "video.fill" : "video.slash.fill",
                accessibilityTitle: isLocalCameraOrScreenOn ? "Turn Camera Off" : "Turn Camera On",
                isProminentWhite: isLocalCameraOrScreenOn,
                symbolOpacity: 0.9,
                bounceTrigger: videoBounceTrigger
            ) {
                videoBounceTrigger += 1
                Task { await store.toggleCallCamera() }
            }

            Spacer(minLength: 0)

            // 3. Mute (`mic.slash.fill` / `mic.fill` — crisp white fill when muted)
            circularCallGlassButton(
                symbol: call.isMuted ? "mic.slash.fill" : "mic.fill",
                accessibilityTitle: call.isMuted ? "Unmute Microphone" : "Mute Microphone",
                isProminentWhite: call.isMuted,
                bounceTrigger: muteBounceTrigger
            ) {
                muteBounceTrigger += 1
                store.toggleCallMute()
            }

            Spacer(minLength: 0)

            // 4. More (`ellipsis`) — True `Button` with identical `40×40pt` translucent circle.
            circularCallGlassButton(
                symbol: "ellipsis",
                accessibilityTitle: "More Call Options",
                isProminentWhite: isMorePopoverPresented
            ) {
                isMorePopoverPresented.toggle()
            }
            .popover(isPresented: $isMorePopoverPresented, arrowEdge: .bottom) {
                moreCallOptionsPopover(for: call)
            }

            Spacer(minLength: 0)

            // 5. Accept (if incoming ringing) + End Call (`#FF3B30` vibrant circular button)
            if isIncomingPending {
                HStack(spacing: GramgramSpacing.xs) {
                    Button {
                        Task { try? await store.acceptCall(callId: call.id) }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(SubsystemTahoeStyle.callAcceptGreen)
                                .frame(width: 40, height: 40)
                            Image(systemName: "phone.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Color.white)
                        }
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .accessibilityLabel("Accept Incoming Call")

                    endCallButton(callId: call.id)
                }
            } else {
                endCallButton(callId: call.id)
            }
        }
    }

    private func circularCallGlassButton(
        symbol: String,
        accessibilityTitle: String,
        isProminentWhite: Bool = false,
        symbolOpacity: Double = 1.0,
        bounceTrigger: Int = 0,
        size: CGFloat = 40,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(isProminentWhite ? Color.white : Color.white.opacity(0.16))
                    .frame(width: size, height: size)
                    .overlay {
                        if !isProminentWhite {
                            Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                        }
                    }

                Image(systemName: symbol)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(
                        isProminentWhite
                            ? Color(red: 0.08, green: 0.09, blue: 0.18)
                            : Color.white.opacity(symbolOpacity)
                    )
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: bounceTrigger)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .accessibilityLabel(accessibilityTitle)
    }

    // MARK: - FaceTime-Style Video Card (`380 × 520pt`, `34pt` continuous corners)

    private func faceTimeCard(for call: ActiveCallSession) -> some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        let isIncomingPending = !call.isOutgoing && isPendingState(call.state)
        let showingRemoteVideo = mediaController.isRemoteVideoActive && mediaController.hasRemoteVideoFrame

        return ZStack {
            faceTimeBackdrop(for: call, showingRemoteVideo: showingRemoteVideo)

            VStack(spacing: 0) {
                VStack(spacing: 4) {
                    Text(call.peerTitle)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .shadow(color: .black.opacity(showingRemoteVideo ? 0.55 : 0), radius: 6, y: 2)
                        .lineLimit(1)
                    callStatusSubtitle(for: call)
                }
                .padding(.top, 30)
                .padding(.horizontal, 24)

                Spacer(minLength: 12)

                if !showingRemoteVideo {
                    ZStack(alignment: .bottom) {
                        PeerAvatarView(
                            peerID: call.userId,
                            title: call.peerTitle,
                            avatarURL: store.fileURL(for: call.avatarFileId),
                            size: 132
                        )
                        .shadow(color: Color.black.opacity(0.35), radius: 22, y: 10)
                    }
                }

                if !CallMediaEngine.isAvailable, case .ready = call.state {
                    Text("Video from \(call.peerTitle) isn't available in this version")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.top, 14)
                        .padding(.horizontal, 36)
                }

                Spacer(minLength: 12)

                faceTimeControls(for: call, isIncomingPending: isIncomingPending)
                    .padding(.bottom, 24)
            }
            .overlay(alignment: .bottomTrailing) {
                if mediaController.isOutgoingCameraActive || mediaController.isOutgoingScreenShare {
                    CallPixelBufferView(
                        pipe: mediaController.localVideoPipe,
                        mirrored: !mediaController.isOutgoingScreenShare
                    )
                    .frame(width: 104, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                    }
                    .shadow(color: Color.black.opacity(0.35), radius: 12, y: 6)
                    .padding(.trailing, 18)
                    .padding(.bottom, 118)
                    .transition(.scale(scale: 0.86, anchor: .bottomTrailing).combined(with: .opacity))
                    .accessibilityLabel(mediaController.isOutgoingScreenShare ? "Your shared screen" : "Your camera preview")
                } else if localMedia.isCameraOn {
                    CameraPreviewView(session: localMedia.session)
                        .frame(width: 104, height: 140)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                        }
                        .shadow(color: Color.black.opacity(0.35), radius: 12, y: 6)
                        .padding(.trailing, 18)
                        .padding(.bottom, 118)
                        .transition(.scale(scale: 0.86, anchor: .bottomTrailing).combined(with: .opacity))
                        .accessibilityLabel("Your camera preview")
                }
            }
        }
        .frame(width: 380, height: 520)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.42), radius: 22, x: 0, y: 12)
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86),
            value: isLocalCameraOrScreenOn
        )
        .environment(\.colorScheme, .dark)
        .popover(isPresented: $isEncryptionPopoverPresented, arrowEdge: .bottom) {
            encryptionKeyPopover(for: call)
        }
        .background {
            if hostedInFloatingPanel { CallHeaderWindowDragRegion() }
        }
    }

    private func faceTimeBackdrop(for call: ActiveCallSession, showingRemoteVideo: Bool) -> some View {
        let stops = TelegramPeerColor(slot: call.colorSlot).monogramGradientStops(highContrast: false)
        return ZStack {
            LinearGradient(
                colors: [
                    (stops.first ?? Color.blue).opacity(0.85),
                    (stops.last ?? Color.purple).opacity(0.55),
                    Color.black
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if showingRemoteVideo {
                CallPixelBufferView(pipe: mediaController.remoteVideoPipe, mirrored: false)
                    .transition(.opacity)

                LinearGradient(
                    colors: [
                        Color.black.opacity(0.46),
                        Color.clear,
                        Color.clear,
                        Color.black.opacity(0.52)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            } else {
                if !reduceTransparency {
                    PeerAvatarView(
                        peerID: call.userId,
                        title: call.peerTitle,
                        avatarURL: store.fileURL(for: call.avatarFileId),
                        size: 200
                    )
                    .scaleEffect(2.6)
                    .blur(radius: 60)
                    .opacity(0.55)
                }

                Color.black.opacity(0.28)
            }
        }
    }

    private func faceTimeControls(for call: ActiveCallSession, isIncomingPending: Bool) -> some View {
        HStack(spacing: 14) {
            circularCallGlassButton(
                symbol: isLocalCameraOrScreenOn ? "video.fill" : "video.slash.fill",
                accessibilityTitle: isLocalCameraOrScreenOn ? "Turn Camera Off" : "Turn Camera On",
                isProminentWhite: isLocalCameraOrScreenOn,
                bounceTrigger: videoBounceTrigger,
                size: 52
            ) {
                videoBounceTrigger += 1
                Task { await store.toggleCallCamera() }
            }

            circularCallGlassButton(
                symbol: call.isMuted ? "mic.slash.fill" : "mic.fill",
                accessibilityTitle: call.isMuted ? "Unmute Microphone" : "Mute Microphone",
                isProminentWhite: call.isMuted,
                bounceTrigger: muteBounceTrigger,
                size: 52
            ) {
                muteBounceTrigger += 1
                store.toggleCallMute()
            }

            circularCallGlassButton(
                symbol: "person.badge.plus",
                accessibilityTitle: "Add People to Call",
                isProminentWhite: isAddParticipantsPresented,
                size: 52
            ) {
                if store.contacts.isEmpty {
                    Task { await store.loadContacts() }
                }
                participantSearchQuery = ""
                selectedInviteUserIds.removeAll()
                isAddParticipantsPresented.toggle()
            }
            .popover(isPresented: $isAddParticipantsPresented, arrowEdge: .top) {
                addParticipantsPopover(for: call)
            }

            circularCallGlassButton(
                symbol: "ellipsis",
                accessibilityTitle: "More Call Options",
                isProminentWhite: isMorePopoverPresented,
                size: 52
            ) {
                isMorePopoverPresented.toggle()
            }
            .popover(isPresented: $isMorePopoverPresented, arrowEdge: .top) {
                moreCallOptionsPopover(for: call)
            }

            if isIncomingPending {
                Button {
                    Task { try? await store.acceptCall(callId: call.id) }
                } label: {
                    ZStack {
                        Circle().fill(SubsystemTahoeStyle.callAcceptGreen).frame(width: 52, height: 52)
                        Image(systemName: "phone.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                }
                .buttonStyle(TactilePressButtonStyle())
                .accessibilityLabel("Accept Incoming Call")
            }

            Button {
                hangUpAndCloseImmediately(callId: call.id)
            } label: {
                ZStack {
                    Circle().fill(SubsystemTahoeStyle.callHangupRed).frame(width: 52, height: 52)
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
            .buttonStyle(TactilePressButtonStyle())
            .accessibilityLabel("End Call")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .modifier(CallPillGlassSurface(cornerRadius: 40, reduceTransparency: reduceTransparency))
    }

    private func endCallButton(callId: Int32) -> some View {
        Button {
            hangUpAndCloseImmediately(callId: callId)
        } label: {
            ZStack {
                Circle()
                    .fill(SubsystemTahoeStyle.callHangupRed)
                    .frame(width: 40, height: 40)
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8)
                    }

                Image(systemName: "phone.down.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 40, height: 40)
            .contentShape(Circle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .accessibilityLabel("End Call")
    }

    private func hangUpAndCloseImmediately(callId: Int32) {
        isMorePopoverPresented = false
        isEncryptionPopoverPresented = false
        locallyDismissedCallIds.insert(callId)
        FloatingCallPanelController.shared.hide(dismissingCallId: callId)
        Task {
            await store.discardCall(callId: callId)
        }
    }

    private func moreCallOptionsPopover(for call: ActiveCallSession) -> some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            Button {
                isMorePopoverPresented = false
                if store.contacts.isEmpty {
                    Task { await store.loadContacts() }
                }
                participantSearchQuery = ""
                selectedInviteUserIds.removeAll()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    isAddParticipantsPresented = true
                }
            } label: {
                Label("Add People to Call…", systemImage: "person.badge.plus")
                    .font(GramgramTypography.controlLabel)
            }
            .buttonStyle(.plain)

            Divider()

            if CallMediaEngine.isAvailable {
                Button {
                    isMorePopoverPresented = false
                    store.toggleCallScreenShare()
                } label: {
                    Label(
                        mediaController.isOutgoingScreenShare ? "Stop Sharing Screen" : "Share Screen",
                        systemImage: "rectangle.inset.filled.and.person.filled"
                    )
                    .font(GramgramTypography.controlLabel)
                }
                .buttonStyle(.plain)

                Divider()
            }

            Toggle("Speaker Output", isOn: $isSpeakerOutputEnabled)
                .font(GramgramTypography.bodyMessage)
                .tint(SubsystemTahoeStyle.messagesBlue)

            if CallMediaEngine.isAvailable {
                if !mediaController.inputDevices.isEmpty {
                    Menu {
                        Button {
                            mediaController.selectInputDevice(uid: "")
                        } label: {
                            HStack {
                                Text("System Default")
                                if mediaController.selectedInputUID.isEmpty { Image(systemName: "checkmark") }
                            }
                        }
                        Divider()
                        ForEach(mediaController.inputDevices) { dev in
                            Button {
                                mediaController.selectInputDevice(uid: dev.uid)
                            } label: {
                                HStack {
                                    Text(dev.name)
                                    if mediaController.selectedInputUID == dev.uid { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        Label("Microphone", systemImage: "mic")
                            .font(GramgramTypography.controlLabel)
                    }
                    .menuStyle(.borderlessButton)
                }

                if !mediaController.outputDevices.isEmpty {
                    Menu {
                        Button {
                            mediaController.selectOutputDevice(uid: "")
                        } label: {
                            HStack {
                                Text("System Default")
                                if mediaController.selectedOutputUID.isEmpty { Image(systemName: "checkmark") }
                            }
                        }
                        Divider()
                        ForEach(mediaController.outputDevices) { dev in
                            Button {
                                mediaController.selectOutputDevice(uid: dev.uid)
                            } label: {
                                HStack {
                                    Text(dev.name)
                                    if mediaController.selectedOutputUID == dev.uid { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        Label("Audio Output", systemImage: "speaker.wave.2")
                            .font(GramgramTypography.controlLabel)
                    }
                    .menuStyle(.borderlessButton)
                }
            }

            if call.emojis.isEmpty == false {
                Divider()
                Button {
                    isMorePopoverPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        isEncryptionPopoverPresented = true
                    }
                } label: {
                    Label("Encryption Key (\(call.emojis.joined()))", systemImage: "lock.shield")
                        .font(GramgramTypography.controlLabel)
                }
                .buttonStyle(.plain)
            }

            Divider()

            if hostedInFloatingPanel {
                Button {
                    isMorePopoverPresented = false
                    FloatingCallPanelController.shared.hide()
                } label: {
                    Label("Dock Inside Workspace", systemImage: "pip.enter")
                        .font(GramgramTypography.controlLabel)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    isMorePopoverPresented = false
                    FloatingCallPanelController.shared.present(store: store)
                } label: {
                    Label("Float in Standalone Window", systemImage: "pip.exit")
                        .font(GramgramTypography.controlLabel)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(GramgramSpacing.md)
        .frame(width: 228)
    }

    private func addParticipantsPopover(for call: ActiveCallSession) -> some View {
        let q = participantSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidates: [TelegramUserProfile] = store.contacts.filter {
            !$0.isBot && $0.id != call.userId && $0.id != store.currentUser?.id
        }
        let existingIds = Set(candidates.map(\.id))
        for d in store.filteredDialogs where d.kind == .direct && d.peerId != call.userId && !existingIds.contains(d.peerId) {
            if let u = store.usersById[d.peerId], !u.isBot {
                candidates.append(u)
            }
        }
        let filtered = q.isEmpty ? candidates : candidates.filter {
            $0.fullName.localizedCaseInsensitiveContains(q) || $0.username.localizedCaseInsensitiveContains(q)
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Add People")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Spacer()
                if !selectedInviteUserIds.isEmpty {
                    Text("\(selectedInviteUserIds.count) selected")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Search contacts…", text: $participantSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.primary.opacity(0.08), in: Capsule())

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filtered.prefix(40)) { person in
                        let isChosen = selectedInviteUserIds.contains(person.id)
                        Button {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                if isChosen {
                                    selectedInviteUserIds.remove(person.id)
                                } else {
                                    selectedInviteUserIds.insert(person.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 9) {
                                PeerAvatarView(
                                    peerID: person.id,
                                    title: person.fullName,
                                    avatarURL: store.fileURL(for: person.avatarFileId),
                                    size: 30,
                                    overridePalette: TelegramPeerColor(slot: person.colorSlot),
                                    isDecorative: true
                                )
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(person.fullName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    Text(person.presence.subtitle)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(isChosen ? GramgramPalette.iMessageBlue : GramgramPalette.tertiaryLabel)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 196)

            HStack {
                Button("Cancel") {
                    isAddParticipantsPresented = false
                }
                .buttonStyle(.glass)
                .controlSize(.small)

                Spacer()

                Button("Add to Call") {
                    let chosen = Array(selectedInviteUserIds)
                    isAddParticipantsPresented = false
                    Task {
                        await store.addParticipantsToOngoingCall(call: call, additionalUserIds: chosen)
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .controlSize(.small)
                .disabled(selectedInviteUserIds.isEmpty)
            }
        }
        .padding(12)
        .frame(width: 272)
    }

    private func encryptionKeyPopover(for call: ActiveCallSession) -> some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            Label("End-to-End Encrypted Call", systemImage: "lock.shield.fill")
                .font(GramgramTypography.rowTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            if call.emojis.isEmpty {
                Text("Encryption key emojis appear as soon as Diffie-Hellman key exchange completes.")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            } else {
                Text(call.emojis.joined(separator: "  "))
                    .font(.system(size: 24))
                    .padding(.vertical, GramgramSpacing.xxs)

                Text("If these four emojis match on \(call.peerTitle)’s screen, this call is 100% end-to-end encrypted.")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
        }
        .padding(GramgramSpacing.md)
        .frame(width: 260)
    }

    private var inlineFluidDragGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                isDraggingInline = true
                activeDragTranslation = value.translation
            }
            .onEnded { value in
                let projectedX = committedDragOffset.width + value.predictedEndTranslation.width * 0.35 + value.translation.width * 0.65
                let projectedY = committedDragOffset.height + value.predictedEndTranslation.height * 0.35 + value.translation.height * 0.65
                let clampedX = min(max(projectedX, -640), 120)
                let clampedY = min(max(projectedY, -40), 520)

                committedDragOffset = CGSize(
                    width: committedDragOffset.width + value.translation.width,
                    height: committedDragOffset.height + value.translation.height
                )
                activeDragTranslation = .zero

                withAnimation(
                    reduceMotion
                        ? .easeOut(duration: 0.15)
                        : .spring(response: 0.36, dampingFraction: 0.84)
                ) {
                    isDraggingInline = false
                    committedDragOffset = CGSize(width: clampedX, height: clampedY)
                }
            }
    }

    private func isPendingState(_ phase: CallLifecyclePhase) -> Bool {
        if case .pending = phase { return true }
        return false
    }

    private func isLiveOrDialing(_ phase: CallLifecyclePhase) -> Bool {
        switch phase {
        case .pending, .exchangingKeys, .ready:
            true
        case .hangingUp, .discarded, .error:
            false
        }
    }

    private func isTerminalState(_ phase: CallLifecyclePhase) -> Bool {
        switch phase {
        case .discarded, .error:
            true
        default:
            false
        }
    }
}

private struct CallPillGlassSurface: ViewModifier {
    let cornerRadius: CGFloat
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        }
    }
}

private struct TerminalStateWatchKey: Equatable {
    let callId: Int32
    let isTerminal: Bool
}
