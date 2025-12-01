import Foundation
import Observation

/// Per-file `@Observable` transfer slot isolating file download/upload progress to only the views rendering `fileId`.
/// Prevents global dictionary invalidation storms across unrelated chat and sidebar rows during heavy TDLib sync.
@MainActor
@Observable
public final class FileTransferSlot: Identifiable {
    public let fileId: Int32
    public internal(set) var localURL: URL?
    public internal(set) var state: TDFileTransferState

    public nonisolated var id: Int32 { fileId }

    public init(fileId: Int32, state: TDFileTransferState? = nil) {
        self.fileId = fileId
        let initial = state ?? TDFileTransferState(fileId: fileId)
        self.state = initial
        self.localURL = initial.localURL
    }

    internal func apply(_ next: TDFileTransferState) {
        let nextURL = next.localURL
        if localURL != nextURL {
            localURL = nextURL
        }
        let statusChanged = state.isDownloadingCompleted != next.isDownloadingCompleted
            || state.isDownloadingActive != next.isDownloadingActive
            || state.isUploadingCompleted != next.isUploadingCompleted
            || state.isUploadingActive != next.isUploadingActive
            || state.localPath != next.localPath
            || abs(state.downloadedPrefixSize - next.downloadedPrefixSize) >= 65_536
        let progressDelta = abs(state.progress - next.progress)
        if statusChanged || progressDelta >= 0.02 {
            state = next
        }
    }
}

/// Live download or upload progress state for a TDLib file (`updateFile`).
public struct TDFileTransferState: Identifiable, Hashable, Codable, Sendable {
    public var fileId: Int32
    public var expectedSize: Int64
    public var downloadedSize: Int64
    public var downloadedPrefixSize: Int64
    public var uploadedSize: Int64
    public var localPath: String?
    public var remoteId: String?
    public var isDownloadingActive: Bool
    public var isDownloadingCompleted: Bool
    public var isUploadingActive: Bool
    public var isUploadingCompleted: Bool

    public var id: Int32 { fileId }

    /// Local filesystem URL once TDLib has completed downloading or staging the file.
    public var localURL: URL? {
        guard isDownloadingCompleted,
              let localPath,
              localPath.isEmpty == false
        else {
            return nil
        }
        return URL(fileURLWithPath: localPath)
    }

    /// Partial or complete local file URL written by TDLib during progressive chunk streaming (`downloadFile(offset:limit:)`).
    public var partialLocalURL: URL? {
        guard let localPath, localPath.isEmpty == false else { return nil }
        return URL(fileURLWithPath: localPath)
    }

    /// Fractional download or upload progress in `0.0 ... 1.0`.
    public var progress: Double {
        if isDownloadingCompleted { return 1.0 }
        guard expectedSize > 0 else { return 0.0 }
        let activeBytes = isUploadingActive ? uploadedSize : downloadedSize
        return min(max(Double(activeBytes) / Double(expectedSize), 0.0), 1.0)
    }

    /// Creates a file transfer state value.
    public init(
        fileId: Int32,
        expectedSize: Int64 = 0,
        downloadedSize: Int64 = 0,
        downloadedPrefixSize: Int64 = 0,
        uploadedSize: Int64 = 0,
        localPath: String? = nil,
        remoteId: String? = nil,
        isDownloadingActive: Bool = false,
        isDownloadingCompleted: Bool = false,
        isUploadingActive: Bool = false,
        isUploadingCompleted: Bool = false
    ) {
        self.fileId = fileId
        self.expectedSize = expectedSize
        self.downloadedSize = downloadedSize
        self.downloadedPrefixSize = downloadedPrefixSize > 0 ? downloadedPrefixSize : downloadedSize
        self.uploadedSize = uploadedSize
        self.localPath = localPath
        self.remoteId = remoteId
        self.isDownloadingActive = isDownloadingActive
        self.isDownloadingCompleted = isDownloadingCompleted
        self.isUploadingActive = isUploadingActive
        self.isUploadingCompleted = isUploadingCompleted
    }
}

/// Ultra-compact blurred JPEG preview embedded inline in TDLib media objects (`minithumbnail`).
