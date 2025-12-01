import SwiftUI

/// Understated 1:1 macOS Tahoe HUD × `tdesktop` `Ui::Toast` Liquid Glass capsule:
/// - **Anti-AI-Slop**: Zero colored neon circle icon wrappers, zero double borders, and **zero live `CAFilter` `.blur(radius:)`**
///   during entrance/exit so `x86_64` sustains locked 60/120fps.
/// - Clean bare `13.5pt` SF Symbol + `12.5pt .medium` label inside a single frosted Liquid Glass pill.
public struct LiquidGlassToastBannerView: View {
    public let toastID: UUID
    public let title: String
    public let subtitle: String?
    public let symbolName: String
    public let accentColor: Color
    public let onDismiss: () -> Void

    @State private var dragOffsetY: CGFloat = 0

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        toastID: UUID = UUID(),
        title: String,
        subtitle: String? = nil,
        symbolName: String = "checkmark.circle.fill",
        accentColor: Color = GramgramPalette.iMessageBlue,
        onDismiss: @escaping () -> Void = {}
    ) {
        self.toastID = toastID
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.accentColor = accentColor
        self.onDismiss = onDismiss
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let highContrast = contrast == .increased
        let dragProgress = min(1.0, max(0.0, -dragOffsetY / 32.0))

        GlassEffectContainer(spacing: 6) {
            toastPillSurface(isDark: isDark, highContrast: highContrast)
        }
        .scaleEffect(1.0 - dragProgress * 0.04)
        .offset(y: dragOffsetY)
        .opacity(1.0 - Double(dragProgress * 0.70))
        .contentShape(Capsule())
        .onTapGesture {
            onDismiss()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 3)
                .onChanged { value in
                    let dy = value.translation.height
                    if dy < 0 {
                        dragOffsetY = dy
                    } else {
                        dragOffsetY = GramgramMotion.rubberband(dy, dimension: 42, constant: 0.25)
                    }
                }
                .onEnded { value in
                    let projectedY = value.predictedEndTranslation.height
                    if value.translation.height < -12 || projectedY < -28 {
                        onDismiss()
                    } else {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.momentum, reduceMotion: reduceMotion)) {
                            dragOffsetY = 0
                        }
                    }
                }
        )
        .focusEffectDisabled()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Click to dismiss notification")
    }

    @ViewBuilder
    private func toastPillSurface(isDark: Bool, highContrast: Bool) -> some View {
        let primaryText = GramgramPalette.floatingChromeIcon(for: colorScheme)
        let secondaryText = GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme)

        let innerContent = HStack(spacing: 7) {
            Image(systemName: symbolName)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(accentColor)
                .contentTransition(.symbolEffect(.replace))

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(primaryText)
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text("·")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(secondaryText)

                    Text(subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: 420)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7.5)

        if reduceTransparency {
            let opaqueBg = isDark
                ? Color(red: 34.0 / 255.0, green: 34.0 / 255.0, blue: 40.0 / 255.0)
                : Color(white: 0.98)
            innerContent
                .background(opaqueBg, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(
                        highContrast
                            ? (isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.40))
                            : (isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.12)),
                        lineWidth: 0.8
                    )
                }
        } else {
            #if arch(x86_64)
            let toastGlass: Glass = .regular
            #else
            let toastGlass: Glass = .regular.interactive()
            #endif
            innerContent
                .glassEffect(toastGlass, in: Capsule())
                .overlay {
                    if highContrast {
                        Capsule().strokeBorder(
                            isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.38),
                            lineWidth: 1
                        )
                    }
                }
        }
    }
}

// MARK: - Zero-CAFilter Fast GPU Toast Transition (`x86_64` + `arm64` Locked Smoothness)

private struct LiquidGlassToastTransitionModifier: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
                .opacity(isActive ? 0.0 : 1.0)
        } else {
            content
                .scaleEffect(isActive ? 0.92 : 1.0, anchor: .top)
                .offset(y: isActive ? -12 : 0)
                .opacity(isActive ? 0.0 : 1.0)
        }
    }
}

public extension AnyTransition {
    static var liquidGlassToast: AnyTransition {
        .modifier(
            active: LiquidGlassToastTransitionModifier(isActive: true),
            identity: LiquidGlassToastTransitionModifier(isActive: false)
        )
    }
}
