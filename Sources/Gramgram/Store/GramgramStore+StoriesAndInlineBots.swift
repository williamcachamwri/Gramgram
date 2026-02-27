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

    public var isVisualTile: Bool {
        switch kind {
        case .photo, .gif, .sticker:
            true
        case .video, .audio, .article:
            false
        }
    }
}

public struct ComposerInlineBotSession: Equatable, Sendable {
    public let botUserId: Int64
    public let botUsername: String
    public let botTitle: String
    public let query: String
    public let queryId: Int64
    public let switchPmText: String?
    public let isGalleryLayout: Bool
    public let nextOffset: String
    public let results: [ComposerInlineBotResultItem]
}

// MARK: - 3. GramgramStore Stories & Inline Bots Engine

extension GramgramStore {

    // MARK: Stories (#2)

    public func loadActiveStoryRings() async {
        guard authState.isReady else { return }
        _ = try? await engine.send([
            "@type": "loadActiveStories",
            "story_list": ["@type": "storyListMain"]
        ])

        // Also check active stories for top pinned/recent chats if `storyRings` hasn't hydrated yet
        var candidateChatIds: [Int64] = []
        if let me = currentUser, let myChatId = await openPrivateChat(userId: me.id) {
            candidateChatIds.append(myChatId)
        }
        for dialog in dialogs.prefix(16) where !candidateChatIds.contains(dialog.id) {
            candidateChatIds.append(dialog.id)
        }

        for cid in candidateChatIds {
            if let resp = try? await engine.send([
                "@type": "getChatActiveStories",
                "chat_id": .int(cid)
            ]), resp.typeName == "chatActiveStories" {
                await hydrateChatActiveStories(resp)
            }
        }
    }


}
