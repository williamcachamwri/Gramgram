import AppKit
import SwiftUI

/// Clean native macOS popover allowing custom `api_id` / `api_hash` (`my.telegram.org`)
/// and SOCKS5 / MTProto / HTTP proxy configuration prior to or during login.
public struct AuthConnectionPopoverView: View {
    public let connectionState: TDLibConnectionState
    public let currentCredentials: TelegramAPICredentials
    public let currentProxy: TelegramProxySettings
    public let onApply: (TelegramAPICredentials, TelegramProxySettings) -> Void
    public let onCancel: () -> Void

    private enum APIMode: String, CaseIterable, Identifiable {
        case desktopDefault = "Default"
        case custom = "Custom API"

        var id: String { rawValue }
    }

    private enum ProxyProtocolChoice: String, CaseIterable, Identifiable {
        case direct = "Direct"
        case socks5 = "SOCKS5"
        case mtproto = "MTProto"
        case http = "HTTP"

        var id: String { rawValue }
    }

    @State private var apiMode: APIMode
    @State private var customApiIDText: String
    @State private var customApiHashText: String

    @State private var proxyChoice: ProxyProtocolChoice
    @State private var proxyServer: String
    @State private var proxyPortText: String
    @State private var proxyUsername: String
    @State private var proxyPassword: String
    @State private var mtprotoSecret: String
    @State private var validationError: String?

    public init(
        connectionState: TDLibConnectionState,
        currentCredentials: TelegramAPICredentials,
        currentProxy: TelegramProxySettings,
        onApply: @escaping (TelegramAPICredentials, TelegramProxySettings) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.connectionState = connectionState
        self.currentCredentials = currentCredentials
        self.currentProxy = currentProxy
        self.onApply = onApply
        self.onCancel = onCancel

        self._apiMode = State(initialValue: currentCredentials.isCustom ? .custom : .desktopDefault)
        self._customApiIDText = State(
            initialValue: currentCredentials.isCustom ? String(currentCredentials.apiId) : ""
        )
        self._customApiHashText = State(
            initialValue: currentCredentials.isCustom ? currentCredentials.apiHash : ""
        )

        let initialChoice: ProxyProtocolChoice = if !currentProxy.isEnabled {
            .direct
        } else {
            switch currentProxy.kind {
            case .none: .direct
            case .socks5: .socks5
            case .mtproto: .mtproto
            case .http: .http
            }
        }
        self._proxyChoice = State(initialValue: initialChoice)
        self._proxyServer = State(initialValue: currentProxy.server)
        self._proxyPortText = State(initialValue: String(currentProxy.port))

        switch currentProxy.kind {
        case .socks5(let user, let pass), .http(let user, let pass, _):
            self._proxyUsername = State(initialValue: user)
            self._proxyPassword = State(initialValue: pass)
            self._mtprotoSecret = State(initialValue: "")
        case .mtproto(let secret):
            self._proxyUsername = State(initialValue: "")
            self._proxyPassword = State(initialValue: "")
            self._mtprotoSecret = State(initialValue: secret)
        case .none:
            self._proxyUsername = State(initialValue: "")
            self._proxyPassword = State(initialValue: "")
            self._mtprotoSecret = State(initialValue: "")
        }
    }


}
