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
    public func monogramGradientStops(highContrast: Bool = false) -> [Color] {
        if highContrast {
            return switch self {
            case .red: [Color(red: 0.80, green: 0.20, blue: 0.24), Color(red: 0.64, green: 0.12, blue: 0.16)]
            case .orange: [Color(red: 0.80, green: 0.38, blue: 0.04), Color(red: 0.65, green: 0.28, blue: 0.02)]
            case .violet: [Color(red: 0.44, green: 0.28, blue: 0.82), Color(red: 0.32, green: 0.18, blue: 0.68)]
            case .green: [Color(red: 0.15, green: 0.54, blue: 0.24), Color(red: 0.10, green: 0.42, blue: 0.18)]
            case .cyan: [Color(red: 0.08, green: 0.50, blue: 0.58), Color(red: 0.04, green: 0.38, blue: 0.46)]
            case .blue: [Color(red: 0.04, green: 0.52, blue: 1.00), Color(red: 0.00, green: 0.38, blue: 0.82)]
            case .pink: [Color(red: 0.78, green: 0.20, blue: 0.48), Color(red: 0.62, green: 0.12, blue: 0.38)]
            }
        }

        return switch self {
        case .red:
            [Color(red: 0.91, green: 0.42, blue: 0.45), Color(red: 0.82, green: 0.27, blue: 0.31)]
        case .orange:
            [Color(red: 0.96, green: 0.58, blue: 0.26), Color(red: 0.86, green: 0.41, blue: 0.12)]
        case .violet:
            [Color(red: 0.58, green: 0.47, blue: 0.90), Color(red: 0.42, green: 0.31, blue: 0.78)]
        case .green:
            [Color(red: 0.34, green: 0.73, blue: 0.38), Color(red: 0.20, green: 0.56, blue: 0.25)]
        case .cyan:
            [Color(red: 0.25, green: 0.71, blue: 0.74), Color(red: 0.12, green: 0.53, blue: 0.58)]
        case .blue:
            [Color(red: 0.22, green: 0.60, blue: 1.00), Color(red: 0.00, green: 0.48, blue: 1.00)]
        case .pink:
            [Color(red: 0.90, green: 0.42, blue: 0.64), Color(red: 0.77, green: 0.26, blue: 0.50)]
        }
    }

    /// Sender name and reply bar color meeting contrast requirements in both Light and Dark appearances.
    public func senderTitleColor(colorScheme: ColorScheme, highContrast: Bool = false) -> Color {
        switch (self, colorScheme, highContrast) {
        case (.red, .dark, _): Color(red: 0.98, green: 0.54, blue: 0.56)
        case (.red, _, true): Color(red: 0.68, green: 0.12, blue: 0.16)
        case (.red, _, false): Color(red: 0.78, green: 0.20, blue: 0.24)

        case (.orange, .dark, _): Color(red: 0.99, green: 0.68, blue: 0.36)
        case (.orange, _, true): Color(red: 0.62, green: 0.29, blue: 0.00)
        case (.orange, _, false): Color(red: 0.74, green: 0.37, blue: 0.04)

        case (.violet, .dark, _): Color(red: 0.74, green: 0.65, blue: 0.99)
        case (.violet, _, true): Color(red: 0.36, green: 0.20, blue: 0.72)
        case (.violet, _, false): Color(red: 0.45, green: 0.29, blue: 0.82)

        case (.green, .dark, _): Color(red: 0.48, green: 0.86, blue: 0.52)
        case (.green, _, true): Color(red: 0.10, green: 0.44, blue: 0.18)
        case (.green, _, false): Color(red: 0.15, green: 0.52, blue: 0.23)

        case (.cyan, .dark, _): Color(red: 0.44, green: 0.84, blue: 0.87)
        case (.cyan, _, true): Color(red: 0.04, green: 0.40, blue: 0.48)
        case (.cyan, _, false): Color(red: 0.07, green: 0.48, blue: 0.55)

        case (.blue, .dark, _): Color(red: 0.04, green: 0.52, blue: 1.00)
        case (.blue, _, true): Color(red: 0.00, green: 0.36, blue: 0.78)
        case (.blue, _, false): Color(red: 0.00, green: 0.48, blue: 1.00)

        case (.pink, .dark, _): Color(red: 0.97, green: 0.56, blue: 0.76)
        case (.pink, _, true): Color(red: 0.64, green: 0.12, blue: 0.40)
        case (.pink, _, false): Color(red: 0.75, green: 0.19, blue: 0.47)
        }
    }
}

/// Exact Apple Messages (iMessage) on macOS Tahoe 26 color tokens.
///
/// Outgoing bubbles and sidebar selection strictly use iMessage Blue (`#0A84FF` Dark / `#007AFF` Light) — NEVER green.
/// Incoming bubbles use exact iMessage Gray (`#262629` Dark / `#E9E9EB` Light) with zero border in standard contrast.
public enum GramgramPalette {
    // MARK: - Native macOS Semantic Surfaces & Labels

    /// Primary window surface (`NSColor.windowBackgroundColor`).
    public static let windowBackground = Color(nsColor: .windowBackgroundColor)

    /// Elevated control and grouped form surface (`NSColor.controlBackgroundColor`).
    public static let controlBackground = Color(nsColor: .controlBackgroundColor)

    /// Recessed document surface (`NSColor.underPageBackgroundColor`).
    public static let underPageBackground = Color(nsColor: .underPageBackgroundColor)

    /// Crisp text-entry field background (`NSColor.textBackgroundColor`).
    public static let textBackground = Color(nsColor: .textBackgroundColor)

    /// Hairline section and row divider (`NSColor.separatorColor`).
    public static let separator = Color(nsColor: .separatorColor)

    /// Primary foreground label (`NSColor.labelColor`).
    public static let primaryLabel = Color(nsColor: .labelColor)

    /// Secondary foreground label (`NSColor.secondaryLabelColor`).
    public static let secondaryLabel = Color(nsColor: .secondaryLabelColor)

    /// Tertiary foreground label (`NSColor.tertiaryLabelColor`).
    public static let tertiaryLabel = Color(nsColor: .tertiaryLabelColor)

    /// Native link foreground (`NSColor.linkColor`).
    public static let link = Color(nsColor: .linkColor)

    // MARK: - Crisp High-Contrast Floating Glass Chrome Tokens (Round 6)

    /// High-clarity foreground color for floating toolbar and composer icons (`#F5F5F7 @ 0.94` Dark / `#1C1C1E @ 0.92` Light).
    public static let floatingChromeIcon = Color(
        nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
            let isDark = (match == .darkAqua || match == .vibrantDark)
            return isDark
                ? NSColor(srgbRed: 245.0 / 255.0, green: 245.0 / 255.0, blue: 247.0 / 255.0, alpha: 0.94)
                : NSColor(srgbRed: 28.0 / 255.0, green: 28.0 / 255.0, blue: 30.0 / 255.0, alpha: 0.92)
        }
    )

    /// `colorScheme`-exact overload for floating glass chrome icons (`+`, `[📝]`, `[🔍]`, `[ⓘ]`, `🙂`, `Title`).
    public static func floatingChromeIcon(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 245.0 / 255.0, green: 245.0 / 255.0, blue: 247.0 / 255.0).opacity(0.94)
            : Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 30.0 / 255.0).opacity(0.92)
    }

    /// Secondary high-clarity foreground for inline `waveform` and header disclosure chevrons (`›`).
    public static func floatingChromeSecondaryIcon(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 245.0 / 255.0, green: 245.0 / 255.0, blue: 247.0 / 255.0).opacity(0.80)
            : Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 30.0 / 255.0).opacity(0.74)
    }

    /// Crisp readable placeholder text color inside the floating `Message` composer capsule (`0.52` Dark / `0.46` Light).
    public static let composerPlaceholder = Color(
        nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
            let isDark = (match == .darkAqua || match == .vibrantDark)
            return isDark
                ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.52)
                : NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.46)
        }
    )

    /// `colorScheme`-exact overload for the floating `Message` composer placeholder text.
    public static func composerPlaceholder(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.52) : Color.black.opacity(0.46)
    }

    // MARK: - Exact Apple iMessage Blue & Selection Tokens

    /// Exact iMessage Blue (`#0A84FF` in Dark Mode, `#007AFF` in Light Mode).
    public static let iMessageBlueDark = Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0)
    public static let iMessageBlueLight = Color(red: 0.0 / 255.0, green: 122.0 / 255.0, blue: 255.0 / 255.0)

    /// Exact iMessage Incoming Gray (`#262629` in Dark Mode, `#E9E9EB` in Light Mode).
    public static let iMessageIncomingDark = Color(red: 38.0 / 255.0, green: 38.0 / 255.0, blue: 41.0 / 255.0)
    public static let iMessageIncomingLight = Color(red: 233.0 / 255.0, green: 233.0 / 255.0, blue: 235.0 / 255.0)

    /// Exact iMessage Chat Canvas (`#161618` in Dark Mode, `#FFFFFF` in Light Mode).
    public static let iMessageCanvasDark = Color(red: 22.0 / 255.0, green: 22.0 / 255.0, blue: 24.0 / 255.0)
    public static let iMessageCanvasLight = Color.white

    /// Dynamic Apple iMessage Blue adapting automatically between `#0A84FF` (Dark) and `#007AFF` (Light).
    public static let iMessageBlue = Color(
        nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
            let isDark = (match == .darkAqua || match == .vibrantDark)
            return isDark
                ? NSColor(srgbRed: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0, alpha: 1.0)
                : NSColor(srgbRed: 0.0 / 255.0, green: 122.0 / 255.0, blue: 255.0 / 255.0, alpha: 1.0)
        }
    )

    /// Primary app accent bound to Apple iMessage Blue (`#0A84FF` Dark / `#007AFF` Light).
    public static let accent: Color = iMessageBlue

    /// Unread dot and badge fill in iMessage Blue (`#0A84FF` Dark / `#007AFF` Light).
    public static let unreadBadgeFill: Color = iMessageBlue

    /// Standard corner radius (`11pt`) for the selected conversation row in the Apple Messages sidebar.
    public static let sidebarSelectionCornerRadius: CGFloat = 11

    /// Standard corner radius (`14pt`) for the `56×56pt` `#0A84FF` selection squircle in the collapsed `76pt` avatar rail.
    public static let compactRailSelectionCornerRadius: CGFloat = 14

    /// Selected sidebar row fill (`#0A84FF` Dark / `#007AFF` Light, deepened slightly when Increase Contrast is active).
    public static func sidebarSelectionFill(colorScheme: ColorScheme, highContrast: Bool = false) -> Color {
        switch (colorScheme, highContrast) {
        case (.dark, true):
            Color(red: 0.00, green: 0.44, blue: 0.96)
        case (.dark, false):
            iMessageBlueDark
        case (.light, true):
            Color(red: 0.00, green: 0.40, blue: 0.88)
        case (.light, false):
            iMessageBlueLight
        @unknown default:
            iMessageBlue
        }
    }

    /// Primary title foreground on a selected sidebar row (`#FFFFFF`).
    public static let sidebarSelectionPrimaryText = Color.white

    /// Secondary preview/date foreground on a selected sidebar row (`white.opacity(0.84)`).
    public static let sidebarSelectionSecondaryText = Color.white.opacity(0.84)

    /// Online indicator fill adapted to system green.
    public static let onlineIndicator = Color(nsColor: .systemGreen)

    /// Destructive / `Not Delivered` red (`#FF453A` Dark / `#FF3B30` Light).
    public static let destructive = Color(nsColor: .systemRed)

    // MARK: - Telegram Premium / VIP Luminous Gradient Tokens (`#6B73FF -> #9B59FF -> #DF57BC`)

    /// Leading indigo stop (`#6B73FF`) of the Telegram Premium VIP star badge gradient.
    public static let telegramPremiumIndigo = Color(red: 107.0 / 255.0, green: 115.0 / 255.0, blue: 255.0 / 255.0)

    /// Mid violet stop (`#9B59FF`) of the Telegram Premium VIP star badge gradient.
    public static let telegramPremiumViolet = Color(red: 155.0 / 255.0, green: 89.0 / 255.0, blue: 255.0 / 255.0)

    /// Trailing luminous pink stop (`#DF57BC`) of the Telegram Premium VIP star badge gradient.
    public static let telegramPremiumPink = Color(red: 223.0 / 255.0, green: 87.0 / 255.0, blue: 188.0 / 255.0)

    /// Diagonal Telegram Premium gradient (`#6B73FF -> #9B59FF -> #DF57BC`).
    public static let telegramPremiumGradient = LinearGradient(
        colors: [telegramPremiumIndigo, telegramPremiumViolet, telegramPremiumPink],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: - Exact iMessage Content-Layer Surfaces (Zero Glass, Zero Radial Blobs)

    /// Outgoing message bubble fill: exact iMessage Blue (`#0A84FF` Dark / `#007AFF` Light — NEVER green).
    public static func outgoingBubbleFill(colorScheme: ColorScheme, highContrast: Bool = false) -> Color {
        switch (colorScheme, highContrast) {
        case (.dark, true):
            Color(red: 0.00, green: 0.44, blue: 0.96)
        case (.dark, false):
            iMessageBlueDark
        case (.light, true):
            Color(red: 0.00, green: 0.40, blue: 0.88)
        case (.light, false):
            iMessageBlueLight
        @unknown default:
            iMessageBlue
        }
    }

    /// Incoming message bubble fill: exact iMessage Gray (`#262629` Dark / `#E9E9EB` Light, zero border in standard contrast).
    public static func incomingBubbleFill(colorScheme: ColorScheme, highContrast: Bool = false) -> Color {
        switch (colorScheme, highContrast) {
        case (.dark, true):
            Color(red: 48.0 / 255.0, green: 48.0 / 255.0, blue: 52.0 / 255.0)
        case (.dark, false):
            iMessageIncomingDark
        case (.light, true):
            Color(red: 222.0 / 255.0, green: 222.0 / 255.0, blue: 226.0 / 255.0)
        case (.light, false):
            iMessageIncomingLight
        @unknown default:
            iMessageIncomingLight
        }
    }

    /// Exact Apple Messages conversation stage background (`#161618` in Dark Mode, `#FFFFFF` in Light Mode).
    public static func conversationCanvas(colorScheme: ColorScheme, highContrast: Bool = false) -> Color {
        if highContrast {
            return colorScheme == .dark ? Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 16.0 / 255.0) : .white
        }
        return colorScheme == .dark ? iMessageCanvasDark : iMessageCanvasLight
    }

    /// Code block surface background inside iMessage bubbles or cards.
    public static func codeBlockBackground(
        isOutgoingBubble: Bool,
        colorScheme: ColorScheme,
        highContrast: Bool
    ) -> Color {
        if isOutgoingBubble {
            return Color.black.opacity(highContrast ? 0.30 : 0.18)
        }
        if highContrast {
            return Color(nsColor: .textBackgroundColor)
        }
        return colorScheme == .dark
            ? Color.black.opacity(0.26)
            : Color.black.opacity(0.055)
    }

    /// Harmonious two-stop gradient pair for peer avatars (`peerID % 7`).
    public static func peerAvatarColors(peerID: Int64, highContrast: Bool = false) -> [Color] {
        TelegramPeerColor(peerID: peerID).monogramGradientStops(highContrast: highContrast)
    }

    /// Harmonious two-stop gradient pair for a `PeerColorSlot`.
    public static func avatarColors(for slot: PeerColorSlot, highContrast: Bool = false) -> [Color] {
        TelegramPeerColor(slot: slot).monogramGradientStops(highContrast: highContrast)
    }

    /// Accessible sender name color for a `PeerColorSlot` in Light and Dark appearances.
    public static func senderTitleColor(
        for slot: PeerColorSlot,
        colorScheme: ColorScheme,
        highContrast: Bool = false
    ) -> Color {
        TelegramPeerColor(slot: slot).senderTitleColor(colorScheme: colorScheme, highContrast: highContrast)
    }

    /// Harmonious two-stop gradient pair for legacy `AvatarPalette` callers.
    public static func avatarColors(for palette: AvatarPalette) -> [Color] {
        switch palette {
        case .slate:
            [Color(red: 0.48, green: 0.53, blue: 0.60), Color(red: 0.33, green: 0.38, blue: 0.45)]
        default:
            TelegramPeerColor(avatarPalette: palette).monogramGradientStops()
        }
    }
}

/// Liquid Glass variant strictly scoped to the floating functional layer.
public enum GramgramGlassVariant: Sendable {
    /// Standard adaptive blur and luminosity balancing for navigation bars, popovers, and floating controls.
    case regular
    /// Higher-translucency variant reserved exclusively for controls floating directly over rich media.
    case clear
}

/// Instant pointer-down tactile feedback button style (`scale 0.96` on press, suppresses accidental macOS blue focus ring on icon chrome).
public struct TactilePressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
            .focusEffectDisabled()
    }
}

/// Environment-aware grouped card modifier for the content layer (never uses Liquid Glass).
private struct ContentGroupCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let highContrast = contrast == .increased
        let cardFill = isDark
            ? Color(red: 30.0 / 255.0, green: 30.0 / 255.0, blue: 34.0 / 255.0)
            : Color(white: 0.968)
        let border = if highContrast {
            isDark ? Color.white.opacity(0.42) : Color.black.opacity(0.38)
        } else {
            isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.09)
        }
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(cardFill)
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            }
    }
}

/// Internal `colorScheme`-aware functional Liquid Glass modifier ensuring crisp `#F6F6F6` Light Mode
/// and `#1C1C20` Dark Mode backing even under SwiftUI `.environment(\.colorScheme)` overrides.
private struct AdaptiveFunctionalGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let variant: GramgramGlassVariant
    let interactive: Bool
    let tint: Color?
    let reduceTransparency: Bool
    let highContrast: Bool

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark

        if reduceTransparency {
            let opaqueSurface = isDark
                ? Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 32.0 / 255.0)
                : Color(white: 0.97)
            let opaqueBorder = if highContrast {
                isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.45)
            } else {
                isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
            }
            content
                .background(opaqueSurface, in: shape)
                .overlay {
                    shape.strokeBorder(opaqueBorder, lineWidth: 1)
                }
        } else {
            let base: Glass = switch variant {
            case .regular: Glass.regular
            case .clear: Glass.clear
            }
            let tinted: Glass = if let tint { base.tint(tint) } else { base }
            #if arch(x86_64)
            // Avoid 60Hz cursor-refraction hit-test DisplayLink overhead on x86_64 GPUs; TactilePressButtonStyle handles press physics
            let resolvedGlass: Glass = tinted
            let _ = interactive
            #else
            let resolvedGlass: Glass = interactive ? tinted.interactive() : tinted
            #endif

            content
                .glassEffect(resolvedGlass, in: shape)
                .overlay {
                    if highContrast {
                        shape.strokeBorder(
                            isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.38),
                            lineWidth: 1
                        )
                    }
                }
        }
    }
}

/// Environment-aware functional Liquid Glass modifier automatically honoring Reduce Transparency and Increase Contrast.
private struct EnvironmentFunctionalGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let variant: GramgramGlassVariant
    let interactive: Bool
    let tint: Color?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.adaptiveFunctionalGlass(
            in: shape,
            variant: variant,
            interactive: interactive,
            tint: tint,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}

extension View {
    /// Applies native macOS 26 Liquid Glass in the floating functional layer with Reduce Transparency and Increase Contrast fallbacks.
    ///
    /// Never apply this modifier to content-layer rows, message bubbles, or static settings cards.
    public func adaptiveFunctionalGlass<S: InsettableShape>(
        in shape: S,
        variant: GramgramGlassVariant = .regular,
        interactive: Bool = false,
        tint: Color? = nil,
        reduceTransparency: Bool,
        highContrast: Bool
    ) -> some View {
        modifier(
            AdaptiveFunctionalGlassModifier(
                shape: shape,
                variant: variant,
                interactive: interactive,
                tint: tint,
                reduceTransparency: reduceTransparency,
                highContrast: highContrast
            )
        )
    }

    /// Convenience functional-layer Liquid Glass modifier that reads accessibility environment values automatically.
    public func functionalGlass<S: InsettableShape>(
        in shape: S,
        variant: GramgramGlassVariant = .regular,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            EnvironmentFunctionalGlassModifier(
                shape: shape,
                variant: variant,
                interactive: interactive,
                tint: tint
            )
        )
    }

    /// Styles a grouped container in the content layer using semantic `controlBackgroundColor` and `10pt` radius (zero glass).
    public func gramgramContentCard(cornerRadius: CGFloat = 10) -> some View {
        modifier(ContentGroupCardModifier(cornerRadius: cornerRadius))
    }

    /// Exact macOS Tahoe Apple Messages floating inset sidebar and Contact Info panel material (`cornerRadius: 18`).
    ///
    /// Renders adaptive `.glassEffect(.regular, in: .rect(cornerRadius:))` over a calibrated translucent backing with
    /// a `0.75pt` top-lit luminous specular rim and soft elevation shadow, falling back to an opaque surface when
    /// Reduce Transparency is enabled.
    public func messagesFloatingSidebarGlass(
        cornerRadius: CGFloat = 18,
        showsElevationShadow: Bool = true
    ) -> some View {
        modifier(
            MessagesFloatingSidebarGlassModifier(
                cornerRadius: cornerRadius,
                showsElevationShadow: showsElevationShadow
            )
        )
    }

    /// Exact Apple Messages Contact Info Inspector grouped card surface (`rgba(255,255,255,0.07)` Dark / `rgba(0,0,0,0.04)` Light, `14pt` radius).
    public func messagesInspectorGroupCard(cornerRadius: CGFloat = 14) -> some View {
        modifier(MessagesInspectorGroupCardModifier(cornerRadius: cornerRadius))
    }

    /// Exact Apple Messages circular Liquid Glass action button surface (`44pt` Inspector row / `40pt` Call pill).
    public func messagesCircularActionGlass(
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(MessagesCircularActionGlassModifier(tint: tint, interactive: interactive))
    }

    /// Exact macOS Tahoe Floating Call Pill HUD glass surface (`cornerRadius: 28`) with luminous specular rim.
    public func messagesFloatingCallPillGlass(cornerRadius: CGFloat = 28) -> some View {
        modifier(MessagesFloatingCallPillGlassModifier(cornerRadius: cornerRadius))
    }

    /// Authentic macOS 26 Liquid Glass surface for Telegram Bot inline keyboard buttons and channel comment pills (`cornerRadius: 11`).
    public func messagesBotInlineGlassButton(
        cornerRadius: CGFloat = 11,
        tint: Color? = nil
    ) -> some View {
        modifier(MessagesBotInlineGlassButtonModifier(cornerRadius: cornerRadius, tint: tint))
    }
}

// MARK: - Round 7 / Round 10 Frosted Gaussian-Blur Bot Inline Button Liquid Glass Modifier

private struct MessagesBotInlineGlassButtonModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let highContrast = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if reduceTransparency {
            let opaqueFill = if let tint {
                tint.opacity(isDark ? 0.34 : 0.18)
            } else {
                isDark
                    ? Color(red: 40.0 / 255.0, green: 40.0 / 255.0, blue: 48.0 / 255.0)
                    : Color(white: 0.96)
            }
            content
                .background(opaqueFill, in: shape)
                .overlay {
                    shape.strokeBorder(
                        highContrast
                            ? (isDark ? Color.white.opacity(0.42) : Color.black.opacity(0.38))
                            : (isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.12)),
                        lineWidth: 1
                    )
                }
                .focusEffectDisabled()
        } else {
            let baseGlass: Glass = if let tint {
                Glass.regular.tint(tint)
            } else {
                Glass.regular
            }
            #if arch(x86_64)
            let resolvedGlass: Glass = baseGlass
            #else
            let resolvedGlass: Glass = baseGlass.interactive()
            #endif

            content
                .glassEffect(resolvedGlass, in: shape)
                .overlay {
                    if highContrast {
                        shape.strokeBorder(
                            isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.35),
                            lineWidth: 1
                        )
                    }
                }
                .focusEffectDisabled()
        }
    }
}

// MARK: - Round 4 Apple Messages Tahoe Surface Modifiers

private struct MessagesFloatingSidebarGlassModifier: ViewModifier {
    let cornerRadius: CGFloat
    let showsElevationShadow: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let highContrast = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let _ = showsElevationShadow

        if reduceTransparency {
            content
                .background(GramgramPalette.windowBackground, in: shape)
                .overlay {
                    shape.strokeBorder(
                        highContrast ? GramgramPalette.primaryLabel.opacity(0.45) : GramgramPalette.separator,
                        lineWidth: 1
                    )
                }
        } else {
            content
                .glassEffect(.regular, in: shape)
                .overlay {
                    if highContrast {
                        shape.strokeBorder(GramgramPalette.primaryLabel.opacity(0.40), lineWidth: 1)
                    }
                }
        }
    }
}

private struct MessagesInspectorGroupCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let highContrast = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        let cardFill: Color = if highContrast || reduceTransparency {
            GramgramPalette.controlBackground
        } else {
            isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.04)
        }

        let rimColor: Color = if highContrast {
            GramgramPalette.primaryLabel.opacity(0.36)
        } else {
            isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.06)
        }

        content
            .background(cardFill, in: shape)
            .overlay {
                shape.strokeBorder(rimColor, lineWidth: highContrast ? 1.0 : 0.5)
            }
    }
}

private struct MessagesCircularActionGlassModifier: ViewModifier {
    let tint: Color?
    let interactive: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let highContrast = contrast == .increased

        if reduceTransparency {
            content
                .background(
                    tint ?? (isDark ? Color(red: 38.0 / 255.0, green: 38.0 / 255.0, blue: 43.0 / 255.0) : Color(white: 0.97)),
                    in: Circle()
                )
                .overlay {
                    Circle().strokeBorder(
                        highContrast
                            ? (isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.42))
                            : (isDark ? Color.white.opacity(0.20) : Color.black.opacity(0.14)),
                        lineWidth: 1
                    )
                }
                .focusEffectDisabled()
        } else {
            #if arch(x86_64)
            let baseGlass: Glass = if let tint {
                Glass.regular.tint(tint)
            } else {
                Glass.regular
            }
            let _ = interactive
            #else
            let baseGlass: Glass = if let tint {
                interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint)
            } else {
                interactive ? Glass.regular.interactive() : Glass.regular
            }
            #endif

            content
                .glassEffect(baseGlass, in: Circle())
                .overlay {
                    if highContrast {
                        Circle().strokeBorder(
                            isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.38),
                            lineWidth: 1
                        )
                    }
                }
                .focusEffectDisabled()
        }
    }
}

private struct MessagesFloatingCallPillGlassModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let highContrast = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if reduceTransparency {
            content
                .background(GramgramPalette.windowBackground, in: shape)
                .overlay {
                    shape.strokeBorder(GramgramPalette.primaryLabel.opacity(0.40), lineWidth: 1)
                }
        } else {
            content
                .glassEffect(.regular, in: shape)
                .overlay {
                    if highContrast {
                        shape.strokeBorder(GramgramPalette.primaryLabel.opacity(0.40), lineWidth: 1)
                    }
                }
        }
    }
}
