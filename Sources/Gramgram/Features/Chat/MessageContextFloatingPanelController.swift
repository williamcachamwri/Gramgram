import AppKit
import SwiftUI

/// Borderless, non-activating `NSPanel` (`level = .popUpMenu`, `becomesKeyOnlyIfNeeded = true`) that floats
/// `MessageContextReactionOverlayView` in **screen coordinates** so right-clicking a message near the bottom,
/// top, or side edge of `Gramgram` extends the reaction bar and action menu **cleanly outside the window bounds**
/// onto `NSScreen.visibleFrame` (`1:1` native macOS `NSMenu` & Apple `Messages.app`).
@MainActor
public final class MessageContextFloatingPanelController {
    public static let shared = MessageContextFloatingPanelController()

    fileprivate static let shadowInset: CGFloat = 24

    private final class FloatingMenuPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    /// Ensures every SwiftUI `Button` inside the borderless `NSPanel` receives immediate first-mouse clicks
    /// on the very first click without ever dropping `mouseDown`.
