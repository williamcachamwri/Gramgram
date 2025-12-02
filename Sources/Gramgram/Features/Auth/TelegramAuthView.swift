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


}
