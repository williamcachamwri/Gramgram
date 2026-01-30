import AppKit
import Foundation
import SwiftUI

// MARK: - 1. Star Gifts, Collectible Gifts, Business Profile & Admin Models (#5, #7, #8)

public struct CatalogStarGiftOption: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let starCount: Int64
    public let upgradeStarCount: Int64
    public let sticker: StickerItem?
    public let remainingCount: Int?
    public let totalCount: Int?
    public let isForBirthday: Bool

    public var isLimited: Bool {
        totalCount != nil && (totalCount ?? 0) > 0
    }
}

public struct PremiumGiftTierOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let monthCount: Int
    public let starCount: Int64
    public let formattedPrice: String
    public let discountPercent: Int
}

public struct ReceivedPeerGiftItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let receivedGiftId: String
    public let giftId: Int64
    public let title: String
    public let collectibleNumber: Int?
    public let isCollectible: Bool
    public let ownerName: String
    public let senderName: String
    public let date: Date
    public let messageText: String
    public let starCount: Int64
    public let convertStarCount: Int64
    public let modelName: String?
    public let modelRarityPermille: Int?
    public let symbolName: String?
    public let symbolRarityPermille: Int?
    public let backdropName: String?
    public let backdropRarityPermille: Int?
    public let backdropCenterRGB: Int?
    public let backdropEdgeRGB: Int?
    public let issuedCount: Int?
    public let totalIssuedCount: Int?
    public let exportUrl: String?
    public let sticker: StickerItem?
}

public struct ChatBoostSummary: Equatable, Sendable {
    public let level: Int
    public let boostCount: Int
    public let currentLevelBoostCount: Int
    public let nextLevelBoostCount: Int
    public let boostUrl: String
}

public struct ChatJoinRequestItem: Identifiable, Equatable, Sendable {
    public let userId: Int64
    public let fullName: String
    public let username: String
    public let bio: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let requestedAt: Date

    public var id: Int64 { userId }
}

public struct ChatInviteLinkItem: Identifiable, Equatable, Sendable {
    public let inviteLink: String
    public let name: String
    public let memberCount: Int
    public let pendingJoinRequestCount: Int
    public let isPrimary: Bool
    public let createsJoinRequest: Bool

    public var id: String { inviteLink }
}

public struct ChatAdminEventItem: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let actorName: String
    public let actorUserId: Int64
    public let actorAvatarFileId: Int32?
    public let actionSummary: String
    public let detailSnippet: String
    public let timestamp: Date
}

public struct SavedMessagesReactionTag: Identifiable, Equatable, Sendable {
    public let emoji: String
    public let customEmojiId: Int64?
    public let label: String
    public let count: Int


}
