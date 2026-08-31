import SwiftUI

/// Sleek Apple Messages–proportioned (`34pt`-height capsule) Liquid Glass voice recording bar
/// with real-time decibel waveform bars, Cancel button, and `#0A84FF` / `#007AFF` `arrow.up.circle.fill` Send trigger.
public struct VoiceRecordingComposerBarView: View {
    @Bindable public var recorder: VoiceRecorderController
    public let onSendVoice: (RecordedVoicePayload) -> Void
    public let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        recorder: VoiceRecorderController,
        onSendVoice: @escaping (RecordedVoicePayload) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.recorder = recorder
        self.onSendVoice = onSendVoice
        self.onCancel = onCancel
    }

    private var iMessageBlue: Color {
        colorScheme == .dark
            ? Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)
            : Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0)
    }

    public var body: some View {
        GlassEffectContainer(spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.xs) {
                Button("Cancel Voice Recording", systemImage: "xmark") {
                    recorder.cancelRecording()
                    onCancel()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .keyboardShortcut(.cancelAction)

                HStack(spacing: GramgramSpacing.sm) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                        .opacity(reduceMotion ? 1.0 : (Int(recorder.elapsedSeconds * 2) % 2 == 0 ? 1.0 : 0.42))

                    Text(Self.formatDuration(recorder.elapsedSeconds))
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Canvas { context, size in
                        let samples = recorder.liveWaveformBars
                        let count = max(samples.count, 1)
                        let barWidth: CGFloat = 2.5
                        let totalBarsWidth = CGFloat(count) * barWidth
                        let gap = max(2, (size.width - totalBarsWidth) / CGFloat(max(count - 1, 1)))

                        for (idx, level) in samples.enumerated() {
                            let x = CGFloat(idx) * (barWidth + gap)
                            guard x + barWidth <= size.width else { break }
                            let height = max(3.5, size.height * CGFloat(level))
                            let y = (size.height - height) * 0.5
                            let rect = CGRect(x: x, y: y, width: barWidth, height: height)
                            context.fill(
                                Path(roundedRect: rect, cornerRadius: 1.25),
                                with: .color(iMessageBlue)
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 18)

                    Button {
                        if let payload = recorder.finishRecording() {
                            onSendVoice(payload)
                        } else {
                            onCancel()
                        }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white, iMessageBlue)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .accessibilityLabel("Send Voice Note")
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.leading, GramgramSpacing.md)
                .padding(.trailing, 6)
                .frame(minHeight: 34)
                .modifier(FunctionalRecorderGlassModifier(
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                ))
            }
        }
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct FunctionalRecorderGlassModifier: ViewModifier {
    let reduceTransparency: Bool
    let highContrast: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(GramgramPalette.windowBackground, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(
                            GramgramPalette.primaryLabel.opacity(highContrast ? 0.45 : 0.14),
                            lineWidth: 1
                        )
                }
        } else {
            #if arch(x86_64)
            content.glassEffect(.regular, in: Capsule())
            #else
            content.glassEffect(.regular.interactive(), in: Capsule())
            #endif
        }
    }
}
