import AppKit
import SwiftUI

/// Lightweight non-observable stage tracker holding:
/// 1. Currently hovered message cluster for `O(1)` right-click overlay presentation (`0` `NSViewRepresentable`s per bubble).
/// 2. Visible cluster vertical spans in `"conversation-stage"` coordinates for `1:1 tdesktop` Drag-Lasso Multi-Select!
@MainActor
final class StageBubbleRightClickRegistry {
    struct ClusterStageSpan {
        let minY: CGFloat
        let maxY: CGFloat
        let messageIds: [Int64]
    }

    var hoveredMessages: [ChatMessage]?
    var isOverlayCurrentlyPresented: Bool = false
    var clusterSpansById: [Int64: ClusterStageSpan] = [:]

    func updateClusterSpan(id: Int64, minY: CGFloat, maxY: CGFloat, messageIds: [Int64]) {
        clusterSpansById[id] = ClusterStageSpan(minY: minY, maxY: maxY, messageIds: messageIds)
    }

    func removeClusterSpan(id: Int64) {
        clusterSpansById.removeValue(forKey: id)
    }

    func clearAll() {
        hoveredMessages = nil
        clusterSpansById.removeAll(keepingCapacity: true)
    }
}

/// Single stage-wide AppKit event monitor (`1` `NSView` for the entire `ConversationDetailView`):
/// - Handles secondary/right-click on bubbles (`MessageContextReactionOverlayView`)
/// - Handles `1:1 tdesktop` **Drag-Lasso Multi-Select**: pressing in the empty side gutter beside bubbles and dragging up/down
///   sweeps selection across consecutive messages smoothly (including edge auto-scrolling)!
struct StageRightClickMonitorRepresentable: NSViewRepresentable {
    let store: GramgramStore
    let registry: StageBubbleRightClickRegistry
    let isSelectionMode: Bool
    let onRightClickCluster: @MainActor ([ChatMessage], CGPoint, CGPoint, NSWindow?, String?) -> Void

    func makeNSView(context: Context) -> StageMonitorNSView {
        let view = StageMonitorNSView()
        view.store = store
        view.registry = registry
        view.isSelectionMode = isSelectionMode
        view.onRightClickCluster = onRightClickCluster
        return view
    }

    func updateNSView(_ nsView: StageMonitorNSView, context: Context) {
        nsView.store = store
        nsView.registry = registry
        nsView.isSelectionMode = isSelectionMode
        nsView.onRightClickCluster = onRightClickCluster
    }

    static func dismantleNSView(_ nsView: StageMonitorNSView, coordinator: ()) {
        nsView.teardownMonitor()
    }

    final class StageMonitorNSView: NSView {
        weak var store: GramgramStore?
        weak var registry: StageBubbleRightClickRegistry?
        var isSelectionMode: Bool = false
        var onRightClickCluster: (@MainActor ([ChatMessage], CGPoint, CGPoint, NSWindow?, String?) -> Void)?
        nonisolated(unsafe) private var eventMonitor: Any?

        // Drag-Lasso state (`@MainActor`)
        private var consumeNextRightMouseUp = false
        private var isTrackingPotentialLasso = false
        private var isLassoActive = false
        private var lassoStartStageY: CGFloat = 0
        private var lassoInitialSelectedIds: Set<Int64> = []
        private var lassoDeselectMode = false
        private var lassoCapturedIdsDuringDrag: Set<Int64> = []

        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                installMonitorIfNeeded()
            } else {
                teardownMonitor()
            }
        }

        private func installMonitorIfNeeded() {
            guard eventMonitor == nil else { return }
            eventMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.rightMouseDown, .rightMouseUp, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
            ) { [weak self] event in
                guard let self else { return event }
                let type = event.type
                let mods = event.modifierFlags
                let winNum = event.windowNumber
                let locInWin = event.locationInWindow

                if type == .rightMouseDown || (type == .leftMouseDown && mods.contains(.control)) {
                    let didConsume = MainActor.assumeIsolated {
                        let consumed = self.handlePotentialSecondaryClick(windowNumber: winNum, locationInWindow: locInWin)
                        self.consumeNextRightMouseUp = consumed
                        return consumed
                    }
                    return didConsume ? nil : event
                }

                if type == .rightMouseUp {
                    let shouldSwallow = MainActor.assumeIsolated {
                        if self.consumeNextRightMouseUp {
                            self.consumeNextRightMouseUp = false
                            return true
                        }
                        return false
                    }
                    return shouldSwallow ? nil : event
                }

                if type == .leftMouseDown {
                    MainActor.assumeIsolated {
                        self.handleLeftMouseDown(windowNumber: winNum, locationInWindow: locInWin)
                    }
                    return event
                }

                if type == .leftMouseDragged {
                    let didConsume = MainActor.assumeIsolated {
                        self.handleLeftMouseDragged(windowNumber: winNum, locationInWindow: locInWin)
                    }
                    return didConsume ? nil : event
                }

                if type == .leftMouseUp {
                    MainActor.assumeIsolated {
                        self.handleLeftMouseUp()
                    }
                    return event
                }

                return event
            }
        }

        func teardownMonitor() {
            if let monitor = eventMonitor {
                NSEvent.removeMonitor(monitor)
                eventMonitor = nil
            }
        }

        deinit {
            if let monitor = eventMonitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        @MainActor
        private func handleLeftMouseDown(windowNumber: Int, locationInWindow: NSPoint) {
            isTrackingPotentialLasso = false
            isLassoActive = false
            lassoCapturedIdsDuringDrag.removeAll(keepingCapacity: true)

            guard let win = self.window,
                  windowNumber == win.windowNumber,
                  let registry,
                  let store,
                  !registry.isOverlayCurrentlyPresented
            else { return }

            let stagePoint = convert(locationInWindow, from: nil)
            // Must start inside the scrollable timeline area (below top header and above bottom composer)
            // AND in the empty side gutter beside bubbles (`registry.hoveredMessages == nil` unless already in selection mode)!
            guard bounds.contains(stagePoint),
                  stagePoint.y > 64,
                  stagePoint.y < bounds.height - 64,
                  stagePoint.x < bounds.width - 14
            else { return }

            guard registry.hoveredMessages == nil || store.isSelectingMessages else { return }

            isTrackingPotentialLasso = true
            lassoStartStageY = stagePoint.y
            lassoInitialSelectedIds = store.selectedMessageIds

            // If starting on an already-selected row in selection mode, sweep-deselect (`1:1 tdesktop`)
            let hitAtStart = registry.clusterSpansById.values.first {
                stagePoint.y >= $0.minY && stagePoint.y <= $0.maxY
            }
            if let firstMsgId = hitAtStart?.messageIds.first, lassoInitialSelectedIds.contains(firstMsgId) {
                lassoDeselectMode = true
            } else {
                lassoDeselectMode = false
            }
        }

        @MainActor
        private func handleLeftMouseDragged(windowNumber: Int, locationInWindow: NSPoint) -> Bool {
            guard isTrackingPotentialLasso,
                  let win = self.window,
                  windowNumber == win.windowNumber,
                  let registry,
                  let store
            else { return false }

            let stagePoint = convert(locationInWindow, from: nil)
            let deltaY = abs(stagePoint.y - lassoStartStageY)
            if !isLassoActive {
                guard deltaY >= 12 else { return false }
                isLassoActive = true
                if !store.isSelectingMessages {
                    store.isSelectingMessages = true
                }
            }

            // Auto-scroll enclosing `NSScrollView` when dragging near top/bottom stage edges
            if let sv = findSiblingTimelineScrollView() {
                let clip = sv.contentView
                var origin = clip.bounds.origin
                if stagePoint.y < 92 {
                    let step = min(22, max(4, (92 - stagePoint.y) * 0.35))
                    origin.y = sv.documentView?.isFlipped == true ? max(0, origin.y - step) : (origin.y + step)
                    clip.scroll(to: origin)
                    sv.reflectScrolledClipView(clip)
                } else if stagePoint.y > bounds.height - 92 {
                    let step = min(22, max(4, (stagePoint.y - (bounds.height - 92)) * 0.35))
                    origin.y = sv.documentView?.isFlipped == true ? (origin.y + step) : max(0, origin.y - step)
                    clip.scroll(to: origin)
                    sv.reflectScrolledClipView(clip)
                }
            }

            let sweepMinY = min(lassoStartStageY, stagePoint.y)
            let sweepMaxY = max(lassoStartStageY, stagePoint.y)
            var currentSweepIds = lassoCapturedIdsDuringDrag
            for span in registry.clusterSpansById.values {
                if span.maxY >= sweepMinY && span.minY <= sweepMaxY {
                    for mid in span.messageIds where mid > 0 {
                        currentSweepIds.insert(mid)
                    }
                }
            }
            lassoCapturedIdsDuringDrag = currentSweepIds

            var updatedSelection = lassoInitialSelectedIds
            if lassoDeselectMode {
                updatedSelection.subtract(currentSweepIds)
            } else {
                updatedSelection.formUnion(currentSweepIds)
            }
            if store.selectedMessageIds != updatedSelection {
                store.selectedMessageIds = updatedSelection
            }
            return true
        }

        @MainActor
        private func handleLeftMouseUp() {
            isTrackingPotentialLasso = false
            if isLassoActive, let store, store.selectedMessageIds.isEmpty {
                store.endSelectingMessages()
            }
            isLassoActive = false
            lassoCapturedIdsDuringDrag.removeAll(keepingCapacity: true)
        }

        private func findSiblingTimelineScrollView() -> NSScrollView? {
            guard let root = superview else { return nil }
            func search(_ v: NSView) -> NSScrollView? {
                if let sv = v as? NSScrollView { return sv }
                for sub in v.subviews {
                    if let hit = search(sub) { return hit }
                }
                return nil
            }
            return search(root)
        }

        @MainActor
        private func handlePotentialSecondaryClick(
            windowNumber: Int,
            locationInWindow: NSPoint
        ) -> Bool {
            guard !isSelectionMode,
                  let win = self.window,
                  windowNumber == win.windowNumber,
                  let registry else {
                return false
            }

            let stagePoint = convert(locationInWindow, from: nil)
            guard bounds.contains(stagePoint),
                  stagePoint.y > 56,
                  stagePoint.y < bounds.height - 58 else {
                return false
            }

            guard let cluster = registry.hoveredMessages else {
                return false
            }

            var preselectedQuote: String?
            if let textView = win.firstResponder as? NSTextView {
                let selRange = textView.selectedRange()
                if selRange.length > 0, let swiftRange = Range(selRange, in: textView.string) {
                    let candidate = String(textView.string[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let fullClusterText = cluster.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
                    if !candidate.isEmpty && fullClusterText.contains(candidate) {
                        preselectedQuote = String(candidate.prefix(1024))
                    }
                }
            }

            let screenPoint = win.convertPoint(toScreen: locationInWindow)
            onRightClickCluster?(cluster, stagePoint, screenPoint, win, preselectedQuote)
            return true
        }
    }
}
