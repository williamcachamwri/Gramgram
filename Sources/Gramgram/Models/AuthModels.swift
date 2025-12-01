import Foundation

/// Authentication lifecycle state driven strictly by TDLib `updateAuthorizationState`.
public enum AuthState: Equatable, Sendable {
    case connecting
    case waitTdlibParameters
    case waitPhoneNumber(qrCodeLink: String?)
    case waitOtherDeviceConfirmation(link: String)
    case waitCode(codeInfo: String)
    case waitRegistration
    case waitPassword(hint: String)
    case ready
    case loggingOut
    case closed

    /// Indicates whether TDLib has completed authorization and entered the ready workspace state.
    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    /// Indicates whether the user needs to complete an interactive login step.
    /// Note: `.connecting` and `.waitTdlibParameters` are transient startup states, NOT interactive login prompts.
    public var requiresInteractiveLogin: Bool {
        switch self {
        case .waitPhoneNumber, .waitOtherDeviceConfirmation, .waitCode, .waitRegistration, .waitPassword:
            true
        case .connecting, .waitTdlibParameters, .ready, .loggingOut, .closed:
            false
        }
    }

    /// Alias used by root scene switching to distinguish an unauthenticated login challenge from startup `.connecting` / `.waitTdlibParameters`.
    public var isExplicitlyAwaitingLogin: Bool {
        requiresInteractiveLogin
    }

    /// Active `tg://login?token=...` QR login URL when QR authentication is active.
    public var activeQrCodeLink: String? {
        switch self {
        case .waitOtherDeviceConfirmation(let link):
            link
        case .waitPhoneNumber(let qrCodeLink):
            qrCodeLink
        default:
            nil
        }
    }
}

/// Real-time TDLib network transport state reported by `updateConnectionState`.
