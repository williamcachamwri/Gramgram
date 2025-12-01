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
            defaultApiId: raw.defaultApiId > 0 ? raw.defaultApiId : 17349,
            defaultApiHash: apiHash.isEmpty ? "344583e45741c457fe1862106095a5eb" : apiHash,
            guidString: guid,
            resolvedRepoPath: repoPath,
            tdjsonPath: tdPath
        )
    }
}

/// Persists custom Telegram `api_id`/`api_hash` and proxy settings across launches using Keychain + UserDefaults.
