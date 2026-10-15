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

}
