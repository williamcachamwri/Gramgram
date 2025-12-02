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
    public static func build(
        from messages: [ChatMessage],
        lastReadInboxMessageId: Int64 = 0,
        unreadCount: Int = 0
    ) -> [ConversationDisplayItem] {
        guard !messages.isEmpty else { return [] }

        // Step 1: Coalesce consecutive messages sharing a non-zero `mediaAlbumId` and compatible category
        var chunks: [[ChatMessage]] = []
        chunks.reserveCapacity(messages.count)

        for message in messages {
            let category = albumCategory(for: message)

            if category != .none,
               let lastChunk = chunks.last,
               let prev = lastChunk.last,
               prev.mediaAlbumId == message.mediaAlbumId,
               albumCategory(for: prev) == category,
               prev.isOutgoing == message.isOutgoing,
               prev.senderName == message.senderName {
                chunks[chunks.count - 1].append(message)
            } else {
                chunks.append([message])
            }
        }

        // Step 2: Emit items preserving precomputed cluster metadata + optional Unread Messages marker
        var items: [ConversationDisplayItem] = []
        items.reserveCapacity(chunks.count + 1)

        let shouldInsertUnreadMarker = unreadCount > 0 && lastReadInboxMessageId > 0
        var didInsertUnreadMarker = false

        for chunk in chunks {
            guard let lead = chunk.first, let tail = chunk.last else { continue }

            if shouldInsertUnreadMarker,
               !didInsertUnreadMarker,
               !lead.isOutgoing,
               lead.id > lastReadInboxMessageId {
                didInsertUnreadMarker = true
                items.append(
                    .unreadDivider(
                        id: -(max(1, abs(lead.id))),
                        count: unreadCount
                    )
                )
            }

            let latestOutgoing = chunk.contains(where: \.isLatestOutgoingInChat)
            items.append(
                .messageCluster(
                    messages: chunk,
                    isFirstInGroup: lead.isFirstInGroup,
                    isLastInGroup: tail.isLastInGroup,
                    showsDateHeader: lead.showsDateHeader,
                    isLatestOutgoingInChat: latestOutgoing
                )
            )
        }

        return items
    }
}
