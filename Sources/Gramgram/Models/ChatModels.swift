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
    public var unreadCount: Int

    /// Compact formatted unread badge (`14.1K`, `20K`, `99`).
    public var formattedUnreadCount: String {
        DialogSummary.formatCompactCount(unreadCount)
    }

    /// Maps TDLib folder icon names (`All`, `Unread`, `Unmuted`, `Bots`, `Channels`, `Groups`, `Private`, `Custom`, `Setup`, `Cat`, `Crown`, `Favorite`, `Flower`, `Game`, `Home`, `Love`, `Mask`, `Party`, `Sport`, `Study`, `Trade`, `Travel`, `Work`, `Airplane`, `Book`, `Light`, `Like`, `Money`, `Note`, `Palette`) to native SF Symbols.
    public var sfSymbolName: String {
        switch iconName {
        case "Unread": "envelope.badge"
        case "Unmuted": "bell"
        case "Bots": "cpu"
        case "Channels": "megaphone"
        case "Groups": "person.3"
        case "Private": "person"
        case "Favorite", "Love", "Like": "star"
        case "Work", "Trade": "briefcase"
        case "Study", "Book": "book"
        case "Travel", "Airplane": "airplane"
        case "Home": "house"
        case "Game": "gamecontroller"
        case "Sport": "figure.run"
        case "Palette": "paintpalette"
        case "Note": "note.text"
        default: "folder"
        }
    }

    public init(
        id: Int32,
        title: String,
        iconName: String = "Custom",
        colorId: Int32 = -1,
        unreadCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.iconName = iconName
        self.colorId = colorId
        self.unreadCount = unreadCount
    }
}

/// Full editable configuration of a Telegram Chat Folder (`chatFolder`) for `ChatFolderEditorSheet`.
public struct ChatFolderConfiguration: Identifiable, Hashable, Codable, Sendable {
    public var id: Int32?
    public var title: String
    public var iconName: String
    public var pinnedChatIds: [Int64]
    public var includedChatIds: [Int64]
    public var excludedChatIds: [Int64]
    public var excludeMuted: Bool
    public var excludeRead: Bool
    public var excludeArchived: Bool
    public var includeContacts: Bool
    public var includeNonContacts: Bool
    public var includeBots: Bool
    public var includeGroups: Bool
    public var includeChannels: Bool

    public init(
        id: Int32? = nil,
        title: String = "",
        iconName: String = "Custom",
        pinnedChatIds: [Int64] = [],
        includedChatIds: [Int64] = [],
        excludedChatIds: [Int64] = [],
        excludeMuted: Bool = false,
        excludeRead: Bool = false,
        excludeArchived: Bool = true,
        includeContacts: Bool = false,
        includeNonContacts: Bool = false,
        includeBots: Bool = false,
        includeGroups: Bool = false,
        includeChannels: Bool = false
    ) {
        self.id = id
        self.title = title
        self.iconName = iconName
        self.pinnedChatIds = pinnedChatIds
        self.includedChatIds = includedChatIds
        self.excludedChatIds = excludedChatIds
        self.excludeMuted = excludeMuted
        self.excludeRead = excludeRead
        self.excludeArchived = excludeArchived
        self.includeContacts = includeContacts
        self.includeNonContacts = includeNonContacts
        self.includeBots = includeBots
        self.includeGroups = includeGroups
        self.includeChannels = includeChannels
    }
}

/// Semantic category of a Telegram peer (`chatTypePrivate`, `chatTypeBasicGroup`, `chatTypeSupergroup`, `chatTypeSecret`).
