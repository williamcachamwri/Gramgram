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

}
