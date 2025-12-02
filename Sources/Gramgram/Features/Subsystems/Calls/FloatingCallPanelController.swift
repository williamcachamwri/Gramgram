import AppKit
import Observation
import SwiftUI

/// `NSHostingView` subclass accepting first-mouse clicks immediately inside a non-activating floating `NSPanel`
/// without swallowing button clicks into window-background drags.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }
}

/// Borderless, translucent floating `NSPanel` hosting the Liquid Glass Call Pill (`ActiveCallOverlayView`).
private final class FloatingCallNSPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

/// Manages a standalone, freely draggable macOS floating Liquid Glass call window (`NSPanel`)
/// matching the macOS Tahoe Continuity / FaceTime call pill 1:1.
///
/// Key macOS WindowServer fixes:
/// - `panel.hasShadow = false` + `24pt` transparent padding around the `348×124pt` pill eliminates the
///   1px jagged black WindowServer shadow border around rounded `.glassEffect` / `NSVisualEffectView` corners.
/// - `panel.isMovableByWindowBackground = false` + `FirstMouseHostingView` ensures all 5 circular buttons
///   respond on the very first click, while the top header row performs smooth 120Hz `window?.performDrag(with:)`.
@MainActor
@Observable
public final class FloatingCallPanelController {
    public static let shared = FloatingCallPanelController()

    /// Outer transparent margin around the `348×124pt` pill accommodating soft SwiftUI drop shadows with zero clipping.
    public static let shadowMargin: CGFloat = 24

    /// Indicates whether the standalone floating `NSPanel` is currently visible on screen.
    public private(set) var isPanelVisible: Bool = false

    /// Tracks call IDs explicitly hung up or dismissed locally so stale `.error` / `.discarded` states never reopen the panel.
    private var dismissedCallIds: Set<Int32> = []
    private var panel: FloatingCallNSPanel?
    private var hasPositionedOnce: Bool = false

    public init() {}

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

        let panelSize = NSSize(
            width: 348 + Self.shadowMargin * 2,
            height: 124 + Self.shadowMargin * 2
        )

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
        newPanel.isMovableByWindowBackground = false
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
        existing.orderOut(nil)
        existing.close()
        self.panel = nil
        self.isPanelVisible = false
    }

    /// Alias for `hide()` preserving existing call sites.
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
