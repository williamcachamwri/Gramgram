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
    private var rawHasAnimatedAvatar: Bool?
    public var animatedAvatarFileId: Int32?
    private var rawActiveStoryRingState: Int?
    private var rawIsCloseFriend: Bool?

    /// Live story ring state parsed from TDLib `user["active_story_state"]` (`tdesktop` `data_session.cpp:817`).
    public var activeStoryState: ActiveStoryRingState {
        get { rawActiveStoryRingState.flatMap(ActiveStoryRingState.init(rawValue:)) ?? .none }
        set { rawActiveStoryRingState = (newValue == .none) ? nil : newValue.rawValue }
    }

    public var isCloseFriend: Bool {
        get { rawIsCloseFriend ?? false }
        set { rawIsCloseFriend = newValue ? true : nil }
    }

    /// Whether this user's profile photo has an animated MP4 video loop (`profilePhoto.has_animation`).
    public var hasAnimatedAvatar: Bool {
        get { rawHasAnimatedAvatar ?? ((animatedAvatarFileId ?? 0) != 0) }
        set { rawHasAnimatedAvatar = newValue ? true : nil }
    }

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
public struct BotCommandSummary: Identifiable, Hashable, Codable, Sendable {
    public var command: String
    public var summary: String

    public var id: String { command }

    public init(command: String, summary: String) {
        self.command = command
        self.summary = summary
    }
}

/// Extended peer inspector metadata assembled from `getUserFullInfo`, `getBasicGroupFullInfo`, or
/// `getSupergroupFullInfo`.
public struct PeerFullInfo: Hashable, Codable, Sendable {
    public var chatId: Int64
    public var peerId: Int64
    public var bioOrDescription: String
    public var username: String
    public var phoneNumber: String
    public var inviteLink: String?
    public var memberCount: Int?
    public var onlineCount: Int?
    public var administratorCount: Int?
    public var canGetStatistics: Bool
    public var canCall: Bool
    public var canVideoCall: Bool
    public var isBlocked: Bool
    public var linkedChatId: Int64?
    public var botCommands: [BotCommandSummary]
    public var botMenuButton: BotMenuButtonInfo?
    public var hasMainWebApp: Bool
    public var botActiveUserCount: Int

    public init(
        chatId: Int64,
        peerId: Int64,
        bioOrDescription: String = "",
        username: String = "",
        phoneNumber: String = "",
        inviteLink: String? = nil,
        memberCount: Int? = nil,
        onlineCount: Int? = nil,
        administratorCount: Int? = nil,
        canGetStatistics: Bool = false,
        canCall: Bool = false,
        canVideoCall: Bool = false,
        isBlocked: Bool = false,
        linkedChatId: Int64? = nil,
        botCommands: [BotCommandSummary] = [],
        botMenuButton: BotMenuButtonInfo? = nil,
        hasMainWebApp: Bool = false,
        botActiveUserCount: Int = 0
    ) {
        self.chatId = chatId
        self.peerId = peerId
        self.bioOrDescription = bioOrDescription
        self.username = username
        self.phoneNumber = phoneNumber
        self.inviteLink = inviteLink
        self.memberCount = memberCount
        self.onlineCount = onlineCount
        self.administratorCount = administratorCount
        self.canGetStatistics = canGetStatistics
        self.canCall = canCall
        self.canVideoCall = canVideoCall
        self.isBlocked = isBlocked
        self.linkedChatId = linkedChatId
        self.botCommands = botCommands
        self.botMenuButton = botMenuButton
        self.hasMainWebApp = hasMainWebApp
        self.botActiveUserCount = botActiveUserCount
    }
}

/// Shared media tab filter in `ChatInspectorColumnView` mapping directly to TDLib `SearchMessagesFilter`.
public enum SharedMediaFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case media
    case gifs
    case files
    case links
    case voice

    public static var photoAndVideo: SharedMediaFilter { .media }
    public static var animation: SharedMediaFilter { .gifs }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .media: "Media"
        case .gifs: "GIFs"
        case .files: "Files"
        case .links: "Links"
        case .voice: "Voice"
        }
    }

    public var tdlibFilterType: String {
        switch self {
        case .media: "searchMessagesFilterPhotoAndVideo"
        case .gifs: "searchMessagesFilterAnimation"
        case .files: "searchMessagesFilterDocument"
        case .links: "searchMessagesFilterUrl"
        case .voice: "searchMessagesFilterVoiceNote"
        }
    }
}

/// Active logged-in Telegram session (`session`) returned by `getActiveSessions`.
public struct ActiveSessionInfo: Identifiable, Hashable, Codable, Sendable {
    public var id: Int64
    public var isCurrent: Bool
    public var isPasswordPending: Bool
    public var isOfficialApplication: Bool
    public var canAcceptCalls: Bool
    public var canAcceptSecretChats: Bool
    public var applicationName: String
    public var applicationVersion: String
    public var deviceModel: String
    public var platform: String
    public var systemVersion: String
    public var ipAddress: String
    public var country: String
    public var region: String
    public var logInDate: Date
    public var lastActiveDate: Date

    public init(
        id: Int64,
        isCurrent: Bool,
        isPasswordPending: Bool = false,
        isOfficialApplication: Bool = false,
        canAcceptCalls: Bool = true,
        canAcceptSecretChats: Bool = true,
        applicationName: String,
        applicationVersion: String,
        deviceModel: String,
        platform: String,
        systemVersion: String,
        ipAddress: String = "",
        country: String = "",
        region: String = "",
        logInDate: Date,
        lastActiveDate: Date
    ) {
        self.id = id
        self.isCurrent = isCurrent
        self.isPasswordPending = isPasswordPending
        self.isOfficialApplication = isOfficialApplication
        self.canAcceptCalls = canAcceptCalls
        self.canAcceptSecretChats = canAcceptSecretChats
        self.applicationName = applicationName
        self.applicationVersion = applicationVersion
        self.deviceModel = deviceModel
        self.platform = platform
        self.systemVersion = systemVersion
        self.ipAddress = ipAddress
        self.country = country
        self.region = region
        self.logInDate = logInDate
        self.lastActiveDate = lastActiveDate
    }
}

/// Media category inside TDLib `getStorageStatistics` / `optimizeStorage` (`tdesktop`
/// `settings_local_storage.cpp`).
public enum StorageCategoryKind: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case photos
    case videos
    case documents
    case audioVoice
    case stickersGifs
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .photos: return "Photos"
        case .videos: return "Videos"
        case .documents: return "Files & Documents"
        case .audioVoice: return "Music & Voice Messages"
        case .stickersGifs: return "Stickers & GIFs"
        case .other: return "Avatars, Stories & Other"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .photos: return "photo.fill"
        case .videos: return "video.fill"
        case .documents: return "doc.fill"
        case .audioVoice: return "waveform"
        case .stickersGifs: return "face.smiling.fill"
        case .other: return "square.stack.3d.up.fill"
        }
    }

    /// Exact TDLib `FileType` `@type` names passed to `optimizeStorage(file_types:)`.
    public var tdFileTypeNames: [String] {
        switch self {
        case .photos:
            return ["fileTypePhoto", "fileTypePhotoStory"]
        case .videos:
            return ["fileTypeVideo", "fileTypeVideoNote", "fileTypeVideoStory", "fileTypeSelfDestructingVideo", "fileTypeSelfDestructingVideoNote"]
        case .documents:
            return ["fileTypeDocument"]
        case .audioVoice:
            return ["fileTypeAudio", "fileTypeVoiceNote", "fileTypeSelfDestructingVoiceNote"]
        case .stickersGifs:
            return ["fileTypeSticker", "fileTypeAnimation"]
        case .other:
            return ["fileTypeProfilePhoto", "fileTypeThumbnail", "fileTypeWallpaper", "fileTypeNotificationSound", "fileTypeUnknown", "fileTypeNone", "fileTypeSecret", "fileTypeSecretThumbnail", "fileTypeSelfDestructingPhoto"]
        }
    }

    public static func classify(tdFileTypeName: String) -> StorageCategoryKind {
        switch tdFileTypeName {
        case "fileTypePhoto", "fileTypePhotoStory", "fileTypeSelfDestructingPhoto":
            return .photos
        case "fileTypeVideo", "fileTypeVideoNote", "fileTypeVideoStory", "fileTypeSelfDestructingVideo", "fileTypeSelfDestructingVideoNote":
            return .videos
        case "fileTypeDocument":
            return .documents
        case "fileTypeAudio", "fileTypeVoiceNote", "fileTypeSelfDestructingVoiceNote":
            return .audioVoice
        case "fileTypeSticker", "fileTypeAnimation":
            return .stickersGifs
        default:
            return .other
        }
    }
}

/// Local disk usage snapshot returned by TDLib `getStorageStatisticsFast` + `getStorageStatistics` /
/// `optimizeStorage`.
public struct StorageStatisticsSummary: Hashable, Codable, Sendable {
    public var filesByteSize: Int64
    public var fileCount: Int
    public var databaseByteSize: Int64
    public var logByteSize: Int64
    public var categoryBytes: [StorageCategoryKind: Int64]
    public var categoryCounts: [StorageCategoryKind: Int]

    public var totalByteSize: Int64 {
        filesByteSize + databaseByteSize + logByteSize
    }

    public var formattedFilesSize: String {
        ByteCountFormatter.string(fromByteCount: max(filesByteSize, 0), countStyle: .file)
    }

    public var formattedDatabaseSize: String {
        ByteCountFormatter.string(fromByteCount: max(databaseByteSize, 0), countStyle: .file)
    }

    public var formattedTotalSize: String {
        ByteCountFormatter.string(fromByteCount: max(totalByteSize, 0), countStyle: .file)
    }

    public func bytes(for category: StorageCategoryKind) -> Int64 {
        categoryBytes[category] ?? 0
    }

    public func count(for category: StorageCategoryKind) -> Int {
        categoryCounts[category] ?? 0
    }

    public static let zero = StorageStatisticsSummary(filesByteSize: 0, fileCount: 0, databaseByteSize: 0, logByteSize: 0)

    public init(
        filesByteSize: Int64,
        fileCount: Int,
        databaseByteSize: Int64,
        logByteSize: Int64 = 0,
        categoryBytes: [StorageCategoryKind: Int64] = [:],
        categoryCounts: [StorageCategoryKind: Int] = [:]
    ) {
        self.filesByteSize = filesByteSize
        self.fileCount = fileCount
        self.databaseByteSize = databaseByteSize
        self.logByteSize = logByteSize
        self.categoryBytes = categoryBytes
        self.categoryCounts = categoryCounts
    }
}

/// Alias used by `ChatFolderEditorSheet` for full folder criteria editing.
public typealias ChatFolderDetail = ChatFolderConfiguration

/// Blocked user or chat entry returned by TDLib `getBlockedMessageSenders`.
public struct BlockedSenderEntry: Identifiable, Hashable, Codable, Sendable {
    public var peerId: Int64
    public var isChat: Bool
    public var title: String
    public var handle: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot

    public var id: String { "\(isChat ? "chat" : "user")-\(peerId)" }

    public init(
        peerId: Int64,
        isChat: Bool,
        title: String,
        handle: String = "",
        avatarFileId: Int32? = nil,
        colorSlot: PeerColorSlot? = nil
    ) {
        self.peerId = peerId
        self.isChat = isChat
        self.title = title
        self.handle = handle
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot ?? .from(peerId: peerId)
    }
}

/// Primary privacy audience mode (`UserPrivacySettingRule`).
public enum PrivacyRuleMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case allowAll
    case allowContacts
    case disallowAll

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allowAll: "Everybody"
        case .allowContacts: "My Contacts"
        case .disallowAll: "Nobody"
        }
    }
}

/// Resolved privacy rule summary for a TDLib `UserPrivacySetting` key.
public struct PrivacyRuleSummary: Identifiable, Hashable, Codable, Sendable {
    public var settingKey: String
    public var mode: PrivacyRuleMode
    public var allowedUsersCount: Int
    public var restrictedUsersCount: Int

    public var id: String { settingKey }

    public init(
        settingKey: String,
        mode: PrivacyRuleMode,
        allowedUsersCount: Int = 0,
        restrictedUsersCount: Int = 0
    ) {
        self.settingKey = settingKey
        self.mode = mode
        self.allowedUsersCount = allowedUsersCount
        self.restrictedUsersCount = restrictedUsersCount
    }
}

/// Entry in the user's call history returned by TDLib `searchCallMessages`.
public struct CallHistoryEntry: Identifiable, Hashable, Codable, Sendable {
    public var id: Int64
    public var chatId: Int64
    public var peerId: Int64
    public var peerTitle: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var isOutgoing: Bool
    public var isVideo: Bool
    public var isMissed: Bool
    public var discardReason: String
    public var durationSeconds: Int
    public var timestamp: Date

    public init(
        id: Int64,
        chatId: Int64,
        peerId: Int64,
        peerTitle: String,
        avatarFileId: Int32? = nil,
        colorSlot: PeerColorSlot? = nil,
        isOutgoing: Bool,
        isVideo: Bool,
        isMissed: Bool,
        discardReason: String = "",
        durationSeconds: Int = 0,
        timestamp: Date
    ) {
        self.id = id
        self.chatId = chatId
        self.peerId = peerId
        self.peerTitle = peerTitle
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot ?? .from(peerId: peerId)
        self.isOutgoing = isOutgoing
        self.isVideo = isVideo
        self.isMissed = isMissed
        self.discardReason = discardReason
        self.durationSeconds = durationSeconds
        self.timestamp = timestamp
    }
}

/// Real-time call state machine driven by TDLib `updateCall`.
public enum CallLifecyclePhase: Hashable, Codable, Sendable {
    case pending(isCreated: Bool, isReceived: Bool)
    case exchangingKeys
    case ready
    case hangingUp
    case discarded(reason: String)
    case error(message: String)

    public var statusLabel: String {
        switch self {
        case .pending(_, let isReceived):
            isReceived ? "Ringing…" : "Calling…"
        case .exchangingKeys:
            "Exchanging encryption keys…"
        case .ready:
            "In call"
        case .hangingUp:
            "Ending call…"
        case .discarded(let reason):
            reason.isEmpty ? "Call ended" : reason
        case .error(let message):
            message
        }
    }
}

/// Active VoIP / video call session (`call`) tracked via TDLib `updateCall`.
public struct ActiveCallSession: Identifiable, Hashable, Codable, Sendable {
    public var id: Int32
    public var userId: Int64
    public var peerTitle: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var isOutgoing: Bool
    public var isVideo: Bool
    public var state: CallLifecyclePhase
    public var emojis: [String]
    public var isMuted: Bool
    public var startedAt: Date?

    public init(
        id: Int32,
        userId: Int64,
        peerTitle: String,
        avatarFileId: Int32? = nil,
        colorSlot: PeerColorSlot? = nil,
        isOutgoing: Bool,
        isVideo: Bool,
        state: CallLifecyclePhase,
        emojis: [String] = [],
        isMuted: Bool = false,
        startedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.peerTitle = peerTitle
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot ?? .from(peerId: userId)
        self.isOutgoing = isOutgoing
        self.isVideo = isVideo
        self.state = state
        self.emojis = emojis
        self.isMuted = isMuted
        self.startedAt = startedAt
    }
}

/// Delta metric value inside TDLib `chatStatistics` (`statisticalValue`).
public struct StatisticalMetricValue: Hashable, Codable, Sendable {
    public var value: Double
    public var previousValue: Double
    public var growthRatePercentage: Double

    public init(value: Double = 0, previousValue: Double = 0, growthRatePercentage: Double = 0) {
        self.value = value
        self.previousValue = previousValue
        self.growthRatePercentage = growthRatePercentage
    }
}

/// Time-series point parsed from TDLib `statisticalGraphData` JSON columns.
public struct StatisticalSeriesPoint: Identifiable, Hashable, Codable, Sendable {
    public var timestamp: Date
    public var seriesName: String
    public var value: Double

    public var id: String { "\(seriesName)-\(Int64(timestamp.timeIntervalSince1970))" }

    public init(timestamp: Date, seriesName: String, value: Double) {
        self.timestamp = timestamp
        self.seriesName = seriesName
        self.value = value
    }
}

/// Chart series parsed from TDLib `StatisticalGraph` for Swift Charts visualization.
public struct StatisticalChartSeries: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var title: String
    public var points: [StatisticalSeriesPoint]
    public var errorMessage: String?

    public init(id: String, title: String, points: [StatisticalSeriesPoint] = [], errorMessage: String? = nil) {
        self.id = id
        self.title = title
        self.points = points
        self.errorMessage = errorMessage
    }
}

/// Channel or supergroup analytics snapshot returned by TDLib `getChatStatistics`.
public struct ChatStatisticsData: Hashable, Codable, Sendable {
    public var isChannel: Bool
    public var periodStart: Date
    public var periodEnd: Date
    public var memberCount: StatisticalMetricValue
    public var meanViewCount: StatisticalMetricValue?
    public var meanShareCount: StatisticalMetricValue?
    public var messageCount: StatisticalMetricValue?
    public var viewerCount: StatisticalMetricValue?
    public var senderCount: StatisticalMetricValue?
    public var enabledNotificationsPercentage: Double
    public var charts: [StatisticalChartSeries]

    public init(
        isChannel: Bool,
        periodStart: Date,
        periodEnd: Date,
        memberCount: StatisticalMetricValue,
        meanViewCount: StatisticalMetricValue? = nil,
        meanShareCount: StatisticalMetricValue? = nil,
        messageCount: StatisticalMetricValue? = nil,
        viewerCount: StatisticalMetricValue? = nil,
        senderCount: StatisticalMetricValue? = nil,
        enabledNotificationsPercentage: Double = 0,
        charts: [StatisticalChartSeries] = []
    ) {
        self.isChannel = isChannel
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.memberCount = memberCount
        self.meanViewCount = meanViewCount
        self.meanShareCount = meanShareCount
        self.messageCount = messageCount
        self.viewerCount = viewerCount
        self.senderCount = senderCount
        self.enabledNotificationsPercentage = enabledNotificationsPercentage
        self.charts = charts
    }
}

/// Block element inside a Telegram Instant View article (`PageBlock`).
public enum InstantViewBlock: Identifiable, Hashable, Codable, Sendable {
    case title(id: Int, text: FormattedTextContent)
    case subtitle(id: Int, text: FormattedTextContent)
    case kicker(id: Int, text: FormattedTextContent)
    case authorDate(id: Int, author: String, publishDate: Date?)
    case header(id: Int, text: FormattedTextContent, level: Int)
    case paragraph(id: Int, text: FormattedTextContent)
    case blockquote(id: Int, text: FormattedTextContent, credit: FormattedTextContent)
    case preformatted(id: Int, code: String, language: String)
    case photo(id: Int, photo: PhotoAttachment, caption: FormattedTextContent)
    case list(id: Int, items: [FormattedTextContent], isOrdered: Bool)
    case table(id: Int, headers: [String], rows: [[FormattedTextContent]])
    case button(id: Int, text: String, url: String)
    case divider(id: Int)

    public var id: Int {
        switch self {
        case .title(let id, _),
             .subtitle(let id, _),
             .kicker(let id, _),
             .authorDate(let id, _, _),
             .header(let id, _, _),
             .paragraph(let id, _),
             .blockquote(let id, _, _),
             .preformatted(let id, _, _),
             .photo(let id, _, _),
             .list(let id, _, _),
             .table(let id, _, _),
             .button(let id, _, _),
             .divider(let id):
            id
        }
    }
}

/// Telegram Instant View reader document returned by TDLib `getWebPageInstantView`.
public struct InstantViewDocument: Hashable, Codable, Sendable {
    public var url: String
    public var viewCount: Int
    public var isRTL: Bool
    public var isFull: Bool
    public var blocks: [InstantViewBlock]

    public init(url: String, viewCount: Int = 0, isRTL: Bool = false, isFull: Bool = true, blocks: [InstantViewBlock]) {
        self.url = url
        self.viewCount = viewCount
        self.isRTL = isRTL
        self.isFull = isFull
        self.blocks = blocks
    }
}
