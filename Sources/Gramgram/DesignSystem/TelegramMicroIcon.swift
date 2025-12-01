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


}
