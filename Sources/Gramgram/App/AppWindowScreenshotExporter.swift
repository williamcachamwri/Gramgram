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
final class AppWindowScreenshotExporter {
    static let shared = AppWindowScreenshotExporter()

    var colorSchemeOverride: ColorScheme?
    var isCompactSidebarOverride: Bool?
    private var hasStartedCapture = false

    static var isAuthCaptureOverrideEnabled: Bool {
        ProcessInfo.processInfo.environment["GRAMGRAM_CAPTURE_AUTH"] == "1"
    }

    static var isCaptureEnvironmentEnabled: Bool {
        guard let rawDir = ProcessInfo.processInfo.environment["GRAMGRAM_CAPTURE_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !rawDir.isEmpty
    }

    func runIfRequested(store: GramgramStore) {
        let env = ProcessInfo.processInfo.environment
        guard let rawDir = env["GRAMGRAM_CAPTURE_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawDir.isEmpty,
              !hasStartedCapture else {
            return
        }
        hasStartedCapture = true

        let captureAuth = (env["GRAMGRAM_CAPTURE_AUTH"] == "1")
        let captureInspector = (env["GRAMGRAM_CAPTURE_INSPECTOR"] == "1")
        let captureCompactSidebar = (env["GRAMGRAM_CAPTURE_COMPACT_SIDEBAR"] == "1")
        let exitAfter = (env["GRAMGRAM_EXIT_AFTER_CAPTURE"] == "1")
        let explicitChatId = env["GRAMGRAM_CAPTURE_CHAT_ID"].flatMap(Int64.init)
        let outputDir = URL(fileURLWithPath: rawDir, isDirectory: true)

        if captureCompactSidebar {
            isCompactSidebarOverride = true
        }

        Task { @MainActor in
            try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

            // Wait for the main workspace window to attach on screen
            var targetWindow: NSWindow?
            for _ in 0..<40 {
                targetWindow = NSApp.windows.first(where: { $0.identifier?.rawValue == "gramgram-main-window" })
                    ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })
                if targetWindow != nil { break }
                try? await Task.sleep(for: .milliseconds(100))
            }

            guard let window = targetWindow else {
                if exitAfter { NSApp.terminate(nil) }
                return
            }

            window.setContentSize(NSSize(width: 1180, height: 760))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)

            if captureAuth {
                try? await Task.sleep(for: .milliseconds(1400))
            } else {
                for _ in 0..<45 {
                    if store.shouldPresentWorkspaceImmediately && store.dialogs.count >= 5 {
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }

                if store.shouldPresentWorkspaceImmediately {
                    if let explicitChatId {
                        store.selectedChatId = explicitChatId
                        await waitForActiveMessages(in: store, maxAttempts: 24)
                    } else {
                        // Scan top 30 dialogs preferring a DM/group with multiple incoming & outgoing `.text` bubbles
                        let candidates = Array(store.dialogs.prefix(30)).sorted { lhs, rhs in
                            let lhsDirect = (lhs.kind == .direct)
                            let rhsDirect = (rhs.kind == .direct)
                            if lhsDirect != rhsDirect { return lhsDirect && !rhsDirect }
                            return false
                        }

                        var bestFallbackChatId: Int64? = store.selectedChatId
                        for candidate in candidates {
                            store.selectedChatId = candidate.id
                            await waitForRichMessages(in: store, maxAttempts: 18)
                            let tailSlice = store.activeMessages.suffix(10)
                            let textCount = tailSlice.filter { msg in
                                if case .text(let formatted, _) = msg.content {
                                    return !formatted.text.isEmpty
                                }
                                return false
                            }.count
                            let hasOutgoing = tailSlice.contains(where: \.isOutgoing)
                            let hasIncoming = tailSlice.contains(where: { !$0.isOutgoing })

                            if textCount >= 1 && bestFallbackChatId == nil {
                                bestFallbackChatId = candidate.id
                            }
                            if textCount >= 3 && hasOutgoing && hasIncoming {
                                bestFallbackChatId = nil
                                break
                            }
                        }

                        if let bestFallbackChatId, store.selectedChatId != bestFallbackChatId {
                            store.selectedChatId = bestFallbackChatId
                            await waitForRichMessages(in: store, maxAttempts: 14)
                        }
                    }

                    if captureInspector {
                        store.isInspectorVisible = true
                        for _ in 0..<25 {
                            if store.authState.isReady { break }
                            try? await Task.sleep(for: .milliseconds(200))
                        }
                        if let activeId = store.selectedChatId {
                            await store.loadSharedMedia(filter: .media, chatId: activeId)
                        }
                        try? await Task.sleep(for: .milliseconds(1200))
                    } else {
                        store.isInspectorVisible = false
                    }

                    try? await Task.sleep(for: .milliseconds(900))
                } else {
                    try? await Task.sleep(for: .milliseconds(1200))
                }
            }

            if !captureAuth {
                store.isInspectorVisible = captureInspector
            }

            let prefix = captureAuth ? "auth-" : (captureCompactSidebar ? "compact-" : "")
            if let lightAppearance = NSAppearance(named: .aqua) {
                let primaryURL = outputDir.appendingPathComponent("\(prefix)light.png")
                await captureWindow(window, appearance: lightAppearance, scheme: .light, to: primaryURL)
                if !prefix.isEmpty {
                    let aliasURL = outputDir.appendingPathComponent("light.png")
                    if !FileManager.default.fileExists(atPath: aliasURL.path) {
                        try? FileManager.default.copyItem(at: primaryURL, to: aliasURL)
                    }
                }
            }

            if let darkAppearance = NSAppearance(named: .darkAqua) {
                let primaryURL = outputDir.appendingPathComponent("\(prefix)dark.png")
                await captureWindow(window, appearance: darkAppearance, scheme: .dark, to: primaryURL)
                if !prefix.isEmpty {
                    let aliasURL = outputDir.appendingPathComponent("dark.png")
                    if !FileManager.default.fileExists(atPath: aliasURL.path) {
                        try? FileManager.default.copyItem(at: primaryURL, to: aliasURL)
                    }
                }
            }

            colorSchemeOverride = nil
            isCompactSidebarOverride = nil
            NSApp.appearance = nil
            window.appearance = nil

            if exitAfter {
                try? await Task.sleep(for: .milliseconds(150))
                NSApp.terminate(nil)
            }
        }
    }

    private func waitForActiveMessages(in store: GramgramStore, maxAttempts: Int) async {
        for _ in 0..<maxAttempts {
            if store.activeMessages.count >= 3 {
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private func waitForRichMessages(in store: GramgramStore, maxAttempts: Int) async {
        for _ in 0..<maxAttempts {
            if store.activeMessages.count >= 4 {
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private func captureWindow(
        _ window: NSWindow,
        appearance: NSAppearance,
        scheme: ColorScheme,
        to destinationURL: URL
    ) async {
        colorSchemeOverride = scheme
        NSApp.appearance = appearance
        window.appearance = appearance
        window.setContentSize(NSSize(width: 1180, height: 760))
        window.contentView?.needsLayout = true
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        try? await Task.sleep(for: .milliseconds(480))
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        guard let targetView = window.contentView?.superview ?? window.contentView else { return }
        let bounds = targetView.bounds
        guard bounds.width > 10, bounds.height > 10,
              let bitmapRep = targetView.bitmapImageRepForCachingDisplay(in: bounds) else {
            return
        }

        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            targetView.cacheDisplay(in: bounds, to: bitmapRep)
        }

        if let pngData = bitmapRep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: destinationURL, options: .atomic)
        }
    }
}
