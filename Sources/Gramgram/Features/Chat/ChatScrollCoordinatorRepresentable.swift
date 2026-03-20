import AppKit
import QuartzCore
import SwiftUI

/// `tdesktop`-exact AppKit `NSScrollView` + `CADisplayLink` (`NSView.displayLink`) coordinator
/// porting `HistoryWidget::animatedScrollToY` (`tdesktop/Telegram/SourceFiles/history/history_widget.cpp:1894-1976`):
///
/// 1. **Single Authoritative Scroll Driver (Zero Competing Animations)**:
///    Drives all outgoing-send glides and `[⌄]` Back-to-Latest jumps directly on `NSClipView` via a display-synced
///    `CADisplayLink` (`0.22s` `easeOutCubic`), pausing immediately upon arrival (`0.0%` idle CPU).
/// 2. **Viewport-Capped Long-Jump Teleport (`maxDelta = clipHeight * 0.92`, `history_widget.cpp:1923-1944`)**:
///    If scrolling to bottom from `> 1` viewport up (e.g. `8,000pt` up in a busy group), synchronously teleports to
///    `maxBottomOriginY - maxDelta` with actions disabled, lays out once, and smoothly animates only the final viewport
///    so `LazyVStack` on `x86_64` never instantiates/destroys 100+ intermediate rows mid-flight!
/// 3. **Live Per-Frame Target Tracking**:
///    Re-queries `maxBottomOriginY` on every display-link tick so `LazyVStack` height refinements are absorbed
///    seamlessly in flight and the newest message always lands `0.0pt` flush above the composer.
/// 4. **Zero Popover / Focus Drift**:
///    Maintains `lockedDistFromBottom` when idle so opening `+` or `🙂` popovers never shifts scroll position.
struct ChatScrollCoordinatorRepresentable: NSViewRepresentable {
    let chatId: Int64
    let topicId: Int64?
    let chatScrollGeneration: Int
    let historyPrependGeneration: Int
    let outgoingSendScrollTrigger: Int
    let highlightedMessageId: Int64?
    let isInitialHistorySettled: Bool
    let canLoadOlderMessages: Bool
    let isLoadingOlderMessages: Bool
    let messageCount: Int
    let tailMessageId: Int64?
    let tailMessageIsOutgoing: Bool
    let explicitBottomTrigger: Int
    let onNearBottomChanged: @MainActor (Bool) -> Void
    let onLiveScrollStateChanged: @MainActor (Bool) -> Void
    let onLoadOlderMessages: @MainActor () async -> Int

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> ScrollHookProbeView {
        let probe = ScrollHookProbeView()
        probe.coordinator = context.coordinator
        return probe
    }

    func updateNSView(_ nsView: ScrollHookProbeView, context: Context) {
        nsView.coordinator = context.coordinator
        context.coordinator.applyUpdate(from: self, probeView: nsView)
    }

    static func dismantleNSView(_ nsView: ScrollHookProbeView, coordinator: Coordinator) {
        coordinator.teardownAll()
        nsView.coordinator = nil
    }

    // MARK: - Zero-Size AppKit Probe View

    final class ScrollHookProbeView: NSView {
        weak var coordinator: Coordinator?

        override var acceptsFirstResponder: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            coordinator?.attachIfNeeded(from: self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.attachIfNeeded(from: self)
        }
    }

    // MARK: - AppKit + CADisplayLink Scroll Coordinator

    @MainActor
    final class Coordinator: NSObject {
        private struct PrependAnchor {
            let chatId: Int64
            let prevOriginY: CGFloat
            let prevDocHeight: CGFloat
            let armedAt: CFAbsoluteTime
        }

        private static var savedDistFromBottomByChatKey: [String: CGFloat] = [:]


}
}
