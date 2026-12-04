import AppKit
import Observation
import SwiftUI

/// `NSHostingView` subclass accepting first-mouse clicks immediately inside a non-activating floating into
/// `NSPanel` without swallowing button clicks window-background drags.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    // Empty areas (including over video) drag the window; SwiftUI buttons still take their own clicks.
    override var mouseDownCanMoveWindow: Bool {
        true
    }
}

/// Borderless, translucent floating `NSPanel` hosting the Liquid Glass Call Pill (`ActiveCallOverlayView`).
private final class FloatingCallNSPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Keeps the panel on a visible screen after being dragged.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    // Window dragging does not depend on hit-testing: a press that moves more than a few points
    // drags the panel, wherever it started (video, glass, text). Taps and button clicks pass through.
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var isDraggingWindow = false

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = frame.origin
            isDraggingWindow = false
            super.sendEvent(event)
        case .leftMouseDragged:
            guard let start = dragStartMouse, let origin = dragStartOrigin else {
                super.sendEvent(event)
                return
            }
            let current = NSEvent.mouseLocation
            let dx = current.x - start.x
            let dy = current.y - start.y
            if !isDraggingWindow, hypot(dx, dy) > 4 {
                isDraggingWindow = true
                // Release any pressed control outside its bounds so it cancels instead of firing.
                if let cancel = NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: NSPoint(x: -5000, y: -5000),
                    modifierFlags: [],
                    timestamp: event.timestamp,
                    windowNumber: windowNumber,
                    context: nil,
                    eventNumber: event.eventNumber,
                    clickCount: 1,
                    pressure: 0
                ) {
                    super.sendEvent(cancel)
                }
            }
            if isDraggingWindow {
                setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
            } else {
                super.sendEvent(event)
            }
        case .leftMouseUp:
            let wasDragging = isDraggingWindow
            dragStartMouse = nil
            dragStartOrigin = nil
            isDraggingWindow = false
            if !wasDragging { super.sendEvent(event) }
        default:
            super.sendEvent(event)
        }
    }
}

/// Manages a standalone, freely draggable macOS floating Liquid Glass call window (`NSPanel`) matching the
/// macOS Tahoe Continuity / FaceTime call pill .
@MainActor
@Observable
public final class FloatingCallPanelController {
    public static let shared = FloatingCallPanelController()

    /// Outer transparent margin around the `348×124pt` pill accommodating soft SwiftUI drop shadows with zero clipping.
    public static let shadowMargin: CGFloat = 24

    /// Indicates whether the standalone floating `NSPanel` is currently visible on screen.
    public private(set) var isPanelVisible: Bool = false

    /// Tracks call IDs explicitly hung up or dismissed locally so stale `.error` / `.discarded` states never
    /// reopen the panel.
    private var dismissedCallIds: Set<Int32> = []
    private var panel: FloatingCallNSPanel?
    private var hasPositionedOnce: Bool = false

    public init() {}

    /// Compact pill (`348 × 124`) for voice calls; FaceTime-style card (`380 × 520`) for video.
    public static func panelSize(expanded: Bool) -> NSSize {
        let card = expanded ? NSSize(width: 380, height: 520) : NSSize(width: 348, height: 124)
        return NSSize(width: card.width + shadowMargin * 2, height: card.height + shadowMargin * 2)
    }

    /// Resizes the floating window between pill and card, keeping its top-trailing corner fixed.
    public func updateExpanded(_ expanded: Bool) {
        guard let panel else { return }
        let size = Self.panelSize(expanded: expanded)
        guard abs(panel.frame.width - size.width) > 0.5 || abs(panel.frame.height - size.height) > 0.5 else { return }
        let frame = panel.frame
        let target = NSRect(
            x: frame.maxX - size.width,
            y: frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
        panel.setFrame(target, display: true, animate: true)
    }

    /// Returns whether `callId` was already hung up or dismissed by the user.
    public func isCallDismissed(_ callId: Int32) -> Bool {
        dismissedCallIds.contains(callId)
    }

    /// Synchronizes the floating call panel lifecycle with `store.activeCall`.
    public func sync(with store: GramgramStore) {
        guard let call = store.activeCall else {
            hide()
            return
        }
        if dismissedCallIds.contains(call.id) {
            hide()
            return
        }
        present(store: store)
    }

    /// Presents (or updates) the borderless draggable Liquid Glass call window for `store`.
    public func present(store: GramgramStore) {
        guard let activeCall = store.activeCall, !dismissedCallIds.contains(activeCall.id) else {
            hide()
            return
        }

        let media = CallMediaController.shared
        let expanded = activeCall.isVideo
            || CallLocalMedia.shared.isCameraOn
            || media.isOutgoingCameraActive
            || media.isOutgoingScreenShare
            || media.isRemoteVideoActive
            || media.hasRemoteVideoFrame
        let panelSize = Self.panelSize(expanded: expanded)

        if let existing = panel {
            if !existing.isVisible {
                existing.orderFrontRegardless()
            }
            isPanelVisible = true
            return
        }

        let newPanel = FloatingCallNSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.level = .floating
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.isMovableByWindowBackground = true
        newPanel.hidesOnDeactivate = false
        newPanel.titleVisibility = .hidden
        newPanel.titlebarAppearsTransparent = true
        newPanel.setFrameAutosaveName("GramgramFloatingCallPillPanelV2")

        newPanel.onEscapePressed = { [weak self, weak store] in
            guard let self else { return }
            let callId = store?.activeCall?.id
            self.hide(dismissingCallId: callId)
            if let store, let callId {
                Task { await store.discardCall(callId: callId) }
            }
        }

        let hostingView = FirstMouseHostingView(
            rootView: ActiveCallOverlayView(store: store, hostedInFloatingPanel: true)
        )
        hostingView.frame = NSRect(origin: .zero, size: panelSize)
        newPanel.contentView = hostingView

        if !hasPositionedOnce {
            positionTopTrailing(panel: newPanel, size: panelSize)
            hasPositionedOnce = true
        }

        newPanel.orderFrontRegardless()
        self.panel = newPanel
        self.isPanelVisible = true
    }

    /// Immediately hides and closes the floating call panel, optionally marking `dismissingCallId` as dismissed.
    public func hide(dismissingCallId: Int32? = nil) {
        if let dismissingCallId {
            dismissedCallIds.insert(dismissingCallId)
        }
        guard let existing = panel else {
            isPanelVisible = false
            return
        }
        CallLocalMedia.shared.stop()
        existing.orderOut(nil)
        existing.close()
        self.panel = nil
        self.isPanelVisible = false
    }

    /// Alias for `hide` preserving existing call sites.
    public func dismiss() {
        hide()
    }

    private func positionTopTrailing(panel: NSPanel, size: NSSize) {
        if let mainWindow = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }) {
            let winFrame = mainWindow.frame
            let origin = NSPoint(
                x: winFrame.maxX - size.width - 8,
                y: winFrame.maxY - size.height - 32
            )
            panel.setFrameOrigin(origin)
        } else if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            let origin = NSPoint(
                x: visible.maxX - size.width - 12,
                y: visible.maxY - size.height - 12
            )
            panel.setFrameOrigin(origin)
        }
    }
}
