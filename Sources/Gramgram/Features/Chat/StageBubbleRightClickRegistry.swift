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

}
}
