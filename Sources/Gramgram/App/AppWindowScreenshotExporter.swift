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


}
}
