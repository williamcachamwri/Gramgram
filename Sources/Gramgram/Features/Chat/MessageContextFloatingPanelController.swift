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
    private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private var panel: FloatingMenuPanel?
    private weak var parentWindow: NSWindow?
    private var currentTarget: MessageContextOverlayTarget?
    private var onDismissCallback: (() -> Void)?
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var notificationTokens: [NSObjectProtocol] = []
    private var lastAppliedContentSize: CGSize = .zero

    private init() {}

    public var isPresented: Bool {
        panel?.isVisible == true
    }

    public func present(
        target: MessageContextOverlayTarget,
        store: GramgramStore,
        parentWindow: NSWindow?,
        onReply: @escaping @MainActor (ChatMessage) -> Void,
        onEdit: @escaping @MainActor (ChatMessage) -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        dismiss(notifyCaller: false)

        self.parentWindow = parentWindow
        self.currentTarget = target
        self.onDismissCallback = onDismiss
        self.lastAppliedContentSize = .zero

        let floatingPanel = FloatingMenuPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 420),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        floatingPanel.isFloatingPanel = true
        floatingPanel.becomesKeyOnlyIfNeeded = false
        floatingPanel.level = .popUpMenu
        floatingPanel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        floatingPanel.isOpaque = false
        floatingPanel.backgroundColor = .clear
        floatingPanel.hasShadow = false
        floatingPanel.hidesOnDeactivate = true
        floatingPanel.isMovable = false
        floatingPanel.acceptsMouseMovedEvents = true
        floatingPanel.animationBehavior = .utilityWindow

        let rootView = MessageContextReactionOverlayView(
            target: target,
            store: store,
            presentsInFloatingPanel: true,
            onIntrinsicSizeChange: { [weak self] intrinsicSize in
                MainActor.assumeIsolated {
                    self?.repositionPanel(forContentSize: intrinsicSize)
                }
            },
            onReply: { [weak self] msg in
                self?.dismiss(notifyCaller: true)
                onReply(msg)
            },
            onEdit: { [weak self] msg in
                self?.dismiss(notifyCaller: true)
                onEdit(msg)
            },
            onDismiss: { [weak self] in
                self?.dismiss(notifyCaller: true)
            }
        )
        .environment(
            \.customEmojiImageLookup,
            CustomEmojiImageLookup(
                resolve: { id, pt in
                    CustomEmojiInlineIconView.cachedInlineImage(
                        store: store,
                        customEmojiId: id,
                        pointSize: pt
                    )
                },
                version: store.customEmojiRenderVersion
            )
        )
        .environment(
            \.animatedCustomEmojiFactory,
            AnimatedCustomEmojiViewFactory { id, pt in
                AnyView(
                    CustomEmojiInlineIconView(
                        store: store,
                        customEmojiId: id,
                        size: pt,
                        allowsAnimation: true
                    )
                )
            }
        )
        .preferredColorScheme(AppWindowScreenshotExporter.shared.colorSchemeOverride)

        let hostingView = FirstMouseHostingView(rootView: rootView)
        hostingView.sizingOptions = [.intrinsicContentSize]
        floatingPanel.contentView = hostingView

        self.panel = floatingPanel

        let initialFit = hostingView.fittingSize
        let seedSize = CGSize(
            width: max(280, initialFit.width),
            height: max(220, initialFit.height)
        )
        repositionPanel(forContentSize: seedSize)

        if let parentWindow {
            floatingPanel.appearance = parentWindow.effectiveAppearance
            parentWindow.addChildWindow(floatingPanel, ordered: .above)
        }
        floatingPanel.makeKeyAndOrderFront(nil)
        installMonitors()
    }

    public func dismiss(notifyCaller: Bool = true) {
        removeMonitors()
        let savedParent = parentWindow
        if let activePanel = panel {
            panel = nil
            if let parent = activePanel.parent {
                parent.removeChildWindow(activePanel)
            }
            activePanel.orderOut(nil)
            activePanel.contentView = nil
            if NSApp.isActive, let savedParent, savedParent.isVisible {
                savedParent.makeKey()
            }
        }
        currentTarget = nil
        parentWindow = nil
        lastAppliedContentSize = .zero
        let cb = onDismissCallback
        onDismissCallback = nil
        if notifyCaller {
            cb?()
        }
    }

    private func repositionPanel(forContentSize rawSize: CGSize) {
        guard let panel, let target = currentTarget else { return }
        let contentW = max(240, ceil(rawSize.width))
        let contentH = max(120, ceil(rawSize.height))
        if abs(contentW - lastAppliedContentSize.width) < 0.5,
           abs(contentH - lastAppliedContentSize.height) < 0.5
        {
            return
        }
        lastAppliedContentSize = CGSize(width: contentW, height: contentH)

        let anchor = target.anchorScreenPoint
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(anchor, $0.frame, false) })
            ?? parentWindow?.screen
            ?? NSScreen.main
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let inset = Self.shadowInset
        let screenMargin: CGFloat = 6

        let isOutgoing = target.messages.first?.isOutgoing ?? false
        let desiredOriginX: CGFloat = if isOutgoing {
            anchor.x - contentW + 32 + inset
        } else {
            anchor.x - 24 - inset
        }

        // In AppKit screen coordinates (`Y` grows upward), place the reaction pill just above `anchor.y`
        // and let the menu card hang freely downward — even below `parentWindow.frame.minY` — clamped only to `visibleFrame`.
        let desiredTopY = anchor.y + 46 + inset
        let desiredOriginY = desiredTopY - contentH

        let minScreenX = visible.minX + screenMargin - inset
        let maxScreenX = max(minScreenX, visible.maxX - screenMargin + inset - contentW)
        let clampedX = min(max(desiredOriginX, minScreenX), maxScreenX)

        let minScreenY = visible.minY + screenMargin - inset
        let maxScreenY = max(minScreenY, visible.maxY - screenMargin + inset - contentH)
        let clampedY = min(max(desiredOriginY, minScreenY), maxScreenY)

        let nextFrame = NSRect(
            x: round(clampedX),
            y: round(clampedY),
            width: contentW,
            height: contentH
        )
        panel.setFrame(nextFrame, display: true)
    }

    private func installMonitors() {
        removeMonitors()

        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            guard let self else { return event }
            let evType = event.type
            let evKeyCode = event.keyCode
            let evWinNum = event.windowNumber
            let evMods = event.modifierFlags
            let scrollMag = abs(event.scrollingDeltaY) + abs(event.scrollingDeltaX)

            let shouldConsume: Bool = MainActor.assumeIsolated {
                guard let activePanel = self.panel, activePanel.isVisible else { return false }

                if evType == .keyDown {
                    if evKeyCode == 53 { // Escape
                        self.dismiss(notifyCaller: true)
                        return true
                    }
                    return false
                }

                // Events occurring inside the floating panel itself ALWAYS pass straight through to SwiftUI buttons!
                let mouseScreenLoc = NSEvent.mouseLocation
                if evWinNum == activePanel.windowNumber || NSMouseInRect(mouseScreenLoc, activePanel.frame, false) {
                    return false
                }

                if evType == .scrollWheel {
                    if scrollMag > 2.5 {
                        self.dismiss(notifyCaller: true)
                    }
                    return false
                }

                if evType == .rightMouseDown || (evType == .leftMouseDown && evMods.contains(.control)) {
                    // Dismiss current panel and allow `StageRightClickMonitorRepresentable` to open a new one if over another bubble
                    self.dismiss(notifyCaller: true)
                    return false
                }

                // Left/middle click outside the panel dismisses it cleanly and consumes the dismiss click (like NSMenu)
                self.dismiss(notifyCaller: true)
                return true
            }
            return shouldConsume ? nil : event
        }

        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss(notifyCaller: true)
            }
        }

        let nc = NotificationCenter.default
        notificationTokens.append(
            nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.dismiss(notifyCaller: true)
                }
            }
        )
        if let parentWin = parentWindow {
            notificationTokens.append(
                nc.addObserver(forName: NSWindow.willCloseNotification, object: parentWin, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.dismiss(notifyCaller: true)
                    }
                }
            )
            notificationTokens.append(
                nc.addObserver(forName: NSWindow.didMoveNotification, object: parentWin, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.dismiss(notifyCaller: true)
                    }
                }
            )
            notificationTokens.append(
                nc.addObserver(forName: NSWindow.didResizeNotification, object: parentWin, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.dismiss(notifyCaller: true)
                    }
                }
            )
        }
    }

    private func removeMonitors() {
        if let local = localEventMonitor {
            NSEvent.removeMonitor(local)
            localEventMonitor = nil
        }
        if let global = globalEventMonitor {
            NSEvent.removeMonitor(global)
            globalEventMonitor = nil
        }
        for tok in notificationTokens {
            NotificationCenter.default.removeObserver(tok)
        }
        notificationTokens.removeAll()
    }
}
