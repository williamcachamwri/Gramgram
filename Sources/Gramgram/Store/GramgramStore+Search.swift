import Foundation

// MARK: - 1. Inline Apple Messages "New Message" ("To:") Models

public struct NewMessageRecipientCandidate: Identifiable, Equatable, Sendable {
    public let id: String
    public let chatId: Int64?
    public let userId: Int64?
    public let title: String
    public let subtitle: String
    public let avatarPeerId: Int64
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isOnline: Bool
    public let isVerified: Bool
    public let isRawLookup: Bool

    public init(
        id: String,
        chatId: Int64?,
        userId: Int64?,
        title: String,
        subtitle: String,
        avatarPeerId: Int64,
        avatarFileId: Int32?,
        colorSlot: PeerColorSlot = .blue,
        isOnline: Bool = false,
        isVerified: Bool = false,
        isRawLookup: Bool = false
    ) {
        self.id = id
        self.chatId = chatId
        self.userId = userId
        self.title = title
        self.subtitle = subtitle
        self.avatarPeerId = avatarPeerId
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot
        self.isOnline = isOnline
        self.isVerified = isVerified
        self.isRawLookup = isRawLookup
    }
}

// MARK: - 2. C++ `tdesktop` Scoped & Global Message Search Models

public enum SidebarMessageSearchScope: Equatable, Hashable, Sendable {
    case allConversations
    case chat(Int64)
    case myMessages(inChatId: Int64?)
}

public struct MessageSearchSenderOption: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let title: String
    public let subtitle: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isCurrentUser: Bool

    public init(
        id: Int64,
        title: String,
        subtitle: String,
        avatarFileId: Int32?,
        colorSlot: PeerColorSlot = .blue,
        isCurrentUser: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot
        self.isCurrentUser = isCurrentUser
    }
}

public struct SidebarSearchedMessageItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let chatId: Int64
    public let messageId: Int64
    public let title: String
    public let senderPrefix: String?
    public let snippet: String
    public let formattedTime: String
    public let timestamp: Date
    public let avatarPeerId: Int64
    public let avatarTitle: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
}

