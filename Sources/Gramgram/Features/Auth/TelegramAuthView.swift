import AppKit
import SwiftUI

/// Calm, Apple-first-party-grade macOS Tahoe login surface for Telegram authentication.
///
/// Driven 100% by `GramgramStore` and TDLib `updateAuthorizationState`:
/// - Mode 1: High-DPI CoreImage QR code login (`requestQrCodeLogin` / `.waitOtherDeviceConfirmation`)
/// - Mode 2: Country + Phone Number login (`submitPhoneNumber`)
/// - Step 3: Verification Code (`submitVerificationCode` + `resendVerificationCode`)
/// - Step 4: Two-Step Verification Cloud Password (`submitTwoFactorPassword`)
/// - Step 5: Account Registration (`submitRegistration`)
/// - Advanced Connection Popover: Custom `api_id`/`api_hash` (`my.telegram.org`) and `SOCKS5`/`MTProto`/`HTTP` proxy
public struct TelegramAuthView: View {
    private enum BackingSource {
        case store(GramgramStore)
        case explicit(ExplicitCallbacks)
    }

    private struct ExplicitCallbacks {
        let authState: AuthState
        let connectionState: TDLibConnectionState
        let countries: [CountryCallingCode]
        let apiCredentials: TelegramAPICredentials
        let proxySettings: TelegramProxySettings
        let canResendAuthCode: Bool
        let nextAuthCodeTypeSummary: String?
        let isBusy: Bool
        let errorMessage: String?
        let prefersQrLogin: Bool
        let onRequestQRCode: () -> Void
        let onSwitchToPhone: () -> Void
        let onSubmitPhone: (String) -> Void
        let onSubmitCode: (String) -> Void
        let onResendCode: () -> Void
        let onSubmitPassword: (String) -> Void
        let onSubmitRegistration: (String, String) -> Void
        let onResetToStart: () -> Void
        let onClearError: () -> Void
        let onApplyConnectionSettings: (TelegramAPICredentials, TelegramProxySettings) -> Void
    }

    private let source: BackingSource

    @State private var localPrefersPhoneMode = false
    @State private var lastSubmittedPhone = ""
    @State private var isConnectionPopoverPresented = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Primary initializer binding directly to the live `@MainActor` `GramgramStore`.
    public init(store: GramgramStore) {
        self.source = .store(store)
    }

    /// Explicit decoupled initializer for isolated previews or tests.
    public init(
        authState: AuthState,
        connectionState: TDLibConnectionState,
        countries: [CountryCallingCode] = CountryCallingCode.defaultCatalog,
        apiCredentials: TelegramAPICredentials = .openSourceDesktopDefault,
        proxySettings: TelegramProxySettings = .disabled,
        canResendAuthCode: Bool = true,
        nextAuthCodeTypeSummary: String? = nil,
        isBusy: Bool = false,
        errorMessage: String? = nil,
        onRequestQRCode: @escaping () -> Void,
        onSubmitPhone: @escaping (String) -> Void,
        onSubmitCode: @escaping (String) -> Void,
        onResendCode: @escaping () -> Void,
        onSubmitPassword: @escaping (String) -> Void,
        onSubmitRegistration: @escaping (String, String) -> Void,
        onResetToStart: @escaping () -> Void,
        onApplyConnectionSettings: @escaping (TelegramAPICredentials, TelegramProxySettings) -> Void
    ) {
        self.source = .explicit(
            ExplicitCallbacks(
                authState: authState,
                connectionState: connectionState,
                countries: countries,
                apiCredentials: apiCredentials,
                proxySettings: proxySettings,
                canResendAuthCode: canResendAuthCode,
                nextAuthCodeTypeSummary: nextAuthCodeTypeSummary,
                isBusy: isBusy,
                errorMessage: errorMessage,
                prefersQrLogin: true,
                onRequestQRCode: onRequestQRCode,
                onSwitchToPhone: {},
                onSubmitPhone: onSubmitPhone,
                onSubmitCode: onSubmitCode,
                onResendCode: onResendCode,
                onSubmitPassword: onSubmitPassword,
                onSubmitRegistration: onSubmitRegistration,
                onResetToStart: onResetToStart,
                onClearError: {},
                onApplyConnectionSettings: onApplyConnectionSettings
            )
        )
    }

    // MARK: - Resolved State Readers

    private var authState: AuthState {
        switch source {
        case .store(let store): store.authState
        case .explicit(let cfg): cfg.authState
        }
    }

    private var connectionState: TDLibConnectionState {
        switch source {
        case .store(let store): store.connectionState
        case .explicit(let cfg): cfg.connectionState
        }
    }

    private var countries: [CountryCallingCode] {
        switch source {
        case .store(let store): store.countries
        case .explicit(let cfg): cfg.countries
        }
    }

    private var apiCredentials: TelegramAPICredentials {
        switch source {
        case .store(let store): store.apiCredentials
        case .explicit(let cfg): cfg.apiCredentials
        }
    }

    private var proxySettings: TelegramProxySettings {
        switch source {
        case .store(let store): store.proxySettings
        case .explicit(let cfg): cfg.proxySettings
        }
    }

    private var isBusy: Bool {
        switch source {
        case .store(let store): store.isAuthBusy
        case .explicit(let cfg): cfg.isBusy
        }
    }

    private var errorMessage: String? {
        switch source {
        case .store(let store): store.authErrorMessage
        case .explicit(let cfg): cfg.errorMessage
        }
    }

    private var canResendAuthCode: Bool {
        switch source {
        case .store(let store): store.canResendAuthCode
        case .explicit(let cfg): cfg.canResendAuthCode
        }
    }

    private var nextAuthCodeTypeSummary: String? {
        switch source {
        case .store(let store): store.nextAuthCodeTypeSummary
        case .explicit(let cfg): cfg.nextAuthCodeTypeSummary
        }
    }

    private var isShowingPhoneMode: Bool {
        switch source {
        case .store(let store):
            localPrefersPhoneMode || !store.prefersQrLoginOnWaitPhone
        case .explicit:
            localPrefersPhoneMode
        }
    }

    private var isCaptureAuthPreview: Bool {
        ProcessInfo.processInfo.environment["GRAMGRAM_CAPTURE_AUTH"] == "1"
    }

    // MARK: - Body

    public var body: some View {
        let highContrast = contrast == .increased

        ZStack(alignment: .topTrailing) {
            GramgramPalette.conversationCanvas(colorScheme: colorScheme, highContrast: highContrast)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: GramgramSpacing.xl) {
                    Spacer(minLength: GramgramSpacing.lg)

                    activeStepContent
                        .frame(maxWidth: 384)
                        .animation(
                            GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion),
                            value: stepTransitionIdentity
                        )

                    Spacer(minLength: GramgramSpacing.lg)
                }
                .padding(.horizontal, GramgramSpacing.xl)
                .padding(.vertical, GramgramSpacing.xl)
                .frame(maxWidth: .infinity, minHeight: 540)
            }

            connectionToolbarButton
                .padding(.top, GramgramSpacing.md)
                .padding(.trailing, GramgramSpacing.lg)
        }
        .frame(minWidth: 520, minHeight: 560)
        .onAppear {
            requestQRCodeStrictlyIfAwaitingPhone()
        }
        .onChange(of: authState) { _, _ in
            requestQRCodeStrictlyIfAwaitingPhone()
        }
    }

    // MARK: - Step Routing

    private var stepTransitionIdentity: String {
        if isCaptureAuthPreview {
            return "capture-qr"
        }
        switch authState {
        case .connecting, .waitTdlibParameters:
            return "connecting"
        case .waitPhoneNumber, .waitOtherDeviceConfirmation:
            return isShowingPhoneMode ? "phone" : "qr"
        case .waitCode:
            return "code"
        case .waitPassword:
            return "password"
        case .waitRegistration:
            return "registration"
        case .loggingOut:
            return "loggingOut"
        case .closed:
            return "closed"
        case .ready:
            return "ready"
        }
    }

    @ViewBuilder
    private var activeStepContent: some View {
        if isCaptureAuthPreview {
            TelegramQRCodeLoginView(
                qrLink: authState.activeQrCodeLink ?? "tg://login?token=GramgramMacOSTahoe26Auth",
                isRefreshing: false,
                errorMessage: nil,
                onSwitchToPhone: {},
                onRetryQR: {}
            )
        } else {
            switch authState {
            case .connecting, .waitTdlibParameters:
                // Never show QR login or call requestQrCodeLogin while TDLib is still booting/reading td.binlog
                connectingStageView(
                    title: "Connecting to Telegram…",
                    subtitle: connectionState.title
                )

            case .waitPhoneNumber(let qrCodeLink):
            if isShowingPhoneMode {
                TelegramPhoneLoginStepView(
                    countries: countries,
                    isSubmitting: isBusy,
                    errorMessage: errorMessage,
                    onSubmitPhone: triggerSubmitPhone,
                    onSwitchToQR: triggerSwitchToQR
                )
            } else {
                TelegramQRCodeLoginView(
                    qrLink: qrCodeLink,
                    isRefreshing: isBusy || qrCodeLink == nil,
                    errorMessage: errorMessage,
                    onSwitchToPhone: triggerSwitchToPhone,
                    onRetryQR: triggerRequestQRCode
                )
            }

        case .waitOtherDeviceConfirmation(let link):
            if isShowingPhoneMode {
                TelegramPhoneLoginStepView(
                    countries: countries,
                    isSubmitting: isBusy,
                    errorMessage: errorMessage,
                    onSubmitPhone: triggerSubmitPhone,
                    onSwitchToQR: triggerSwitchToQR
                )
            } else {
                TelegramQRCodeLoginView(
                    qrLink: link,
                    isRefreshing: isBusy,
                    errorMessage: errorMessage,
                    onSwitchToPhone: triggerSwitchToPhone,
                    onRetryQR: triggerRequestQRCode
                )
            }

        case .waitCode(let codeInfo):
            TelegramVerificationCodeStepView(
                phoneNumberDisplay: lastSubmittedPhone,
                deliveryDescription: codeInfo,
                canResendCode: canResendAuthCode,
                nextCodeTypeSummary: nextAuthCodeTypeSummary,
                isSubmitting: isBusy,
                errorMessage: errorMessage,
                onClearError: triggerClearError,
                onSubmitCode: triggerSubmitCode,
                onResendCode: triggerResendCode,
                onBackToPhone: triggerSwitchToPhone
            )

        case .waitPassword(let hint):
            TelegramCloudPasswordStepView(
                passwordHint: hint,
                isSubmitting: isBusy,
                errorMessage: errorMessage,
                onSubmitPassword: triggerSubmitPassword,
                onBackToStart: triggerResetToStart
            )

        case .waitRegistration:
            TelegramRegistrationStepView(
                isSubmitting: isBusy,
                errorMessage: errorMessage,
                onSubmitRegistration: triggerSubmitRegistration,
                onCancelRegistration: triggerResetToStart
            )

        case .loggingOut:
            connectingStageView(
                title: "Signing Out…",
                subtitle: "Closing active Telegram session cleanly."
            )

        case .closed:
            VStack(spacing: GramgramSpacing.md) {
                ProgressView()
                    .controlSize(.regular)

                Text("Session Closed")
                    .font(GramgramTypography.sectionTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Button("Reconnect") {
                    triggerResetToStart()
                }
                .buttonStyle(.borderedProminent)
                .tint(GramgramPalette.accent)
            }

            case .ready:
                connectingStageView(
                    title: "Signed In",
                    subtitle: "Opening workspace…"
                )
            }
        }
    }

    private func connectingStageView(title: String, subtitle: String) -> some View {
        VStack(spacing: GramgramSpacing.md) {
            ProgressView()
                .controlSize(.regular)

            VStack(spacing: GramgramSpacing.xxs) {
                Text(title)
                    .font(GramgramTypography.sectionTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text(subtitle)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            if let errorMessage, !errorMessage.isEmpty {
                AuthInlineErrorBanner(message: errorMessage)
            }
        }
        .padding(GramgramSpacing.xl)
    }

    // MARK: - Floating Functional-Layer Connection & Proxy Control

    private var connectionToolbarButton: some View {
        Button {
            isConnectionPopoverPresented.toggle()
        } label: {
            HStack(spacing: GramgramSpacing.xs) {
                Circle()
                    .fill(connectionDotColor)
                    .frame(width: 7, height: 7)

                Text(proxySettings.isEnabled ? "Proxy · \(connectionState.title)" : connectionState.title)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .rotationEffect(.degrees(isConnectionPopoverPresented && !reduceMotion ? 45 : 0))
                    .animation(GramgramMotion.resolved(GramgramMotion.symbolPop, reduceMotion: reduceMotion), value: isConnectionPopoverPresented)
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, 6)
        }
        .buttonStyle(TactilePressButtonStyle())
        .functionalGlass(in: Capsule(), interactive: true)
        .help("Configure Telegram API credentials or SOCKS5 / MTProto proxy")
        .accessibilityLabel("Connection and Proxy Settings, status: \(connectionState.title)")
        .popover(isPresented: $isConnectionPopoverPresented, arrowEdge: .bottom) {
            AuthConnectionPopoverView(
                connectionState: connectionState,
                currentCredentials: apiCredentials,
                currentProxy: proxySettings,
                onApply: { updatedCredentials, updatedProxy in
                    isConnectionPopoverPresented = false
                    triggerApplyConnectionSettings(updatedCredentials, updatedProxy)
                },
                onCancel: {
                    isConnectionPopoverPresented = false
                }
            )
        }
    }

    private var connectionDotColor: Color {
        switch connectionState {
        case .ready:
            GramgramPalette.onlineIndicator
        case .connecting, .updating, .connectingToProxy:
            Color.orange
        case .waitingForNetwork:
            GramgramPalette.destructive
        }
    }

    // MARK: - Action Dispatchers (Strictly Guarded Against Disrupting Existing Sessions)

    /// Requests QR authentication ONLY when TDLib has explicitly entered `.waitPhoneNumber(qrCodeLink: nil)`.
    /// Never fires during `.connecting`, `.waitTdlibParameters`, `.ready`, `.loggingOut`, or `.closed`.
    private func requestQRCodeStrictlyIfAwaitingPhone() {
        guard !isCaptureAuthPreview, !isShowingPhoneMode else { return }
        guard case .waitPhoneNumber(let qrLink) = authState, qrLink == nil, !isBusy else { return }
        triggerRequestQRCode()
    }

    private func triggerRequestQRCode() {
        guard !isCaptureAuthPreview else { return }
        switch source {
        case .store(let store):
            guard case .waitPhoneNumber = store.authState else { return }
            Task { await store.requestQrCodeLogin() }
        case .explicit(let cfg):
            guard case .waitPhoneNumber = cfg.authState else { return }
            cfg.onRequestQRCode()
        }
    }

    private func triggerSwitchToQR() {
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            localPrefersPhoneMode = false
        }
        guard !isCaptureAuthPreview else { return }
        switch source {
        case .store(let store):
            store.prefersQrLoginOnWaitPhone = true
            if case .waitPhoneNumber(let qrLink) = store.authState, qrLink == nil {
                Task { await store.requestQrCodeLogin() }
            }
        case .explicit(let cfg):
            if case .waitPhoneNumber(let qrLink) = cfg.authState, qrLink == nil {
                cfg.onRequestQRCode()
            }
        }
    }

    private func triggerSwitchToPhone() {
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            localPrefersPhoneMode = true
        }
        switch source {
        case .store(let store):
            Task { await store.switchToPhoneLogin() }
        case .explicit(let cfg):
            cfg.onSwitchToPhone()
        }
    }

    private func triggerSubmitPhone(_ phone: String) {
        lastSubmittedPhone = phone
        switch source {
        case .store(let store):
            Task { await store.submitPhoneNumber(phone) }
        case .explicit(let cfg):
            cfg.onSubmitPhone(phone)
        }
    }

    private func triggerSubmitCode(_ code: String) {
        switch source {
        case .store(let store):
            Task { await store.submitVerificationCode(code) }
        case .explicit(let cfg):
            cfg.onSubmitCode(code)
        }
    }

    private func triggerResendCode() {
        switch source {
        case .store(let store):
            Task { await store.resendVerificationCode() }
        case .explicit(let cfg):
            cfg.onResendCode()
        }
    }

    private func triggerSubmitPassword(_ password: String) {
        switch source {
        case .store(let store):
            Task { await store.submitTwoFactorPassword(password) }
        case .explicit(let cfg):
            cfg.onSubmitPassword(password)
        }
    }

    private func triggerSubmitRegistration(_ firstName: String, _ lastName: String) {
        switch source {
        case .store(let store):
            Task { await store.submitRegistration(firstName: firstName, lastName: lastName) }
        case .explicit(let cfg):
            cfg.onSubmitRegistration(firstName, lastName)
        }
    }

    private func triggerResetToStart() {
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            localPrefersPhoneMode = false
        }
        guard !isCaptureAuthPreview else { return }
        switch source {
        case .store(let store):
            store.prefersQrLoginOnWaitPhone = true
            store.clearAuthError()
            store.startEngineIfNeeded()
            if case .waitPhoneNumber(let qrLink) = store.authState, qrLink == nil {
                Task { await store.requestQrCodeLogin() }
            }
        case .explicit(let cfg):
            cfg.onResetToStart()
        }
    }

    private func triggerClearError() {
        switch source {
        case .store(let store):
            store.clearAuthError()
        case .explicit(let cfg):
            cfg.onClearError()
        }
    }

    private func triggerApplyConnectionSettings(
        _ updatedCredentials: TelegramAPICredentials,
        _ updatedProxy: TelegramProxySettings
    ) {
        let previousCredentials = apiCredentials
        switch source {
        case .store(let store):
            Task {
                await store.applyProxySettings(updatedProxy)
                if updatedCredentials != previousCredentials {
                    await store.updateAPICredentials(
                        apiId: updatedCredentials.apiId,
                        apiHash: updatedCredentials.apiHash,
                        useDefault: !updatedCredentials.isCustom
                    )
                }
            }
        case .explicit(let cfg):
            cfg.onApplyConnectionSettings(updatedCredentials, updatedProxy)
        }
    }
}
