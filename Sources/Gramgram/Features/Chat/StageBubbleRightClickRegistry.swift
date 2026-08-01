import AppKit
import SwiftUI

/// Lightweight non-observable stage tracker holding the currently hovered message cluster
/// so a SINGLE stage `NSEvent` monitor resolves right-clicks with **0 `NSViewRepresentable`s**
/// and **0 `.onGeometryChange` observers** per `MessageBubbleRowView`.
@MainActor
final class StageBubbleRightClickRegistry {
    var hoveredMessages: [ChatMessage]?
    var isOverlayCurrentlyPresented: Bool = false

    func clearAll() {
        hoveredMessages = nil
    }
}

/// Single stage-wide right-click monitor (`1` `NSView` for the entire `ConversationDetailView` instead of N per bubble).
struct StageRightClickMonitorRepresentable: NSViewRepresentable {
    let registry: StageBubbleRightClickRegistry
    let isSelectionMode: Bool
    let onRightClickCluster: @MainActor ([ChatMessage], CGPoint) -> Void

    func makeNSView(context: Context) -> StageMonitorNSView {
        let view = StageMonitorNSView()
        view.registry = registry
        view.isSelectionMode = isSelectionMode
        view.onRightClickCluster = onRightClickCluster
        return view
    }

    func updateNSView(_ nsView: StageMonitorNSView, context: Context) {
        nsView.registry = registry
        nsView.isSelectionMode = isSelectionMode
        nsView.onRightClickCluster = onRightClickCluster
    }

    static func dismantleNSView(_ nsView: StageMonitorNSView, coordinator: ()) {
        nsView.teardownMonitor()
    }

    final class StageMonitorNSView: NSView {
        weak var registry: StageBubbleRightClickRegistry?
        var isSelectionMode: Bool = false
        var onRightClickCluster: (@MainActor ([ChatMessage], CGPoint) -> Void)?
        nonisolated(unsafe) private var eventMonitor: Any?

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
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                guard let self else { return event }
                let isSecondary = (event.type == .rightMouseDown)
                    || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
                guard isSecondary else { return event }
                let eventWindowNumber = event.windowNumber
                let locationInWindow = event.locationInWindow
                let didConsume: Bool = MainActor.assumeIsolated {
                    self.handlePotentialSecondaryClick(
                        windowNumber: eventWindowNumber,
                        locationInWindow: locationInWindow
                    )
                }
                return didConsume ? nil : event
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
        private func handlePotentialSecondaryClick(
            windowNumber: Int,
            locationInWindow: NSPoint
        ) -> Bool {
            guard !isSelectionMode,
                  let win = self.window,
                  windowNumber == win.windowNumber,
                  let registry,
                  !registry.isOverlayCurrentlyPresented else {
                return false
            }

            let stagePoint = convert(locationInWindow, from: nil)
            // Ignore clicks outside stage, inside top floating header (`y <= 56`), or inside bottom composer (`y >= height - 58`)
            guard bounds.contains(stagePoint),
                  stagePoint.y > 56,
                  stagePoint.y < bounds.height - 58 else {
                return false
            }

            guard let cluster = registry.hoveredMessages else {
                return false
            }

            onRightClickCluster?(cluster, stagePoint)
            return true
        }
    }
}
