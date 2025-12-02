import AppKit
import SwiftUI

/// Authentic 1:1 Telegram Desktop + Apple Messages outgoing send entrance and
/// GPU slow-drifting dust-particle disintegration ("Thu hồi / Xoá tin nhắn") effects.
///
/// Performance guarantee (`x86_64` & `arm64`):
/// - Zero timers, zero `TimelineView`s, and zero offscreen buffers on stationary messages (`0.0%` idle CPU).
/// - `TimelineView(.animation)` mounts **only** on the specific message IDs inside `store.deletingMessageIds`
///   for the `0.95s` disintegration window, then tears down completely when the message is removed.
public enum TelegramMessageEffects {
    public static let disintegrationDuration: TimeInterval = 0.95
}

// MARK: - Outgoing Message Send Launch Modifier

struct TelegramOutgoingSendEntranceModifier: ViewModifier {
    let isActiveEntrance: Bool
    let isOutgoing: Bool

    @State private var hasSettled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isActiveEntrance: Bool, isOutgoing: Bool) {
        self.isActiveEntrance = isActiveEntrance
        self.isOutgoing = isOutgoing
        self._hasSettled = State(initialValue: !isActiveEntrance)
    }

    func body(content: Content) -> some View {
        let showLaunchState = !hasSettled && !reduceMotion
        content
            .scaleEffect(
                showLaunchState ? 0.92 : 1.0,
                anchor: isOutgoing ? .bottomTrailing : .bottomLeading
            )
            .offset(
                x: 0,
                y: showLaunchState ? 14 : 0
            )
            .opacity(showLaunchState ? 0.0 : 1.0)
            .onAppear {
                guard !hasSettled else { return }
                if reduceMotion {
                    hasSettled = true
                } else {
                    withAnimation(.spring(duration: 0.24, bounce: 0.0)) {
                        hasSettled = true
                    }
                }
            }
            .onChange(of: isActiveEntrance) { _, active in
                if active && hasSettled && !reduceMotion {
                    hasSettled = false
                    withAnimation(.spring(duration: 0.24, bounce: 0.0)) {
                        hasSettled = true
                    }
                }
            }
    }
}

// MARK: - 1:1 Telegram Particle Disintegration (Vaporize) Delete / Unsend Effect

struct TelegramParticleDisintegrationModifier: ViewModifier {
    let isDisintegrating: Bool
    let isOutgoing: Bool
    let seedId: Int64

    @State private var startedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if !isDisintegrating {
            content
        } else if reduceMotion {
            content
                .opacity(0.0)
                .animation(.easeOut(duration: 0.18), value: isDisintegrating)
        } else {
            TimelineView(.animation) { timeline in
                let origin = startedAt ?? timeline.date
                let elapsed = max(0, timeline.date.timeIntervalSince(origin))
                let rawProgress = min(1.0, elapsed / TelegramMessageEffects.disintegrationDuration)
                // Smooth erosion wave sweeps across bubble over first 52% (`0.49s`), leaving 48% (`0.46s`) for slow airy particle float
                let waveRaw = min(1.0, rawProgress / 0.52)
                let waveProgress = waveRaw * waveRaw * (3.0 - 2.0 * waveRaw)

                content
                    .scaleEffect(
                        1.0 - CGFloat(waveProgress) * 0.025,
                        anchor: isOutgoing ? .trailing : .leading
                    )
                    .mask {
                        GeometryReader { geo in
                            let w = max(1, geo.size.width)
                            let h = max(1, geo.size.height)
                            let band: CGFloat = min(64, max(28, w * 0.24))
                            let cutX = CGFloat(waveProgress) * (w + band) - band
                            HStack(spacing: 0) {
                                Color.clear
                                    .frame(width: max(0, min(w, cutX)))
                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.45), .black],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: min(band, max(0, w - max(0, cutX))))
                                Color.black
                                    .frame(maxWidth: .infinity)
                            }
                            .frame(width: w, height: h, alignment: .leading)
                        }
                    }
                    .opacity(1.0 - pow(waveProgress, 2.0) * 0.96)
                    .overlay {
                        TelegramDustCloudCanvas(
                            progress: rawProgress,
                            isOutgoing: isOutgoing,
                            isDark: colorScheme == .dark,
                            seed: UInt64(bitPattern: seedId)
                        )
                        .padding(-36)
                        .allowsHitTesting(false)
                    }
            }
            .onAppear {
                if startedAt == nil {
                    startedAt = Date()
                }
            }
        }
    }
}

