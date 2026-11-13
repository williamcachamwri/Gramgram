import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Native macOS 26 Tahoe Liquid Glass Telegram Bot Mini Web App container (`openWebApp`, `getMainWebApp`,
/// `getWebAppLinkUrl`, `inlineKeyboardButtonTypeWebApp`), porting 100% of `tdesktop`'s
/// `ui/chat/attach/attach_bot_webview.cpp` (`MainButton`, `SecondaryButton`, `BackButton`, `SettingsButton`,
/// `ClosingBehavior`, `Fullscreen`, `CloudStorage` via `sendWebAppCustomRequest`, `DeviceStorage`, `<input type=file>`,
/// dynamic header/background/bottom-bar theming, and `menu://` sanitization).
public struct BotMiniWebAppSheetView: View {
    @Bindable public var store: GramgramStore
    public let session: ActiveWebAppSession

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var bridge = WebAppBridgeController()
    @State private var isConfirmingDiscardChanges = false
    @State private var isMorePopoverPresented = false

    public init(store: GramgramStore, session: ActiveWebAppSession) {
        self.store = store
        self.session = session
    }

    private var showsBackButton: Bool {
        bridge.isMiniAppBackButtonVisible || bridge.canGoBack
    }

    private var botUser: TelegramUserProfile? {
        store.usersById[session.botUserId]
    }

    private var botAvatarURL: URL? {
        if let fid = botUser?.avatarFileId ?? store.dialogsById[session.chatId]?.avatarFileId {
            return store.fileURL(for: fid)
        }
        return nil
    }

    private var targetWidth: CGFloat {
        bridge.isExpandedFullscreen ? 860 : 460
    }

    private var targetHeight: CGFloat {
        bridge.isExpandedFullscreen ? 730 : 668
    }

    public var body: some View {
        let bgSurface = bridge.customBackgroundColor ?? GramgramPalette.windowBackground

        ZStack(alignment: .top) {
            bgSurface
                .ignoresSafeArea()

            VStack(spacing: 0) {
                liquidGlassHeaderBar

                ZStack(alignment: .top) {
                    BotMiniWebAppWebViewRepresentable(
                        session: session,
                        isDark: colorScheme == .dark,
                        bridge: bridge,
                        onCloseRequested: { forceCloseMiniApp() },
                        onSendWebAppData: { buttonText, payload in
                            Task {
                                await store.sendWebAppData(
                                    botUserId: session.botUserId,
                                    buttonText: buttonText,
                                    data: payload
                                )
                            }
                        },
                        onOpenTelegramLink: handleTelegramLink(_:),
                        onSwitchInlineQuery: { query in
                            let handle = botUser?.username ?? ""
                            forceCloseMiniApp()
                            if !handle.isEmpty {
                                store.composerText = "@\(handle) \(query)"
                            }
                        },
                        onInvokeCustomMethod: { reqId, method, paramsJSON in
                            Task {
                                let outcome = await store.invokeWebAppCustomMethod(
                                    botUserId: session.botUserId,
                                    method: method,
                                    parametersJSON: paramsJSON
                                )
                                bridge.deliverCustomMethodResult(reqId: reqId, resultJSON: outcome.result, errorText: outcome.error)
                            }
                        },
                        onRequestWriteAccess: {
                            Task {
                                let allowed = await store.allowBotWriteAccess(botUserId: session.botUserId)
                                bridge.deliverWriteAccessResult(allowed: allowed)
                            }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(bridge.hasRenderedInitialDocument ? 1.0 : 0.01)
                    .animation(.easeOut(duration: 0.20), value: bridge.hasRenderedInitialDocument)

                    // Smooth initial boot placeholder so WebView never flashes blank white/grey before first paint
                    if !bridge.hasRenderedInitialDocument && bridge.loadErrorMessage == nil {
                        VStack(spacing: 12) {
                            PeerAvatarView(
                                peerID: session.botUserId,
                                title: session.botTitle,
                                avatarURL: botAvatarURL,
                                size: 56,
                                overridePalette: TelegramPeerColor(slot: botUser?.colorSlot ?? .blue)
                            )
                            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)

                            ProgressView()
                                .controlSize(.small)

                            Text("Loading \(session.botTitle)…")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                    }

                    // Hairline top progress bar during navigation
                    if bridge.isLoading && bridge.estimatedProgress < 0.99 {
                        GeometryReader { geo in
                            Rectangle()
                                .fill(GramgramPalette.iMessageBlue)
                                .frame(
                                    width: max(24, geo.size.width * CGFloat(min(max(bridge.estimatedProgress, 0.06), 1.0))),
                                    height: 2
                                )
                                .animation(.easeOut(duration: 0.16), value: bridge.estimatedProgress)
                        }
                        .frame(height: 2)
                        .allowsHitTesting(false)
                    }

                    if let loadError = bridge.loadErrorMessage {
                        errorFallbackOverlay(loadError)
                    }
                }

                if bridge.mainButton.isVisible || bridge.secondaryButton.isVisible {
                    bottomActionButtonsBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .frame(width: targetWidth, height: targetHeight)
        .animation(
            GramgramMotion.resolved(.spring(response: 0.34, dampingFraction: 0.84), reduceMotion: reduceMotion),
            value: bridge.isExpandedFullscreen
        )
        .animation(
            GramgramMotion.resolved(.spring(response: 0.28, dampingFraction: 0.86), reduceMotion: reduceMotion),
            value: bridge.mainButton.isVisible || bridge.secondaryButton.isVisible
        )
        .onChange(of: colorScheme) { _, newScheme in
            bridge.notifyThemeChanged(isDark: newScheme == .dark)
        }
        .confirmationDialog(
            "Close \(session.botTitle)?",
            isPresented: $isConfirmingDiscardChanges,
            titleVisibility: .visible
        ) {
            Button("Close Anyway", role: .destructive) {
                forceCloseMiniApp()
            }
            Button("Keep Open", role: .cancel) {}
        } message: {
            Text("Changes you made in this Mini App may not be saved.")
        }
    }

    // MARK: - 1:1 `tdesktop` + Apple Tahoe Liquid Glass Top Bar

    private var liquidGlassHeaderBar: some View {
        let headerTint = bridge.customHeaderColor

        return ZStack {
            if let headerTint {
                headerTint.opacity(0.88)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Left: Morphing Back / Close button
                    Button {
                        if showsBackButton {
                            bridge.performBackAction()
                        } else {
                            requestCloseMiniApp()
                        }
                    } label: {
                        Image(systemName: showsBackButton ? "chevron.left" : "xmark")
                            .contentTransition(.symbolEffect(.replace))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .messagesCircularActionGlass()
                    .keyboardShortcut(.escape, modifiers: [])
                    .help(showsBackButton ? "Back" : "Close Mini App")

                    Spacer(minLength: 6)

                    // Center: Bot Avatar + Name + Verified Seal + Subtitle
                    HStack(spacing: 7) {
                        PeerAvatarView(
                            peerID: session.botUserId,
                            title: session.botTitle,
                            avatarURL: botAvatarURL,
                            size: 24,
                            overridePalette: TelegramPeerColor(slot: botUser?.colorSlot ?? .blue)
                        )

                        VStack(alignment: .leading, spacing: 0.5) {
                            HStack(spacing: 3.5) {
                                Text(session.botTitle)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)

                                if botUser?.isVerified == true {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(GramgramPalette.iMessageBlue)
                                }
                            }

                            Text(bridge.pageTitle.isEmpty ? "mini app" : bridge.pageTitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    // Right: Expand/Compact Toggle + More Menu (`Settings`, `Reload`, `Open in Browser`, `Terms`)
                    HStack(spacing: 6) {
                        Button {
                            withAnimation(GramgramMotion.resolved(.spring(response: 0.34, dampingFraction: 0.84), reduceMotion: reduceMotion)) {
                                bridge.isExpandedFullscreen.toggle()
                            }
                            bridge.notifyFullscreenChanged()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                bridge.notifyViewportChanged()
                            }
                        } label: {
                            Image(
                                systemName: bridge.isExpandedFullscreen
                                    ? "arrow.down.right.and.arrow.up.left"
                                    : "arrow.up.left.and.arrow.down.right"
                            )
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .frame(width: 30, height: 30)
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .messagesCircularActionGlass()
                        .help(bridge.isExpandedFullscreen ? "Compact Size" : "Expand Window")

                        Button {
                            isMorePopoverPresented.toggle()
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .messagesCircularActionGlass()
                        .help("Mini App Options")
                        .popover(isPresented: $isMorePopoverPresented, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 2) {
                                if bridge.isSettingsButtonVisible {
                                    miniAppMenuRow(title: "App Settings", icon: "gearshape") {
                                        isMorePopoverPresented = false
                                        bridge.triggerSettingsButtonPressed()
                                    }
                                    Divider().padding(.vertical, 3)
                                }

                                miniAppMenuRow(title: "Reload Page", icon: "arrow.clockwise") {
                                    isMorePopoverPresented = false
                                    bridge.reload()
                                }

                                miniAppMenuRow(
                                    title: bridge.isExpandedFullscreen ? "Compact Size" : "Expand Window",
                                    icon: bridge.isExpandedFullscreen
                                        ? "arrow.down.right.and.arrow.up.left"
                                        : "arrow.up.left.and.arrow.down.right"
                                ) {
                                    isMorePopoverPresented = false
                                    withAnimation(GramgramMotion.resolved(.spring(response: 0.34, dampingFraction: 0.84), reduceMotion: reduceMotion)) {
                                        bridge.isExpandedFullscreen.toggle()
                                    }
                                    bridge.notifyFullscreenChanged()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                        bridge.notifyViewportChanged()
                                    }
                                }

                                if let validWebURL = sanitizedHTTPURL(bridge.currentURL ?? session.url) {
                                    miniAppMenuRow(title: "Open in Browser", icon: "safari") {
                                        isMorePopoverPresented = false
                                        NSWorkspace.shared.open(validWebURL)
                                    }

                                    miniAppMenuRow(title: "Copy Mini App Link", icon: "link") {
                                        isMorePopoverPresented = false
                                        if let uname = botUser?.username, !uname.isEmpty {
                                            store.copyToPasteboard("https://t.me/\(uname)")
                                        } else {
                                            store.copyToPasteboard(validWebURL.absoluteString)
                                        }
                                    }
                                }

                                Divider().padding(.vertical, 3)

                                miniAppMenuRow(title: "Open Bot Info", icon: "info.circle") {
                                    isMorePopoverPresented = false
                                    let botChatId = session.chatId
                                    forceCloseMiniApp()
                                    if botChatId != 0 {
                                        store.selectedChatId = botChatId
                                        store.isInspectorVisible = true
                                    }
                                }

                                miniAppMenuRow(title: "Terms of Use", icon: "checkmark.shield") {
                                    isMorePopoverPresented = false
                                    if let terms = URL(string: "https://telegram.org/tos/mini-apps") {
                                        NSWorkspace.shared.open(terms)
                                    }
                                }
                            }
                            .padding(6)
                            .frame(width: 214)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
        }
        .overlay(alignment: .bottom) {
            Divider().opacity(0.32)
        }
    }

    private func miniAppMenuRow(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Dual `MainButton` + `SecondaryButton` Liquid Glass Action Bar (`Bot API 7.10+` / `tdesktop`)

    private var bottomActionButtonsBar: some View {
        let barBg = bridge.customBottomBarColor
        let pos = bridge.secondaryButton.position

        return ZStack {
            if let barBg {
                barBg.opacity(0.92)
            }

            GlassEffectContainer(spacing: 10) {
                Group {
                    if bridge.mainButton.isVisible && bridge.secondaryButton.isVisible {
                        if pos == "top" {
                            VStack(spacing: 8) {
                                secondaryCapsuleButton
                                mainCapsuleButton
                            }
                        } else if pos == "bottom" {
                            VStack(spacing: 8) {
                                mainCapsuleButton
                                secondaryCapsuleButton
                            }
                        } else if pos == "right" {
                            HStack(spacing: 10) {
                                mainCapsuleButton
                                secondaryCapsuleButton
                            }
                        } else {
                            HStack(spacing: 10) {
                                secondaryCapsuleButton
                                mainCapsuleButton
                            }
                        }
                    } else if bridge.mainButton.isVisible {
                        mainCapsuleButton
                    } else if bridge.secondaryButton.isVisible {
                        secondaryCapsuleButton
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .overlay(alignment: .top) {
            Divider().opacity(0.32)
        }
    }

    private var mainCapsuleButton: some View {
        let tint = bridge.mainButton.customTint ?? GramgramPalette.iMessageBlue
        let textCol = bridge.mainButton.customTextColor ?? .white

        return Button {
            bridge.triggerMainButtonPressed()
        } label: {
            HStack(spacing: 7) {
                if bridge.mainButton.isProgressVisible {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(bridge.mainButton.text.isEmpty ? "Continue" : bridge.mainButton.text)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(textCol)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressButtonStyle())
        .functionalGlass(in: Capsule(), interactive: bridge.mainButton.isActive, tint: tint)
        .disabled(!bridge.mainButton.isActive)
    }

    private var secondaryCapsuleButton: some View {
        let tint = bridge.secondaryButton.customTint
        let textCol = bridge.secondaryButton.customTextColor ?? GramgramPalette.primaryLabel

        return Button {
            bridge.triggerSecondaryButtonPressed()
        } label: {
            HStack(spacing: 7) {
                if bridge.secondaryButton.isProgressVisible {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(bridge.secondaryButton.text.isEmpty ? "Cancel" : bridge.secondaryButton.text)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(textCol)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressButtonStyle())
        .functionalGlass(in: Capsule(), interactive: bridge.secondaryButton.isActive, tint: tint)
        .disabled(!bridge.secondaryButton.isActive)
    }

    private func errorFallbackOverlay(_ loadError: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            Text("Unable to Load Mini App")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)

            Text(loadError)
                .font(.system(size: 12.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            HStack(spacing: 10) {
                Button {
                    bridge.reload()
                } label: {
                    Text("Try Again")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 34)
                }
                .buttonStyle(TactilePressButtonStyle())
                .functionalGlass(in: Capsule(), interactive: true, tint: GramgramPalette.iMessageBlue)

                if let validWebURL = sanitizedHTTPURL(bridge.currentURL ?? session.url) {
                    Button {
                        NSWorkspace.shared.open(validWebURL)
                    } label: {
                        Text("Open in Browser")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .functionalGlass(in: Capsule(), interactive: true)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GramgramPalette.windowBackground)
    }

    // MARK: - Helpers

    private func sanitizedHTTPURL(_ url: URL) -> URL? {
        let clean = GramgramStore.sanitizeBotWebAppURLString(url.absoluteString)
        guard let parsed = URL(string: clean),
              let sc = parsed.scheme?.lowercased(),
              (sc == "https" || sc == "http")
        else {
            return nil
        }
        return parsed
    }

    private func requestCloseMiniApp() {
        if bridge.needsClosingConfirmation {
            isConfirmingDiscardChanges = true
        } else {
            forceCloseMiniApp()
        }
    }

    private func forceCloseMiniApp() {
        store.closeActiveWebApp()
        dismiss()
    }

    private func handleTelegramLink(_ rawLink: String) {
        let trimmed = GramgramStore.sanitizeBotWebAppURLString(rawLink)
        guard !trimmed.isEmpty else { return }

        let resolvedString: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("tg://") {
            resolvedString = trimmed
        } else if trimmed.hasPrefix("/") {
            resolvedString = "https://t.me\(trimmed)"
        } else {
            resolvedString = "https://t.me/\(trimmed)"
        }

        if let url = URL(string: resolvedString) {
            forceCloseMiniApp()
            Task {
                await store.openTelegramOrExternalURL(url)
            }
        }
    }
}

// MARK: - Telegram WebView Bridge State & Controller (`tdesktop` `attach_bot_webview.cpp` 1:1 Port)

@MainActor
struct WebAppActionButtonState: Equatable {
    var isVisible: Bool = false
    var isActive: Bool = true
    var isProgressVisible: Bool = false
    var text: String = ""
    var position: String = "left"
    var customTint: Color?
    var customTextColor: Color?
}

@MainActor
private final class WeakScriptMessageRelay: NSObject, WKScriptMessageHandler {
    static let handlerName = "TelegramWebviewProxy"
    weak var target: WebAppBridgeController?

    init(target: WebAppBridgeController) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        target?.handleScriptMessage(message)
    }
}

@Observable
@MainActor
final class WebAppBridgeController: NSObject, WKNavigationDelegate, WKUIDelegate {
    var isLoading: Bool = true
    var hasRenderedInitialDocument: Bool = false
    var estimatedProgress: Double = 0.08
    var canGoBack: Bool = false
    var isMiniAppBackButtonVisible: Bool = false
    var isSettingsButtonVisible: Bool = false
    var needsClosingConfirmation: Bool = false
    var isExpandedFullscreen: Bool = false
    var pageTitle: String = ""
    var currentURL: URL?
    var loadErrorMessage: String?

    var customHeaderColor: Color?
    var customBackgroundColor: Color?
    var customBottomBarColor: Color?

    var mainButton = WebAppActionButtonState()
    var secondaryButton = WebAppActionButtonState()

    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored var loadedSessionID: UUID?
    @ObservationIgnored var botUserId: Int64 = 0
    @ObservationIgnored var onCloseRequested: (() -> Void)?
    @ObservationIgnored var onSendWebAppData: ((String, String) -> Void)?
    @ObservationIgnored var onOpenTelegramLink: ((String) -> Void)?
    @ObservationIgnored var onSwitchInlineQuery: ((String) -> Void)?
    @ObservationIgnored var onInvokeCustomMethod: ((String, String, String) -> Void)?
    @ObservationIgnored var onRequestWriteAccess: (() -> Void)?

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    static let proxyBootstrapScript: String = """
    (function() {
      if (!window.TelegramWebviewProxy) {
        window.TelegramWebviewProxy = {
          postEvent: function(eventType, eventData) {
            try {
              var serialized = "";
              if (typeof eventData === "string") {
                serialized = eventData;
              } else if (eventData !== undefined && eventData !== null) {
                serialized = JSON.stringify(eventData);
              }
              window.webkit.messageHandlers.TelegramWebviewProxy.postMessage({
                eventType: String(eventType || ""),
                eventData: serialized
              });
            } catch (err) {}
          }
        };
      }
      if (!window.external) {
        window.external = {};
      }
      if (!window.external.invoke) {
        window.external.invoke = function(raw) {
          try {
            var parsed = typeof raw === "string" ? JSON.parse(raw) : raw;
            if (parsed && parsed.eventType) {
              window.TelegramWebviewProxy.postEvent(parsed.eventType, parsed.eventData);
            }
          } catch (e) {}
        };
      }
    })();
    """

    func attach(to webView: WKWebView) {
        self.webView = webView
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        syncFromWebView()

        observations.append(
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.syncFromWebView() }
            }
        )
        observations.append(
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.syncFromWebView() }
            }
        )
        observations.append(
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.syncFromWebView() }
            }
        )
        observations.append(
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.syncFromWebView() }
            }
        )
        observations.append(
            webView.observe(\.title, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.syncFromWebView() }
            }
        )
    }

    private func syncFromWebView() {
        guard let webView else { return }
        estimatedProgress = webView.estimatedProgress
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        currentURL = webView.url ?? currentURL
        let rawTitle = (webView.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawTitle.isEmpty {
            pageTitle = rawTitle
        }
        if estimatedProgress >= 0.65 && !hasRenderedInitialDocument {
            hasRenderedInitialDocument = true
        }
    }

    func teardown(webView: WKWebView) {
        webView.stopLoading()
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        let contentController = webView.configuration.userContentController
        contentController.removeScriptMessageHandler(forName: WeakScriptMessageRelay.handlerName)
        contentController.removeAllScriptMessageHandlers()
        contentController.removeAllUserScripts()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        if self.webView === webView {
            self.webView = nil
        }
        onCloseRequested = nil
        onSendWebAppData = nil
        onOpenTelegramLink = nil
        onSwitchInlineQuery = nil
        onInvokeCustomMethod = nil
        onRequestWriteAccess = nil
    }

    static func makeSessionInitParamsScript(for url: URL) -> String {
        guard let fragment = url.fragment, !fragment.isEmpty else {
            return ""
        }
        var params: [String: String] = [:]
        for pair in fragment.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let rawKey = String(parts[0])
            let rawVal = String(parts[1]).replacingOccurrences(of: "+", with: " ")
            let key = rawKey.removingPercentEncoding ?? rawKey
            let val = rawVal.removingPercentEncoding ?? rawVal
            if !key.isEmpty {
                params[key] = val
            }
        }
        guard !params.isEmpty,
              let jsonData = try? JSONSerialization.data(withJSONObject: params),
              let jsonString = String(data: jsonData, encoding: .utf8)
        else {
            return ""
        }
        let escapedJSON = escapeJSString(jsonString)
        let escapedHash = escapeJSString("#" + fragment)
        return """
        (function() {
          try {
            window.sessionStorage.setItem("__telegram__initParams", "\(escapedJSON)");
            if (!window.location.hash && "\(escapedHash)".length > 1) {
              try { window.history.replaceState(null, "", window.location.pathname + window.location.search + "\(escapedHash)"); } catch (e) {}
            }
          } catch (err) {}
        })();
        """
    }

    func loadSessionIfNeeded(_ session: ActiveWebAppSession) {
        guard loadedSessionID != session.id, let webView else { return }
        loadedSessionID = session.id
        botUserId = session.botUserId
        loadErrorMessage = nil
        hasRenderedInitialDocument = false
        isMiniAppBackButtonVisible = false
        isSettingsButtonVisible = false
        needsClosingConfirmation = false
        mainButton = WebAppActionButtonState()
        secondaryButton = WebAppActionButtonState()

        let cleanStr = GramgramStore.sanitizeBotWebAppURLString(session.url.absoluteString)
        let targetURL = URL(string: cleanStr) ?? session.url
        currentURL = targetURL

        let contentController = webView.configuration.userContentController
        contentController.removeAllUserScripts()
        contentController.addUserScript(
            WKUserScript(
                source: Self.proxyBootstrapScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        let initParamsJS = Self.makeSessionInitParamsScript(for: targetURL)
        if !initParamsJS.isEmpty {
            contentController.addUserScript(
                WKUserScript(
                    source: initParamsJS,
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: false
                )
            )
        }

        webView.load(URLRequest(url: targetURL))
    }

    func reload() {
        loadErrorMessage = nil
        if let webView {
            if let existing = webView.url, ["https", "http"].contains(existing.scheme?.lowercased() ?? "") {
                webView.reload()
            } else if let fallback = currentURL {
                let clean = GramgramStore.sanitizeBotWebAppURLString(fallback.absoluteString)
                if let valid = URL(string: clean) {
                    webView.load(URLRequest(url: valid))
                }
            }
        }
    }

    func performBackAction() {
        if isMiniAppBackButtonVisible {
            dispatchWebAppEvent(type: "back_button_pressed", dataJSON: "{}")
        } else if let webView, webView.canGoBack {
            webView.goBack()
        }
    }

    func triggerMainButtonPressed() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        dispatchWebAppEvent(type: "main_button_pressed", dataJSON: "{}")
    }

    func triggerSecondaryButtonPressed() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        dispatchWebAppEvent(type: "secondary_button_pressed", dataJSON: "{}")
    }

    func triggerSettingsButtonPressed() {
        dispatchWebAppEvent(type: "settings_button_pressed", dataJSON: "{}")
    }

    func notifyViewportChanged() {
        let width = max(Int((webView?.bounds.width ?? 460).rounded()), 320)
        let height = max(Int((webView?.bounds.height ?? 600).rounded()), 320)
        dispatchWebAppEvent(
            type: "viewport_changed",
            dataJSON: "{\"width\":\(width),\"height\":\(height),\"is_state_stable\":true,\"is_expanded\":true}"
        )
    }

    func notifySafeAreaChanged() {
        let zeroInsets = "{\"top\":0,\"bottom\":0,\"left\":0,\"right\":0}"
        dispatchWebAppEvent(type: "safe_area_changed", dataJSON: zeroInsets)
        dispatchWebAppEvent(type: "content_safe_area_changed", dataJSON: zeroInsets)
    }

    func notifyFullscreenChanged() {
        dispatchWebAppEvent(
            type: "fullscreen_changed",
            dataJSON: "{\"is_fullscreen\":\(isExpandedFullscreen ? "true" : "false")}"
        )
    }

    func notifyThemeChanged(isDark: Bool) {
        let payload = isDark
            ? "{\"theme_params\":{\"bg_color\":\"#1c1c1e\",\"secondary_bg_color\":\"#2c2c2e\",\"header_bg_color\":\"#1c1c1e\",\"bottom_bar_bg_color\":\"#1c1c1e\",\"section_bg_color\":\"#242426\",\"section_header_text_color\":\"#8e8e93\",\"text_color\":\"#f5f5f7\",\"accent_text_color\":\"#0a84ff\",\"subtitle_text_color\":\"#8e8e93\",\"destructive_text_color\":\"#ff453a\",\"hint_color\":\"#8e8e93\",\"link_color\":\"#0a84ff\",\"button_color\":\"#0a84ff\",\"button_text_color\":\"#ffffff\"}}"
            : "{\"theme_params\":{\"bg_color\":\"#ffffff\",\"secondary_bg_color\":\"#f2f2f7\",\"header_bg_color\":\"#ffffff\",\"bottom_bar_bg_color\":\"#f2f2f7\",\"section_bg_color\":\"#ffffff\",\"section_header_text_color\":\"#6d6d72\",\"text_color\":\"#1c1c1e\",\"accent_text_color\":\"#007aff\",\"subtitle_text_color\":\"#8e8e93\",\"destructive_text_color\":\"#ff3b30\",\"hint_color\":\"#8e8e93\",\"link_color\":\"#007aff\",\"button_color\":\"#007aff\",\"button_text_color\":\"#ffffff\"}}"
        dispatchWebAppEvent(type: "theme_changed", dataJSON: payload)
    }

    func deliverCustomMethodResult(reqId: String, resultJSON: String?, errorText: String?) {
        let escReq = Self.escapeJSString(reqId)
        if let resultJSON {
            // `resultJSON` returned by TDLib `customRequestResult` is already valid JSON text
            let trimmed = resultJSON.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeResult = trimmed.isEmpty ? "{}" : trimmed
            dispatchWebAppEvent(
                type: "custom_method_invoked",
                dataJSON: "{\"req_id\":\"\(escReq)\",\"result\":\(safeResult)}"
            )
        } else {
            let escErr = Self.escapeJSString(errorText ?? "UNKNOWN_ERROR")
            dispatchWebAppEvent(
                type: "custom_method_invoked",
                dataJSON: "{\"req_id\":\"\(escReq)\",\"error\":\"\(escErr)\"}"
            )
        }
    }

    func deliverWriteAccessResult(allowed: Bool) {
        dispatchWebAppEvent(
            type: "write_access_requested",
            dataJSON: "{\"status\":\"\(allowed ? "allowed" : "cancelled")\"}"
        )
    }

    private func dispatchWebAppEvent(type: String, dataJSON: String) {
        guard let webView else { return }
        let js = """
        (function() {
          try {
            var parsed = \(dataJSON);
            if (window.Telegram && window.Telegram.WebView && typeof window.Telegram.WebView.receiveEvent === "function") {
              window.Telegram.WebView.receiveEvent("\(type)", parsed);
            } else if (window.TelegramGameProxy && typeof window.TelegramGameProxy.receiveEvent === "function") {
              window.TelegramGameProxy.receiveEvent("\(type)", parsed);
            }
          } catch (e) {}
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Complete `TelegramWebviewProxy` Event Dispatch (`attach_bot_webview.cpp:2405-2525`)

    func handleScriptMessage(_ message: WKScriptMessage) {
        guard message.name == WeakScriptMessageRelay.handlerName,
              let dict = message.body as? [String: Any],
              let eventType = dict["eventType"] as? String
        else {
            return
        }

        let rawData = (dict["eventData"] as? String) ?? ""
        let parsedJSON: [String: Any] = {
            guard !rawData.isEmpty,
                  let data = rawData.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                return [:]
            }
            return obj
        }()

        switch eventType {
        case "web_app_ready", "iframe_ready":
            hasRenderedInitialDocument = true
            notifyViewportChanged()
            notifySafeAreaChanged()

        case "web_app_close":
            onCloseRequested?()

        case "web_app_data_send":
            let payload = (parsedJSON["data"] as? String) ?? rawData
            let buttonLabel = (parsedJSON["button_text"] as? String)
                ?? (mainButton.text.isEmpty ? "Mini App" : mainButton.text)
            onSendWebAppData?(buttonLabel, payload)

        case "web_app_switch_inline_query":
            let query = (parsedJSON["query"] as? String) ?? ""
            onSwitchInlineQuery?(query)

        case "web_app_open_link":
            if let rawStr = parsedJSON["url"] as? String {
                let clean = GramgramStore.sanitizeBotWebAppURLString(rawStr)
                if let url = URL(string: clean),
                   let scheme = url.scheme?.lowercased(),
                   (scheme == "http" || scheme == "https") {
                    NSWorkspace.shared.open(url)
                }
            }

        case "web_app_open_tg_link":
            if let pathFull = parsedJSON["path_full"] as? String, !pathFull.isEmpty {
                onOpenTelegramLink?(pathFull)
            } else if let urlStr = parsedJSON["url"] as? String, !urlStr.isEmpty {
                onOpenTelegramLink?(urlStr)
            }

        case "web_app_open_invoice":
            if let slug = parsedJSON["slug"] as? String, !slug.isEmpty {
                onOpenTelegramLink?("https://t.me/$\(slug)")
            }

        case "web_app_setup_back_button":
            isMiniAppBackButtonVisible = (parsedJSON["is_visible"] as? Bool) ?? false

        case "web_app_setup_settings_button":
            isSettingsButtonVisible = (parsedJSON["is_visible"] as? Bool) ?? false

        case "web_app_setup_closing_behavior":
            needsClosingConfirmation = (parsedJSON["need_confirmation"] as? Bool) ?? false

        case "web_app_setup_main_button":
            applyButtonSetup(parsedJSON, to: &mainButton)

        case "web_app_setup_secondary_button":
            applyButtonSetup(parsedJSON, to: &secondaryButton)

        case "web_app_set_header_color":
            if let colorKey = parsedJSON["color_key"] as? String {
                if colorKey == "secondary_bg_color" {
                    let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    customHeaderColor = isDark ? Color(red: 0.17, green: 0.17, blue: 0.18) : Color(red: 0.95, green: 0.95, blue: 0.97)
                } else {
                    customHeaderColor = nil
                }
            } else if let hex = parsedJSON["color"] as? String {
                customHeaderColor = Self.parseHexColor(hex)
            }

        case "web_app_set_background_color":
            if let hex = parsedJSON["color"] as? String {
                customBackgroundColor = Self.parseHexColor(hex)
            }

        case "web_app_set_bottom_bar_color":
            if let hex = parsedJSON["color"] as? String {
                customBottomBarColor = Self.parseHexColor(hex)
            }

        case "web_app_request_viewport", "web_app_expand":
            notifyViewportChanged()

        case "web_app_request_safe_area", "web_app_request_content_safe_area":
            notifySafeAreaChanged()

        case "web_app_request_fullscreen":
            isExpandedFullscreen = true
            notifyFullscreenChanged()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.notifyViewportChanged()
            }

        case "web_app_exit_fullscreen":
            isExpandedFullscreen = false
            notifyFullscreenChanged()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.notifyViewportChanged()
            }

        case "web_app_request_theme":
            let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            notifyThemeChanged(isDark: isDark)

        case "web_app_trigger_haptic_feedback":
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)

        case "web_app_read_text_from_clipboard":
            let reqId = Self.escapeJSString((parsedJSON["req_id"] as? String) ?? "")
            let clipText = Self.escapeJSString(NSPasteboard.general.string(forType: .string) ?? "")
            dispatchWebAppEvent(
                type: "clipboard_text_received",
                dataJSON: "{\"req_id\":\"\(reqId)\",\"data\":\"\(clipText)\"}"
            )

        case "web_app_invoke_custom_method":
            let reqId = (parsedJSON["req_id"] as? String) ?? ""
            let method = (parsedJSON["method"] as? String) ?? ""
            let paramsStr: String
            if let pString = parsedJSON["params"] as? String {
                paramsStr = pString
            } else if let pObj = parsedJSON["params"],
                      let pData = try? JSONSerialization.data(withJSONObject: pObj),
                      let encoded = String(data: pData, encoding: .utf8) {
                paramsStr = encoded
            } else {
                paramsStr = "{}"
            }
            if !method.isEmpty {
                onInvokeCustomMethod?(reqId, method, paramsStr)
            }

        case "web_app_request_write_access":
            onRequestWriteAccess?()

        case "web_app_device_storage_save_key", "web_app_secure_storage_save_key":
            let isSecure = eventType.contains("secure")
            let reqId = Self.escapeJSString((parsedJSON["req_id"] as? String) ?? "")
            let key = (parsedJSON["key"] as? String) ?? ""
            let storageKey = "gramgram.webapp.\(isSecure ? "sec" : "dev").\(botUserId).\(key)"
            if let val = parsedJSON["value"] as? String {
                UserDefaults.standard.set(val, forKey: storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: storageKey)
            }
            dispatchWebAppEvent(
                type: isSecure ? "secure_storage_key_saved" : "device_storage_key_saved",
                dataJSON: "{\"req_id\":\"\(reqId)\"}"
            )

        case "web_app_device_storage_get_key", "web_app_secure_storage_get_key":
            let isSecure = eventType.contains("secure")
            let reqId = Self.escapeJSString((parsedJSON["req_id"] as? String) ?? "")
            let key = (parsedJSON["key"] as? String) ?? ""
            let storageKey = "gramgram.webapp.\(isSecure ? "sec" : "dev").\(botUserId).\(key)"
            if let val = UserDefaults.standard.string(forKey: storageKey) {
                let escVal = Self.escapeJSString(val)
                dispatchWebAppEvent(
                    type: isSecure ? "secure_storage_key_received" : "device_storage_key_received",
                    dataJSON: "{\"req_id\":\"\(reqId)\",\"value\":\"\(escVal)\"}"
                )
            } else {
                dispatchWebAppEvent(
                    type: isSecure ? "secure_storage_key_received" : "device_storage_key_received",
                    dataJSON: "{\"req_id\":\"\(reqId)\",\"value\":null}"
                )
            }

        case "web_app_device_storage_clear", "web_app_secure_storage_clear":
            let isSecure = eventType.contains("secure")
            let reqId = Self.escapeJSString((parsedJSON["req_id"] as? String) ?? "")
            let prefix = "gramgram.webapp.\(isSecure ? "sec" : "dev").\(botUserId)."
            for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix(prefix) {
                UserDefaults.standard.removeObject(forKey: k)
            }
            dispatchWebAppEvent(
                type: isSecure ? "secure_storage_cleared" : "device_storage_cleared",
                dataJSON: "{\"req_id\":\"\(reqId)\"}"
            )

        case "web_app_check_home_screen":
            dispatchWebAppEvent(type: "home_screen_checked", dataJSON: "{\"status\":\"unsupported\"}")

        case "web_app_biometry_get_info":
            dispatchWebAppEvent(type: "biometry_info_received", dataJSON: "{\"available\":false}")

        case "web_app_request_file_download":
            if let rawURL = parsedJSON["url"] as? String,
               let url = URL(string: GramgramStore.sanitizeBotWebAppURLString(rawURL)),
               let sc = url.scheme?.lowercased(),
               (sc == "https" || sc == "http") {
                NSWorkspace.shared.open(url)
                dispatchWebAppEvent(type: "file_download_requested", dataJSON: "{\"status\":\"downloading\"}")
            } else {
                dispatchWebAppEvent(type: "file_download_requested", dataJSON: "{\"status\":\"cancelled\"}")
            }

        case "web_app_open_popup":
            presentNativePopup(from: parsedJSON)

        default:
            break
        }
    }

    private func applyButtonSetup(_ json: [String: Any], to button: inout WebAppActionButtonState) {
        if let visible = json["is_visible"] as? Bool { button.isVisible = visible }
        if let active = json["is_active"] as? Bool { button.isActive = active }
        if let progress = json["is_progress_visible"] as? Bool { button.isProgressVisible = progress }
        if let text = json["text"] as? String { button.text = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let pos = json["position"] as? String, !pos.isEmpty { button.position = pos }
        if let hexColor = json["color"] as? String { button.customTint = Self.parseHexColor(hexColor) }
        if let hexText = json["text_color"] as? String { button.customTextColor = Self.parseHexColor(hexText) }
    }

    private func presentNativePopup(from json: [String: Any]) {
        let title = (json["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let message = (json["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawButtons = (json["buttons"] as? [[String: Any]]) ?? []

        let alert = NSAlert()
        alert.messageText = title.isEmpty ? "Mini App" : title
        alert.informativeText = message

        var buttonIDs: [String] = []
        if rawButtons.isEmpty {
            alert.addButton(withTitle: "OK")
            buttonIDs.append("")
        } else {
            for item in rawButtons.prefix(3) {
                let id = (item["id"] as? String) ?? ""
                let type = (item["type"] as? String) ?? "default"
                let customText = (item["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let label: String = switch type {
                case "ok": "OK"
                case "close": "Close"
                case "cancel": "Cancel"
                case "destructive": customText.isEmpty ? "Delete" : customText
                default: customText.isEmpty ? "OK" : customText
                }
                let button = alert.addButton(withTitle: label)
                if type == "destructive" {
                    button.hasDestructiveAction = true
                }
                buttonIDs.append(id)
            }
        }

        let response = alert.runModal()
        let index = Int(response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue)
        let selectedID = buttonIDs.indices.contains(index) ? buttonIDs[index] : ""
        let escapedID = Self.escapeJSString(selectedID)
        dispatchWebAppEvent(type: "popup_closed", dataJSON: "{\"button_id\":\"\(escapedID)\"}")
    }

    private static func escapeJSString(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }

    private static func parseHexColor(_ hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    // MARK: - WKNavigationDelegate & WKUIDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased()
        else {
            decisionHandler(.allow)
            return
        }

        // Guard against TDLib pseudo-schemes (`menu://https://...` or `start://https://...`)
        if scheme == "menu" || scheme == "start" {
            let clean = GramgramStore.sanitizeBotWebAppURLString(url.absoluteString)
            decisionHandler(.cancel)
            if let sanitizedURL = URL(string: clean),
               let sc = sanitizedURL.scheme?.lowercased(),
               (sc == "https" || sc == "http") {
                webView.load(URLRequest(url: sanitizedURL))
            }
            return
        }

        if scheme == "tg" {
            onOpenTelegramLink?(url.absoluteString)
            decisionHandler(.cancel)
            return
        }

        if let host = url.host?.lowercased(),
           (host == "t.me" || host == "telegram.me" || host == "telegram.dog"),
           navigationAction.navigationType == .linkActivated {
            onOpenTelegramLink?(url.absoluteString)
            decisionHandler(.cancel)
            return
        }

        if ["http", "https", "about", "blob", "data"].contains(scheme) {
            decisionHandler(.allow)
        } else {
            // Only forward genuinely registered external schemes (`mailto:`, `tel:`, `ton:`), never unknown internal tokens
            if ["mailto", "tel", "ton"].contains(scheme) {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadErrorMessage = nil
        hasRenderedInitialDocument = true
        notifyViewportChanged()
        notifySafeAreaChanged()
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        loadErrorMessage = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil,
              let targetURL = navigationAction.request.url
        else {
            return nil
        }

        let scheme = targetURL.scheme?.lowercased() ?? ""
        if scheme == "menu" || scheme == "start" {
            let clean = GramgramStore.sanitizeBotWebAppURLString(targetURL.absoluteString)
            if let valid = URL(string: clean) {
                webView.load(URLRequest(url: valid))
            }
        } else if scheme == "tg" {
            onOpenTelegramLink?(targetURL.absoluteString)
        } else if scheme == "http" || scheme == "https" {
            webView.load(navigationAction.request)
        } else if ["mailto", "tel", "ton"].contains(scheme) {
            NSWorkspace.shared.open(targetURL)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.begin { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Mini App"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        completionHandler()
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Mini App"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        completionHandler(response == .alertFirstButtonReturn)
    }
}

// MARK: - NSViewRepresentable Wrapper

private struct BotMiniWebAppWebViewRepresentable: NSViewRepresentable {
    let session: ActiveWebAppSession
    let isDark: Bool
    let bridge: WebAppBridgeController
    let onCloseRequested: () -> Void
    let onSendWebAppData: (String, String) -> Void
    let onOpenTelegramLink: (String) -> Void
    let onSwitchInlineQuery: (String) -> Void
    let onInvokeCustomMethod: (String, String, String) -> Void
    let onRequestWriteAccess: () -> Void

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let contentController = WKUserContentController()
        let bootstrapScript = WKUserScript(
            source: WebAppBridgeController.proxyBootstrapScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        contentController.addUserScript(bootstrapScript)
        contentController.add(
            WeakScriptMessageRelay(target: bridge),
            name: WeakScriptMessageRelay.handlerName
        )
        configuration.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = bridge
        webView.uiDelegate = bridge
        webView.allowsBackForwardNavigationGestures = true
        webView.setValue(false, forKey: "drawsBackground")

        bridge.onCloseRequested = onCloseRequested
        bridge.onSendWebAppData = onSendWebAppData
        bridge.onOpenTelegramLink = onOpenTelegramLink
        bridge.onSwitchInlineQuery = onSwitchInlineQuery
        bridge.onInvokeCustomMethod = onInvokeCustomMethod
        bridge.onRequestWriteAccess = onRequestWriteAccess
        bridge.attach(to: webView)
        bridge.loadSessionIfNeeded(session)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        bridge.onCloseRequested = onCloseRequested
        bridge.onSendWebAppData = onSendWebAppData
        bridge.onOpenTelegramLink = onOpenTelegramLink
        bridge.onSwitchInlineQuery = onSwitchInlineQuery
        bridge.onInvokeCustomMethod = onInvokeCustomMethod
        bridge.onRequestWriteAccess = onRequestWriteAccess
        nsView.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        bridge.loadSessionIfNeeded(session)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: WebAppDismantleCoordinator) {
        coordinator.bridge?.teardown(webView: nsView)
        coordinator.bridge = nil
    }

    func makeCoordinator() -> WebAppDismantleCoordinator {
        WebAppDismantleCoordinator(bridge: bridge)
    }
}

@MainActor
private final class WebAppDismantleCoordinator {
    weak var bridge: WebAppBridgeController?

    init(bridge: WebAppBridgeController) {
        self.bridge = bridge
    }
}
