import AppKit
import AVFoundation
import CoreImage
import Foundation
import ImageIO

// MARK: - 1. Telegram Stories Models (#2)

public enum StoryPrivacyChoice: String, CaseIterable, Identifiable, Sendable {
    case everyone = "Everyone"
    case contacts = "My Contacts"
    case closeFriends = "Close Friends"

    public var id: String { rawValue }

    internal var tdJson: TDJSON {
        switch self {
        case .everyone:
            ["@type": "storyPrivacySettingsEveryone", "except_user_ids": .array([])]
        case .contacts:
            ["@type": "storyPrivacySettingsContacts", "except_user_ids": .array([])]
        case .closeFriends:
            ["@type": "storyPrivacySettingsCloseFriends"]
        }
    }
}

public struct StoryPostSenderOption: Identifiable, Equatable, Sendable {
    public let chatId: Int64
    public let title: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isPersonal: Bool

    public var id: Int64 { chatId }
}

public struct StoryViewerInteractionItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let peerChatId: Int64
    public let userId: Int64?
    public let title: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let viewedAt: Date
    public let reactionEmoji: String?
}

public struct TelegramStoryItem: Identifiable, Equatable, Sendable {
    public let id: Int32
    public let posterChatId: Int64
    public let date: Date
    public let caption: String
    public let photoFileId: Int32?
    public let videoFileId: Int32?
    public let thumbnailFileId: Int32?
    public let viewCount: Int
    public var isLikedByMe: Bool

    public var isVideo: Bool {
        videoFileId != nil && videoFileId != 0
    }
}

public struct StoryPeerRingSummary: Identifiable, Equatable, Sendable {
    public let peerChatId: Int64
    public var title: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var maxReadStoryId: Int32
    public var isMyStories: Bool
    public var stories: [TelegramStoryItem]

    public var id: Int64 { peerChatId }

    public var hasUnreadStories: Bool {
        stories.contains { $0.id > maxReadStoryId }
    }
}

// MARK: - 2. General Composer Inline Bot Models (#3)

public struct ComposerInlineBotResultItem: Identifiable, Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case photo
        case gif
        case sticker
        case video
        case audio
        case article
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String
    public let thumbFileId: Int32?
    public let mediaFileId: Int32?
    public let thumbWebURL: URL?
    public let width: Int
    public let height: Int


}
