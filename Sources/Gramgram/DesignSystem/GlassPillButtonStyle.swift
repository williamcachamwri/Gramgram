import SwiftUI

/// Capsule Liquid Glass button for settings rows and sheets; replaces the flat system bordered look.
public struct GlassPillButtonStyle: ButtonStyle {
    public var isProminent: Bool

    public init(isProminent: Bool = false) {
        self.isProminent = isProminent
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(isProminent ? Color.white : GramgramPalette.primaryLabel)
            .padding(.horizontal, 14)
            .frame(minHeight: 28)
            .functionalGlass(
                in: Capsule(),
                interactive: true,
                tint: isProminent ? GramgramPalette.iMessageBlue : nil
            )
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
