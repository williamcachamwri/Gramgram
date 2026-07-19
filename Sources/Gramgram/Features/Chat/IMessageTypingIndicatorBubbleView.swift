import SwiftUI

/// Authentic Apple Messages (iMessage) gray `•••` live typing indicator bubble with curved `IMessageBubbleShape` tail.
///
/// Mounted strictly when `store.activeChatTypingSubtitle != nil`, consuming `0.0%` CPU when no peer is typing.
struct IMessageTypingIndicatorBubbleView: View {
    let subtitle: String
    let showsAvatarSpacer: Bool

    @State private var isAnimatingPhase = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if showsAvatarSpacer {
                Color.clear
                    .frame(width: 28, height: 28)
            }

            HStack(spacing: 4.5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(GramgramPalette.secondaryLabel)
                        .frame(width: 6.5, height: 6.5)
                        .scaleEffect(reduceMotion ? 1.0 : (isAnimatingPhase ? 1.06 : 0.76))
                        .opacity(reduceMotion ? 0.72 : (isAnimatingPhase ? 0.92 : 0.34))
                        .animation(
                            reduceMotion
                                ? nil
                                : .easeInOut(duration: 0.55)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(index) * 0.16),
                            value: isAnimatingPhase
                        )
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .iMessageBubbleBackground(
                isOutgoing: false,
                hasTail: true,
                mergesWithPrevious: false,
                mergesWithNext: false,
                colorScheme: colorScheme,
                highContrast: contrast == .increased
            )

            if !subtitle.isEmpty && subtitle.lowercased() != "typing…" && subtitle.lowercased() != "typing..." {
                Text(subtitle)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)
                    .padding(.bottom, 5)
            }

            Spacer(minLength: 48)
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
        .onAppear {
            guard !reduceMotion else { return }
            isAnimatingPhase = true
        }
        .onDisappear {
            isAnimatingPhase = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(subtitle.isEmpty ? "Typing" : subtitle)
    }
}
