import Foundation

/// Active chat list filter in the sidebar (`chatListMain`, `chatListArchive`, or `chatListFolder`).
public enum ChatListSelection: Hashable, Codable, Identifiable, Sendable {
    case main
    case archive
    case folder(id: Int32)

    public var id: String {
        switch self {
        case .main: "main"
        case .archive: "archive"
        case .folder(let id): "folder-\(id)"
        }
    }
}

/// Optional quick category filter inside the Apple Messages-style sidebar filter menu.
public enum SidebarQuickFilter: String, CaseIterable, Hashable, Codable, Identifiable, Sendable {
    case all
    case unread
    case groups
    case channels

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All Messages"
        case .unread: "Unread"
        case .groups: "Groups"
        case .channels: "Channels"
        }
    }
}

/// User-configured Telegram Chat Folder received from TDLib `updateChatFolders`.
public struct ChatFolderItem: Identifiable, Hashable, Codable, Sendable {
    public var id: Int32
    public var title: String
    public var iconName: String
    public var colorId: Int32

}
