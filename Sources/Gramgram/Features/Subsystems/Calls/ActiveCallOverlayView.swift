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

/// AppKit drag handle placed strictly behind the top caller/waveform header row inside the floating `NSPanel`
/// so dragging the top half moves the window via `performDrag(with:)` while the 5 bottom buttons receive instant first-mouse clicks.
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

/// Pixel-accurate macOS Tahoe Liquid Glass Call Pill porting `tdesktop/Telegram/SourceFiles/calls/` (`calls_panel.cpp`,
/// `calls_emoji_fingerprint.cpp`, `calls_signal_bars.cpp`) to native Apple Continuity / FaceTime call HUD design.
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
    @State private var isSpeakerOutputEnabled: Bool = true
    @State private var muteBounceTrigger: Int = 0
    @State private var videoBounceTrigger: Int = 0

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

    // MARK: - 1:1 Image 8 Call Pill (`348 × 124pt`, `28pt` Continuous Capsule-Rect)

    private func callPillCard(for call: ActiveCallSession) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let highContrast = contrast == .increased

        return GlassEffectContainer(spacing: GramgramSpacing.sm) {
            VStack(spacing: GramgramSpacing.md) {
                topCallerAndWaveformRow(for: call)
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
                TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
                    let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
                    let mins = elapsed / 60
                    let secs = elapsed % 60
                    Text(String(format: "%02d:%02d", mins, secs))
                        .font(.system(size: 13, weight: .regular).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(Color(red: 0.76, green: 0.78, blue: 0.98))
                }

                if call.emojis.isEmpty == false {
                    Text(call.emojis.joined())
                        .font(.system(size: 12))
                        .help("End-to-End Encryption Key: \(call.emojis.joined(separator: " "))")
                }
            }
        } else {
            Text(conversationalPhaseSubtitle(for: call))
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color(red: 0.76, green: 0.78, blue: 0.98))
                .lineLimit(1)
        }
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

}
