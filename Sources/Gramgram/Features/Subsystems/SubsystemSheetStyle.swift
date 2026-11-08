import SwiftUI

/// Shared Apple Messages macOS Tahoe sheet styling tokens and components for `Features/Subsystems/`.
///
/// Follows Apple's Liquid Glass sheet rules (`liquid-glass-controls`):
/// - Never paint an opaque window background inside a `.sheet` so macOS 26's native inset Liquid Glass sheet material shines through.
/// - Use `GramgramTheme`'s `.messagesInspectorGroupCard(cornerRadius: 14)` (`rgba(255,255,255,0.07)` Dark / `rgba(0,0,0,0.04)` Light) with subtle specular hairline rims.
enum SubsystemTahoeStyle {
    /// Apple Messages vibrant primary blue (`#0A84FF`).
    static let messagesBlue = Color(red: 0.039, green: 0.518, blue: 1.0)

    /// Apple Call / FaceTime vibrant destructive hangup red (`#FF3B30`).
    static let callHangupRed = Color(red: 1.0, green: 0.231, blue: 0.188)

    /// Apple Call / FaceTime vibrant incoming accept green (`#30D158`).
    static let callAcceptGreen = Color(red: 0.188, green: 0.820, blue: 0.345)

    /// Standard leading inset (`64pt`) aligning row hairlines cleanly with text beside a `40pt` avatar (`12 + 40 + 12`).
    static let avatarRowDividerInset: CGFloat = 64
}

/// Sleek rounded Apple Messages search pill (`magnifyingglass` + `"Search"` + instant clear button).
struct SubsystemSearchPill: View {
    let prompt: String
    @Binding var text: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let highContrast = contrast == .increased
        let fill: Color = if reduceTransparency {
            GramgramPalette.textBackground
        } else if colorScheme == .dark {
            Color.white.opacity(0.08)
        } else {
            Color.black.opacity(0.05)
        }

        HStack(spacing: GramgramSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(GramgramTypography.bodyMessage)

            if text.isEmpty == false {
                Button("Clear Search", systemImage: "xmark.circle.fill") {
                    text = ""
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, 7)
        .background(fill, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(
                    highContrast
                        ? GramgramPalette.primaryLabel.opacity(0.32)
                        : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)),
                    lineWidth: 0.75
                )
        }
    }
}

extension View {
    /// Applies the unified Apple Messages Tahoe grouped card treatment (`14pt` continuous corners, zero boxy opaque slab).
    func subsystemGroupCard(cornerRadius: CGFloat = 14) -> some View {
        messagesInspectorGroupCard(cornerRadius: cornerRadius)
    }
}
