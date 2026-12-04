import Foundation

/// Active chat list filter in the sidebar (`chatListMain`, `chatListArchive`, or `chatListFolder`).
public enum ChatListSelection: Hashable, Codable, Identifiable, Sendable {
    case main
    case archive
    case folder(id: Int32)

    public var id: String {
        switch self {
        case .main: "main"
        case .archive: "archive"
        case .folder(let id): "folder-\(id)"
        }
    }
}

/// Optional quick category filter inside the Apple Messages-style sidebar filter menu.
public enum SidebarQuickFilter: String, CaseIterable, Hashable, Codable, Identifiable, Sendable {
    case all
    case unread
    case groups
    case channels

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All Messages"
        case .unread: "Unread"
        case .groups: "Groups"
        case .channels: "Channels"
        }
    }
}

/// User-configured Telegram Chat Folder received from TDLib `updateChatFolders`.
public struct ChatFolderItem: Identifiable, Hashable, Codable, Sendable {
    public var id: Int32
    public var title: String
    public var iconName: String
    public var colorId: Int32
    public var unreadCount: Int

    /// Compact formatted unread badge (`14.1K`, `20K`, `99`).
    public var formattedUnreadCount: String {
        DialogSummary.formatCompactCount(unreadCount)
    }

    /// Maps TDLib folder icon names (`All`, `Unread`, `Unmuted`, `Bots`, `Channels`, `Groups`, `Private`, to
    /// `Custom`, `Setup`, `Cat`, `Crown`, `Favorite`, `Flower`, `Game`, `Home`, `Love`, `Mask`, `Party`, `Sport`, `Study`.
    public var sfSymbolName: String {
        switch iconName {
        case "Unread": "envelope.badge"
        case "Unmuted": "bell"
        case "Bots": "cpu"
        case "Channels": "megaphone"
        case "Groups": "person.3"
        case "Private": "person"
        case "Favorite", "Love", "Like": "star"
        case "Work", "Trade": "briefcase"
        case "Study", "Book": "book"
        case "Travel", "Airplane": "airplane"
        case "Home": "house"
        case "Game": "gamecontroller"
        case "Sport": "figure.run"
        case "Palette": "paintpalette"
        case "Note": "note.text"
        default: "folder"
        }
    }

    public init(
        id: Int32,
        title: String,
        iconName: String = "Custom",
        colorId: Int32 = -1,
        unreadCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.iconName = iconName
        self.colorId = colorId
        self.unreadCount = unreadCount
    }
}

/// Full editable configuration of a Telegram Chat Folder (`chatFolder`) for `ChatFolderEditorSheet`.
public struct ChatFolderConfiguration: Identifiable, Hashable, Codable, Sendable {
    public var id: Int32?
    public var title: String
    public var iconName: String
    public var pinnedChatIds: [Int64]
    public var includedChatIds: [Int64]
    public var excludedChatIds: [Int64]
    public var excludeMuted: Bool
    public var excludeRead: Bool
    public var excludeArchived: Bool
    public var includeContacts: Bool
    public var includeNonContacts: Bool
    public var includeBots: Bool
    public var includeGroups: Bool
    public var includeChannels: Bool

    public init(
        id: Int32? = nil,
        title: String = "",
        iconName: String = "Custom",
        pinnedChatIds: [Int64] = [],
        includedChatIds: [Int64] = [],
        excludedChatIds: [Int64] = [],
        excludeMuted: Bool = false,
        excludeRead: Bool = false,
        excludeArchived: Bool = true,
        includeContacts: Bool = false,
        includeNonContacts: Bool = false,
        includeBots: Bool = false,
        includeGroups: Bool = false,
        includeChannels: Bool = false
    ) {
        self.id = id
        self.title = title
        self.iconName = iconName
        self.pinnedChatIds = pinnedChatIds
        self.includedChatIds = includedChatIds
        self.excludedChatIds = excludedChatIds
        self.excludeMuted = excludeMuted
        self.excludeRead = excludeRead
        self.excludeArchived = excludeArchived
        self.includeContacts = includeContacts
        self.includeNonContacts = includeNonContacts
        self.includeBots = includeBots
        self.includeGroups = includeGroups
        self.includeChannels = includeChannels
    }
}

/// Semantic category of a Telegram peer (`chatTypePrivate`, `chatTypeBasicGroup`, `chatTypeSupergroup`,
/// `chatTypeSecret`).
public enum PeerKind: String, Codable, Hashable, Sendable {
    case savedMessages
    case replies
    case direct
    case bot
    case basicGroup
    case supergroup
    case channel
    case secretChat

    public var isGroupOrChannel: Bool {
        switch self {
        case .basicGroup, .supergroup, .channel: true
        default: false
        }
    }
}

/// End-to-end encrypted Diffie-Hellman handshake lifecycle state (`secretChatStatePending` / `Ready` / `Closed`).
public enum SecretChatLifecycleState: Int, Hashable, Codable, Sendable {
    case ready = 0
    case pending = 1
    case closed = 2
}

/// Outbound message or sticker queued locally while a Secret Chat awaits peer Diffie-Hellman handshake
/// (`secretChatStatePending`).
public enum PendingSecretChatOutboxItem: Sendable {
    case text(tempId: Int64, text: String, replyToMessageId: Int64?, replyQuoteText: String?)
    case sticker(tempId: Int64, sticker: StickerItem, replyToMessageId: Int64?)

    public var tempId: Int64 {
        switch self {
        case .text(let id, _, _, _): id
        case .sticker(let id, _, _): id
        }
    }
}

/// Live presence, member count, or chat action status (`updateUserStatus` / `updateChatAction`).
public enum PresenceState: Hashable, Codable, Sendable {
    case online
    case lastSeenAt(Date)
    case recently(String)
    case action(String)
    case members(total: Int, online: Int)
    case subscribers(Int)
    case bot
    case savedMessages
    case offline

    /// Human-readable subtitle text suitable for conversation headers and the inspector.
    public var subtitle: String {
        switch self {
        case .online:
            return "online"
        case .lastSeenAt(let date):
            return "last seen \(date.formatted(.relative(presentation: .named)))"
        case .recently(let window):
            return "last seen \(window)"
        case .action(let description):
            return description
        case .members(let total, let online):
            let noun = total == 1 ? "member" : "members"
            if online > 0 {
                return "\(total.formatted()) \(noun), \(online.formatted()) online"
            } else {
                return "\(total.formatted()) \(noun)"
            }
        case .subscribers(let total):
            let noun = total == 1 ? "subscriber" : "subscribers"
            return "\(total.formatted()) \(noun)"
        case .bot:
            return "bot"
        case .savedMessages:
            return "cloud storage"
        case .offline:
            return "offline"
        }
    }

    /// Indicates whether an online badge dot should be displayed on the peer's avatar.
    public var isOnlineIndicatorVisible: Bool {
        if case .online = self { return true }
        return false
    }

    /// Indicates whether someone is actively typing, recording voice, or uploading media.
    public var isActiveChatAction: Bool {
        if case .action = self { return true }
        return false
    }
}

/// 7-slot Telegram peer fallback monogram color index (`abs(peerId) % 7`).
public enum PeerColorSlot: Int, Codable, CaseIterable, Hashable, Sendable {
    case red = 0
    case orange = 1
    case violet = 2
    case green = 3
    case cyan = 4
    case blue = 5
    case pink = 6

    public static func from(peerId: Int64) -> PeerColorSlot {
        let index = Int(abs(peerId % 7))
        return PeerColorSlot(rawValue: index) ?? .blue
    }
}

/// Reaction pill attached to a TDLib message (`messageReaction`).
public struct MessageReaction: Identifiable, Hashable, Codable, Sendable {
    public var emoji: String
    public var customEmojiId: Int64?
    public var count: Int
    public var isSelectedByMe: Bool

    public var id: String {
        if let customEmojiId {
            "custom-\(customEmojiId)"
        } else {
            emoji
        }
    }

    public init(emoji: String, customEmojiId: Int64? = nil, count: Int, isSelectedByMe: Bool = false) {
        self.emoji = emoji
        self.customEmojiId = customEmojiId
        self.count = count
        self.isSelectedByMe = isSelectedByMe
    }
}

/// Media size preference inside TDLib `linkPreviewOptions` (`tdesktop` WebPage preview controls).
public enum LinkPreviewMediaSizeMode: String, Codable, Hashable, Sendable {
    case automatic
    case large
    case small
}

/// Live composer link preview configuration (`linkPreviewOptions` in TDLib 1.8.71).
public struct ComposerLinkPreviewState: Equatable, Hashable, Codable, Sendable {
    public var detectedURLs: [String]
    public var selectedURL: String
    public var webPage: WebPagePreview?
    public var showAboveText: Bool
    public var mediaSizeMode: LinkPreviewMediaSizeMode
    public var isDisabled: Bool
    public var isLoading: Bool

    public init(
        detectedURLs: [String],
        selectedURL: String,
        webPage: WebPagePreview? = nil,
        showAboveText: Bool = false,
        mediaSizeMode: LinkPreviewMediaSizeMode = .automatic,
        isDisabled: Bool = false,
        isLoading: Bool = false
    ) {
        self.detectedURLs = detectedURLs
        self.selectedURL = selectedURL
        self.webPage = webPage
        self.showAboveText = showAboveText
        self.mediaSizeMode = mediaSizeMode
        self.isDisabled = isDisabled
        self.isLoading = isLoading
    }
}

/// Compact metadata describing a replied-to message inside a bubble or the composer bar /
/// (`messageReplyToMessage` `inputMessageReplyToExternalMessage`).
public struct ReplyPreview: Hashable, Codable, Sendable {
    public var chatId: Int64
    public var messageId: Int64
    public var senderName: String
    public var excerpt: String
    public var quoteText: String?
    public var quoteEntities: [TextEntitySpan]?
    public var externalSourceChatTitle: String?
    public var mediaBadge: String?
    public var thumbnailFileId: Int32?
    private var rawIsStoryReply: Bool?
    public var storyPosterChatId: Int64?
    public var storyId: Int32?

    public var isStoryReply: Bool {
        get { rawIsStoryReply ?? (storyId != nil && storyId != 0) }
        set { rawIsStoryReply = newValue ? true : nil }
    }

    public init(
        chatId: Int64,
        messageId: Int64,
        senderName: String,
        excerpt: String,
        quoteText: String? = nil,
        quoteEntities: [TextEntitySpan]? = nil,
        externalSourceChatTitle: String? = nil,
        mediaBadge: String? = nil,
        thumbnailFileId: Int32? = nil,
        isStoryReply: Bool = false,
        storyPosterChatId: Int64? = nil,
        storyId: Int32? = nil
    ) {
        self.chatId = chatId
        self.messageId = messageId
        self.senderName = senderName
        self.excerpt = excerpt
        let trimmedQuote = quoteText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.quoteText = trimmedQuote.isEmpty ? nil : trimmedQuote
        self.quoteEntities = (quoteEntities?.isEmpty == false) ? quoteEntities : nil
        let trimmedSource = externalSourceChatTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.externalSourceChatTitle = trimmedSource.isEmpty ? nil : trimmedSource
        self.mediaBadge = mediaBadge
        self.thumbnailFileId = thumbnailFileId
        self.rawIsStoryReply = isStoryReply ? true : nil
        self.storyPosterChatId = storyPosterChatId
        self.storyId = storyId
    }
}

/// Forwarded origin header (`messageForwardInfo`).
public struct ForwardOriginSummary: Hashable, Codable, Sendable {
    public var senderTitle: String
    public var fromChatId: Int64?
    public var fromMessageId: Int64?
    public var fromUserId: Int64?
    public var originalDate: Date

    public init(
        senderTitle: String,
        fromChatId: Int64? = nil,
        fromMessageId: Int64? = nil,
        fromUserId: Int64? = nil,
        originalDate: Date = .now
    ) {
        self.senderTitle = senderTitle
        self.fromChatId = fromChatId
        self.fromMessageId = fromMessageId
        self.fromUserId = fromUserId
        self.originalDate = originalDate
    }
}

/// Rich TDLib message content (`MessageContent`) discriminating every native media and service type.
public enum MessageContentPayload: Hashable, Codable, Sendable {
    case text(FormattedTextContent, webPage: WebPagePreview?)
    case photo(PhotoAttachment, caption: FormattedTextContent)
    case animation(AnimationAttachment, caption: FormattedTextContent)
    case sticker(StickerItem)
    case animatedEmoji(StickerItem, emoji: String)
    case video(VideoAttachment, caption: FormattedTextContent)
    case videoNote(VideoNoteAttachment)
    case voiceNote(VoiceNoteAttachment, caption: FormattedTextContent)
    case audio(AudioAttachment, caption: FormattedTextContent)
    case document(DocumentAttachment, caption: FormattedTextContent)
    case poll(PollAttachment)
    case location(latitude: Double, longitude: Double, horizontalAccuracy: Double, livePeriod: Int32, expiresIn: Int32 = 0)
    case venue(title: String, address: String, provider: String, latitude: Double, longitude: Double)
    case contact(phoneNumber: String, firstName: String, lastName: String, userId: Int64, vcard: String)
    case dice(emoji: String, value: Int32)
    case story(storySenderChatId: Int64, storyId: Int32, caption: String)
    case paidMedia(starCount: Int64, caption: FormattedTextContent)
    case game(title: String, description: String, photo: PhotoAttachment?)
    case giveaway(GiveawayAttachment)
    case gift(TelegramGiftAttachment)
    case checklist(ChecklistAttachment)
    case richMessage(blocks: [InstantViewBlock], isRTL: Bool, isFull: Bool)
    case call(isVideo: Bool, discardReason: String, durationSeconds: Int)
    case serviceEvent(String)
    case unsupported(typeName: String)

    /// `true` for text-only payloads that have no file upload to cancel.
    public var isPlainTextContent: Bool {
        switch self {
        case .text, .poll, .location, .venue, .contact, .dice, .checklist, .serviceEvent, .unsupported:
            true
        default:
            false
        }
    }

    /// Short media type badge shown in `DialogRowView` and reply previews (e.g. `"GIF"`, `"Photo"`, `"Voice message"`).
    public var sidebarMediaBadge: String? {
        switch self {
        case .text: nil
        case .photo: "Photo"
        case .animation: "GIF"
        case .sticker(let item): "\(item.emoji) Sticker".trimmingCharacters(in: .whitespaces)
        case .animatedEmoji(_, let emoji): emoji
        case .video: "Video"
        case .videoNote: "Video message"
        case .voiceNote: "Voice message"
        case .audio(let audio, _): audio.title.isEmpty ? "Audio" : audio.title
        case .document(let doc, _): doc.fileName
        case .poll(let poll): "📊 \(poll.question.text)"
        case .location(_, _, _, let livePeriod, _): livePeriod > 0 ? "📍 Live Location" : "📍 Location"
        case .venue(let title, _, _, _, _): title.isEmpty ? "📍 Venue" : "📍 \(title)"
        case .contact(_, let firstName, let lastName, _, _):
            "👤 \([firstName, lastName].filter { !$0.isEmpty }.joined(separator: " "))".trimmingCharacters(in: .whitespaces)
        case .dice(let emoji, _): emoji
        case .story: "✨ Story"
        case .paidMedia(let starCount, _): "⭐️ \(starCount) Stars"
        case .game(let title, _, _): title.isEmpty ? "🎮 Game" : "🎮 \(title)"
        case .giveaway(let ga): ga.isCompletedWinnersCard ? "🏆 Giveaway Winners" : "🎁 \(ga.prizeSummary)"
        case .gift(let gift): "🎁 \(gift.kindTitle)"
        case .checklist(let list): "☑️ \(list.title.text)"
        case .richMessage: nil
        case .call(let isVideo, _, _): isVideo ? "Video call" : "Voice call"
        case .serviceEvent: nil
        case .unsupported: nil
        }
    }

    /// Indicates whether the message should be rendered frameless without a standard chat bubble background.
    public var rendersFrameless: Bool {
        switch self {
        case .sticker, .animatedEmoji, .videoNote, .dice, .serviceEvent:
            true
        default:
            false
        }
    }
}

/// Outgoing TDLib message delivery state (`sendingState` + `lastReadOutboxMessageId`).
public enum DeliveryStatus: String, Codable, Hashable, Sendable {
    case sending
    case failed
    case sent
    case read
}

/// Interactive action triggered by a Telegram bot/channel inline keyboard button (`InlineKeyboardButtonType`).
public enum InlineButtonAction: Hashable, Codable, Sendable {
    case callback(dataBase64: String)
    case url(String)
    case webApp(url: String)
    case switchInline(query: String, inCurrentChat: Bool)
    case copyText(String)
}

/// Pre-send media item configured inside `PreSendMediaEditorSheet` (crop/rotate staged URL, HD `2560px`,
/// album grouping, document mode, spoiler, self-destruct timer).
public struct PreparedMediaSendItem: Hashable, Sendable {
    public let url: URL
    public let sendAsDocument: Bool
    public let sendInHighResolution: Bool
    public let groupAsAlbum: Bool
    public let hasSpoiler: Bool
    /// `nil` = normal, `0` = View Once (`messageSelfDestructTypeImmediately`), `> 0` = timer seconds
    /// (`messageSelfDestructTypeTimer`).
    public let selfDestructSeconds: Int?

    public init(
        url: URL,
        sendAsDocument: Bool = false,
        sendInHighResolution: Bool = true,
        groupAsAlbum: Bool = true,
        hasSpoiler: Bool = false,
        selfDestructSeconds: Int? = nil
    ) {
        self.url = url
        self.sendAsDocument = sendAsDocument
        self.sendInHighResolution = sendInHighResolution
        self.groupAsAlbum = groupAsAlbum
        self.hasSpoiler = hasSpoiler
        self.selfDestructSeconds = selfDestructSeconds
    }
}

/// Allowed Unicode or Custom Emoji reaction returned by TDLib `getMessageAvailableReactions`.
public struct AvailableReactionItem: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let emoji: String
    public let customEmojiId: Int64?
    public let needsPremium: Bool

    public init(
        id: String? = nil,
        emoji: String,
        customEmojiId: Int64? = nil,
        needsPremium: Bool = false
    ) {
        let validCustom = (customEmojiId ?? 0) != 0 ? customEmojiId : nil
        self.id = id ?? (validCustom.map { "custom-\($0)" } ?? emoji)
        self.emoji = emoji
        self.customEmojiId = validCustom
        self.needsPremium = needsPremium
    }
}

/// Real viewer (`messageViewer`) or reactor (`addedReaction`) entry for message context menu inspection.
public struct MessageInteractionActorItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let peerId: Int64
    public let isUser: Bool
    public let displayName: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let timestamp: Date?
    public let reactionEmoji: String?
    public let customEmojiId: Int64?

    public init(
        id: String,
        peerId: Int64,
        isUser: Bool,
        displayName: String,
        avatarFileId: Int32?,
        colorSlot: PeerColorSlot,
        timestamp: Date?,
        reactionEmoji: String?,
        customEmojiId: Int64?
    ) {
        self.id = id
        self.peerId = peerId
        self.isUser = isUser
        self.displayName = displayName
        self.avatarFileId = avatarFileId
        self.colorSlot = colorSlot
        self.timestamp = timestamp
        self.reactionEmoji = reactionEmoji
        self.customEmojiId = customEmojiId
    }
}

/// Configured bot menu button (`botMenuButton`) displayed beside the composer or inside the bot inspector.
public struct BotMenuButtonInfo: Equatable, Hashable, Codable, Sendable {
    public let text: String
    public let url: String?

    public init(text: String, url: String? = nil) {
        self.text = text
        self.url = url
    }
}

/// Active in-app Telegram Bot Mini Web App session (`openWebApp` / `getMainWebApp`).
public struct ActiveWebAppSession: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let chatId: Int64
    public let botUserId: Int64
    public let botTitle: String
    public let launchId: Int64
    public let url: URL

    public init(
        id: UUID = UUID(),
        chatId: Int64,
        botUserId: Int64,
        botTitle: String,
        launchId: Int64 = 0,
        url: URL
    ) {
        self.id = id
        self.chatId = chatId
        self.botUserId = botUserId
        self.botTitle = botTitle
        self.launchId = launchId
        self.url = url
    }
}

/// Single button inside a bot or channel message's `replyMarkupInlineKeyboard`.
public struct InlineKeyboardButtonItem: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var text: String
    public var action: InlineButtonAction
    public var iconCustomEmojiId: Int64?

    /// Indicates whether tapping this button opens an external URL (`↗` badge; Mini WebApps open in-app).
    public var opensExternalURL: Bool {
        switch action {
        case .url: true
        default: false
        }
    }

    /// Indicates whether tapping this button launches an in-app Telegram Mini Web App.
    public var isWebAppAction: Bool {
        if case .webApp = action { return true }
        return false
    }

    /// Indicates whether tapping this button copies text to the clipboard (`⧉` badge).
    public var isCopyAction: Bool {
        if case .copyText = action { return true }
        return false
    }

    public init(
        id: String,
        text: String,
        action: InlineButtonAction,
        iconCustomEmojiId: Int64? = nil
    ) {
        self.id = id
        self.text = text
        self.action = action
        self.iconCustomEmojiId = (iconCustomEmojiId ?? 0) != 0 ? iconCustomEmojiId : nil
    }
}

/// Persistent or one-time custom bot reply keyboard (`replyMarkupShowKeyboard`).
public struct ReplyKeyboardMarkup: Hashable, Codable, Sendable {
    public var rows: [[String]]
    public var isOneTime: Bool
    public var placeholder: String?

    public init(rows: [[String]], isOneTime: Bool = false, placeholder: String? = nil) {
        self.rows = rows
        self.isOneTime = isOneTime
        self.placeholder = placeholder
    }
}

/// Role badge category for group/supergroup senders (`tdesktop` `HistoryView::Message::BadgeRole`).
public enum SenderRoleBadgeKind: String, Codable, Hashable, Sendable {
    case owner
    case admin
    case memberTag
}

/// Single real TDLib message (`message`) inside a conversation history.
public struct ChatMessage: Identifiable, Hashable, Codable, Sendable {
    public var id: Int64
    public var chatId: Int64
    public var senderUserId: Int64?
    public var senderChatId: Int64?
    public var senderName: String
    public var senderAvatarFileId: Int32?
    public var senderColorSlot: PeerColorSlot
    public var senderCustomTitle: String?
    public var senderRoleBadgeKind: SenderRoleBadgeKind?
    public var isOutgoing: Bool
    public var isChannelPost: Bool
    public var content: MessageContentPayload
    public var formattedText: FormattedTextContent
    public var timestamp: Date
    public var editedAt: Date?
    public var isPinned: Bool
    public var canBeEdited: Bool
    public var canBeForwarded: Bool
    public var canBeDeletedOnlyForSelf: Bool
    public var canBeDeletedForAllUsers: Bool
    public var mediaAlbumId: Int64
    public var replyToMessageId: Int64?
    public var replyPreview: ReplyPreview?
    public var forwardInfo: ForwardOriginSummary?
    public var reactions: [MessageReaction]
    public var deliveryStatus: DeliveryStatus
    public var viewsCount: Int?
    public var replyThreadCount: Int?
    public var forumTopicId: Int64?
    public var forumTopicName: String?
    /// `true` for `messageInvoice` posts, which can be paid from the bubble.
    public var isInvoiceMessage: Bool?

    // Optional backing storage keeps sizeof(ChatMessage) compact and preserves 100% Codable backward compatibility
    private var rawInlineKeyboardRows: [[InlineKeyboardButtonItem]]?
    private var rawReplyCommentCount: Int?
    private var rawCanGetMessageThread: Bool?
    private var rawRecentReplierPeerIds: [Int64]?
    public var senderEmojiStatusId: Int64?
    private var rawSenderIsPremium: Bool?
    public var stableClientId: Int64?
    public var viaBotUsername: String?
    /// `0` = View Once (`messageSelfDestructTypeImmediately`), `> 0` = timer seconds (`messageSelfDestructTypeTimer`).
    public var selfDestructSeconds: Int?
    /// Live remaining countdown in seconds once opened (`message.self_destruct_in`).
    public var selfDestructIn: Double?
    /// `true` once TDLib converts the content into `messageExpiredPhoto` / `messageExpiredVideo`.
    public var isExpiredSelfDestruct: Bool?
    private var rawShowLinkPreviewAboveText: Bool?
    private var rawForceSmallLinkPreviewMedia: Bool?
    private var rawForceLargeLinkPreviewMedia: Bool?
    public var effectId: Int64?

    // Precomputed layout & cluster metadata (zero O(N) neighbor scans or DateFormatters in SwiftUI `body`)
    public var isFirstInGroup: Bool
    public var isLastInGroup: Bool
    public var showsDateHeader: String?
    public var formattedTimeShort: String
    public var isLatestOutgoingInChat: Bool

    /// Whether `link_preview_options.show_above_text` is enabled on this message (`tdesktop` WebPage above text).
    public var showLinkPreviewAboveText: Bool {
        get { rawShowLinkPreviewAboveText ?? false }
        set { rawShowLinkPreviewAboveText = newValue ? true : nil }
    }

    /// Whether `link_preview_options.force_small_media` was explicitly requested on this message.
    public var forceSmallLinkPreviewMedia: Bool {
        get { rawForceSmallLinkPreviewMedia ?? false }
        set { rawForceSmallLinkPreviewMedia = newValue ? true : nil }
    }

    /// Whether `link_preview_options.force_large_media` was explicitly requested on this message.
    public var forceLargeLinkPreviewMedia: Bool {
        get { rawForceLargeLinkPreviewMedia ?? false }
        set { rawForceLargeLinkPreviewMedia = newValue ? true : nil }
    }

    /// Stable SwiftUI timeline identity preserved across `optimistic negative ID -> confirmed server message.id` swaps.
    public var stableRenderIdentity: Int64 {
        stableClientId ?? id
    }

    /// Whether the message sender has Telegram Premium (`usersById[senderUserId]?.isPremium`).
    public var senderIsPremium: Bool {
        get { rawSenderIsPremium ?? false }
        set { rawSenderIsPremium = newValue ? true : nil }
    }

    /// Up to 3 recent replier peer IDs (`user_id` or `chat_id`) for channel post comment mini-avatars (`5 comments ›`).
    public var recentReplierPeerIds: [Int64] {
        get { rawRecentReplierPeerIds ?? [] }
        set { rawRecentReplierPeerIds = newValue.isEmpty ? nil : newValue }
    }

    /// Bot or channel inline keyboard rows (`replyMarkupInlineKeyboard`).
    public var inlineKeyboardRows: [[InlineKeyboardButtonItem]] {
        get { rawInlineKeyboardRows ?? [] }
        set { rawInlineKeyboardRows = newValue.isEmpty ? nil : newValue }
    }

    /// Number of linked discussion comments or thread replies (`interaction_info.reply_info.reply_count`).
    public var replyCommentCount: Int {
        get { rawReplyCommentCount ?? (replyThreadCount ?? 0) }
        set { rawReplyCommentCount = newValue > 0 ? newValue : nil }
    }

    /// Indicates whether `getMessageThreadHistory` / linked discussion comments are available on this message.
    public var canGetMessageThread: Bool {
        get { rawCanGetMessageThread ?? false }
        set { rawCanGetMessageThread = newValue ? true : nil }
    }

    /// Compact formatted view counter (`14.1K`, `20K`, `999`) for channel posts.
    public var formattedViewsCount: String {
        DialogSummary.formatCompactCount(viewsCount ?? 0)
    }

    /// Plain text or caption convenience string.
    public var text: String {
        formattedText.text
    }

    public init(
        id: Int64,
        chatId: Int64,
        senderUserId: Int64? = nil,
        senderChatId: Int64? = nil,
        senderName: String,
        senderAvatarFileId: Int32? = nil,
        senderColorSlot: PeerColorSlot = .blue,
        senderCustomTitle: String? = nil,
        senderRoleBadgeKind: SenderRoleBadgeKind? = nil,
        senderEmojiStatusId: Int64? = nil,
        senderIsPremium: Bool = false,
        isOutgoing: Bool,
        isChannelPost: Bool = false,
        content: MessageContentPayload,
        formattedText: FormattedTextContent = .empty,
        timestamp: Date,
        editedAt: Date? = nil,
        isPinned: Bool = false,
        canBeEdited: Bool = false,
        canBeForwarded: Bool = true,
        canBeDeletedOnlyForSelf: Bool = true,
        canBeDeletedForAllUsers: Bool = false,
        mediaAlbumId: Int64 = 0,
        replyToMessageId: Int64? = nil,
        replyPreview: ReplyPreview? = nil,
        forwardInfo: ForwardOriginSummary? = nil,
        reactions: [MessageReaction] = [],
        deliveryStatus: DeliveryStatus = .sent,
        viewsCount: Int? = nil,
        replyThreadCount: Int? = nil,
        forumTopicId: Int64? = nil,
        forumTopicName: String? = nil,
        inlineKeyboardRows: [[InlineKeyboardButtonItem]] = [],
        replyCommentCount: Int? = nil,
        canGetMessageThread: Bool = false,
        recentReplierPeerIds: [Int64] = [],
        stableClientId: Int64? = nil,
        viaBotUsername: String? = nil,
        selfDestructSeconds: Int? = nil,
        selfDestructIn: Double? = nil,
        isExpiredSelfDestruct: Bool? = nil,
        isFirstInGroup: Bool = true,
        isLastInGroup: Bool = true,
        showsDateHeader: String? = nil,
        formattedTimeShort: String = "",
        isLatestOutgoingInChat: Bool = false
    ) {
        self.id = id
        self.chatId = chatId
        self.senderUserId = senderUserId
        self.senderChatId = senderChatId
        self.senderName = senderName
        self.senderAvatarFileId = senderAvatarFileId
        self.senderColorSlot = senderColorSlot
        self.senderCustomTitle = senderCustomTitle
        self.senderRoleBadgeKind = senderRoleBadgeKind
        self.senderEmojiStatusId = (senderEmojiStatusId ?? 0) != 0 ? senderEmojiStatusId : nil
        self.rawSenderIsPremium = senderIsPremium ? true : nil
        self.isOutgoing = isOutgoing
        self.isChannelPost = isChannelPost
        self.content = content
        self.formattedText = formattedText
        self.timestamp = timestamp
        self.editedAt = editedAt
        self.isPinned = isPinned
        self.canBeEdited = canBeEdited
        self.canBeForwarded = canBeForwarded
        self.canBeDeletedOnlyForSelf = canBeDeletedOnlyForSelf
        self.canBeDeletedForAllUsers = canBeDeletedForAllUsers
        self.mediaAlbumId = mediaAlbumId
        self.replyToMessageId = replyToMessageId
        self.replyPreview = replyPreview
        self.forwardInfo = forwardInfo
        self.reactions = reactions
        self.deliveryStatus = deliveryStatus
        self.viewsCount = viewsCount
        self.replyThreadCount = replyThreadCount
        self.forumTopicId = forumTopicId
        self.forumTopicName = forumTopicName
        self.rawInlineKeyboardRows = inlineKeyboardRows.isEmpty ? nil : inlineKeyboardRows
        let resolvedComments = replyCommentCount ?? replyThreadCount ?? 0
        self.rawReplyCommentCount = resolvedComments > 0 ? resolvedComments : nil
        self.rawCanGetMessageThread = canGetMessageThread ? true : nil
        self.rawRecentReplierPeerIds = recentReplierPeerIds.isEmpty ? nil : recentReplierPeerIds
        self.stableClientId = stableClientId
        let cleanVia = viaBotUsername?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.viaBotUsername = cleanVia.isEmpty ? nil : cleanVia
        self.selfDestructSeconds = selfDestructSeconds
        self.selfDestructIn = selfDestructIn
        self.isExpiredSelfDestruct = isExpiredSelfDestruct
        self.isFirstInGroup = isFirstInGroup
        self.isLastInGroup = isLastInGroup
        self.showsDateHeader = showsDateHeader
        self.formattedTimeShort = formattedTimeShort
        self.isLatestOutgoingInChat = isLatestOutgoingInChat
    }
}

/// Forum topic summary inside a Telegram Forum Supergroup (`forumTopic` / `forumTopicInfo`).
public struct ForumTopicSummary: Identifiable, Hashable, Codable, Sendable {
    public var id: Int64
    public var name: String
    public var iconColorRGB: Int32
    public var customEmojiId: Int64
    public var isGeneral: Bool
    public var isPinned: Bool
    public var isClosed: Bool
    public var order: Int64
    public var unreadCount: Int
    public var formattedUnreadCount: String
    public var lastMessagePreview: String

    public init(
        id: Int64,
        name: String,
        iconColorRGB: Int32 = 0x6FB9F0,
        customEmojiId: Int64 = 0,
        isGeneral: Bool = false,
        isPinned: Bool = false,
        isClosed: Bool = false,
        order: Int64 = 0,
        unreadCount: Int = 0,
        formattedUnreadCount: String? = nil,
        lastMessagePreview: String = ""
    ) {
        self.id = id
        self.name = name
        self.iconColorRGB = iconColorRGB
        self.customEmojiId = customEmojiId
        self.isGeneral = isGeneral
        self.isPinned = isPinned
        self.isClosed = isClosed
        self.order = order
        self.unreadCount = unreadCount
        self.formattedUnreadCount = formattedUnreadCount ?? DialogSummary.formatCompactCount(unreadCount)
        self.lastMessagePreview = lastMessagePreview
    }
}

/// Placement position of a chat inside a TDLib chat list (`chatPosition`).
public struct ChatListPositionEntry: Hashable, Codable, Sendable {
    public var list: ChatListSelection
    public var order: Int64
    public var isPinned: Bool

    public init(list: ChatListSelection, order: Int64, isPinned: Bool) {
        self.list = list
        self.order = order
        self.isPinned = isPinned
    }
}

/// Active story ring indicator shown around peer avatars in the chat list (`tdesktop` `Dialogs::Stories::Content`).
public enum ActiveStoryRingState: Int, Codable, Hashable, Sendable {
    case none = 0
    case read = 1
    case unread = 2
    case closeFriends = 3
    case live = 4
}

/// Real TDLib conversation summary (`chat`) for the sidebar, folders, archive, MenuBarExtra, and Quick Switcher.
public struct DialogSummary: Identifiable, Hashable, Codable, Sendable {
    public var id: Int64
    public var peerId: Int64
    public var supergroupId: Int64?
    public var basicGroupId: Int64?
    public var title: String
    public var handle: String
    public var kind: PeerKind
    public var isForum: Bool
    public var avatarFileId: Int32?
    public var avatarLocalURL: URL?
    public var avatarMinithumbnail: MinithumbnailData?
    public var avatarInitials: String
    public var colorSlot: PeerColorSlot
    public var presence: PresenceState
    public var unreadCount: Int
    public var formattedUnreadCount: String
    public var unreadMentionCount: Int
    public var unreadReactionCount: Int
    public var isMarkedAsUnread: Bool
    public var lastReadInboxMessageId: Int64
    public var lastReadOutboxMessageId: Int64
    public var positions: [ChatListPositionEntry]
    public var isMuted: Bool
    public var isVerified: Bool
    public var isPremium: Bool
    public var isScam: Bool
    public var isFake: Bool
    public var draftText: String
    public var draftReplyToMessageId: Int64?
    public var lastMessageId: Int64?
    public var lastMessagePreview: String
    public var lastMessageMediaBadge: String?
    public var lastSenderPrefix: String?
    public var lastMessageIsOutgoing: Bool
    public var lastMessageDeliveryStatus: DeliveryStatus?
    public var lastActivityAt: Date
    public var formattedLastActivity: String

    // Optional backing storage preserves 100% Codable compatibility with existing workspace snapshots
    private var rawCanSendMessages: Bool?
    private var rawIsMember: Bool?
    private var rawSlowModeDelaySeconds: Int?
    private var rawHasLinkedDiscussion: Bool?
    public var linkedDiscussionChatId: Int64?
    public var emojiStatusCustomEmojiId: Int64?
    private var rawHasMainWebApp: Bool?
    private var rawBotActiveUserCount: Int?
    public var botMenuButton: BotMenuButtonInfo?
    private var rawLastMessageCustomEmojiIds: [Int64]?
    private var rawHasScheduledMessages: Bool?
    public var activeGroupCallId: Int32?
    public var secretChatId: Int32?
    private var rawSecretChatState: Int?
    private var rawActiveStoryRingState: Int?
    private var rawStorySegmentTotal: Int?
    private var rawStorySegmentUnread: Int?
    private var rawHasAnimatedAvatar: Bool?
    public var animatedAvatarFileId: Int32?

    /// Total active story segment count for `PaintOutlineSegments` (`dialogs_row.cpp:564`).
    public var storySegmentTotal: Int {
        get { max(rawStorySegmentTotal ?? (activeStoryState == .none ? 0 : 1), activeStoryState == .none ? 0 : 1) }
        set { rawStorySegmentTotal = newValue > 1 ? newValue : nil }
    }

    /// Unread story segment count for `PaintOutlineSegments` (`dialogs_row.cpp:569`).
    public var storySegmentUnread: Int {
        get {
            if let explicit = rawStorySegmentUnread { return explicit }
            switch activeStoryState {
            case .unread, .closeFriends, .live: return max(1, storySegmentTotal)
            case .read, .none: return 0
            }
        }
        set { rawStorySegmentUnread = newValue > 0 ? newValue : nil }
    }

    /// Live Diffie-Hellman lifecycle state of a Secret Chat (`pending` / `ready` / `closed`).
    public var secretChatState: SecretChatLifecycleState {
        get { rawSecretChatState.flatMap(SecretChatLifecycleState.init(rawValue:)) ?? .ready }
        set { rawSecretChatState = (newValue == .ready) ? nil : newValue.rawValue }
    }

    /// Story ring state displayed around the conversation's avatar in `DialogRowView` (`tdesktop`).
    public var activeStoryState: ActiveStoryRingState {
        get { rawActiveStoryRingState.flatMap(ActiveStoryRingState.init(rawValue:)) ?? .none }
        set { rawActiveStoryRingState = (newValue == .none) ? nil : newValue.rawValue }
    }

    /// Whether this peer's profile photo has an animated MP4 video loop (`chatPhotoInfo.has_animation`).
    public var hasAnimatedAvatar: Bool {
        get { rawHasAnimatedAvatar ?? ((animatedAvatarFileId ?? 0) != 0) }
        set { rawHasAnimatedAvatar = newValue ? true : nil }
    }

    /// Whether TDLib reports pending scheduled messages in this conversation (`chat.has_scheduled_messages`).
    public var hasScheduledMessages: Bool {
        get { rawHasScheduledMessages ?? false }
        set { rawHasScheduledMessages = newValue ? true : nil }
    }

    /// Whether this bot chat configures a main Telegram Mini Web App (`Open` pill in sidebar & `Open App` in
    /// inspector).
    public var hasMainWebApp: Bool {
        get { rawHasMainWebApp ?? false }
        set { rawHasMainWebApp = newValue ? true : nil }
    }

    /// Monthly active user count for a bot (`2,971 monthly users`).
    public var botActiveUserCount: Int {
        get { rawBotActiveUserCount ?? 0 }
        set { rawBotActiveUserCount = newValue > 0 ? newValue : nil }
    }

    /// Human-readable monthly user count subtitle (`"2,971 monthly users"`) when `botActiveUserCount > 0`.
    public var formattedBotActiveUsers: String? {
        guard botActiveUserCount > 0 else { return nil }
        return "\(botActiveUserCount.formatted()) monthly users"
    }

    /// Custom emoji IDs embedded inside `last_message` for sidebar custom emoji preloading.
    public var lastMessageCustomEmojiIds: [Int64] {
        get { rawLastMessageCustomEmojiIds ?? [] }
        set { rawLastMessageCustomEmojiIds = newValue.isEmpty ? nil : newValue }
    }

    /// Whether the current user has permission to post messages in this chat/channel (`false` for subscriber
    /// broadcast channels or restricted chats).
    public var canSendMessages: Bool {
        get { rawCanSendMessages ?? true }
        set { rawCanSendMessages = newValue ? nil : false }
    }

    /// Whether the current user is an active member/subscriber (`status .= chatMemberStatusLeft`).
    public var isMember: Bool {
        get { rawIsMember ?? true }
        set { rawIsMember = newValue ? nil : false }
    }

    /// Active slow-mode interval in seconds (`0` when slow mode is disabled).
    public var slowModeDelaySeconds: Int {
        get { rawSlowModeDelaySeconds ?? 0 }
        set { rawSlowModeDelaySeconds = newValue > 0 ? newValue : nil }
    }

    /// Indicates whether a broadcast channel has a linked discussion supergroup (`supergroup.has_linked_chat`).
    public var hasLinkedDiscussion: Bool {
        get { rawHasLinkedDiscussion ?? ((linkedDiscussionChatId ?? 0) != 0) }
        set { rawHasLinkedDiscussion = newValue ? true : nil }
    }

    public var chatId: Int64 { id }

    /// Formats large Telegram unread counts compactly (`0` -> `""`, `999` -> `"999"`, `14120` -> `"14.1K"`, ->
    /// `19974` `"20K"`, `1250000` -> `"1.3M"`).
    public static func formatCompactCount(_ count: Int) -> String {
        guard count > 0 else { return "" }
        if count < 1_000 {
            return String(count)
        }
        if count < 99_950 {
            let tenths = Int((Double(count) / 100.0).rounded())
            if tenths >= 1000 {
                return "100K"
            }
            if tenths % 10 == 0 {
                return "\(tenths / 10)K"
            }
            return "\(tenths / 10).\(tenths % 10)K"
        }
        if count < 999_500 {
            let k = Int((Double(count) / 1_000.0).rounded())
            return "\(k)K"
        }
        let mTenths = Int((Double(count) / 100_000.0).rounded())
        if mTenths % 10 == 0 {
            return "\(mTenths / 10)M"
        }
        return "\(mTenths / 10).\(mTenths % 10)M"
    }

    /// Indicates whether the chat is pinned inside `list`.
    public func isPinned(in list: ChatListSelection) -> Bool {
        positions.first { $0.list == list }?.isPinned ?? false
    }

    /// Returns the 64-bit TDLib sort order inside `list` (`0` means not visible in that list).
    public func sortOrder(in list: ChatListSelection) -> Int64 {
        positions.first { $0.list == list }?.order ?? 0
    }

    /// Convenience check for pinned status in the main chat list.
    public var isPinnedInMain: Bool {
        isPinned(in: .main)
    }

    /// Convenience check indicating whether the chat currently lives in Archived Chats.
    public var isArchived: Bool {
        sortOrder(in: .archive) > 0
    }

    public init(
        id: Int64,
        peerId: Int64,
        supergroupId: Int64? = nil,
        basicGroupId: Int64? = nil,
        title: String,
        handle: String = "",
        kind: PeerKind,
        isForum: Bool = false,
        avatarFileId: Int32? = nil,
        avatarLocalURL: URL? = nil,
        avatarMinithumbnail: MinithumbnailData? = nil,
        avatarInitials: String,
        colorSlot: PeerColorSlot,
        presence: PresenceState = .offline,
        unreadCount: Int = 0,
        formattedUnreadCount: String? = nil,
        unreadMentionCount: Int = 0,
        unreadReactionCount: Int = 0,
        isMarkedAsUnread: Bool = false,
        lastReadInboxMessageId: Int64 = 0,
        lastReadOutboxMessageId: Int64 = 0,
        positions: [ChatListPositionEntry] = [],
        isMuted: Bool = false,
        isVerified: Bool = false,
        isPremium: Bool = false,
        isScam: Bool = false,
        isFake: Bool = false,
        draftText: String = "",
        draftReplyToMessageId: Int64? = nil,
        lastMessageId: Int64? = nil,
        lastMessagePreview: String = "",
        lastMessageMediaBadge: String? = nil,
        lastSenderPrefix: String? = nil,
        lastMessageIsOutgoing: Bool = false,
        lastMessageDeliveryStatus: DeliveryStatus? = nil,
        lastActivityAt: Date = .distantPast,
        formattedLastActivity: String = "",
        canSendMessages: Bool = true,
        isMember: Bool = true,
        slowModeDelaySeconds: Int = 0,
        hasLinkedDiscussion: Bool = false,
        linkedDiscussionChatId: Int64? = nil,
        emojiStatusCustomEmojiId: Int64? = nil,
        hasMainWebApp: Bool = false,
        botActiveUserCount: Int = 0,
        botMenuButton: BotMenuButtonInfo? = nil,
        lastMessageCustomEmojiIds: [Int64] = []
    ) {
        self.id = id
        self.peerId = peerId
        self.supergroupId = supergroupId
        self.basicGroupId = basicGroupId
        self.title = title
        self.handle = handle
        self.kind = kind
        self.isForum = isForum
        self.avatarFileId = avatarFileId
        self.avatarLocalURL = avatarLocalURL
        self.avatarMinithumbnail = avatarMinithumbnail
        self.avatarInitials = avatarInitials
        self.colorSlot = colorSlot
        self.presence = presence
        self.unreadCount = unreadCount
        self.formattedUnreadCount = formattedUnreadCount ?? Self.formatCompactCount(unreadCount)
        self.unreadMentionCount = unreadMentionCount
        self.unreadReactionCount = unreadReactionCount
        self.isMarkedAsUnread = isMarkedAsUnread
        self.lastReadInboxMessageId = lastReadInboxMessageId
        self.lastReadOutboxMessageId = lastReadOutboxMessageId
        self.positions = positions
        self.isMuted = isMuted
        self.isVerified = isVerified
        self.isPremium = isPremium
        self.isScam = isScam
        self.isFake = isFake
        self.draftText = draftText
        self.draftReplyToMessageId = draftReplyToMessageId
        self.lastMessageId = lastMessageId
        self.lastMessagePreview = lastMessagePreview
        self.lastMessageMediaBadge = lastMessageMediaBadge
        self.lastSenderPrefix = lastSenderPrefix
        self.lastMessageIsOutgoing = lastMessageIsOutgoing
        self.lastMessageDeliveryStatus = lastMessageDeliveryStatus
        self.lastActivityAt = lastActivityAt
        self.formattedLastActivity = formattedLastActivity
        self.rawCanSendMessages = canSendMessages ? nil : false
        self.rawIsMember = isMember ? nil : false
        self.rawSlowModeDelaySeconds = slowModeDelaySeconds > 0 ? slowModeDelaySeconds : nil
        self.rawHasLinkedDiscussion = (hasLinkedDiscussion || (linkedDiscussionChatId ?? 0) != 0) ? true : nil
        self.linkedDiscussionChatId = (linkedDiscussionChatId ?? 0) != 0 ? linkedDiscussionChatId : nil
        self.emojiStatusCustomEmojiId = (emojiStatusCustomEmojiId ?? 0) != 0 ? emojiStatusCustomEmojiId : nil
        self.rawHasMainWebApp = hasMainWebApp ? true : nil
        self.rawBotActiveUserCount = botActiveUserCount > 0 ? botActiveUserCount : nil
        self.botMenuButton = botMenuButton
        self.rawLastMessageCustomEmojiIds = lastMessageCustomEmojiIds.isEmpty ? nil : lastMessageCustomEmojiIds
    }
}

/// Semantic category driving `LiquidGlassToastBannerView` icon and accent tinting.
public enum GramgramToastKind: Equatable, Hashable, Sendable {
    case success
    case info
    case copied
    case muted(Bool)
    case botResponse
    case warning
    case error
}

/// Native macOS HIG alert payload for Telegram bot callback alerts (`show_alert: true` / bot response and
/// dialogs) errors.
public struct TelegramNativeAlert: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let message: String

    public init(id: UUID = UUID(), title: String, message: String) {
        self.id = id
        self.title = title
        self.message = message
    }
}

/// Transient workspace notification banner rendered in Apple Tahoe Liquid Glass.
public struct GramgramToast: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let subtitle: String?
    public let kind: GramgramToastKind

    public init(
        id: UUID = UUID(),
        title: String,
        subtitle: String? = nil,
        kind: GramgramToastKind = .info
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
    }
}
