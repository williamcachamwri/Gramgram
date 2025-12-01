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

}
