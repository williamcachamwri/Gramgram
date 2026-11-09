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


}
