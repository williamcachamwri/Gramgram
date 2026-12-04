import AppKit
import Observation
import SwiftUI

/// Configures the hosting `NSWindow` for Apple Messages-style full-size content with a transparent, hidden
/// titlebar while positioning macOS traffic light buttons cleanly inside the `8pt`-inset floating Liquid Glass sidebar.
struct MacWindowChromeConfigurator: NSViewRepresentable {
    /// X of the close button; the other two follow at `+20` / `+40`.
    var trafficLightBaseX: CGFloat = 20

    func makeNSView(context: Context) -> NSView {
        let probe = WindowConfigProbeView()
        probe.baseX = trafficLightBaseX
        return probe
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        // Intentional no-op when already attached to the same window: mutating NSWindow styleMask or NSThemeFrame.
        if let probe = nsView as? WindowConfigProbeView {
            probe.configureOnceIfNeeded()
            if abs(probe.baseX - trafficLightBaseX) > 0.5 {
                probe.baseX = trafficLightBaseX
                probe.reapplyTrafficLights()
            }
        }
    }

    private final class WindowConfigProbeView: NSView {
        private weak var observedWindow: NSWindow?
        private weak var configuredWindow: NSWindow?
        var baseX: CGFloat = 20

        func reapplyTrafficLights() {
            scheduleWindowConfiguration(includeChromeStyle: false)
        }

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
                (.closeButton, baseX),
                (.miniaturizeButton, baseX + 20),
                (.zoomButton, baseX + 40)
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
        if let showcaseDir = ProcessInfo.processInfo.environment["GRAMGRAM_README_SHOWCASE_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !showcaseDir.isEmpty
        {
            runReadmeShowcaseIfRequested(store: store, rawOutputDir: showcaseDir)
            return
        }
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

    // MARK: - Automated Live Showcase Capture (WindowServer Liquid Glass Screenshots + 60fps Video + Audio Cues)

    private func runReadmeShowcaseIfRequested(store: GramgramStore, rawOutputDir: String) {
        guard !hasStartedCapture else { return }
        hasStartedCapture = true

        let outputDir = URL(fileURLWithPath: rawOutputDir, isDirectory: true)

        Task { @MainActor in
            try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

            var targetWindow: NSWindow?
            for _ in 0..<50 {
                targetWindow = NSApp.windows.first(where: { $0.identifier?.rawValue == "gramgram-main-window" })
                    ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })
                if targetWindow != nil { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let window = targetWindow else {
                _exit(0)
            }

            if let darkAppearance = NSAppearance(named: .darkAqua) {
                colorSchemeOverride = .dark
                NSApp.appearance = darkAppearance
                window.appearance = darkAppearance
            }
            window.setContentSize(NSSize(width: 1200, height: 780))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)

            for _ in 0..<45 {
                if store.shouldPresentWorkspaceImmediately && store.dialogs.count >= 5 { break }
                try? await Task.sleep(for: .milliseconds(200))
            }
            try? await Task.sleep(for: .milliseconds(1000))

            if ProcessInfo.processInfo.environment["GRAMGRAM_CAPTURE_ABOUT_ONLY"] == "1" {
                AboutGramgramWindowController.shared.showWindow()
                try? await Task.sleep(for: .milliseconds(650))
                if let aboutWin = NSApp.windows.first(where: { $0.title == "About Gramgram" }) {
                    runWindowServerScreenshot(window: aboutWin, to: outputDir.appendingPathComponent("about-gramgram.png"))
                }
                _exit(0)
            }

            // Ensure no modal sheets are left open from previous state before taking clean workspace shots
            store.isMyProfilePresented = false
            store.inspectedPeerUserId = nil
            store.isQuickSwitcherPresented = false
            store.isInspectorVisible = false
            try? await Task.sleep(for: .milliseconds(350))

            // Pick a rich channel/supergroup for main workspace & inspector screenshots
            let richDialog = store.dialogs.first(where: { $0.kind == .channel || $0.kind == .supergroup })
                ?? store.dialogs.first(where: { $0.kind == .bot || $0.kind == .direct })
            if let richDialog {
                store.selectedChatId = richDialog.id
                await waitForRichMessages(in: store, maxAttempts: 24)
                try? await Task.sleep(for: .milliseconds(700))
            }

            // Screenshot 1: Main Chat Workspace (Real WindowServer Liquid Glass)
            store.isMyProfilePresented = false
            store.isInspectorVisible = false
            try? await Task.sleep(for: .milliseconds(500))
            runWindowServerScreenshot(window: window, to: outputDir.appendingPathComponent("chat-workspace.png"))

            // Screenshot 2: Liquid Glass Search & Recent Peers Grid
            store.sidebarSearchFocusTrigger &+= 1
            try? await Task.sleep(for: .milliseconds(600))
            runWindowServerScreenshot(window: window, to: outputDir.appendingPathComponent("search-recents.png"))
            store.clearSidebarSearchAndScope()
            window.makeFirstResponder(nil)
            try? await Task.sleep(for: .milliseconds(400))

            // Screenshot 3: Chat Inspector Open with Shared Media
            withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                store.isInspectorVisible = true
            }
            if let activeId = store.selectedChatId {
                await store.loadSharedMedia(filter: .media, chatId: activeId)
            }
            try? await Task.sleep(for: .milliseconds(1000))
            runWindowServerScreenshot(window: window, to: outputDir.appendingPathComponent("chat-inspector.png"))

            // Screenshot 4: Compact Avatar Rail + Chat + Inspector
            isCompactSidebarOverride = true
            try? await Task.sleep(for: .milliseconds(550))
            runWindowServerScreenshot(window: window, to: outputDir.appendingPathComponent("compact-rail.png"))
            isCompactSidebarOverride = nil
            store.isInspectorVisible = false
            try? await Task.sleep(for: .milliseconds(450))

            if ProcessInfo.processInfo.environment["GRAMGRAM_SHOWCASE_SCREENSHOTS_ONLY"] == "1" {
                _exit(0)
            }

            // Screenshot 5: My Profile (`Contacts.app`-styled modal sheet)
            store.isMyProfilePresented = true
            try? await Task.sleep(for: .milliseconds(950))
            runWindowRectScreenshot(window: window, to: outputDir.appendingPathComponent("my-profile.png"))
            store.isMyProfilePresented = false
            try? await Task.sleep(for: .milliseconds(500))

            // Screenshot 6: Peer Profile (`PeerContactsProfileSheetView` with `Send Message` button)
            if let samplePeer = store.usersById.values.first(where: { $0.id != store.currentUser?.id && !$0.fullName.isEmpty }) {
                store.inspectedPeerUserId = samplePeer.id
                try? await Task.sleep(for: .milliseconds(950))
                runWindowRectScreenshot(window: window, to: outputDir.appendingPathComponent("peer-profile.png"))
                store.inspectedPeerUserId = nil
                try? await Task.sleep(for: .milliseconds(500))
            }

            // Screenshot 7: About Gramgram Window
            AboutGramgramWindowController.shared.showWindow()
            try? await Task.sleep(for: .milliseconds(600))
            if let aboutWin = NSApp.windows.first(where: { $0.title == "About Gramgram" }) {
                runWindowServerScreenshot(window: aboutWin, to: outputDir.appendingPathComponent("about-gramgram.png"))
                aboutWin.orderOut(nil)
            }

            // Switch to Saved Messages for safe live send animation + Chat Inspector + particle unsend video
            let savedDialog = store.dialogs.first(where: { $0.kind == .savedMessages })
                ?? store.dialogsById.values.first(where: { $0.kind == .savedMessages })
            let showcaseChatId: Int64
            if let savedDialog {
                showcaseChatId = savedDialog.id
            } else if let meId = store.currentUser?.id, let createdSaved = await store.openPrivateChat(userId: meId) {
                showcaseChatId = createdSaved
            } else {
                showcaseChatId = 0
            }

            if showcaseChatId != 0 {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                store.selectedChatId = showcaseChatId
                store.isInspectorVisible = false
                try? await Task.sleep(for: .milliseconds(800))
                // Ensure Saved Messages is scrolled all the way to the latest bottom message before recording
                store.outgoingSendScrollTrigger &+= 1
                try? await Task.sleep(for: .milliseconds(600))

                let preExistingIds = Set(store.messagesByChatId[showcaseChatId]?.map(\.id) ?? [])
                let rawVideoURL = outputDir.appendingPathComponent("raw-showcase.mov")
                try? FileManager.default.removeItem(at: rawVideoURL)

                let recordProc = startWindowRectVideoRecording(window: window, durationSeconds: 9, to: rawVideoURL)
                let recordStartWall = CACurrentMediaTime()
                var audioCueSeconds: [Double] = []

                // Wait briefly for WindowServer recorder startup
                try? await Task.sleep(for: .milliseconds(650))

                // Send 1: Full curved throw animation
                store.composerText = "Native Swift 6 + TDLib 1.8 on macOS Tahoe 🚀"
                store.commitComposerSubmission()
                audioCueSeconds.append(CACurrentMediaTime() - recordStartWall)

                try? await Task.sleep(for: .milliseconds(1200))

                // Send 2 & 3: Rapid burst (< 0.25s apart)
                store.composerText = "Liquid Glass chrome + 120Hz ProMotion physics ✨"
                store.commitComposerSubmission()
                audioCueSeconds.append(CACurrentMediaTime() - recordStartWall)

                try? await Task.sleep(for: .milliseconds(190))

                store.composerText = "Instant curved throw & smooth scroll glide ⚡️"
                store.commitComposerSubmission()
                audioCueSeconds.append(CACurrentMediaTime() - recordStartWall)

                try? await Task.sleep(for: .milliseconds(1300))

                // Send 4: After pause, automatically returns to full curved throw
                store.composerText = "Opening Chat Inspector & testing particle unsend…"
                store.commitComposerSubmission()
                audioCueSeconds.append(CACurrentMediaTime() - recordStartWall)

                try? await Task.sleep(for: .milliseconds(1100))

                // Open Chat Inspector smoothly
                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                    store.isInspectorVisible = true
                }
                await store.loadSharedMedia(filter: .media, chatId: showcaseChatId)

                try? await Task.sleep(for: .milliseconds(1300))

                // Trigger GPU dust-particle disintegration + smooth 120Hz row collapse on demo messages
                let demoIds = (store.messagesByChatId[showcaseChatId] ?? [])
                    .map(\.id)
                    .filter { !preExistingIds.contains($0) && $0 > 0 }
                if !demoIds.isEmpty {
                    Task { await store.deleteMessages(chatId: showcaseChatId, messageIds: demoIds, revoke: true) }
                }

                try? await Task.sleep(for: .milliseconds(1600))

                // Close Chat Inspector cleanly
                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                    store.isInspectorVisible = false
                }

                recordProc?.waitUntilExit()

                // Clean up any leftover demo messages in Saved Messages
                let remainingDemoIds = (store.messagesByChatId[showcaseChatId] ?? [])
                    .map(\.id)
                    .filter { !preExistingIds.contains($0) && $0 > 0 }
                if !remainingDemoIds.isEmpty {
                    _ = try? await store.engine.send([
                        "@type": "deleteMessages",
                        "chat_id": .int(showcaseChatId),
                        "message_ids": .array(remainingDemoIds.map { .int($0) }),
                        "revoke": true
                    ])
                }

                let cueLog = audioCueSeconds.map { String(format: "%.3f", $0) }.joined(separator: "\n")
                try? cueLog.write(to: outputDir.appendingPathComponent("audio_cues.txt"), atomically: true, encoding: .utf8)
            }

            try? await Task.sleep(for: .milliseconds(250))
            _exit(0)
        }
    }

    private func windowScreenCaptureRect(for window: NSWindow) -> String {
        let screenHeight = NSScreen.screens.first?.frame.height ?? window.screen?.frame.height ?? 900
        let frame = window.frame
        let x = Int(round(frame.origin.x))
        let y = Int(round(screenHeight - frame.maxY))
        let w = Int(round(frame.width))
        let h = Int(round(frame.height))
        return "\(x),\(y),\(w),\(h)"
    }

    private func runWindowServerScreenshot(window: NSWindow, to url: URL) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", url.path]
        try? proc.run()
        proc.waitUntilExit()
    }

    private func runWindowRectScreenshot(window: NSWindow, to url: URL) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-x", "-R", windowScreenCaptureRect(for: window), url.path]
        try? proc.run()
        proc.waitUntilExit()
    }

    private func startWindowRectVideoRecording(window: NSWindow, durationSeconds: Int, to url: URL) -> Process? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-x", "-v", "-V", "\(durationSeconds)", "-R", windowScreenCaptureRect(for: window), url.path]
        do {
            try proc.run()
            return proc
        } catch {
            return nil
        }
    }
}
