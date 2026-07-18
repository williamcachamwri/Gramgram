import Foundation

/// Renderable conversation timeline item coalescing consecutive multi-photo/GIF/video albums
/// AND consecutive multi-document/audio file batches sharing a non-zero `mediaAlbumId`.
public enum ConversationDisplayItem: Identifiable, Hashable, Sendable {
    case unreadDivider(id: Int64, count: Int)
    case messageCluster(
        messages: [ChatMessage],
        isFirstInGroup: Bool,
        isLastInGroup: Bool,
        showsDateHeader: String?,
        isLatestOutgoingInChat: Bool
    )

    public var id: Int64 {
        switch self {
        case .unreadDivider(let id, _):
            id
        case .messageCluster(let messages, _, _, _, _):
            messages.first?.stableRenderIdentity ?? 0
        }
    }

    /// Indicates whether `targetMessageId` belongs to this timeline item (including grouped album/file items).
    public func contains(messageId targetMessageId: Int64) -> Bool {
        switch self {
        case .unreadDivider:
            false
        case .messageCluster(let messages, _, _, _, _):
            messages.contains { $0.id == targetMessageId }
        }
    }
}

public enum ConversationTimelineBuilder {
    private enum AlbumGroupingCategory: Equatable {
        case none
        case visualMedia
        case fileOrAudio
    }

    private static func albumCategory(for message: ChatMessage) -> AlbumGroupingCategory {
        guard message.mediaAlbumId != 0 else { return .none }
        switch message.content {
        case .photo, .animation, .video:
            return .visualMedia
        case .document, .audio:
            return .fileOrAudio
        default:
            return .none
        }
    }

    /// Builds renderable timeline items in a single O(N) pass with zero `DateFormatter` calls.

}
