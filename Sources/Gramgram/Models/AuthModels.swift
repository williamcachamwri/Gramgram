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
public enum TDLibConnectionState: String, Codable, Hashable, Sendable {
    case waitingForNetwork
    case connectingToProxy
    case connecting
    case updating
    case ready

    /// Concise status label suitable for window subtitles or network indicators.
    public var title: String {
        switch self {
        case .waitingForNetwork: "Waiting for network…"
        case .connectingToProxy: "Connecting to proxy…"
        case .connecting: "Connecting…"
        case .updating: "Updating…"
        case .ready: "Connected"
        }
    }

    /// Indicates whether the client is fully synchronized and live.
    public var isOnlineAndSynced: Bool {
        self == .ready
    }
}

/// Telegram API credentials (`api_id` and `api_hash`) supplied to `setTdlibParameters`.
public struct TelegramAPICredentials: Codable, Equatable, Sendable {
    public var apiId: Int32
    public var apiHash: String
    public var isCustom: Bool

    /// Default open-source Telegram Desktop test/build credentials from `tdesktop/Telegram/SourceFiles/config.h`.
    public static let openSourceDesktopDefault = TelegramAPICredentials(
        apiId: 17349,
        apiHash: "344583e45741c457fe1862106095a5eb",
        isCustom: false
    )

    /// Creates a Telegram API credentials value.
    public init(apiId: Int32, apiHash: String, isCustom: Bool = true) {
        self.apiId = apiId
        self.apiHash = apiHash
        self.isCustom = isCustom
    }
}

/// Proxy protocol configuration supported by TDLib `addProxy`.
