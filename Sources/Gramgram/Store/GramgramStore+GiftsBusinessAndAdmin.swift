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

    public var id: String {
        if let cid = customEmojiId, cid != 0 {
            return "ce:\(cid)"
        }
        return "em:\(emoji)"
    }
}

public struct ActiveRichPeerExtras: Equatable, Sendable {
    public let chatId: Int64
    public var personalChannelChat: DialogSummary?
    public var profileAudioTitle: String?
    public var profileAudioPerformer: String?
    public var profileAudioFileId: Int32?
    public var profileAudioDuration: Int
    public var businessOpeningHoursSummary: String?
    public var businessIsOpenNow: Bool
    public var businessLocationAddress: String?
    public var businessLatitude: Double?
    public var businessLongitude: Double?
    public var isContact: Bool
    public var giftCount: Int
    public var receivedGifts: [ReceivedPeerGiftItem]
    public var groupsInCommonCount: Int
    public var groupsInCommon: [DialogSummary]
    public var similarChats: [DialogSummary]
    public var boostStatus: ChatBoostSummary?
    public var pendingJoinRequestsCount: Int
    public var pendingJoinRequests: [ChatJoinRequestItem]
    public var inviteLinks: [ChatInviteLinkItem]
    public var autoDeleteTimeSeconds: Int
    public var isAdminOrCreator: Bool

    // Owned & Public Bot Inspector Metadata (Images 2, 3, 4, 5)
    public var botCanBeEdited: Bool = false
    public var botCanJoinGroups: Bool = false
    public var botPrivacyPolicyUrl: String? = nil
    public var botAffiliateProgramActive: Bool = false
    public var botShortDescription: String = ""
    public var botDescription: String = ""
    public var botEditCommandsLink: String? = nil
    public var botEditSettingsLink: String? = nil
}

public struct OwnedBotEditableSnapshot: Equatable, Sendable {
    public var botUserId: Int64
    public var name: String
    public var username: String
    public var shortDescription: String
    public var description: String
    public var affiliateActive: Bool
    public var commands: [BotCommandSummary]
    public var editCommandsLink: String?
    public var editSettingsLink: String?
}

public struct ShareBotLinkTarget: Identifiable, Equatable, Sendable {
    public let id: String
    public let botTitle: String
    public let botLinkURL: String

    public init(botTitle: String, botLinkURL: String) {
        self.id = botLinkURL
        self.botTitle = botTitle
        self.botLinkURL = botLinkURL
    }
}

public struct PendingJoinChatPreviewInfo: Identifiable, Equatable, Sendable {
    public enum PeerBadgeKind: String, Equatable, Sendable {
        case group = "Group"
        case supergroup = "Supergroup"
        case channel = "Channel"
    }

    public let id: String
    public let inviteLink: String?
    public let publicChatId: Int64?
    public let publicUsername: String?
    public let title: String
    public let kindBadge: PeerBadgeKind
    public let descriptionText: String
    public let memberCount: Int
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isVerified: Bool
    public let isScam: Bool
    public let isFake: Bool
    public let createsJoinRequest: Bool
    public let previewMemberIds: [Int64]
}

