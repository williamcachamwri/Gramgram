import Foundation

/// Detailed user or contact record populated from TDLib `updateUser` and `getUserFullInfo`.
public struct TelegramUserProfile: Identifiable, Hashable, Codable, Sendable {
    public var id: Int64
    public var firstName: String
    public var lastName: String
    public var username: String
    public var phoneNumber: String
    public var bio: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var presence: PresenceState
    public var isVerified: Bool
    public var isPremium: Bool
    public var isBot: Bool
    public var isContact: Bool
    public var isMutualContact: Bool
    public var isScam: Bool
    public var isFake: Bool
    public var emojiStatusCustomEmojiId: Int64?
    private var rawHasMainWebApp: Bool?
    private var rawBotActiveUserCount: Int?

    /// Whether this bot user configures a main Telegram Mini Web App (`userTypeBot.has_main_web_app`).
    public var hasMainWebApp: Bool {
        get { rawHasMainWebApp ?? false }
        set { rawHasMainWebApp = newValue ? true : nil }
    }

    /// Monthly active user count reported for a bot (`userTypeBot.active_user_count`, e.g. `2971`).
    public var botActiveUserCount: Int {
        get { rawBotActiveUserCount ?? 0 }
        set { rawBotActiveUserCount = newValue > 0 ? newValue : nil }
    }

    /// Display full name combining first and last names cleanly.
    public var fullName: String {
        let joined = [firstName, lastName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
            .joined(separator: " ")
        if joined.isEmpty == false {
            return joined
        }
        return username.isEmpty ? "Telegram User" : "@\(username)"
    }

    /// Two-letter avatar monogram initials.
    public var initials: String {
        let f = firstName.trimmingCharacters(in: .whitespaces).prefix(1)
        let l = lastName.trimmingCharacters(in: .whitespaces).prefix(1)
        let combined = "\(f)\(l)".uppercased()
        if combined.isEmpty == false {
            return combined
        }
        return String(fullName.prefix(2)).uppercased()
    }

    public init(
        id: Int64,
        firstName: String,
        lastName: String = "",
        username: String = "",
        phoneNumber: String = "",
        bio: String = "",
        avatarFileId: Int32? = nil,
        colorSlot: PeerColorSlot? = nil,
        presence: PresenceState = .offline,
        isVerified: Bool = false,
        isPremium: Bool = false,
        isBot: Bool = false,
        isContact: Bool = false,
        isMutualContact: Bool = false,
        isScam: Bool = false,
        isFake: Bool = false,
        emojiStatusCustomEmojiId: Int64? = nil,
        hasMainWebApp: Bool = false,
        botActiveUserCount: Int = 0
    ) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.username = username
        self.phoneNumber = phoneNumber
        self.bio = bio
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot ?? .from(peerId: id)
        self.presence = presence
        self.isVerified = isVerified
        self.isPremium = isPremium
        self.isBot = isBot
        self.isContact = isContact
        self.isMutualContact = isMutualContact
        self.isScam = isScam
        self.isFake = isFake
        self.emojiStatusCustomEmojiId = (emojiStatusCustomEmojiId ?? 0) != 0 ? emojiStatusCustomEmojiId : nil
        self.rawHasMainWebApp = hasMainWebApp ? true : nil
        self.rawBotActiveUserCount = botActiveUserCount > 0 ? botActiveUserCount : nil
    }
}

/// Canonical user item alias used by `@mention` member search and contact pickers.
public typealias ContactUserItem = TelegramUserProfile

/// Slash command advertised by a bot (`botCommand`).
