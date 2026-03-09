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


}
