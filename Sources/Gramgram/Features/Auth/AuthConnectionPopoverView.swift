import AppKit
import SwiftUI

/// Clean native macOS popover allowing custom `api_id` / `api_hash` (`my.telegram.org`) and SOCKS5 / / to
/// MTProto HTTP proxy configuration prior or during login.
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

    public var body: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.md) {
            headerBar

            Divider()

            apiCredentialsSection

            Divider()

            proxySection

            if let validationError {
                AuthInlineErrorBanner(message: validationError)
            }

            footerButtons
        }
        .padding(GramgramSpacing.md)
        .frame(width: 340)
    }

    private var headerBar: some View {
        HStack(spacing: GramgramSpacing.xs) {
            Circle()
                .fill(connectionState.isOnlineAndSynced ? GramgramPalette.onlineIndicator : Color.orange)
                .frame(width: 8, height: 8)

            Text("Connection & API")
                .font(GramgramTypography.sectionTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            Spacer()

            Text(connectionState.title)
                .font(GramgramTypography.captionMeta)
                .foregroundStyle(GramgramPalette.secondaryLabel)
        }
    }

    private var apiCredentialsSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            HStack {
                Text("Telegram API")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                Button("my.telegram.org") {
                    if let url = URL(string: "https://my.telegram.org") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .font(GramgramTypography.captionMeta)
                .buttonStyle(.link)
            }

            Picker("API Source", selection: $apiMode) {
                ForEach(APIMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if apiMode == .custom {
                VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                    TextField("api_id (numeric)", text: $customApiIDText)
                        .textFieldStyle(.roundedBorder)
                        .font(GramgramTypography.codeBlock)
                        .onChange(of: customApiIDText) { validationError = nil }

                    TextField("api_hash (32-char hex)", text: $customApiHashText)
                        .textFieldStyle(.roundedBorder)
                        .font(GramgramTypography.codeBlock)
                        .onChange(of: customApiHashText) { validationError = nil }
                }
                .padding(.top, GramgramSpacing.xxs)
            } else {
                Text("Uses the built-in open-source Telegram Desktop API ID (17349).")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
        }
    }

    private var proxySection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            Text("Proxy")
                .font(GramgramTypography.rowTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            Picker("Proxy Mode", selection: $proxyChoice) {
                ForEach(ProxyProtocolChoice.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: proxyChoice) {
                validationError = nil
                if proxyChoice == .mtproto && proxyPortText == "1080" {
                    proxyPortText = "443"
                } else if proxyChoice == .socks5 && proxyPortText == "443" {
                    proxyPortText = "1080"
                }
            }

            if proxyChoice != .direct {
                VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                    HStack(spacing: GramgramSpacing.xs) {
                        TextField("Server hostname or IP", text: $proxyServer)
                            .textFieldStyle(.roundedBorder)
                            .font(GramgramTypography.bodyMessage)
                            .onChange(of: proxyServer) { validationError = nil }

                        TextField("Port", text: $proxyPortText)
                            .textFieldStyle(.roundedBorder)
                            .font(GramgramTypography.tabularMeta)
                            .frame(width: 72)
                            .onChange(of: proxyPortText) { validationError = nil }
                    }

                    switch proxyChoice {
                    case .socks5, .http:
                        HStack(spacing: GramgramSpacing.xs) {
                            TextField("Username (optional)", text: $proxyUsername)
                                .textFieldStyle(.roundedBorder)
                                .font(GramgramTypography.bodyMessage)

                            SecureField("Password", text: $proxyPassword)
                                .textFieldStyle(.roundedBorder)
                                .font(GramgramTypography.bodyMessage)
                        }

                    case .mtproto:
                        TextField("MTProto Secret (hex or base64)", text: $mtprotoSecret)
                            .textFieldStyle(.roundedBorder)
                            .font(GramgramTypography.codeBlock)
                            .onChange(of: mtprotoSecret) { validationError = nil }

                    case .direct:
                        EmptyView()
                    }
                }
                .padding(.top, GramgramSpacing.xxs)
            } else {
                Text("Connects directly to Telegram data centers without a proxy.")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
        }
    }

    private var footerButtons: some View {
        HStack(spacing: GramgramSpacing.xs) {
            Spacer()

            Button("Cancel", action: onCancel)
                .keyboardShortcut(.cancelAction)

            Button("Save & Reconnect") {
                submitConfiguration()
            }
            .buttonStyle(.borderedProminent)
            .tint(GramgramPalette.accent)
            .keyboardShortcut(.defaultAction)
        }
    }

    private func submitConfiguration() {
        let resolvedCredentials: TelegramAPICredentials
        switch apiMode {
        case .desktopDefault:
            resolvedCredentials = .openSourceDesktopDefault
        case .custom:
            let trimmedID = customApiIDText.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedHash = customApiHashText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsedID = Int32(trimmedID), parsedID > 0 else {
                validationError = "Enter a valid numeric api_id from my.telegram.org."
                return
            }
            guard trimmedHash.count >= 16 else {
                validationError = "Enter your full api_hash string from my.telegram.org."
                return
            }
            resolvedCredentials = TelegramAPICredentials(apiId: parsedID, apiHash: trimmedHash, isCustom: true)
        }

        let resolvedProxy: TelegramProxySettings
        if proxyChoice == .direct {
            resolvedProxy = .disabled
        } else {
            let host = proxyServer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty else {
                validationError = "Enter the proxy server hostname or IP address."
                return
            }
            guard let port = Int(proxyPortText.trimmingCharacters(in: .whitespacesAndNewlines)),
                  (1...65535).contains(port) else {
                validationError = "Enter a valid TCP port between 1 and 65535."
                return
            }

            let kind: TelegramProxyKind
            switch proxyChoice {
            case .socks5:
                kind = .socks5(
                    username: proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines),
                    password: proxyPassword
                )
            case .http:
                kind = .http(
                    username: proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines),
                    password: proxyPassword,
                    httpOnly: false
                )
            case .mtproto:
                let secret = mtprotoSecret.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !secret.isEmpty else {
                    validationError = "Enter the MTProto proxy secret."
                    return
                }
                kind = .mtproto(secret: secret)
            case .direct:
                kind = .none
            }

            resolvedProxy = TelegramProxySettings(
                isEnabled: true,
                server: host,
                port: port,
                kind: kind
            )
        }

        onApply(resolvedCredentials, resolvedProxy)
    }
}
