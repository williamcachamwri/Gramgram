import AppKit
import SwiftUI

/// Native Apple Messages (iMessage) + Telegram Desktop message row in the content layer.
///
/// Key guarantees:
/// - **Zero `NSViewRepresentable`s and zero `.onGeometryChange` observers per row**: stationary hover registers
///   the active cluster for `StageRightClickMonitorRepresentable`, with live-scroll hover suppression (`store.isUserLiveScrolling`).
/// - **All 6 `tdesktop` Media / Album / File Bubble Cases** (`#100` Item 2 + `#103` Items 1 & 2):
///   1. Grouped Photos/Videos ONLY (`TDesktopGroupedMediaLayouter` mosaic, `18pt` outer corners, floating timestamp pill),
///   2. Single Photo/Video ONLY (`fittedBubbleSize`, `18pt` outer corners, floating timestamp pill),
///   3. Single Photo/Video + Text (unified `cardWidth`, `100%` edge-to-edge media with `bottomCorners: 0`, `0pt` side void),
///   4. Media Album + Text (unified `albumWidth`, `100%` full-bleed `PhotoAlbumGridView`, inline reactions + `👁 2.3K 22:13` + integrated `[mini-avatars] 5 comments ›` footer),
///   5. Single File ONLY (intrinsic `268...320pt` Apple Messages file bubble),
///   6. File(s) + Text / Grouped Files (unified `308...356pt` bubble stacking `1..N` inset file/audio rows + caption).
/// - **`interactionMessage` Resolution (`#103` Item 1)**: resolves reactions, `viewsCount`, `replyCommentCount`,
///   `canGetMessageThread`, and `recentReplierPeerIds` from the album's captioned root message (`messages[0]`) so
///   grouped albums never hide reactions or comments.
/// - **Conforms to `Equatable`** (`nonisolated static func ==`) so unchanged rows skip body evaluation in O(1).
public struct MessageBubbleRowView: View, Equatable {
    public let messages: [ChatMessage]
    public let isFirstInGroup: Bool
    public let isLastInGroup: Bool
    public let showsDateHeader: String?
    public let isLatestOutgoingInChat: Bool
    public let isGroupOrChannel: Bool
    public let isForumChat: Bool
    public let selectedForumTopicId: Int64?
    public let isHighlighted: Bool
    public let isSelectionMode: Bool
    public let isSelectedForBatch: Bool
    public let isDisintegrating: Bool
    public let isRecentlySentEntrance: Bool
    public let translatedText: String?
    public let showCompactTimestamps: Bool
    public let chatHandle: String
    public let store: GramgramStore
    public let router: WorkspaceSheetRouter
    let rightClickRegistry: StageBubbleRightClickRegistry?
    public let onReply: (ChatMessage) -> Void
    public let onEdit: (ChatMessage) -> Void
    public let onJumpToMessage: (Int64, Int64?) -> Void
    public let onOpenComments: (ChatMessage) -> Void


}
