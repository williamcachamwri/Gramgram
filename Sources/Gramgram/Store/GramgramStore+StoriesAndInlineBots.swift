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

