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
public enum TelegramProxyKind: Hashable, Codable, Sendable {
    case none
    case socks5(username: String, password: String)
    case mtproto(secret: String)
    case http(username: String, password: String, httpOnly: Bool)
}

/// User-configurable SOCKS5, MTProto, or HTTP proxy settings persisted locally.
public struct TelegramProxySettings: Hashable, Codable, Sendable {
    public var isEnabled: Bool
    public var server: String
    public var port: Int
    public var kind: TelegramProxyKind

    public static let disabled = TelegramProxySettings(
        isEnabled: false,
        server: "",
        port: 1080,
        kind: .none
    )

    /// Creates proxy configuration settings.
    public init(isEnabled: Bool, server: String, port: Int, kind: TelegramProxyKind) {
        self.isEnabled = isEnabled
        self.server = server
        self.port = port
        self.kind = kind
    }
}

/// Standard telephony country calling code entry returned by TDLib `getCountries` or ISO fallback table.
public struct CountryCallingCode: Identifiable, Hashable, Codable, Sendable {
    public var countryCode: String
    public var name: String
    public var callingCode: String

    public var id: String { "\(countryCode)-\(callingCode)" }

    /// Unicode regional indicator flag for the ISO 3166-1 alpha-2 country code.
    public var flagEmoji: String {
        let base: UInt32 = 127397
        var scalars = String.UnicodeScalarView()
        for scalar in countryCode.uppercased().unicodeScalars {
            if let flagScalar = UnicodeScalar(base + scalar.value) {
                scalars.append(flagScalar)
            }
        }
        return scalars.isEmpty ? "🌐" : String(scalars)
    }

    /// Creates a country calling code entry.
    public init(countryCode: String, name: String, callingCode: String) {
        self.countryCode = countryCode
        self.name = name
        self.callingCode = callingCode
    }

    /// Standard ITU-T E.164 calling codes used before TDLib `getCountries` finishes loading.
    public static let defaultCatalog: [CountryCallingCode] = [
        CountryCallingCode(countryCode: "US", name: "United States", callingCode: "1"),
        CountryCallingCode(countryCode: "CA", name: "Canada", callingCode: "1"),
        CountryCallingCode(countryCode: "GB", name: "United Kingdom", callingCode: "44"),
        CountryCallingCode(countryCode: "DE", name: "Germany", callingCode: "49"),
        CountryCallingCode(countryCode: "FR", name: "France", callingCode: "33"),
        CountryCallingCode(countryCode: "NL", name: "Netherlands", callingCode: "31"),
        CountryCallingCode(countryCode: "CH", name: "Switzerland", callingCode: "41"),
        CountryCallingCode(countryCode: "SE", name: "Sweden", callingCode: "46"),
        CountryCallingCode(countryCode: "ES", name: "Spain", callingCode: "34"),
        CountryCallingCode(countryCode: "IT", name: "Italy", callingCode: "39"),
        CountryCallingCode(countryCode: "UA", name: "Ukraine", callingCode: "380"),
        CountryCallingCode(countryCode: "PL", name: "Poland", callingCode: "48"),
        CountryCallingCode(countryCode: "AE", name: "United Arab Emirates", callingCode: "971"),
        CountryCallingCode(countryCode: "IL", name: "Israel", callingCode: "972"),
        CountryCallingCode(countryCode: "IN", name: "India", callingCode: "91"),
        CountryCallingCode(countryCode: "SG", name: "Singapore", callingCode: "65"),
        CountryCallingCode(countryCode: "JP", name: "Japan", callingCode: "81"),
        CountryCallingCode(countryCode: "KR", name: "South Korea", callingCode: "82"),
        CountryCallingCode(countryCode: "AU", name: "Australia", callingCode: "61"),
        CountryCallingCode(countryCode: "BR", name: "Brazil", callingCode: "55"),
        CountryCallingCode(countryCode: "MX", name: "Mexico", callingCode: "52")
    ]
}
