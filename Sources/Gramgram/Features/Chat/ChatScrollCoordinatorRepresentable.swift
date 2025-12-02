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

        private static func chatKey(chatId: Int64, topicId: Int64?) -> String {
            "\(chatId):\(topicId ?? 0)"
        }

        var parent: ChatScrollCoordinatorRepresentable
        private weak var scrollView: NSScrollView?
        private weak var observedClipView: NSClipView?
        private weak var observedDocView: NSView?

        // Display-synced `HistoryWidget::animatedScrollToY` flight state
        private var displayLink: CADisplayLink?
        private var animStartTime: CFTimeInterval = 0
        private var animDuration: CFTimeInterval = 0.24
        private var animInitialDistFromBottom: CGFloat = 0

        private var lastGeneration: Int
        private var lastHistoryPrependGeneration: Int
        private var lastOutgoingSendScrollTrigger: Int
        private var lastHighlightedMessageId: Int64?
        private var lastChatId: Int64
        private var lastTopicId: Int64?
        private var lastSettled: Bool
        private var lastTailMessageId: Int64?
        private var lastExplicitBottomTrigger: Int

        private var lastOriginY: CGFloat = 0
        private var lastObservedDocHeight: CGFloat = 0
        private var lockedDistFromBottom: CGFloat = 0
        private var lockedOriginY: CGFloat = 0
        private var isNearBottomReported = true
        private var isUserLiveScrolling = false
        private var isProgrammaticAnimating = false
        private var isRestoringBoundsInternally = false
        private var allowMidChatJumpUntil: CFAbsoluteTime = 0
        private var prependCompensationUntil: CFAbsoluteTime = 0
        private var recentBottomAppendUntil: CFAbsoluteTime = 0
        private var lastPaginationRequestAt: CFAbsoluteTime = 0
        private var pendingSavedRestoreDistFromBottom: CGFloat?
        private var keepPinnedDuringInitialHydration = true
        private var isFetchingOlder = false
        private var lastAttemptedHeadCount: Int = -1
        private var pendingPrependAnchor: PrependAnchor?

        init(parent: ChatScrollCoordinatorRepresentable) {
            self.parent = parent
            self.lastGeneration = parent.chatScrollGeneration
            self.lastHistoryPrependGeneration = parent.historyPrependGeneration
            self.lastOutgoingSendScrollTrigger = parent.outgoingSendScrollTrigger
            self.lastHighlightedMessageId = parent.highlightedMessageId
            self.lastChatId = parent.chatId
            self.lastTopicId = parent.topicId
            self.lastSettled = parent.isInitialHistorySettled
            self.lastTailMessageId = parent.tailMessageId
            self.lastExplicitBottomTrigger = parent.explicitBottomTrigger
            super.init()
        }

        func attachIfNeeded(from probe: NSView) {
            guard let foundScrollView = findEnclosingScrollView(from: probe) else { return }
            if scrollView !== foundScrollView {
                teardownAll()
                scrollView = foundScrollView
                setupObservers(for: foundScrollView)
                lockedDistFromBottom = 0
                scheduleTwoPassImmediateBottomSnap()
            } else if observedDocView !== foundScrollView.documentView {
                rebindDocumentObserver(for: foundScrollView)
            }
        }

        private func findEnclosingScrollView(from view: NSView) -> NSScrollView? {
            var cursor: NSView? = view
            while let current = cursor {
                if let sv = current as? NSScrollView {
                    return sv
                }
                cursor = current.superview
            }
            return nil
        }

        private func setupObservers(for sv: NSScrollView) {
            let nc = NotificationCenter.default
            let clip = sv.contentView
            clip.postsBoundsChangedNotifications = true
            observedClipView = clip

            nc.addObserver(
                self,
                selector: #selector(clipBoundsDidChange(_:)),
                name: NSView.boundsDidChangeNotification,
                object: clip
            )
            nc.addObserver(
                self,
                selector: #selector(willStartLiveScroll(_:)),
                name: NSScrollView.willStartLiveScrollNotification,
                object: sv
            )
            nc.addObserver(
                self,
                selector: #selector(didEndLiveScroll(_:)),
                name: NSScrollView.didEndLiveScrollNotification,
                object: sv
            )

            rebindDocumentObserver(for: sv)
        }

        private func rebindDocumentObserver(for sv: NSScrollView) {
            let nc = NotificationCenter.default
            if let oldDoc = observedDocView {
                nc.removeObserver(self, name: NSView.frameDidChangeNotification, object: oldDoc)
            }
            if let doc = sv.documentView {
                doc.postsFrameChangedNotifications = true
                observedDocView = doc
                lastObservedDocHeight = doc.frame.height
                nc.addObserver(
                    self,
                    selector: #selector(documentFrameDidChange(_:)),
                    name: NSView.frameDidChangeNotification,
                    object: doc
                )
            }
        }

        func teardownAll() {
            cancelScrollAnimation()
            displayLink?.invalidate()
            displayLink = nil
            NotificationCenter.default.removeObserver(self)
        }

        // MARK: - Unified Inset-Aware Scroll Geometry

        private func computeGeometry(sv: NSScrollView, doc: NSView) -> (
            originY: CGFloat,
            docHeight: CGFloat,
            clipHeight: CGFloat,
            maxBottomOriginY: CGFloat,
            distFromTop: CGFloat,
            distFromBottom: CGFloat
        ) {
            let clip = sv.contentView
            let originY = clip.bounds.origin.y
            let docHeight = doc.frame.height
            let clipHeight = max(1, clip.bounds.height)
            let topInset = sv.contentInsets.top
            let bottomInset = sv.contentInsets.bottom

            if doc.isFlipped {
                let minTopY = -topInset
                let maxBottomY = max(minTopY, docHeight + bottomInset - clipHeight)
                let distTop = max(0, originY - minTopY)
                let distBottom = max(0, maxBottomY - originY)
                return (originY, docHeight, clipHeight, maxBottomY, distTop, distBottom)
            } else {
                let maxBottomY = -bottomInset
                let maxTopY = max(maxBottomY, docHeight + topInset - clipHeight)
                let distBottom = max(0, originY - maxBottomY)
                let distTop = max(0, maxTopY - originY)
                return (originY, docHeight, clipHeight, maxBottomY, distTop, distBottom)
            }
        }


}
}
