import AppKit
import Foundation
import SwiftUI

// MARK: - Star Gifts, Collectible Gifts, Business Profile & Admin Models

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
    /// Owner-only actions reported by TDLib (`can_be_upgraded`, `can_be_transferred`).
    public var canBeUpgraded: Bool = false
    public var canBeTransferred: Bool = false
    /// Stars still to pay for the upgrade; `0` when it was prepaid by the sender.
    public var upgradeStarCount: Int64 = 0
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

// MARK: - GramgramStore Rich Profile, Star Gifts, Business, Admin & Utilities Engine

extension GramgramStore {

    // MARK: - Rich Peer Extras Hydration (Images 4, 5, 6 & #7)

    // MARK: - Standalone Peer Profile Bundle (`Contacts.app` + Full `ChatInspector` Parity Without Leaving Group Chat)

    public struct StandalonePeerProfileBundle {
        public let dialog: DialogSummary?
        public let user: TelegramUserProfile?
        public let fullInfo: PeerFullInfo?
        public let extras: ActiveRichPeerExtras?
        public let birthdayLabel: String?
    }

    /// Resolves or creates the 1-on-1 private `DialogSummary` in `dialogsById` **without** mutating `selectedChatId`.
    public func ensureSilentPrivateChatId(for userId: Int64) async -> Int64? {
        guard userId != 0 else { return nil }
        if let existing = dialogsById.values.first(where: { ($0.kind == .direct || $0.kind == .bot) && $0.peerId == userId }) {
            return existing.id
        }
        guard let chatJson = try? await engine.send([
            "@type": "createPrivateChat",
            "user_id": .int(userId),
            "force": false
        ]), let chatId = chatJson["id"].int64Value else {
            return nil
        }
        ingestChatWithoutRebuild(chatJson)
        return chatId
    }

    public func fetchStandalonePeerProfileBundle(userId: Int64) async -> StandalonePeerProfileBundle {
        guard userId != 0 else {
            return StandalonePeerProfileBundle(dialog: nil, user: nil, fullInfo: nil, extras: nil, birthdayLabel: nil)
        }

        if let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(userId)]),
           let parsedUser = TDLibMapper.parseUser(uJson)
        {
            harvestFilesRecursively(from: uJson)
            usersById[userId] = parsedUser
            if let avId = parsedUser.avatarFileId {
                downloadFile(fileId: avId, priority: 32)
            }
        }

        let dmChatId = await ensureSilentPrivateChatId(for: userId)
        if let dmChatId, let avId = dialogsById[dmChatId]?.avatarFileId {
            downloadFile(fileId: avId, priority: 32)
        }

        var birthdayString: String?
        var builtFullInfo: PeerFullInfo?
        var builtExtras = ActiveRichPeerExtras(
            chatId: dmChatId ?? userId,
            personalChannelChat: nil,
            profileAudioTitle: nil,
            profileAudioPerformer: nil,
            profileAudioFileId: nil,
            profileAudioDuration: 0,
            businessOpeningHoursSummary: nil,
            businessIsOpenNow: false,
            businessLocationAddress: nil,
            businessLatitude: nil,
            businessLongitude: nil,
            isContact: usersById[userId]?.isContact == true || usersById[userId]?.isBot == true,
            giftCount: 0,
            receivedGifts: [],
            groupsInCommonCount: 0,
            groupsInCommon: [],
            similarChats: [],
            boostStatus: nil,
            pendingJoinRequestsCount: 0,
            pendingJoinRequests: [],
            inviteLinks: [],
            autoDeleteTimeSeconds: 0,
            isAdminOrCreator: false
        )

        if let full = try? await engine.send(["@type": "getUserFullInfo", "user_id": .int(userId)]) {
            harvestFilesRecursively(from: full["photo"])
            harvestFilesRecursively(from: full["personal_photo"])
            if let animAvatarId = full["personal_photo"]["animation"]["file"]["id"].int32Value
                ?? full["photo"]["animation"]["file"]["id"].int32Value
                ?? full["photo"]["small_animation"]["file"]["id"].int32Value,
               animAvatarId > 0
            {
                downloadFile(fileId: animAvatarId, priority: 28)
                usersById[userId]?.animatedAvatarFileId = animAvatarId
                usersById[userId]?.hasAnimatedAvatar = true
                if let dmChatId, var d = dialogsById[dmChatId] {
                    d.animatedAvatarFileId = animAvatarId
                    d.hasAnimatedAvatar = true
                    dialogsById[dmChatId] = d
                }
            }

            let bio = full["bio"]["text"].stringValue ?? ""
            usersById[userId]?.bio = bio

            let bdate = full["birthdate"]
            if bdate != .null, let day = bdate["day"].intValue, let month = bdate["month"].intValue, day > 0, month > 0 {
                let year = bdate["year"].intValue ?? 0
                var comps = DateComponents()
                comps.day = day
                comps.month = month
                comps.year = year > 0 ? year : 2000
                if let date = Calendar.current.date(from: comps) {
                    let df = DateFormatter()
                    df.dateFormat = year > 0 ? "MMM d, yyyy" : "MMM d"
                    birthdayString = df.string(from: date)
                }
            }

            let commands: [BotCommandSummary] = (full["bot_info"]["commands"].arrayValue ?? []).compactMap { cmd in
                guard let c = cmd["command"].stringValue else { return nil }
                return BotCommandSummary(command: c, summary: cmd["description"].stringValue ?? "")
            }

            let rawMenu = full["bot_info"]["menu_button"]
            var parsedMenuButton: BotMenuButtonInfo?
            if rawMenu != .null {
                let menuText = rawMenu["text"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let rawMenuURL = rawMenu["url"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let menuURL = Self.sanitizeBotWebAppURLString(rawMenuURL)
                if !menuText.isEmpty || !menuURL.isEmpty {
                    parsedMenuButton = BotMenuButtonInfo(
                        text: menuText.isEmpty ? "Open App" : menuText,
                        url: menuURL.isEmpty ? nil : menuURL
                    )
                }
            }

            let u = usersById[userId]
            builtFullInfo = PeerFullInfo(
                chatId: dmChatId ?? userId,
                peerId: userId,
                bioOrDescription: bio,
                username: u?.username ?? "",
                phoneNumber: u?.phoneNumber ?? "",
                canCall: full["can_be_called"].boolValue ?? false,
                canVideoCall: full["supports_video_calls"].boolValue ?? false,
                isBlocked: full["block_list"] != .null,
                botCommands: commands,
                botMenuButton: parsedMenuButton,
                hasMainWebApp: u?.hasMainWebApp ?? false,
                botActiveUserCount: u?.botActiveUserCount ?? 0
            )

            builtExtras.giftCount = full["gift_count"].intValue ?? 0
            builtExtras.groupsInCommonCount = full["group_in_common_count"].intValue ?? 0
            if let personalChatId = full["personal_chat_id"].int64Value, personalChatId != 0 {
                if dialogsById[personalChatId] == nil,
                   let pChat = try? await engine.send(["@type": "getChat", "chat_id": .int(personalChatId)])
                {
                    ingestChatWithoutRebuild(pChat)
                }
                builtExtras.personalChannelChat = dialogsById[personalChatId]
                if let avId = builtExtras.personalChannelChat?.avatarFileId {
                    downloadFile(fileId: avId, priority: 28)
                }
            }

            let audioNode = full["first_profile_audio"]
            if audioNode != .null, let afid = audioNode["audio"]["id"].int32Value, afid != 0 {
                builtExtras.profileAudioFileId = afid
                builtExtras.profileAudioTitle = audioNode["title"].stringValue ?? audioNode["file_name"].stringValue ?? "Audio"
                builtExtras.profileAudioPerformer = audioNode["performer"].stringValue
                builtExtras.profileAudioDuration = audioNode["duration"].intValue ?? 0
            }

            let biz = full["business_info"]
            if biz != .null {
                let loc = biz["location"]
                if loc != .null, let addr = loc["address"].stringValue, !addr.isEmpty {
                    builtExtras.businessLocationAddress = addr
                    builtExtras.businessLatitude = loc["location"]["latitude"].doubleValue
                    builtExtras.businessLongitude = loc["location"]["longitude"].doubleValue
                }
                let hours = biz["opening_hours"]
                if hours != .null, let intervals = hours["opening_hours"].arrayValue, !intervals.isEmpty {
                    let firstStart = intervals.first?["start_minute"].intValue ?? 0
                    let firstEnd = intervals.first?["end_minute"].intValue ?? 0
                    if firstEnd - firstStart >= 1439 {
                        builtExtras.businessOpeningHoursSummary = "open 24 hours"
                        builtExtras.businessIsOpenNow = true
                    } else {
                        let sh = (firstStart % 1440) / 60
                        let sm = firstStart % 60
                        let eh = (firstEnd % 1440) / 60
                        let em = firstEnd % 60
                        builtExtras.businessOpeningHoursSummary = String(format: "%02d:%02d – %02d:%02d", sh, sm, eh, em)
                        builtExtras.businessIsOpenNow = true
                    }
                }
            }
        }

        // Received Star Gifts
        let ownerTitle = usersById[userId]?.fullName ?? "User"
        if let giftsResp = try? await engine.send([
            "@type": "getReceivedGifts",
            "owner_id": ["@type": "messageSenderUser", "user_id": .int(userId)],
            "offset": "",
            "limit": 18
        ]) {
            let parsedGifts = Self.parseReceivedGiftsResponse(giftsResp, defaultOwnerName: ownerTitle)
            builtExtras.receivedGifts = parsedGifts
            if let total = giftsResp["total_count"].intValue, total > builtExtras.giftCount {
                builtExtras.giftCount = total
            }
            for g in parsedGifts.prefix(8) {
                if let st = g.sticker {
                    if let thumbId = st.thumbnailFileId, thumbId != 0 {
                        downloadFile(fileId: thumbId, priority: 24)
                    } else if st.fileId != 0 {
                        downloadFile(fileId: st.fileId, priority: 18)
                    }
                }
            }
        }

        // Groups in Common
        if builtExtras.groupsInCommonCount > 0,
           let commonResp = try? await engine.send([
               "@type": "getGroupsInCommon",
               "user_id": .int(userId),
               "offset_chat_id": 0,
               "limit": 20
           ])
        {
            var commonDialogs: [DialogSummary] = []
            for cid in (commonResp["chat_ids"].arrayValue?.compactMap(\.int64Value) ?? []) {
                if dialogsById[cid] == nil,
                   let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)])
                {
                    ingestChatWithoutRebuild(cJson)
                }
                if let d = dialogsById[cid] {
                    if d.avatarLocalURL == nil, let avId = d.avatarFileId {
                        downloadFile(fileId: avId, priority: 28)
                    }
                    commonDialogs.append(d)
                }
            }
            builtExtras.groupsInCommon = commonDialogs
        }

        return StandalonePeerProfileBundle(
            dialog: dmChatId.flatMap { dialogsById[$0] },
            user: usersById[userId],
            fullInfo: builtFullInfo,
            extras: builtExtras,
            birthdayLabel: birthdayString
        )
    }

    /// Loads shared media (`Media`, `GIFs`, `Files`, `Links`, `Voice`) for a standalone profile modal without
    /// mutating `sharedMediaMessages`.
    public func fetchStandaloneSharedMedia(chatId: Int64, filter: SharedMediaFilter) async -> [ChatMessage] {
        guard chatId != 0,
              let resp = try? await engine.send([
                  "@type": "searchChatMessages",
                  "chat_id": .int(chatId),
                  "query": "",
                  "from_message_id": 0,
                  "offset": 0,
                  "limit": 48,
                  "filter": ["@type": .string(filter.tdlibFilterType)]
              ])
        else {
            return []
        }
        let parsed = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        for item in parsed.prefix(24) {
            switch item.content {
            case .photo(let p, _):
                if let preview = p.previewVariant { downloadFile(fileId: preview.fileId, priority: 22) }
            case .video(let v, _):
                if let tid = v.thumbnailFileId { downloadFile(fileId: tid, priority: 22) }
            case .animation(let a, _):
                if let tid = a.thumbnailFileId { downloadFile(fileId: tid, priority: 22) }
            default:
                break
            }
        }
        return parsed.sorted { $0.timestamp > $1.timestamp }
    }

    /// Fetches recent messages sent by `userId` inside `groupChatId` (`searchChatMessages` with `sender_id`).
    public func fetchMemberMessagesInChat(groupChatId: Int64, userId: Int64) async -> [ChatMessage] {
        guard groupChatId != 0, userId != 0,
              let resp = try? await engine.send([
                  "@type": "searchChatMessages",
                  "chat_id": .int(groupChatId),
                  "query": "",
                  "sender_id": ["@type": "messageSenderUser", "user_id": .int(userId)],
                  "from_message_id": 0,
                  "offset": 0,
                  "limit": 30,
                  "filter": .null
              ])
        else {
            return []
        }
        return (resp["messages"].arrayValue ?? [])
            .compactMap { parseMessage($0) }
            .sorted { $0.timestamp > $1.timestamp }
    }

    public func loadRichPeerExtras(for chatId: Int64) async {
        guard let dialog = dialogsById[chatId] else { return }

        var chatJson: TDJSON = .null
        if let fetchedChat = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
            chatJson = fetchedChat
        }

        let autoDeleteSec = chatJson["message_auto_delete_time"].intValue ?? 0
        let pendingReqsCount = chatJson["pending_join_requests"]["total_count"].intValue ?? 0

        var extras = ActiveRichPeerExtras(
            chatId: chatId,
            personalChannelChat: nil,
            profileAudioTitle: nil,
            profileAudioPerformer: nil,
            profileAudioFileId: nil,
            profileAudioDuration: 0,
            businessOpeningHoursSummary: nil,
            businessIsOpenNow: false,
            businessLocationAddress: nil,
            businessLatitude: nil,
            businessLongitude: nil,
            isContact: true,
            giftCount: 0,
            receivedGifts: [],
            groupsInCommonCount: 0,
            groupsInCommon: [],
            similarChats: [],
            boostStatus: nil,
            pendingJoinRequestsCount: pendingReqsCount,
            pendingJoinRequests: [],
            inviteLinks: [],
            autoDeleteTimeSeconds: autoDeleteSec,
            isAdminOrCreator: false
        )

        // Direct User / Bot Full Info (``: Personal Channel, Profile Music, Business Hours/Location, Gifts, Groups in Common)
        if (dialog.kind == .direct || dialog.kind == .bot), dialog.peerId != 0 {
            let userId = dialog.peerId
            var userJsonRaw: TDJSON = .null
            if let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(userId)]) {
                userJsonRaw = uJson
                if let uProfile = TDLibMapper.parseUser(uJson) {
                    usersById[userId] = uProfile
                    extras.isContact = uProfile.isContact || uProfile.isBot || userId == currentUser?.id
                }
                if uJson["type"].typeName == "userTypeBot" {
                    extras.botCanBeEdited = uJson["type"]["can_be_edited"].boolValue ?? false
                    extras.botCanJoinGroups = uJson["type"]["can_join_groups"].boolValue ?? true
                }
            }

            if let full = try? await engine.send(["@type": "getUserFullInfo", "user_id": .int(userId)]) {
                extras.giftCount = full["gift_count"].intValue
                    ?? full[" incoming_paid_message_star_count"].intValue
                    ?? 0
                extras.groupsInCommonCount = full["group_in_common_count"].intValue ?? 0

                let botInfoNode = full["bot_info"]
                if botInfoNode != .null {
                    if botInfoNode["can_be_edited"].boolValue == true {
                        extras.botCanBeEdited = true
                    }
                    extras.botShortDescription = botInfoNode["short_description"].stringValue ?? ""
                    extras.botDescription = botInfoNode["description"].stringValue ?? ""
                    extras.botPrivacyPolicyUrl = botInfoNode["privacy_policy_url"].stringValue.flatMap { $0.isEmpty ? nil : $0 }
                    extras.botAffiliateProgramActive = (botInfoNode["affiliate_program"] != .null)
                    extras.botEditCommandsLink = botInfoNode["edit_commands_link"]["url"].stringValue
                        ?? botInfoNode["edit_commands_link"].stringValue
                    extras.botEditSettingsLink = botInfoNode["edit_settings_link"]["url"].stringValue
                        ?? botInfoNode["edit_settings_link"].stringValue
                    if extras.botEditSettingsLink != nil || extras.botEditCommandsLink != nil {
                        extras.botCanBeEdited = true
                    }
                }
                if dialog.kind == .bot && !extras.botCanBeEdited {
                    // Authoritative TDLib ownership check: `getBotName` succeeds ONLY if current user owns/manages the bot.
                    if (try? await engine.send([
                        "@type": "getBotName",
                        "bot_user_id": .int(userId),
                        "language_code": ""
                    ])) != nil {
                        extras.botCanBeEdited = true
                    }
                }
                let _ = userJsonRaw

                // Personal Channel (`personal_chat_id` in .)
                if let personalChatId = full["personal_chat_id"].int64Value, personalChatId != 0 {
                    if dialogsById[personalChatId] == nil,
                       let pChat = try? await engine.send(["@type": "getChat", "chat_id": .int(personalChatId)])
                    {
                        ingestChatWithoutRebuild(pChat)
                    }
                    extras.personalChannelChat = dialogsById[personalChatId]
                }

                // Profile Music (`first_profile_audio` in .)
                let audioNode = full["first_profile_audio"]
                if audioNode != .null, let afid = audioNode["audio"]["id"].int32Value, afid != 0 {
                    extras.profileAudioFileId = afid
                    extras.profileAudioTitle = audioNode["title"].stringValue ?? audioNode["file_name"].stringValue ?? "Audio"
                    extras.profileAudioPerformer = audioNode["performer"].stringValue
                    extras.profileAudioDuration = audioNode["duration"].intValue ?? 0
                }

                // Business Hours & Business Location (`business_info` in .)
                let biz = full["business_info"]
                if biz != .null {
                    let loc = biz["location"]
                    if loc != .null, let addr = loc["address"].stringValue, !addr.isEmpty {
                        extras.businessLocationAddress = addr
                        extras.businessLatitude = loc["location"]["latitude"].doubleValue
                        extras.businessLongitude = loc["location"]["longitude"].doubleValue
                    }
                    let hours = biz["opening_hours"]
                    if hours != .null {
                        let intervals = hours["opening_hours"].arrayValue ?? []
                        if !intervals.isEmpty {
                            let firstStart = intervals.first?["start_minute"].intValue ?? 0
                            let firstEnd = intervals.first?["end_minute"].intValue ?? 0
                            if firstEnd - firstStart >= 1439 {
                                extras.businessOpeningHoursSummary = "open 24 hours"
                                extras.businessIsOpenNow = true
                            } else {
                                let sh = (firstStart % 1440) / 60
                                let sm = firstStart % 60
                                let eh = (firstEnd % 1440) / 60
                                let em = firstEnd % 60
                                extras.businessOpeningHoursSummary = String(format: "%02d:%02d – %02d:%02d", sh, sm, eh, em)
                                extras.businessIsOpenNow = true
                            }
                        }
                    }
                }
            }

            // Received Gifts (`getReceivedGifts`)
            let giftsOwnerSpec: TDJSON = ["@type": "messageSenderUser", "user_id": .int(userId)]
            if let giftsResp = try? await engine.send([
                "@type": "getReceivedGifts",
                "owner_id": giftsOwnerSpec,
                "offset": "",
                "limit": 24
            ]) {
                let parsedGifts = Self.parseReceivedGiftsResponse(giftsResp, defaultOwnerName: dialog.title)
                extras.receivedGifts = parsedGifts
                if let total = giftsResp["total_count"].intValue, total > extras.giftCount {
                    extras.giftCount = total
                }
                for g in parsedGifts.prefix(10) {
                    if let st = g.sticker {
                        if let thumbId = st.thumbnailFileId, thumbId != 0 {
                            downloadFile(fileId: thumbId, priority: 24)
                        } else if st.fileId != 0 {
                            downloadFile(fileId: st.fileId, priority: 18)
                        }
                    }
                }
            }

            // Groups in Common (`getGroupsInCommon`)
            if extras.groupsInCommonCount > 0,
               let commonResp = try? await engine.send([
                   "@type": "getGroupsInCommon",
                   "user_id": .int(userId),
                   "offset_chat_id": 0,
                   "limit": 20
               ])
            {
                var commonDialogs: [DialogSummary] = []
                for cid in (commonResp["chat_ids"].arrayValue?.compactMap(\.int64Value) ?? []) {
                    if dialogsById[cid] == nil,
                       let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)])
                    {
                        ingestChatWithoutRebuild(cJson)
                    }
                    if let d = dialogsById[cid] {
                        commonDialogs.append(d)
                    }
                }
                extras.groupsInCommon = commonDialogs
            }
        }

        // Basic Group Admin Rights & Invite Links
        if let bgId = dialog.basicGroupId {
            if let bgJson = try? await engine.send(["@type": "getBasicGroup", "basic_group_id": .int(bgId)]) {
                let statusType = bgJson["status"]["@type"].stringValue ?? ""
                extras.isAdminOrCreator = (statusType == "chatMemberStatusCreator" || statusType == "chatMemberStatusAdministrator")
            }
            if extras.isAdminOrCreator, let meId = currentUser?.id,
               let linksResp = try? await engine.send([
                   "@type": "getChatInviteLinks",
                   "chat_id": .int(chatId),
                   "creator_user_id": .int(meId),
                   "is_revoked": false,
                   "offset_date": 0,
                   "offset_invite_link": "",
                   "limit": 10
               ])
            {
                extras.inviteLinks = (linksResp["invite_links"].arrayValue ?? []).compactMap { linkNode in
                    guard let url = linkNode["invite_link"].stringValue, !url.isEmpty else { return nil }
                    return ChatInviteLinkItem(
                        inviteLink: url,
                        name: linkNode["name"].stringValue ?? "",
                        memberCount: linkNode["member_count"].intValue ?? 0,
                        pendingJoinRequestCount: linkNode["pending_join_request_count"].intValue ?? 0,
                        isPrimary: linkNode["is_primary"].boolValue ?? false,
                        createsJoinRequest: linkNode["creates_join_request"].boolValue ?? false
                    )
                }
            }
        }

        // Supergroup / Channel Boosts, Similar Channels, Admin Rights, Invite Links & Join Requests
        if let sgId = dialog.supergroupId {
            if let sgJson = try? await engine.send(["@type": "getSupergroup", "supergroup_id": .int(sgId)]) {
                let statusType = sgJson["status"]["@type"].stringValue ?? ""
                extras.isAdminOrCreator = (statusType == "chatMemberStatusCreator" || statusType == "chatMemberStatusAdministrator")
            }

            if let boostResp = try? await engine.send(["@type": "getChatBoostStatus", "chat_id": .int(chatId)]),
               boostResp.typeName == "chatBoostStatus"
            {
                extras.boostStatus = ChatBoostSummary(
                    level: boostResp["level"].intValue ?? 0,
                    boostCount: boostResp["boost_count"].intValue ?? 0,
                    currentLevelBoostCount: boostResp["current_level_boost_count"].intValue ?? 0,
                    nextLevelBoostCount: boostResp["next_level_boost_count"].intValue ?? 0,
                    boostUrl: boostResp["boost_url"].stringValue ?? ""
                )
            }

            if dialog.kind == .channel || dialog.kind == .bot {
                if let simResp = try? await engine.send(["@type": "getChatSimilarChats", "chat_id": .int(chatId)]) {
                    var sims: [DialogSummary] = []
                    for cid in (simResp["chat_ids"].arrayValue?.compactMap(\.int64Value) ?? []).prefix(12) {
                        if dialogsById[cid] == nil,
                           let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)])
                        {
                            ingestChatWithoutRebuild(cJson)
                        }
                        if let d = dialogsById[cid] {
                            sims.append(d)
                        }
                    }
                    extras.similarChats = sims
                }
            }

            if extras.isAdminOrCreator {
                if let meId = currentUser?.id,
                   let linksResp = try? await engine.send([
                       "@type": "getChatInviteLinks",
                       "chat_id": .int(chatId),
                       "creator_user_id": .int(meId),
                       "is_revoked": false,
                       "offset_date": 0,
                       "offset_invite_link": "",
                       "limit": 10
                   ])
                {
                    extras.inviteLinks = (linksResp["invite_links"].arrayValue ?? []).compactMap { linkNode in
                        guard let url = linkNode["invite_link"].stringValue, !url.isEmpty else { return nil }
                        return ChatInviteLinkItem(
                            inviteLink: url,
                            name: linkNode["name"].stringValue ?? "",
                            memberCount: linkNode["member_count"].intValue ?? 0,
                            pendingJoinRequestCount: linkNode["pending_join_request_count"].intValue ?? 0,
                            isPrimary: linkNode["is_primary"].boolValue ?? false,
                            createsJoinRequest: linkNode["creates_join_request"].boolValue ?? false
                        )
                    }
                }

                if let reqsResp = try? await engine.send([
                    "@type": "getChatJoinRequests",
                    "chat_id": .int(chatId),
                    "invite_link": "",
                    "query": "",
                    "offset_request": .null,
                    "limit": 20
                ]) {
                    var reqItems: [ChatJoinRequestItem] = []
                    for r in (reqsResp["requests"].arrayValue ?? []) {
                        guard let uid = r["user_id"].int64Value, uid != 0 else { continue }
                        if usersById[uid] == nil,
                           let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                           let parsed = TDLibMapper.parseUser(uJson)
                        {
                            usersById[uid] = parsed
                        }
                        let u = usersById[uid]
                        reqItems.append(
                            ChatJoinRequestItem(
                                userId: uid,
                                fullName: u?.fullName ?? "User \(uid)",
                                username: u?.username ?? "",
                                bio: r["bio"].stringValue ?? "",
                                avatarFileId: u?.avatarFileId,
                                colorSlot: u?.colorSlot ?? .blue,
                                requestedAt: Date(timeIntervalSince1970: TimeInterval(r["date"].int64Value ?? 0))
                            )
                        )
                    }
                    extras.pendingJoinRequests = reqItems
                    extras.pendingJoinRequestsCount = max(extras.pendingJoinRequestsCount, reqItems.count)
                }
            }
        }

        if selectedChatId == chatId {
            activeRichPeerExtras = extras
        }
    }

    // MARK: - Star Gifts & Gift Premium Catalog (Images 5 & 6 — #5)

    public func fetchGiftCatalogAndPremiumOptions(for userId: Int64) async -> (gifts: [CatalogStarGiftOption], premiumTiers: [PremiumGiftTierOption]) {
        // Refresh Stars balance if available
        if let me = currentUser,
           let txResp = try? await engine.send([
               "@type": "getStarTransactions",
               "owner_id": ["@type": "messageSenderUser", "user_id": .int(me.id)],
               "subscription_id": "",
               "direction": .null,
               "offset": "",
               "limit": 1
           ]),
           let bal = txResp["star_amount"]["star_count"].int64Value
        {
            ownedStarCount = bal
        }

        async let giftsReq = try? engine.send(["@type": "getAvailableGifts"])
        async let premReq = try? engine.send(["@type": "getPremiumGiftPaymentOptions"])

        let (giftsResp, premResp) = await (giftsReq, premReq)

        var catalog: [CatalogStarGiftOption] = []
        let rawGifts = giftsResp?["gifts"].arrayValue ?? []
        for entry in rawGifts {
            let giftNode = entry["gift"].typeName != nil ? entry["gift"] : entry
            guard let gid = giftNode["id"].int64Value ?? Int64(giftNode["id"].stringValue ?? "0"), gid != 0 else { continue }
            let stars = giftNode["star_count"].int64Value ?? 15
            let upgradeStars = giftNode["upgrade_star_count"].int64Value ?? 0
            let sticker = TDLibMapper.parseSticker(giftNode["sticker"])
            if let st = sticker, st.fileId != 0 {
                downloadFile(fileId: st.fileId, priority: 20)
            }
            let remaining = giftNode["overall_limits"]["remaining_count"].intValue ?? giftNode["remaining_count"].intValue
            let total = giftNode["overall_limits"]["total_count"].intValue ?? giftNode["total_count"].intValue

            catalog.append(
                CatalogStarGiftOption(
                    id: gid,
                    starCount: stars,
                    upgradeStarCount: upgradeStars,
                    sticker: sticker,
                    remainingCount: remaining,
                    totalCount: total,
                    isForBirthday: giftNode["is_for_birthday"].boolValue ?? false
                )
            )
        }

        var tiers: [PremiumGiftTierOption] = []
        for opt in (premResp?["options"].arrayValue ?? []) {
            let months = opt["month_count"].intValue ?? 3
            let stars = opt["star_count"].int64Value ?? Int64(months * 330)
            let currency = opt["currency"].stringValue ?? "USD"
            let amount = Double(opt["amount"].int64Value ?? 0) / 100.0
            let discount = opt["discount_percentage"].intValue ?? 0
            let formatted = amount > 0
                ? String(format: "%.0f %@", amount, currency)
                : "⭐ \(stars)"
            tiers.append(
                PremiumGiftTierOption(
                    id: "prem-\(months)",
                    monthCount: months,
                    starCount: stars,
                    formattedPrice: formatted,
                    discountPercent: discount
                )
            )
        }
        if tiers.isEmpty {
            tiers = [
                PremiumGiftTierOption(id: "prem-3", monthCount: 3, starCount: 1000, formattedPrice: "⭐ 1,000", discountPercent: 0),
                PremiumGiftTierOption(id: "prem-6", monthCount: 6, starCount: 1500, formattedPrice: "⭐ 1,500", discountPercent: 25),
                PremiumGiftTierOption(id: "prem-12", monthCount: 12, starCount: 2500, formattedPrice: "⭐ 2,500", discountPercent: 38)
            ]
        }

        return (catalog, tiers)
    }

    public func sendStarGiftToPeer(
        giftId: Int64,
        recipientUserId: Int64,
        message: String,
        isPrivate: Bool,
        payForUpgrade: Bool
    ) async throws {
        _ = try await engine.send([
            "@type": "sendGift",
            "gift_id": .int(giftId),
            "owner_id": [
                "@type": "messageSenderUser",
                "user_id": .int(recipientUserId)
            ],
            "text": [
                "@type": "formattedText",
                "text": .string(message),
                "entities": .array([])
            ],
            "is_private": .bool(isPrivate),
            "pay_for_upgrade": .bool(payForUpgrade)
        ])
        if let cid = selectedChatId {
            await loadRichPeerExtras(for: cid)
        }
    }

    public func giftTelegramPremiumWithStars(recipientUserId: Int64, monthCount: Int, starCount: Int64, message: String) async throws {
        _ = try await engine.send([
            "@type": "giftPremiumWithStars",
            "user_id": .int(recipientUserId),
            "star_count": .int(starCount),
            "month_count": .int(Int64(monthCount)),
            "text": [
                "@type": "formattedText",
                "text": .string(message),
                "entities": .array([])
            ]
        ])
    }

    private static func parseReceivedGiftsResponse(_ json: TDJSON, defaultOwnerName: String) -> [ReceivedPeerGiftItem] {
        let rawList = json["gifts"].arrayValue ?? []
        var items: [ReceivedPeerGiftItem] = []

        for (idx, node) in rawList.enumerated() {
            let rxId = node["received_gift_id"].stringValue ?? "gift-\(idx)"
            let ts = Date(timeIntervalSince1970: TimeInterval(node["date"].int64Value ?? 0))
            let msgText = node["text"]["text"].stringValue ?? ""
            let giftUnion = node["gift"]

            if giftUnion.typeName == "sentGiftUpgraded" {
                let up = giftUnion["gift"]
                let gid = up["id"].int64Value ?? Int64(idx + 1)
                let title = up["title"].stringValue ?? "Collectible Gift"
                let number = up["number"].intValue
                let model = up["model"]
                let symbol = up["symbol"]
                let backdrop = up["backdrop"]
                let sticker = TDLibMapper.parseSticker(model["sticker"])

                items.append(
                    ReceivedPeerGiftItem(
                        id: rxId,
                        receivedGiftId: rxId,
                        giftId: gid,
                        title: title,
                        collectibleNumber: number,
                        isCollectible: true,
                        ownerName: defaultOwnerName,
                        senderName: "",
                        date: ts,
                        messageText: msgText,
                        starCount: node["sell_star_count"].int64Value ?? 0,
                        convertStarCount: node["sell_star_count"].int64Value ?? 0,
                        modelName: model["name"].stringValue,
                        modelRarityPermille: model["rarity_per_mille"].intValue,
                        symbolName: symbol["name"].stringValue,
                        symbolRarityPermille: symbol["rarity_per_mille"].intValue,
                        backdropName: backdrop["name"].stringValue,
                        backdropRarityPermille: backdrop["rarity_per_mille"].intValue,
                        backdropCenterRGB: backdrop["colors"]["center_color"].intValue,
                        backdropEdgeRGB: backdrop["colors"]["edge_color"].intValue,
                        issuedCount: up["total_upgraded_count"].intValue,
                        totalIssuedCount: up["max_upgraded_count"].intValue,
                        exportUrl: up["name"].stringValue.map { "https://t.me/nft/\($0)" },
                        sticker: sticker
                    )
                )
            } else {
                let reg = giftUnion["gift"].typeName != nil ? giftUnion["gift"] : giftUnion
                let gid = reg["id"].int64Value ?? Int64(idx + 1)
                let sticker = TDLibMapper.parseSticker(reg["sticker"])
                let stars = reg["star_count"].int64Value ?? 25
                let sellStars = node["sell_star_count"].int64Value ?? reg["default_sell_star_count"].int64Value ?? stars

                items.append(
                    ReceivedPeerGiftItem(
                        id: rxId,
                        receivedGiftId: rxId,
                        giftId: gid,
                        title: "Telegram Gift",
                        collectibleNumber: nil,
                        isCollectible: false,
                        ownerName: defaultOwnerName,
                        senderName: "",
                        date: ts,
                        messageText: msgText,
                        starCount: stars,
                        convertStarCount: sellStars,
                        modelName: nil,
                        modelRarityPermille: nil,
                        symbolName: nil,
                        symbolRarityPermille: nil,
                        backdropName: nil,
                        backdropRarityPermille: nil,
                        backdropCenterRGB: nil,
                        backdropEdgeRGB: nil,
                        issuedCount: reg["overall_limits"]["total_count"].intValue.map { $0 - (reg["overall_limits"]["remaining_count"].intValue ?? 0) },
                        totalIssuedCount: reg["overall_limits"]["total_count"].intValue,
                        exportUrl: nil,
                        sticker: sticker
                    )
                )
            }
        }
        for (i, node) in rawList.enumerated() where i < items.count {
            items[i].canBeUpgraded = node["can_be_upgraded"].boolValue ?? false
            items[i].canBeTransferred = node["can_be_transferred"].boolValue ?? false
            let prepaid = node["prepaid_upgrade_star_count"].int64Value ?? 0
            let giftNode = node["gift"].typeName != nil && node["gift"]["gift"] != .null ? node["gift"]["gift"] : node["gift"]
            items[i].upgradeStarCount = prepaid > 0 ? 0 : (giftNode["upgrade_star_count"].int64Value ?? 0)
        }
        return items
    }

    // MARK: - Group / Channel Admin Actions, Join Requests, Invite Links & Event Log

    public func addPeerUserToContacts(userId: Int64, fullName: String, phone: String) async {
        let parts = fullName.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let first = parts.first.map(String.init) ?? fullName
        let last = parts.count > 1 ? String(parts[1]) : ""

        _ = try? await engine.send([
            "@type": "addContact",
            "contact": [
                "@type": "contact",
                "phone_number": .string(phone),
                "first_name": .string(first),
                "last_name": .string(last),
                "vcard": "",
                "user_id": .int(userId)
            ],
            "share_phone_number": false
        ])
        await loadContacts()
        if let cid = selectedChatId {
            await loadRichPeerExtras(for: cid)
        }
    }

    public func handleChatJoinRequest(chatId: Int64, userId: Int64, approve: Bool) async {
        _ = try? await engine.send([
            "@type": "processChatJoinRequest",
            "chat_id": .int(chatId),
            "user_id": .int(userId),
            "approve": .bool(approve)
        ])
        await loadRichPeerExtras(for: chatId)
    }

    public func createAdditionalChatInviteLink(chatId: Int64, name: String, requiresApproval: Bool) async {
        _ = try? await engine.send([
            "@type": "createChatInviteLink",
            "chat_id": .int(chatId),
            "name": .string(name),
            "expiration_date": 0,
            "member_limit": 0,
            "creates_join_request": .bool(requiresApproval)
        ])
        await loadRichPeerExtras(for: chatId)
    }

    public func fetchChatAdminEventLog(chatId: Int64) async -> [ChatAdminEventItem] {
        guard let resp = try? await engine.send([
            "@type": "getChatEventLog",
            "chat_id": .int(chatId),
            "query": "",
            "from_event_id": 0,
            "limit": 60,
            "filters": [
                "@type": "chatEventLogFilters",
                "message_edits": true,
                "message_deletions": true,
                "message_pins": true,
                "member_joins": true,
                "member_leaves": true,
                "member_invites": true,
                "member_promotions": true,
                "member_restrictions": true,
                "info_changes": true,
                "setting_changes": true,
                "invite_link_changes": true,
                "video_chat_changes": true,
                "forum_changes": true
            ],
            "user_ids": .array([])
        ]) else {
            return []
        }

        var items: [ChatAdminEventItem] = []
        for ev in (resp["events"].arrayValue ?? []) {
            let eid = ev["id"].int64Value ?? Int64(items.count + 1)
            let actorUid = ev["member_id"]["user_id"].int64Value ?? 0
            if actorUid != 0 && usersById[actorUid] == nil,
               let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(actorUid)]),
               let parsed = TDLibMapper.parseUser(uJson)
            {
                usersById[actorUid] = parsed
            }
            let actorName = usersById[actorUid]?.fullName ?? "Admin"
            let avatarId = usersById[actorUid]?.avatarFileId
            let ts = Date(timeIntervalSince1970: TimeInterval(ev["date"].int64Value ?? 0))
            let action = ev["action"]
            let actionType = (action.typeName ?? "chatEvent")
                .replacingOccurrences(of: "chatEvent", with: "")
                .replacing(/([a-z])([A-Z])/, with: { "\($0.1) \($0.2)" })
            let snippet = action["message"]["content"]["text"]["text"].stringValue
                ?? action["new_message"]["content"]["text"]["text"].stringValue
                ?? action["old_message"]["content"]["text"]["text"].stringValue
                ?? action["title"].stringValue
                ?? ""

            items.append(
                ChatAdminEventItem(
                    id: eid,
                    actorName: actorName,
                    actorUserId: actorUid,
                    actorAvatarFileId: avatarId,
                    actionSummary: actionType,
                    detailSnippet: snippet,
                    timestamp: ts
                )
            )
        }
        return items
    }

    // MARK: - Saved Messages Reaction Tags

    public func loadSavedMessagesReactionTags() async {
        guard let resp = try? await engine.send([
            "@type": "getSavedMessagesTags",
            "saved_messages_topic_id": 0
        ]) else { return }

        let tags: [SavedMessagesReactionTag] = (resp["tags"].arrayValue ?? []).compactMap { node in
            let rType = node["tag"]
            let emoji = rType["emoji"].stringValue ?? "⭐"
            let ceId = rType["custom_emoji_id"].int64Value
            let count = node["count"].intValue ?? 0
            guard count > 0 else { return nil }
            return SavedMessagesReactionTag(
                emoji: emoji,
                customEmojiId: ceId,
                label: node["label"].stringValue ?? "",
                count: count
            )
        }
        savedMessagesTags = tags
    }

    internal func applySavedMessagesTagFilter() async {
        guard let dialog = selectedDialog, dialog.kind == .savedMessages else { return }
        let tagEmoji = selectedSavedMessagesTagEmoji
        let topicId = selectedSavedMessagesTopicId
        guard tagEmoji != nil || topicId != nil else {
            syncActiveChatDerivedMessages()
            return
        }

        var request: [String: TDJSON] = [
            "@type": "searchChatMessages",
            "chat_id": .int(dialog.id),
            "query": "",
            "from_message_id": 0,
            "offset": 0,
            "limit": 50,
            "filter": ["@type": "searchMessagesFilterEmpty"]
        ]
        if let tagEmoji {
            request["saved_messages_tag"] = [
                "@type": "reactionTypeEmoji",
                "emoji": .string(tagEmoji)
            ]
        }
        if let topicId {
            request["topic_id"] = [
                "@type": "messageTopicSavedMessages",
                "saved_messages_topic_id": .int(topicId)
            ]
        }

        if let resp = try? await engine.send(request) {
            guard selectedTagOrTopicStillMatches(tag: tagEmoji, topic: topicId) else { return }
            let filtered = (resp["messages"].arrayValue ?? []).compactMap { parseMessage($0) }.sorted(by: Self.isMessageOrderedBefore)
            var clustered = filtered
            recomputeMessageClusters(&clustered)
            activeMessages = clustered
        }
    }

    private func selectedTagOrTopicStillMatches(tag: String?, topic: Int64?) -> Bool {
        selectedSavedMessagesTagEmoji == tag && selectedSavedMessagesTopicId == topic
    }

    // MARK: - Inline Message Translation, Voice-to-Text & Auto-Delete Timer

    /// Batch-translates the visible/recent foreign-language messages in `chatId` (`Translate Entire Chat` bar).
    public func translateRecentMessagesInChat(_ chatId: Int64) async {
        let candidates = (messagesByChatId[chatId] ?? [])
            .suffix(24)
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && translatedTextByMessageId[$0.id] == nil }
        for msg in candidates {
            guard autoTranslateEnabledChatIds.contains(chatId) else { break }
            await translateMessage(msg)
        }
    }

    /// Triggers a full-stage 120fps celebration burst and notifies TDLib `clickAnimatedEmojiMessage`
    /// (`tdesktop` `EmojiInteractions`).
    public func triggerAnimatedEmojiOrEffectClick(chatId: Int64, messageId: Int64, emoji: String, sendTDLibClick: Bool = true) {
        let cleanEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayEmoji = cleanEmoji.isEmpty ? "✨" : cleanEmoji
        activeCelebrationEffectBurst = (id: UUID(), emoji: displayEmoji, date: Date())
        if sendTDLibClick && messageId > 0 {
            Task {
                _ = try? await engine.send([
                    "@type": "clickAnimatedEmojiMessage",
                    "chat_id": .int(chatId),
                    "message_id": .int(messageId)
                ])
            }
        }
    }

    public static func builtInEffectEmoji(for effectId: Int64?) -> String? {
        guard let effectId, effectId != 0 else { return nil }
        switch effectId {
        case 5107584321108051014: return "👍"
        case 5104858069142078462: return "👎"
        case 5159385139981059251: return "❤️"
        case 5104841245755180586: return "🔥"
        case 5046509860389126442: return "🎉"
        case 5046589136895476101: return "💩"
        case 5044134455711629726: return "🥰"
        default: return "✨"
        }
    }

    /// `tdesktop` `Media::Player::Widget::playNext`: when a Voice Note or Round Video Note finishes playing,
    /// automatically scrolls to and starts the next sequential Voice Note or Round Video Note below it in `chatId`.
    public func playNextSequentialVoiceOrVideoNote(afterMessageId currentMessageId: Int64, in chatId: Int64) {
        guard chatId != 0, let list = messagesByChatId[chatId],
              let idx = list.firstIndex(where: { $0.id == currentMessageId }),
              idx + 1 < list.count
        else { return }

        for nextIdx in (idx + 1)..<list.count {
            let candidate = list[nextIdx]
            switch candidate.content {
            case .voiceNote(let vn, _):
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.selectedChatId == chatId {
                        self.highlightedMessageId = candidate.id
                        self.jumpScrollTrigger &+= 1
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(900))
                            if self?.highlightedMessageId == candidate.id {
                                self?.highlightedMessageId = nil
                            }
                        }
                    }
                    let url: URL? = if let existing = self.fileURL(for: vn.fileId) {
                        existing
                    } else {
                        await self.downloadFileAsync(fileId: vn.fileId, priority: 32)
                    }
                    guard let url else { return }
                    AudioPlaybackController.shared.togglePlayback(
                        itemID: "voice-\(candidate.id)-\(vn.fileId)",
                        fileURL: url,
                        fallbackDuration: TimeInterval(vn.durationSeconds),
                        title: "Voice Message",
                        artist: candidate.senderName,
                        chatId: candidate.chatId,
                        messageId: candidate.id
                    )
                }
                return

            case .videoNote(let vNote):
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.selectedChatId == chatId {
                        self.highlightedMessageId = candidate.id
                        self.jumpScrollTrigger &+= 1
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(900))
                            if self?.highlightedMessageId == candidate.id {
                                self?.highlightedMessageId = nil
                            }
                        }
                    }
                    if self.fileURL(for: vNote.fileId) == nil {
                        _ = await self.downloadFileAsync(fileId: vNote.fileId, priority: 32)
                    }
                    NotificationCenter.default.post(
                        name: Notification.Name("GramgramAutoPlayVideoNote"),
                        object: nil,
                        userInfo: ["messageId": candidate.id]
                    )
                }
                return

            default:
                continue
            }
        }
    }

    public func clearTranslationsForChat(_ chatId: Int64) {
        let ids = (messagesByChatId[chatId] ?? []).map(\.id)
        for mid in ids {
            translatedTextByMessageId.removeValue(forKey: mid)
        }
    }

    public func translateMessage(_ message: ChatMessage, targetLanguageCode: String? = nil) async {
        let sourceTrimmed = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceTrimmed.isEmpty, !translatingMessageIds.contains(message.id) else { return }
        if translatedTextByMessageId[message.id] != nil {
            translatedTextByMessageId.removeValue(forKey: message.id)
            return
        }

        translatingMessageIds.insert(message.id)
        defer { translatingMessageIds.remove(message.id) }

        let sysLang = Locale.current.language.languageCode?.identifier ?? "vi"
        let resolvedLang = targetLanguageCode ?? sysLang

        if let resp = try? await engine.send([
            "@type": "translateText",
            "text": [
                "@type": "formattedText",
                "text": .string(message.text),
                "entities": .array([])
            ],
            "to_language_code": .string(resolvedLang)
        ]),
           let translated = resp["text"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !translated.isEmpty,
           translated.caseInsensitiveCompare(sourceTrimmed) != .orderedSame
        {
            translatedTextByMessageId[message.id] = translated
        }
    }

    public func transcribeVoiceOrVideoMessage(chatId: Int64, messageId: Int64) async {
        if speechTranscriptByMessageId[messageId] != nil {
            speechTranscriptByMessageId.removeValue(forKey: messageId)
            return
        }
        guard !transcribingMessageIds.contains(messageId) else { return }
        transcribingMessageIds.insert(messageId)
        defer { transcribingMessageIds.remove(messageId) }

        _ = try? await engine.send([
            "@type": "recognizeSpeech",
            "chat_id": .int(chatId),
            "message_id": .int(messageId)
        ])

        // Poll message speech_recognition_result cleanly up to 8s
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(650))
            if let msgJson = try? await engine.send([
                "@type": "getMessage",
                "chat_id": .int(chatId),
                "message_id": .int(messageId)
            ]) {
                let voiceRes = msgJson["content"]["voice_note"]["speech_recognition_result"]
                let videoRes = msgJson["content"]["video_note"]["speech_recognition_result"]
                let res = voiceRes != .null ? voiceRes : videoRes
                if res.typeName == "speechRecognitionResultText" {
                    let txt = res["text"].stringValue ?? ""
                    speechTranscriptByMessageId[messageId] = txt.isEmpty ? "(No speech detected)" : txt
                    return
                } else if res.typeName == "speechRecognitionResultError" {
                    let errMsg = res["error"]["message"].stringValue ?? "Speech recognition requires Telegram Premium."
                    presentNativeAlert(title: "Voice-to-Text", message: errMsg)
                    return
                } else if let partial = res["partial_text"].stringValue, !partial.isEmpty {
                    speechTranscriptByMessageId[messageId] = partial + "…"
                }
            }
        }
    }

    public func setChatAutoDeleteTimer(chatId: Int64, seconds: Int) async {
        let clamped = max(0, seconds)
        let prev = activeRichPeerExtras?.autoDeleteTimeSeconds
        if activeRichPeerExtras?.chatId == chatId {
            activeRichPeerExtras?.autoDeleteTimeSeconds = clamped
        }
        do {
            if dialogsById[chatId]?.kind == .secretChat {
                _ = try await engine.send([
                    "@type": "sendChatSetMessageAutoDeleteTime",
                    "chat_id": .int(chatId),
                    "message_auto_delete_time": .int(Int64(clamped))
                ])
            } else {
                _ = try await engine.send([
                    "@type": "setChatMessageAutoDeleteTime",
                    "chat_id": .int(chatId),
                    "message_auto_delete_time": .int(Int64(clamped))
                ])
            }
            await loadRichPeerExtras(for: chatId)
            presentToast(
                clamped == 0 ? "Self-destruct timer disabled" : "Self-destruct timer updated",
                kind: .success
            )
        } catch {
            if activeRichPeerExtras?.chatId == chatId, let prev {
                activeRichPeerExtras?.autoDeleteTimeSeconds = prev
            }
            presentNativeAlert(
                title: "Self-Destruct Timer",
                message: error.message
            )
        }
    }

    // MARK: - Owned Bot Management (`setBotName`, `setBotInfoShortDescription`, `setBotInfoDescription`, `setBotProfilePhoto`), Invite, Add to Group, Report & Stop/Block Bot

    public func loadOwnedBotEditableSnapshot(botUserId: Int64) async -> OwnedBotEditableSnapshot {
        let user = usersById[botUserId]
        var resolvedName = user?.fullName ?? "Bot"
        var resolvedShort = activeRichPeerExtras?.botShortDescription ?? ""
        var resolvedDesc = activeRichPeerExtras?.botDescription ?? ""

        if let nameResp = try? await engine.send([
            "@type": "getBotName",
            "bot_user_id": .int(botUserId),
            "language_code": ""
        ]), let txt = nameResp["text"].stringValue, !txt.isEmpty {
            resolvedName = txt
        }

        if let shortResp = try? await engine.send([
            "@type": "getBotInfoShortDescription",
            "bot_user_id": .int(botUserId),
            "language_code": ""
        ]), let txt = shortResp["text"].stringValue {
            resolvedShort = txt
        }

        if let descResp = try? await engine.send([
            "@type": "getBotInfoDescription",
            "bot_user_id": .int(botUserId),
            "language_code": ""
        ]), let txt = descResp["text"].stringValue {
            resolvedDesc = txt
        }

        return OwnedBotEditableSnapshot(
            botUserId: botUserId,
            name: resolvedName,
            username: user?.username ?? "",
            shortDescription: resolvedShort,
            description: resolvedDesc,
            affiliateActive: activeRichPeerExtras?.botAffiliateProgramActive ?? false,
            commands: activePeerFullInfo?.botCommands ?? [],
            editCommandsLink: activeRichPeerExtras?.botEditCommandsLink,
            editSettingsLink: activeRichPeerExtras?.botEditSettingsLink
        )
    }

    public func saveOwnedBotEdits(
        botUserId: Int64,
        name: String,
        shortDescription: String,
        description: String
    ) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanName.isEmpty {
            _ = try await engine.send([
                "@type": "setBotName",
                "bot_user_id": .int(botUserId),
                "language_code": "",
                "name": .string(cleanName)
            ])
        }

        _ = try await engine.send([
            "@type": "setBotInfoShortDescription",
            "bot_user_id": .int(botUserId),
            "language_code": "",
            "short_description": .string(shortDescription.trimmingCharacters(in: .whitespacesAndNewlines))
        ])

        _ = try await engine.send([
            "@type": "setBotInfoDescription",
            "bot_user_id": .int(botUserId),
            "language_code": "",
            "description": .string(description.trimmingCharacters(in: .whitespacesAndNewlines))
        ])

        if let chatId = selectedChatId {
            await loadActivePeerFullInfo(for: chatId)
            await loadRichPeerExtras(for: chatId)
        }
    }

    public func updateOwnedBotProfilePhoto(botUserId: Int64, imageURL: URL) async throws {
        var staged = try Self.stageUploadFile(imageURL)
        staged = try Self.transcodePhotoIfExceedingTelegramLimit(
            staged,
            maxDimension: 1280,
            maxBytes: 8_000_000,
            forceJPEG: true
        )
        _ = try await engine.send([
            "@type": "setBotProfilePhoto",
            "bot_user_id": .int(botUserId),
            "photo": [
                "@type": "inputChatPhotoStatic",
                "photo": [
                    "@type": "inputFileLocal",
                    "path": .string(staged.path(percentEncoded: false))
                ]
            ]
        ])
        if let chatId = selectedChatId {
            await loadActivePeerFullInfo(for: chatId)
            await loadRichPeerExtras(for: chatId)
        }
    }

    public func openBotFatherInApp(initialCommand: String? = "/mybots") async {
        manageBotTargetUserId = nil
        if let pub = try? await engine.send([
            "@type": "searchPublicChat",
            "username": "BotFather"
        ]), let cid = pub["id"].int64Value {
            ingestChat(pub)
            selectedChatId = cid
            if let initialCommand, !initialCommand.isEmpty {
                await sendText(initialCommand, chatId: cid)
            }
        }
    }

    public func addBotToGroupOrChannel(botUserId: Int64, targetChatId: Int64) async throws {
        _ = try await engine.send([
            "@type": "addChatMember",
            "chat_id": .int(targetChatId),
            "user_id": .int(botUserId),
            "forward_limit": 0
        ])
        selectedChatId = targetChatId
    }

    public func stopAndBlockBot(botUserId: Int64, chatId: Int64, currentlyBlocked: Bool) async {
        do {
            try await setSenderBlocked(id: botUserId, isChat: false, isBlocked: !currentlyBlocked)
            if currentlyBlocked {
                // Restart bot cleanly when unblocking
                await sendText("/start", chatId: chatId)
            }
            await loadActivePeerFullInfo(for: chatId)
        } catch {
            presentNativeAlert(title: "Bot Action Failed", message: error.localizedDescription)
        }
    }

    public func submitChatReport(chatId: Int64, reasonKeywords: [String], comment: String) async throws {
        let initial = try await engine.send([
            "@type": "reportChat",
            "chat_id": .int(chatId),
            "option_id": "",
            "message_ids": .array([]),
            "text": .string(comment)
        ])

        if initial.typeName == "reportChatResultOptionRequired",
           let options = initial["options"].arrayValue,
           !options.isEmpty
        {
            let matched = options.first { opt in
                let label = (opt["text"].stringValue ?? "").lowercased()
                return reasonKeywords.contains { label.contains($0.lowercased()) }
            } ?? options.first

            if let optionId = matched?["id"].stringValue {
                let step2 = try await engine.send([
                    "@type": "reportChat",
                    "chat_id": .int(chatId),
                    "option_id": .string(optionId),
                    "message_ids": .array([]),
                    "text": .string(comment)
                ])
                if step2.typeName == "reportChatResultOptionRequired",
                   let subOpts = step2["options"].arrayValue,
                   let firstSubId = subOpts.first?["id"].stringValue
                {
                    _ = try? await engine.send([
                        "@type": "reportChat",
                        "chat_id": .int(chatId),
                        "option_id": .string(firstSubId),
                        "message_ids": .array([]),
                        "text": .string(comment)
                    ])
                }
            }
        }
    }

    // MARK: - `tdesktop`-Exact In-App `t.me` Link Router & Group / Supergroup / Channel Join Preview Sheet

    public func openTelegramUsernameInApp(_ rawUsername: String) async {
        let clean = rawUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@/ ").union(.whitespacesAndNewlines))
        guard !clean.isEmpty else { return }
        if let url = URL(string: "https://t.me/\(clean)") {
            await openTelegramOrExternalURL(url)
        }
    }

    public func openTelegramOrExternalURL(_ url: URL) async {
        let rawAbs = url.absoluteString
        if rawAbs.lowercased().hasPrefix("menu://") || rawAbs.lowercased().hasPrefix("start://") {
            let clean = Self.sanitizeBotWebAppURLString(rawAbs)
            if let sanitized = URL(string: clean), let chatId = selectedChatId {
                let isDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                await launchBotWebApp(
                    chatId: chatId,
                    botUserId: dialogsById[chatId]?.peerId ?? 0,
                    rawURL: sanitized.absoluteString,
                    isDark: isDark
                )
            }
            return
        }

        let scheme = (url.scheme ?? "").lowercased()
        let host = (url.host ?? "").lowercased()

        // 1. `tg://join?invite=.` or `tg://resolve?domain=.`
        if scheme == "tg" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if host == "join",
               let inviteHash = comps?.queryItems?.first(where: { $0.name == "invite" })?.value,
               !inviteHash.isEmpty
            {
                await inspectInviteLinkAndPresentOrOpen("https://t.me/+\(inviteHash)")
                return
            }
            if host == "resolve",
               let domain = comps?.queryItems?.first(where: { $0.name == "domain" })?.value,
               !domain.isEmpty
            {
                let postId = comps?.queryItems?.first(where: { $0.name == "post" })?.value.flatMap(Int64.init)
                await inspectPublicUsernameAndPresentOrOpen(username: domain, postId: postId)
                return
            }
            NSWorkspace.shared.open(url)
            return
        }

        // 2. `https://t.me/.` or `https://telegram.me/.`
        guard host == "t.me" || host == "www.t.me" || host == "telegram.me" || host == "telegram.dog" else {
            NSWorkspace.shared.open(url)
            return
        }

        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let first = parts.first else {
            NSWorkspace.shared.open(url)
            return
        }

        // Invite links: `t.me/+HASH` or `t.me/joinchat/HASH`
        if first.hasPrefix("+") {
            await inspectInviteLinkAndPresentOrOpen(url.absoluteString)
            return
        }
        if first.lowercased() == "joinchat", parts.count >= 2 {
            await inspectInviteLinkAndPresentOrOpen(url.absoluteString)
            return
        }

        // Skip special system paths (`addstickers`, `addemoji`, `giftcode`, `iv`, `proxy`, `socks`, `share`)
        let lowerFirst = first.lowercased()
        if ["iv", "proxy", "socks", "share", "boost"].contains(lowerFirst) {
            NSWorkspace.shared.open(url)
            return
        }
        if lowerFirst == "addlist", parts.count >= 2 {
            await presentFolderInvite(link: "https://t.me/addlist/\(parts[1])")
            return
        }
        if lowerFirst == "addstickers" || lowerFirst == "addemoji", parts.count >= 2 {
            if let setResp = try? await engine.send(["@type": "searchStickerSet", "name": .string(parts[1])]),
               let setId = setResp["id"].int64Value, setId != 0
            {
                presentStickerSetPreview(setId: setId)
                return
            }
        }

        // Direct-link Mini Apps: `t.me/<bot>/<short_name>?startapp=.` or `t.me/<bot>?startapp=.`
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let startAppParam = comps?.queryItems?.first(where: { $0.name == "startapp" || $0.name == "startattach" })?.value
        if parts.count == 2 && Int64(parts[1]) == nil {
            if await launchDirectLinkMiniApp(
                botUsername: first,
                appShortName: parts[1],
                startParameter: startAppParam ?? ""
            ) {
                return
            }
        } else if let startAppParam {
            if await launchDirectLinkMiniApp(
                botUsername: first,
                appShortName: nil,
                startParameter: startAppParam
            ) {
                return
            }
        }

        // Public peer link: `t.me/<username>` or `t.me/<username>/<msgId>`
        let postId: Int64? = parts.count >= 2 ? Int64(parts[parts.count - 1]) : nil
        await inspectPublicUsernameAndPresentOrOpen(username: first, postId: postId)
    }

    private func inspectInviteLinkAndPresentOrOpen(_ inviteLink: String) async {
        do {
            let info = try await engine.send([
                "@type": "checkChatInviteLink",
                "invite_link": .string(inviteLink)
            ])
            harvestFilesRecursively(from: info)

            let existingChatId = info["chat_id"].int64Value ?? 0
            if existingChatId != 0 {
                if dialogsById[existingChatId] == nil,
                   let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(existingChatId)])
                {
                    ingestChat(chatJson)
                }
                if let d = dialogsById[existingChatId], d.isMember {
                    selectedChatId = existingChatId
                    return
                }
            }

            let title = info["title"].stringValue ?? "Telegram Group"
            let desc = info["description"].stringValue ?? ""
            let memberCount = info["member_count"].intValue ?? 0
            let avatarFid = info["photo"]["small"]["id"].int32Value
            if let avatarFid { downloadFile(fileId: avatarFid, priority: 24) }
            let typeNode = info["type"].typeName ?? ""
            let badge: PendingJoinChatPreviewInfo.PeerBadgeKind = switch typeNode {
            case "inviteLinkChatTypeChannel": .channel
            case "inviteLinkChatTypeSupergroup": .supergroup
            default: .group
            }
            let memberIds = info["member_user_ids"].arrayValue?.compactMap(\.int64Value) ?? []
            for uid in memberIds.prefix(6) {
                if usersById[uid] == nil,
                   let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                   let u = TDLibMapper.parseUser(uJson)
                {
                    usersById[uid] = u
                    if let av = u.avatarFileId { downloadFile(fileId: av, priority: 14) }
                }
            }

            activeJoinChatPreview = PendingJoinChatPreviewInfo(
                id: "invite-\(inviteLink)",
                inviteLink: inviteLink,
                publicChatId: existingChatId != 0 ? existingChatId : nil,
                publicUsername: nil,
                title: title,
                kindBadge: badge,
                descriptionText: desc,
                memberCount: memberCount,
                avatarFileId: avatarFid,
                colorSlot: .from(peerId: existingChatId != 0 ? existingChatId : Int64(abs(title.hashValue))),
                isVerified: info["is_verified"].boolValue ?? false,
                isScam: info["is_scam"].boolValue ?? false,
                isFake: info["is_fake"].boolValue ?? false,
                createsJoinRequest: info["creates_join_request"].boolValue ?? false,
                previewMemberIds: Array(memberIds.prefix(6))
            )
        } catch {
            presentNativeAlert(
                title: "Invite Link",
                message: error.message
            )
        }
    }

    private func inspectPublicUsernameAndPresentOrOpen(username: String, postId: Int64?) async {
        let clean = username.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard let chatJson = try? await engine.send([
            "@type": "searchPublicChat",
            "username": .string(clean)
        ]), let chatId = chatJson["id"].int64Value, chatId != 0 else {
            if let fallbackURL = URL(string: "https://t.me/\(clean)") {
                NSWorkspace.shared.open(fallbackURL)
            }
            return
        }

        ingestChat(chatJson)
        guard let dialog = dialogsById[chatId] else { return }

        // If it's a Group / Supergroup / Channel that the user has NOT joined yet (and no specific message link), present.
        if dialog.kind.isGroupOrChannel && !dialog.isMember && postId == nil {
            var memberCount = 0
            var desc = ""
            var createsJoinReq = false

            if let sgId = dialog.supergroupId {
                if let sg = try? await engine.send(["@type": "getSupergroup", "supergroup_id": .int(sgId)]) {
                    memberCount = sg["member_count"].intValue ?? 0
                    createsJoinReq = sg["join_by_request"].boolValue ?? false
                }
                if let sgFull = try? await engine.send(["@type": "getSupergroupFullInfo", "supergroup_id": .int(sgId)]) {
                    desc = sgFull["description"].stringValue ?? ""
                    if memberCount == 0 {
                        memberCount = sgFull["member_count"].intValue ?? 0
                    }
                }
            }

            let badge: PendingJoinChatPreviewInfo.PeerBadgeKind = switch dialog.kind {
            case .channel: .channel
            case .supergroup: .supergroup
            default: .group
            }
            if let av = dialog.avatarFileId {
                downloadFile(fileId: av, priority: 24)
            }

            activeJoinChatPreview = PendingJoinChatPreviewInfo(
                id: "public-\(chatId)",
                inviteLink: nil,
                publicChatId: chatId,
                publicUsername: "@\(clean)",
                title: dialog.title,
                kindBadge: badge,
                descriptionText: desc,
                memberCount: memberCount,
                avatarFileId: dialog.avatarFileId,
                colorSlot: dialog.colorSlot,
                isVerified: dialog.isVerified,
                isScam: dialog.isScam,
                isFake: dialog.isFake,
                createsJoinRequest: createsJoinReq,
                previewMemberIds: []
            )
            return
        }

        // Otherwise open chat directly (and jump to post if specified)
        selectedChatId = chatId
        if let postId, postId > 0 {
            let tdMsgId = postId << 20
            await jumpToMessage(tdMsgId, in: chatId)
        }
    }

    public func confirmJoinFromPreview(_ preview: PendingJoinChatPreviewInfo) async throws -> Bool {
        if let invite = preview.inviteLink {
            if preview.createsJoinRequest {
                do {
                    _ = try await engine.send([
                        "@type": "joinChatByInviteLink",
                        "invite_link": .string(invite)
                    ])
                } catch {
                    if !error.message.localizedCaseInsensitiveContains("INVITE_REQUEST_SENT") {
                        throw error
                    }
                }
                return false
            }
            let joinedChat = try await engine.send([
                "@type": "joinChatByInviteLink",
                "invite_link": .string(invite)
            ])
            ingestChat(joinedChat)
            if let cid = joinedChat["id"].int64Value, cid != 0 {
                withAnimation(.spring(duration: 0.28, bounce: 0.0)) {
                    activeJoinChatPreview = nil
                    selectedChatId = cid
                }
                return true
            }
            return false
        } else if let chatId = preview.publicChatId {
            do {
                _ = try await engine.send([
                    "@type": "joinChat",
                    "chat_id": .int(chatId)
                ])
            } catch {
                if preview.createsJoinRequest || error.message.localizedCaseInsensitiveContains("INVITE_REQUEST_SENT") {
                    return false
                }
                throw error
            }
            if preview.createsJoinRequest {
                return false
            }
            if let refreshed = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
                ingestChat(refreshed)
            }
            withAnimation(.spring(duration: 0.28, bounce: 0.0)) {
                activeJoinChatPreview = nil
                selectedChatId = chatId
            }
            return true
        }
        return false
    }
}
