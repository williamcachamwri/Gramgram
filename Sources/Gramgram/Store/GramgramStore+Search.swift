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

