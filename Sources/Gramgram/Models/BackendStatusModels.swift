import Foundation

/// Read-only verification snapshot of the untouched `telegramdesktop/tdesktop` macOS sparse checkout and
/// linked TDLib engine.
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
        backendHeaderCount: Int,
        backendSourceCount: Int,
        localEncryptIterCount: Int,
        localEncryptSaltSize: Int,
        autoSearchTimeoutMs: Int,
        maxSelectedItems: Int,
        defaultApiId: Int32 = 17349,
        defaultApiHash: String = "344583e45741c457fe1862106095a5eb",
        guidString: String,
        resolvedRepoPath: String,
        tdjsonPath: String
    ) {
        self.repositoryPresent = repositoryPresent
        self.mtprotoPresent = mtprotoPresent
        self.dataLayerPresent = dataLayerPresent
        self.storageLayerPresent = storageLayerPresent
        self.macPlatformPresent = macPlatformPresent
        self.localTDataDetected = localTDataDetected
        self.tdjsonLibraryAvailable = tdjsonLibraryAvailable
        self.backendHeaderCount = backendHeaderCount
        self.backendSourceCount = backendSourceCount
        self.localEncryptIterCount = localEncryptIterCount
        self.localEncryptSaltSize = localEncryptSaltSize
        self.autoSearchTimeoutMs = autoSearchTimeoutMs
        self.maxSelectedItems = maxSelectedItems
        self.defaultApiId = defaultApiId
        self.defaultApiHash = defaultApiHash
        self.guidString = guidString
        self.resolvedRepoPath = resolvedRepoPath
        self.tdjsonPath = tdjsonPath
    }
}

/// Errors surfaced by TDLib engine requests (`@type == "error"`).
public struct TDLibError: Error, LocalizedError, Equatable, Sendable {
    public var code: Int
    public var message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }

    public var errorDescription: String? {
        message
    }
}
