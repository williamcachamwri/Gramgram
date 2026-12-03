import CTDesktopBridge
import Foundation
import Security

/// Read-only `tdesktop` C++ repository inspector and Keychain/UserDefaults credential persistence.
public struct TDesktopDiagnosticsClient: Sendable {
    public init() {}

    /// Inspects the untouched `/Users/william/Downloads/Gramgram/tdesktop` checkout via `CTDesktopBridge`.
    public func inspectBackend(workspaceHint: String? = nil) -> TDesktopIntegrityReport {
        let raw: GGBackendSnapshot = if let workspaceHint {
            workspaceHint.withCString { ptr in
                gg_inspect_tdesktop_backend(ptr)
            }
        } else {
            gg_inspect_tdesktop_backend(nil)
        }

        let apiHash = withUnsafePointer(to: raw.defaultApiHash) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: raw.defaultApiHash)) {
                String(cString: $0)
            }
        }
        let guid = withUnsafePointer(to: raw.guidString) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: raw.guidString)) {
                String(cString: $0)
            }
        }
        let repoPath = withUnsafePointer(to: raw.resolvedRepoPath) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: raw.resolvedRepoPath)) {
                String(cString: $0)
            }
        }
        let tdPath = withUnsafePointer(to: raw.tdjsonPath) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: raw.tdjsonPath)) {
                String(cString: $0)
            }
        }

        let bundleApiId: Int32 = {
            if let str = Bundle.main.object(forInfoDictionaryKey: "GramgramTelegramAPIID") as? String,
               let parsed = Int32(str.trimmingCharacters(in: .whitespacesAndNewlines)),
               parsed > 0 {
                return parsed
            }
            if let num = Bundle.main.object(forInfoDictionaryKey: "GramgramTelegramAPIID") as? NSNumber,
               num.int32Value > 0 {
                return num.int32Value
            }
            return 0
        }()
        let bundleApiHash = (Bundle.main.object(forInfoDictionaryKey: "GramgramTelegramAPIHash") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedApiId: Int32 = (bundleApiId > 0 && !bundleApiHash.isEmpty)
            ? bundleApiId
            : (raw.defaultApiId > 0 ? raw.defaultApiId : 17349)
        let resolvedApiHash: String = (bundleApiId > 0 && !bundleApiHash.isEmpty)
            ? bundleApiHash
            : (apiHash.isEmpty ? "344583e45741c457fe1862106095a5eb" : apiHash)

        return TDesktopIntegrityReport(
            repositoryPresent: raw.repositoryPresent,
            mtprotoPresent: raw.mtprotoPresent,
            dataLayerPresent: raw.dataLayerPresent,
            storageLayerPresent: raw.storageLayerPresent,
            macPlatformPresent: raw.macPlatformPresent,
            localTDataDetected: raw.localTDataDetected,
            tdjsonLibraryAvailable: raw.tdjsonLibraryAvailable,
            backendHeaderCount: Int(raw.backendHeaderCount),
            backendSourceCount: Int(raw.backendSourceCount),
            localEncryptIterCount: Int(raw.localEncryptIterCount),
            localEncryptSaltSize: Int(raw.localEncryptSaltSize),
            autoSearchTimeoutMs: Int(raw.autoSearchTimeoutMs),
            maxSelectedItems: Int(raw.maxSelectedItems),
            defaultApiId: resolvedApiId,
            defaultApiHash: resolvedApiHash,
            guidString: guid,
            resolvedRepoPath: repoPath,
            tdjsonPath: tdPath
        )
    }
}

/// Persists custom Telegram `api_id`/`api_hash` and proxy settings across launches using Keychain + UserDefaults.
public enum TDLibConfigurationStore {
    private static let serviceName = "app.gramgram.macos.tdlib"
    private static let apiHashAccount = "custom_api_hash"
    private static let apiIdDefaultsKey = "gramgram.tdlib.customApiId"
    private static let isCustomApiDefaultsKey = "gramgram.tdlib.isCustomApi"
    private static let proxyDefaultsKey = "gramgram.tdlib.proxySettings"

    public static func loadCredentials() -> TelegramAPICredentials {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: isCustomApiDefaultsKey) else {
            return .openSourceDesktopDefault
        }
        let apiId = Int32(defaults.integer(forKey: apiIdDefaultsKey))
        let storedHash = readKeychainSecret(account: apiHashAccount)
            ?? defaults.string(forKey: "gramgram.tdlib.customApiHashFallback")
            ?? ""
        guard apiId > 0, storedHash.isEmpty == false else {
            return .openSourceDesktopDefault
        }
        return TelegramAPICredentials(apiId: apiId, apiHash: storedHash, isCustom: true)
    }

    public static func saveCredentials(_ credentials: TelegramAPICredentials) {
        let defaults = UserDefaults.standard
        if credentials.isCustom, credentials.apiId > 0, credentials.apiHash.isEmpty == false {
            defaults.set(true, forKey: isCustomApiDefaultsKey)
            defaults.set(Int(credentials.apiId), forKey: apiIdDefaultsKey)
            if writeKeychainSecret(credentials.apiHash, account: apiHashAccount) == false {
                defaults.set(credentials.apiHash, forKey: "gramgram.tdlib.customApiHashFallback")
            }
        } else {
            defaults.set(false, forKey: isCustomApiDefaultsKey)
            defaults.removeObject(forKey: apiIdDefaultsKey)
            defaults.removeObject(forKey: "gramgram.tdlib.customApiHashFallback")
            deleteKeychainSecret(account: apiHashAccount)
        }
    }

    public static func loadProxySettings() -> TelegramProxySettings {
        guard let data = UserDefaults.standard.data(forKey: proxyDefaultsKey),
              let decoded = try? JSONDecoder().decode(TelegramProxySettings.self, from: data)
        else {
            return .disabled
        }
        return decoded
    }

    public static func saveProxySettings(_ settings: TelegramProxySettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: proxyDefaultsKey)
        }
    }

    private static func writeKeychainSecret(_ secret: String, account: String) -> Bool {
        let data = Data(secret.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        return status == errSecSuccess
    }

    private static func readKeychainSecret(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func deleteKeychainSecret(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
