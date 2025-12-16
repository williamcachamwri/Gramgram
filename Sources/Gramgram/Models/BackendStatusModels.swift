import Foundation

/// Read-only verification snapshot of the untouched `telegramdesktop/tdesktop` macOS sparse checkout and linked TDLib engine.
public struct TDesktopIntegrityReport: Equatable, Sendable {
    public var repositoryPresent: Bool
    public var mtprotoPresent: Bool
    public var dataLayerPresent: Bool
    public var storageLayerPresent: Bool
    public var macPlatformPresent: Bool
    public var localTDataDetected: Bool
    public var tdjsonLibraryAvailable: Bool
    public var backendHeaderCount: Int
    public var backendSourceCount: Int
    public var localEncryptIterCount: Int
    public var localEncryptSaltSize: Int
    public var autoSearchTimeoutMs: Int
    public var maxSelectedItems: Int
    public var defaultApiId: Int32
    public var defaultApiHash: String
    public var guidString: String
    public var resolvedRepoPath: String
    public var tdjsonPath: String

    /// Indicates whether all core macOS and MTProto backend directories are intact.
    public var isBackendIntact: Bool {
        repositoryPresent && mtprotoPresent && dataLayerPresent && storageLayerPresent && macPlatformPresent
    }

    /// Total number of untouched C/C++/Objective-C++ backend files verified on disk.
    public var totalVerifiedFiles: Int {
        backendHeaderCount + backendSourceCount
    }

    /// Creates an integrity snapshot.
    public init(
        repositoryPresent: Bool,
        mtprotoPresent: Bool,
        dataLayerPresent: Bool,
        storageLayerPresent: Bool,
        macPlatformPresent: Bool,
        localTDataDetected: Bool,
        tdjsonLibraryAvailable: Bool,

}
