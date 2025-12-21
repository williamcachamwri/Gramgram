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

}
