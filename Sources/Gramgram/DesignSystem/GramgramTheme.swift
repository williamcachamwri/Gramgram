import AppKit
import SwiftUI

/// Strict base-4 / base-8 spacing tokens preventing arbitrary layout rhythm across macOS surfaces.
public enum GramgramSpacing {
    /// 4pt micro gap (inline icon-to-label, compact metadata stacks).
    public static let xxs: CGFloat = 4
    /// 8pt related control gap and compact internal padding.
    public static let xs: CGFloat = 8
    /// 12pt standard row / bubble internal horizontal padding.
    public static let sm: CGFloat = 12
    /// 16pt card padding and grouped control spacing.
    public static let md: CGFloat = 16
    /// 20pt standard macOS window / dialog margin.
    public static let lg: CGFloat = 20
    /// 24pt major section separation.
    public static let xl: CGFloat = 24
    /// 32pt wide structural stage separation.
    public static let xxl: CGFloat = 32
}

/// Native macOS SF Pro and SF Mono typographic hierarchy calibrated for Apple Messages on macOS Tahoe.
public enum GramgramTypography {
    /// 20pt Semibold — calm onboarding and authentication window title.
    public static let authTitle = Font.system(size: 20, weight: .semibold)
    /// 15pt Semibold — primary window, sheet, and inspector header title.
    public static let headerTitle = Font.system(size: 15, weight: .semibold)
    /// 14pt Semibold — grouped card or subsection title.
    public static let sectionTitle = Font.system(size: 14, weight: .semibold)
    /// 13.5pt Semibold — Apple Messages sidebar conversation row title.
    public static let dialogRowTitle = Font.system(size: 13.5, weight: .semibold)
    /// 13pt Semibold — conversation row title and emphasized desktop label.
    public static let rowTitle = Font.system(size: 13, weight: .semibold)
    /// 13pt Regular — standard macOS desktop body and iMessage bubble copy.
    public static let bodyMessage = Font.system(size: 13, weight: .regular)
    /// 12pt Regular — sidebar 2-line message preview and secondary supporting copy.
    public static let sidebarSecondary = Font.system(size: 12, weight: .regular)
    /// 12pt Medium — compact control label, sender header, and banner title.
    public static let controlLabel = Font.system(size: 12, weight: .medium)
    /// 11pt Regular — metadata, centered iMessage date headers, and delivery status.
    public static let captionMeta = Font.system(size: 11, weight: .regular)
    /// 11pt Regular Tabular — timestamps, counters, durations, and byte sizes.
    public static let tabularMeta = Font.system(size: 11, weight: .regular).monospacedDigit()
    /// 11pt Medium — compact section headers and badge labels.
    public static let sectionLabel = Font.system(size: 11, weight: .medium)
    /// 12pt SF Mono Regular — multi-line `PreCode` blocks and diagnostics.
    public static let codeBlock = Font.system(size: 12, weight: .regular, design: .monospaced)
    /// 12pt SF Mono Medium — inline `code` entities within message text.
    public static let inlineCode = Font.system(size: 12, weight: .medium, design: .monospaced)
}

/// Fluid, interruptible spring curves grounded in Apple's Designing Fluid Interfaces principles.
public enum GramgramMotion {
    /// Critically damped default spring (`dampingFraction = 1.0`) — fast, calm, zero overshoot.
    public static let structural = Animation.spring(response: 0.26, dampingFraction: 1.0)

    /// Snappy micro-transition for pointer hover, focus rings, and icon morphs.
    public static let hover = Animation.spring(response: 0.18, dampingFraction: 1.0)

    /// Tactile UI pop spring for Tapback reactions and symbol transitions.
    public static let symbolPop = Animation.spring(response: 0.30, dampingFraction: 0.68)

    /// Under-damped spring reserved strictly for momentum-carrying gesture releases.
    public static let momentum = Animation.spring(response: 0.32, dampingFraction: 0.82)

    /// Resolves an animation respecting the user's Reduce Motion accessibility preference.
    public static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? .easeInOut(duration: 0.14) : animation
    }

    /// Progressive rubber-band boundary resistance (`constant = 0.55`).
    public static func rubberband(_ overshoot: CGFloat, dimension: CGFloat, constant: CGFloat = 0.55) -> CGFloat {
        guard dimension > 0 else { return 0 }
        let magnitude = abs(overshoot)
        let damped = (magnitude * dimension * constant) / (dimension + constant * magnitude)
        return overshoot >= 0 ? damped : -damped
    }
}

/// Authentic 7-slot Telegram peer color palette (`peerId % 7`) with accessible Light/Dark variants.
public enum TelegramPeerColor: Int, CaseIterable, Hashable, Codable, Sendable {
    case red = 0
    case orange = 1
    case violet = 2
    case green = 3
    case cyan = 4
    case blue = 5
    case pink = 6

    /// Deterministically maps any TDLib user, group, or negative supergroup/channel ID to `0..<7`.
    public init(peerID: Int64) {
        let normalized: Int64 = peerID == .min ? 0 : abs(peerID)
        let slot = Int(normalized % 7)
        self = TelegramPeerColor(rawValue: slot) ?? .blue
    }

    /// Maps `PeerColorSlot` (`Models/ChatModels.swift`) onto `TelegramPeerColor`.
    public init(slot: PeerColorSlot) {
        self = TelegramPeerColor(rawValue: slot.rawValue) ?? .blue
    }

    /// Maps legacy `AvatarPalette` values onto the authentic 7-slot Telegram peer palette.
    public init(avatarPalette: AvatarPalette) {
        switch avatarPalette {
        case .coral: self = .red
        case .amber: self = .orange
        case .indigo: self = .violet
        case .emerald: self = .green
        case .teal: self = .cyan
        case .cerulean, .sapphire, .slate: self = .blue
        }
    }

    /// Two-stop subtle top-to-bottom avatar monogram fill calibrated for crisp white initials.

}
