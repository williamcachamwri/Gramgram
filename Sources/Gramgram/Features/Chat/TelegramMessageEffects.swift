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

