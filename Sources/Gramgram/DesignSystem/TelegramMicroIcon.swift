import SwiftUI

/// Discrete, zero-idle-CPU micro-animation preset roles inspired by native Telegram Desktop and SF Symbols 7.
///
/// Every preset is strictly value-driven (`0.0%` CPU at rest, zero perpetual timers) and honors Reduce Motion.
public enum TelegramMicroIconPreset: Hashable, Sendable {
    /// Upward paperplane / arrow launch impulse on send.
    case sendLaunch
    /// Smooth single-to-double read checkmark morph.
    case readCheckmark
    /// Tactile `-22°` tilt and drop when pinning/unpinning.
    case pinTiltDrop
    /// Bell swing + slash morph on mute toggle.
    case muteBellSlash
    /// Nib scribble bounce on `square.and.pencil` compose action.
    case composePencilTap
    /// Filter funnel/lines morph in the sidebar header.
    case filterMorph
    /// Elastic Tapback / emoji reaction pop.
    case reactionPop
    /// Playful bounce when opening the Emoji / GIF / Sticker popover.
    case emojiWink
    /// Gentle horizontal wiggle for validation or failed-delivery attention.
    case attentionWiggle
}

/// Reusable SF Symbol micro-interaction view combining SF Symbols 7 discrete effects with keyframe spring choreography.
///
/// Consumes `0.0%` CPU when idle: animations fire strictly when `trigger` or `systemName` changes.
public struct AnimatedSymbolIcon<Trigger: Equatable & Sendable>: View {
    public let systemName: String
    public let preset: TelegramMicroIconPreset
    public let trigger: Trigger
    public let size: CGFloat
    public let weight: Font.Weight
    public let foreground: Color?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        systemName: String,
        preset: TelegramMicroIconPreset,
        trigger: Trigger,
        size: CGFloat = 15,
        weight: Font.Weight = .medium,
        foreground: Color? = nil
    ) {
        self.systemName = systemName
        self.preset = preset
        self.trigger = trigger
        self.size = size
        self.weight = weight
        self.foreground = foreground
    }

    public var body: some View {
        if reduceMotion {
            baseSymbolView
                .symbolEffectsRemoved(true)
        } else {
            choreographedSymbolView
        }
    }

    @ViewBuilder
    private var baseSymbolView: some View {
        let symbol = Image(systemName: systemName)
            .font(.system(size: size, weight: weight))
            .contentTransition(.symbolEffect(.replace))
            .animation(GramgramMotion.resolved(GramgramMotion.symbolPop, reduceMotion: reduceMotion), value: systemName)

        if let foreground {
            symbol.foregroundStyle(foreground)
        } else {
            symbol
        }
    }

    @ViewBuilder
    private var choreographedSymbolView: some View {
        switch preset {
        case .sendLaunch:
            baseSymbolView
                .keyframeAnimator(initialValue: LaunchPose(), trigger: trigger) { view, pose in
                    view
                        .scaleEffect(pose.scale)
                        .offset(x: pose.offsetX, y: pose.offsetY)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(0.86, duration: 0.07)
                        SpringKeyframe(1.16, duration: 0.16, spring: .bouncy)
                        SpringKeyframe(1.0, duration: 0.18, spring: .smooth)
                    }
                    KeyframeTrack(\.offsetY) {
                        CubicKeyframe(2.0, duration: 0.07)
                        SpringKeyframe(-4.5, duration: 0.15, spring: .snappy)
                        SpringKeyframe(0.0, duration: 0.20, spring: .smooth)
                    }
                }

        case .readCheckmark:
            baseSymbolView
                .symbolEffect(.bounce.up.byLayer, value: trigger)

        case .pinTiltDrop:
            baseSymbolView
                .keyframeAnimator(initialValue: PinPose(), trigger: trigger) { view, pose in
                    view
                        .rotationEffect(.degrees(pose.angle))
                        .offset(y: pose.offsetY)
                        .scaleEffect(pose.scale)
                } keyframes: { _ in
                    KeyframeTrack(\.angle) {
                        CubicKeyframe(-22, duration: 0.10)
                        SpringKeyframe(6, duration: 0.14, spring: .snappy)
                        SpringKeyframe(0, duration: 0.18, spring: .smooth)
                    }
                    KeyframeTrack(\.offsetY) {
                        CubicKeyframe(-3.5, duration: 0.10)
                        SpringKeyframe(1.5, duration: 0.12, spring: .bouncy)
                        SpringKeyframe(0, duration: 0.16, spring: .smooth)
                    }
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(1.12, duration: 0.10)
                        SpringKeyframe(1.0, duration: 0.22, spring: .smooth)
                    }
                }

        case .muteBellSlash:
            baseSymbolView
                .symbolEffect(.wiggle.byLayer, value: trigger)

        case .composePencilTap:
            baseSymbolView
                .keyframeAnimator(initialValue: PencilPose(), trigger: trigger) { view, pose in
                    view
                        .rotationEffect(.degrees(pose.angle), anchor: .bottomLeading)
                        .scaleEffect(pose.scale)
                } keyframes: { _ in
                    KeyframeTrack(\.angle) {
                        CubicKeyframe(-12, duration: 0.09)
                        CubicKeyframe(7, duration: 0.09)
                        SpringKeyframe(0, duration: 0.18, spring: .smooth)
                    }
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(0.92, duration: 0.08)
                        SpringKeyframe(1.08, duration: 0.14, spring: .snappy)
                        SpringKeyframe(1.0, duration: 0.16, spring: .smooth)
                    }
                }

        case .filterMorph:
            baseSymbolView
                .symbolEffect(.bounce.down.byLayer, value: trigger)

        case .reactionPop:
            baseSymbolView
                .keyframeAnimator(initialValue: PopPose(), trigger: trigger) { view, pose in
                    view
                        .scaleEffect(pose.scale)
                        .offset(y: pose.offsetY)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        SpringKeyframe(1.32, duration: 0.15, spring: .bouncy)
                        SpringKeyframe(0.95, duration: 0.12, spring: .snappy)
                        SpringKeyframe(1.0, duration: 0.16, spring: .smooth)
                    }
                    KeyframeTrack(\.offsetY) {
                        CubicKeyframe(-4, duration: 0.12)
                        SpringKeyframe(0, duration: 0.20, spring: .smooth)
                    }
                }

        case .emojiWink:
            baseSymbolView
                .symbolEffect(.bounce.up, value: trigger)

        case .attentionWiggle:
            baseSymbolView
                .symbolEffect(.wiggle, value: trigger)
        }
    }
}

/// Typealias matching both naming conventions in swarm specs (`TelegramMicroIcon` & `AnimatedSymbolIcon`).
public typealias TelegramMicroIcon<Trigger: Equatable & Sendable> = AnimatedSymbolIcon<Trigger>

/// Apple Messages inline composer trailing control morphing smoothly between `waveform` (voice note)
/// and the iMessage Blue `arrow.up.circle.fill` (or `checkmark.circle.fill` when editing) send button.
public struct ComposerActionMorphIcon: View {
    public let hasSendableContent: Bool
    public let isEditingMessage: Bool
    public let sendTrigger: Int
    public let size: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        hasSendableContent: Bool,
        isEditingMessage: Bool = false,
        sendTrigger: Int = 0,
        size: CGFloat = 24
    ) {
        self.hasSendableContent = hasSendableContent
        self.isEditingMessage = isEditingMessage
        self.sendTrigger = sendTrigger
        self.size = size
    }

    public var body: some View {
        ZStack {
            if hasSendableContent {
                AnimatedSymbolIcon(
                    systemName: isEditingMessage ? "checkmark.circle.fill" : "arrow.up.circle.fill",
                    preset: .sendLaunch,
                    trigger: sendTrigger,
                    size: size,
                    weight: .semibold,
                    foreground: GramgramPalette.iMessageBlue
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale(scale: 0.55).combined(with: .opacity)
                )
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: max(14, size - 8), weight: .medium))
                    .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                    .frame(width: size, height: size)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .scale(scale: 0.65).combined(with: .opacity)
                    )
            }
        }
        .frame(width: size, height: size)
        .animation(GramgramMotion.resolved(GramgramMotion.symbolPop, reduceMotion: reduceMotion), value: hasSendableContent)
        .animation(GramgramMotion.resolved(GramgramMotion.symbolPop, reduceMotion: reduceMotion), value: isEditingMessage)
    }
}

/// Crisp Telegram / iMessage outgoing delivery indicator supporting `.sending` clock, single `.sent` check,
/// staggered double `.read` checkmarks, and red `.failed` (`!`) badge with zero idle CPU.
public struct TelegramReadCheckmarksView: View {
    public let status: DeliveryStatus
    public let size: CGFloat
    public let tint: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        status: DeliveryStatus,
        size: CGFloat = 11,
        tint: Color = GramgramPalette.iMessageBlue
    ) {
        self.status = status
        self.size = size
        self.tint = tint
    }

    public var body: some View {
        Group {
            switch status {
            case .sending:
                Image(systemName: "clock")
                    .font(.system(size: size - 1, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

            case .failed:
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: size + 2, weight: .semibold))
                    .foregroundStyle(GramgramPalette.destructive)
                    .symbolEffect(.wiggle, value: status)
                    .symbolEffectsRemoved(reduceMotion)

            case .sent:
                Image(systemName: "checkmark")
                    .font(.system(size: size - 1, weight: .semibold))
                    .foregroundStyle(tint)

            case .read:
                HStack(spacing: -max(3, size * 0.36)) {
                    Image(systemName: "checkmark")
                        .font(.system(size: size - 1, weight: .semibold))
                    Image(systemName: "checkmark")
                        .font(.system(size: size - 1, weight: .semibold))
                        .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                }
                .foregroundStyle(tint)
            }
        }
        .animation(GramgramMotion.resolved(GramgramMotion.symbolPop, reduceMotion: reduceMotion), value: status)
        .accessibilityLabel(accessibilityStatusDescription)
    }

    private var accessibilityStatusDescription: String {
        switch status {
        case .sending: "Sending"
        case .failed: "Not Delivered"
        case .sent: "Delivered"
        case .read: "Read"
        }
    }
}

/// Crisp vector Telegram Premium VIP star badge (`#6B73FF -> #9B59FF -> #DF57BC`) for Premium users,
/// bots, and groups/channels when no custom emoji status sticker is set (or while custom emoji stickers load).
///
/// Consumes `0.0%` idle CPU (pure vector `Shape`, zero timers) and supports optional `monochromeTint`
/// (e.g., `.white` when rendered on a selected iMessage Blue sidebar row).
public struct TelegramPremiumStarBadge: View {
    public let size: CGFloat
    public let monochromeTint: Color?

    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        size: CGFloat = 13,
        monochromeTint: Color? = nil
    ) {
        self.size = size
        self.monochromeTint = monochromeTint
    }

    public var body: some View {
        let starShape = TelegramPremiumStarShape()

        Group {
            if let monochromeTint {
                starShape
                    .fill(monochromeTint)
            } else {
                starShape
                    .fill(GramgramPalette.telegramPremiumGradient)
                    .overlay {
                        starShape
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(contrast == .increased ? 0.34 : 0.24),
                                        Color.clear
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .center
                                )
                            )
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Telegram Premium")
    }
}

/// Smoothly filleted 5-point Telegram Premium star vector shape with optical vertical centering.
public struct TelegramPremiumStarShape: Shape, Sendable {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let minDim = min(rect.width, rect.height)
        guard minDim > 0 else { return Path() }

        let cx = rect.midX
        let cy = rect.midY + minDim * 0.03
        let rOuter = minDim * 0.49
        let rInner = rOuter * 0.47

        var vertices: [CGPoint] = []
        vertices.reserveCapacity(10)
        for index in 0..<10 {
            let angle = -CGFloat.pi / 2.0 + CGFloat(index) * (CGFloat.pi / 5.0)
            let radius = (index.isMultiple(of: 2)) ? rOuter : rInner
            vertices.append(
                CGPoint(
                    x: cx + cos(angle) * radius,
                    y: cy + sin(angle) * radius
                )
            )
        }

        var path = Path()
        for index in 0..<10 {
            let prev = vertices[(index + 9) % 10]
            let curr = vertices[index]
            let next = vertices[(index + 1) % 10]
            let fillet: CGFloat = index.isMultiple(of: 2) ? 0.24 : 0.18

            let entry = CGPoint(
                x: curr.x + (prev.x - curr.x) * fillet,
                y: curr.y + (prev.y - curr.y) * fillet
            )
            let exit = CGPoint(
                x: curr.x + (next.x - curr.x) * fillet,
                y: curr.y + (next.y - curr.y) * fillet
            )

            if index == 0 {
                path.move(to: entry)
            } else {
                path.addLine(to: entry)
            }
            path.addQuadCurve(to: exit, control: curr)
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Keyframe Value Poses (`Sendable` for Swift 6 KeyframeAnimator)

private struct LaunchPose: Sendable {
    var scale: CGFloat = 1.0
    var offsetX: CGFloat = 0.0
    var offsetY: CGFloat = 0.0
}

private struct PinPose: Sendable {
    var angle: Double = 0.0
    var offsetY: CGFloat = 0.0
    var scale: CGFloat = 1.0
}

private struct PencilPose: Sendable {
    var angle: Double = 0.0
    var scale: CGFloat = 1.0
}

private struct PopPose: Sendable {
    var scale: CGFloat = 1.0
    var offsetY: CGFloat = 0.0
}
