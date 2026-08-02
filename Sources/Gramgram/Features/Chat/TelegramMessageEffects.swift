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

private struct TelegramDustCloudCanvas: View {
    let progress: Double
    let isOutgoing: Bool
    let isDark: Bool
    let seed: UInt64

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let padOuter: CGFloat = 36
            let bubbleW = size.width - padOuter * 2
            let bubbleH = size.height - padOuter * 2
            guard bubbleW > 4, bubbleH > 4, progress > 0.005 else { return }

            // Dense fine-grained 1:1 Telegram `spoiler_mess` dust field (`34 × 15 = 510` micro-particles)
            let cols = 34
            let rows = 15
            let padX: CGFloat = 6
            let padY: CGFloat = 5
            let innerW = max(8, bubbleW - padX * 2)
            let innerH = max(8, bubbleH - padY * 2)

            let primaryColor: Color = if isOutgoing {
                Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0)
            } else if isDark {
                Color(white: 0.76)
            } else {
                Color(white: 0.50)
            }
            let midAccentColor: Color = if isOutgoing {
                Color(red: 95.0 / 255.0, green: 185.0 / 255.0, blue: 255.0 / 255.0)
            } else if isDark {
                Color(white: 0.88)
            } else {
                Color(white: 0.64)
            }
            let highlightColor: Color = isOutgoing
                ? Color.white.opacity(0.95)
                : (isDark ? Color.white.opacity(0.68) : Color.black.opacity(0.36))

            for r in 0..<rows {
                for c in 0..<cols {
                    let idx = UInt64(r * cols + c)
                    var h = seed &+ (idx &* 0x9E37_79B9_7F4A_7C15)
                    h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
                    h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
                    h = h ^ (h >> 31)

                    let jitterX = CGFloat(h & 0xFF) / 255.0
                    let jitterY = CGFloat((h >> 8) & 0xFF) / 255.0
                    let normX = (CGFloat(c) + jitterX) / CGFloat(cols)
                    let normY = (CGFloat(r) + jitterY) / CGFloat(rows)

                    // Ignite smoothly along the sweeping diagonal erosion wave (`0.0 ... 0.46`)
                    let triggerAt = Double(normX) * 0.44 + Double(normY) * 0.04
                    guard progress > triggerAt else { continue }
                    let lifeSpan = 0.52 + Double((h >> 40) & 0xFF) / 255.0 * 0.06
                    let localT = min(1.0, (progress - triggerAt) / max(0.28, min(lifeSpan, 1.0 - triggerAt)))

                    // Slow, weightless deceleration (`easeOutCubic` + gentle sinusoidal air curl)
                    let decel = 1.0 - pow(1.0 - localT, 2.8)
                    let vxSeed = (Double((h >> 16) & 0xFFFF) / 65535.0) - 0.18
                    let vySeed = (Double((h >> 32) & 0xFFFF) / 65535.0) - 0.72
                    let curlPhase = Double((h >> 48) & 0xFF) / 255.0 * (.pi * 2.0)

                    let curlX = sin(localT * 4.2 + curlPhase) * 6.5 * localT
                    let curlY = cos(localT * 3.6 + curlPhase) * 4.5 * localT
                    let driftX = CGFloat(vxSeed * 46.0 * decel + curlX)
                    let driftY = CGFloat(vySeed * 42.0 * decel - localT * localT * 18.0 + curlY)

                    let x = padOuter + padX + normX * innerW + driftX
                    let y = padOuter + padY + normY * innerH + driftY

                    // Smooth bell-curve fade in -> lingering float -> silky exponential fade out
                    let fadeIn = min(1.0, localT / 0.14)
                    let fadeOut = pow(max(0.0, 1.0 - localT), 1.65)
                    let twinkle = 0.82 + 0.18 * sin(localT * 11.0 + curlPhase)
                    let alpha = fadeIn * fadeOut * twinkle
                    guard alpha > 0.015 else { continue }

                    let sizeBucket = (h >> 56) & 7
                    let baseRadius: CGFloat = switch sizeBucket {
                    case 0: 1.95
                    case 1, 2: 1.45
                    case 3, 4, 5: 1.12
                    default: 0.85
                    }
                    let radius = max(0.45, baseRadius * CGFloat(1.0 - localT * 0.38))
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)

                    var particleCtx = context
                    particleCtx.opacity = alpha
                    let colorPick = (h >> 52) & 7
                    let tint: Color = switch colorPick {
                    case 0, 1: highlightColor
                    case 2, 3: midAccentColor
                    default: primaryColor
                    }
                    particleCtx.fill(Path(ellipseIn: rect), with: .color(tint))
                }
            }
        }
    }
}

extension View {
    func telegramOutgoingSendEntrance(isActive: Bool, isOutgoing: Bool) -> some View {
        modifier(TelegramOutgoingSendEntranceModifier(isActiveEntrance: isActive, isOutgoing: isOutgoing))
    }

    func telegramParticleDisintegration(isDisintegrating: Bool, isOutgoing: Bool, seedId: Int64) -> some View {
        modifier(
            TelegramParticleDisintegrationModifier(
                isDisintegrating: isDisintegrating,
                isOutgoing: isOutgoing,
                seedId: seedId
            )
        )
    }
}
