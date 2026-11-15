import AppKit
import Observation
import SwiftUI

/// Configures the hosting `NSWindow` for Apple Messages-style full-size content with a transparent,
/// hidden titlebar while positioning macOS traffic light buttons cleanly inside the `8pt`-inset floating Liquid Glass sidebar.
struct MacWindowChromeConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowConfigProbeView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        // Intentional no-op when already attached to the same window:
        // mutating NSWindow styleMask or NSThemeFrame standardWindowButton frames on every SwiftUI update
        // forces `NSWindow._resetDragMarginsIfNeeded` during `UpdateStructuralRegions`.
        if let probe = nsView as? WindowConfigProbeView {
            probe.configureOnceIfNeeded()
        }
    }

    private final class WindowConfigProbeView: NSView {
        private weak var observedWindow: NSWindow?
        private weak var configuredWindow: NSWindow?

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            bindWindowObserversIfNeeded()
            configureOnceIfNeeded()
        }

        func configureOnceIfNeeded() {
            guard let window, configuredWindow !== window else { return }
            configuredWindow = window
            scheduleWindowConfiguration(includeChromeStyle: true)
        }

        private func bindWindowObserversIfNeeded() {
            guard let window, observedWindow !== window else { return }
            NotificationCenter.default.removeObserver(self)
            observedWindow = window
            let nc = NotificationCenter.default
            for name in [
                NSWindow.didResizeNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didDeminiaturizeNotification
            ] {
                nc.addObserver(
                    self,
                    selector: #selector(handleWindowGeometryNotification(_:)),
                    name: name,
                    object: window
                )
            }
        }

        @objc private func handleWindowGeometryNotification(_ note: Notification) {
            scheduleWindowConfiguration(includeChromeStyle: false)
        }

        private func scheduleWindowConfiguration(includeChromeStyle: Bool) {
            DispatchQueue.main.async { [weak self] in
                self?.applyWindowConfiguration(includeChromeStyle: includeChromeStyle)
            }
        }

        @MainActor
        private func applyWindowConfiguration(includeChromeStyle: Bool) {
            guard let window else { return }
            if includeChromeStyle {
                if window.identifier?.rawValue != "gramgram-main-window" {
                    window.identifier = NSUserInterfaceItemIdentifier("gramgram-main-window")
                }
                if window.titleVisibility != .hidden {
                    window.titleVisibility = .hidden
                }
                if !window.titlebarAppearsTransparent {
                    window.titlebarAppearsTransparent = true
                }
                if !window.styleMask.contains(.fullSizeContentView) {
                    window.styleMask.insert(.fullSizeContentView)
                }
                if window.toolbar != nil {
                    window.toolbar = nil
                }
                if window.isMovableByWindowBackground {
                    window.isMovableByWindowBackground = false
                }
            }

            // Inset traffic light buttons (`🔴 🟡 🟢`) cleanly inside the `8pt`-inset `18pt`-rounded floating sidebar
            guard !window.styleMask.contains(.fullScreen) else { return }
            let buttonSpecs: [(NSWindow.ButtonType, CGFloat)] = [
                (.closeButton, 20),
                (.miniaturizeButton, 40),
                (.zoomButton, 60)
            ]
            for (type, targetX) in buttonSpecs {
                guard let btn = window.standardWindowButton(type) else { continue }
                let targetY: CGFloat = 1
                if abs(btn.frame.origin.x - targetX) > 0.5 || abs(btn.frame.origin.y - targetY) > 0.5 {
                    btn.setFrameOrigin(NSPoint(x: targetX, y: targetY))
                }
            }
        }
    }
}

/// Automated Light & Dark full-window PNG exporter activated strictly when `GRAMGRAM_CAPTURE_DIR` is set.
///
/// Supports:
/// - `GRAMGRAM_CAPTURE_DIR=<dir>` (writes `light.png` & `dark.png`, or `auth-light.png` & `auth-dark.png`)
/// - `GRAMGRAM_CAPTURE_AUTH=1` (captures `TelegramAuthView` without touching active TDLib session)
/// - `GRAMGRAM_CAPTURE_INSPECTOR=1` (opens `ChatInspectorColumnView` and preloads `1:1` shared media thumbnails)
/// - `GRAMGRAM_CAPTURE_COMPACT_SIDEBAR=1` (captures the `76pt` Collapsed Avatar-Only Sidebar Rail matching Image 7)
/// - `GRAMGRAM_EXIT_AFTER_CAPTURE=1` (flushes and terminates cleanly after writing PNGs)
@Observable
@MainActor
