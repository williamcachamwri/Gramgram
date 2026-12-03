import AppKit
import AVFoundation
import Foundation

/// Authoritative resolved role & granular TDLib permissions (`chat.permissions` + `supergroup.status` / &
/// `basicGroup.status`) matching `tdesktop`'s `Data::CanSend` `ChatRestrictions` .
public struct EffectivePeerPermissions: Equatable, Sendable {
    public var isMember: Bool = true
    public var isCreator: Bool = false
    public var isAdminOrCreator: Bool = false
    public var hasProtectedContent: Bool = false
    public var canSendBasicMessages: Bool = true
    public var canSendPhotos: Bool = true
    public var canSendVideos: Bool = true
    public var canSendDocuments: Bool = true
    public var canSendAudios: Bool = true
    public var canSendVoiceNotes: Bool = true
    public var canSendVideoNotes: Bool = true
    public var canSendPolls: Bool = true
    public var canSendOtherMessages: Bool = true
    public var canPinMessages: Bool = true
    public var canManageTopics: Bool = false
    public var canInviteUsers: Bool = true
    public var canChangeInfo: Bool = true
    public var canManageVideoChats: Bool = false

    /// Creators and Administrators are NEVER subject to Slow Mode in Telegram.
    public var isExemptFromSlowMode: Bool {
        isAdminOrCreator
    }
}

extension GramgramStore {
    // MARK: - Membership, Granular Permissions & Slow Mode Resolution

    public func effectivePermissions(for chatId: Int64) -> EffectivePeerPermissions {
        guard let dialog = dialogsById[chatId] else {
            return EffectivePeerPermissions()
        }
        let basePerms = chatPermissionsByChatId[chatId]
        let protectedContent = chatHasProtectedContentByChatId[chatId] ?? false

        func baseFlag(_ key: String, default fallback: Bool = true) -> Bool {
            basePerms?[key].boolValue ?? fallback
        }

        // Saved Messages, 1-on-1 Direct Chats, Secret Chats & Bots
        switch dialog.kind {
        case .savedMessages, .direct, .secretChat, .bot, .replies:
            let isClosedSecret = (dialog.kind == .secretChat && dialog.secretChatState == .closed)
            let canSend = !isClosedSecret && (chatBaseCanSendByChatId[chatId] ?? true)
            return EffectivePeerPermissions(
                isMember: true,
                isCreator: dialog.kind == .savedMessages,
                isAdminOrCreator: dialog.kind == .savedMessages,
                hasProtectedContent: protectedContent || dialog.kind == .secretChat,
                canSendBasicMessages: canSend,
                canSendPhotos: canSend,
                canSendVideos: canSend,
                canSendDocuments: canSend,
                canSendAudios: canSend,
                canSendVoiceNotes: canSend,
                canSendVideoNotes: canSend,
                canSendPolls: canSend && dialog.kind != .secretChat,
                canSendOtherMessages: canSend,
                canPinMessages: dialog.kind != .replies && dialog.kind != .secretChat,
                canManageTopics: false,
                canInviteUsers: false,
                canChangeInfo: dialog.kind == .direct || dialog.kind == .savedMessages,
                canManageVideoChats: false
            )
        case .channel, .supergroup, .basicGroup:
            break
        }

        // Broadcast Channel (`supergroup.is_channel == true`)
        if dialog.kind == .channel {
            let sg = dialog.supergroupId.flatMap { supergroupsById[$0] }
            let status = sg?["status"] ?? .null
            let isMember = status != .null ? isActiveMemberStatus(status) : dialog.isMember
            switch status.typeName {
            case "chatMemberStatusCreator":
                return EffectivePeerPermissions(
                    isMember: isMember,
                    isCreator: true,
                    isAdminOrCreator: true,
                    hasProtectedContent: protectedContent,
                    canSendBasicMessages: true,
                    canSendPhotos: true,
                    canSendVideos: true,
                    canSendDocuments: true,
                    canSendAudios: true,
                    canSendVoiceNotes: true,
                    canSendVideoNotes: true,
                    canSendPolls: true,
                    canSendOtherMessages: true,
                    canPinMessages: true,
                    canManageTopics: false,
                    canInviteUsers: true,
                    canChangeInfo: true,
                    canManageVideoChats: true
                )
            case "chatMemberStatusAdministrator":
                let rights = status["rights"]
                let canPost = rights["can_post_messages"].boolValue ?? false
                let canEdit = rights["can_edit_messages"].boolValue ?? false
                let canPin = (rights["can_pin_messages"].boolValue ?? false) || canPost || canEdit
                return EffectivePeerPermissions(
                    isMember: isMember,
                    isCreator: false,
                    isAdminOrCreator: true,
                    hasProtectedContent: protectedContent,
                    canSendBasicMessages: canPost,
                    canSendPhotos: canPost,
                    canSendVideos: canPost,
                    canSendDocuments: canPost,
                    canSendAudios: canPost,
                    canSendVoiceNotes: canPost,
                    canSendVideoNotes: canPost,
                    canSendPolls: canPost,
                    canSendOtherMessages: canPost,
                    canPinMessages: canPin,
                    canManageTopics: false,
                    canInviteUsers: rights["can_invite_users"].boolValue ?? false,
                    canChangeInfo: rights["can_change_info"].boolValue ?? false,
                    canManageVideoChats: rights["can_manage_video_chats"].boolValue ?? false
                )
            default:
                // Regular subscriber in a broadcast channel: read-only.
                return EffectivePeerPermissions(
                    isMember: isMember,
                    isCreator: false,
                    isAdminOrCreator: false,
                    hasProtectedContent: protectedContent,
                    canSendBasicMessages: false,
                    canSendPhotos: false,
                    canSendVideos: false,
                    canSendDocuments: false,
                    canSendAudios: false,
                    canSendVoiceNotes: false,
                    canSendVideoNotes: false,
                    canSendPolls: false,
                    canSendOtherMessages: false,
                    canPinMessages: false,
                    canManageTopics: false,
                    canInviteUsers: false,
                    canChangeInfo: false,
                    canManageVideoChats: false
                )
            }
        }

        // Supergroup or Basic Group
        let status: TDJSON = if let sgId = dialog.supergroupId, let sg = supergroupsById[sgId] {
            sg["status"]
        } else if let bgId = dialog.basicGroupId, let bg = basicGroupsById[bgId] {
            bg["status"]
        } else {
            .null
        }
        let isMember = status != .null ? isActiveMemberStatus(status) : dialog.isMember

        switch status.typeName {
        case "chatMemberStatusCreator":
            return EffectivePeerPermissions(
                isMember: true,
                isCreator: true,
                isAdminOrCreator: true,
                hasProtectedContent: protectedContent,
                canSendBasicMessages: true,
                canSendPhotos: true,
                canSendVideos: true,
                canSendDocuments: true,
                canSendAudios: true,
                canSendVoiceNotes: true,
                canSendVideoNotes: true,
                canSendPolls: true,
                canSendOtherMessages: true,
                canPinMessages: true,
                canManageTopics: dialog.isForum,
                canInviteUsers: true,
                canChangeInfo: true,
                canManageVideoChats: true
            )

        case "chatMemberStatusAdministrator":
            let rights = status["rights"]
            return EffectivePeerPermissions(
                isMember: true,
                isCreator: false,
                isAdminOrCreator: true,
                hasProtectedContent: protectedContent,
                canSendBasicMessages: true,
                canSendPhotos: true,
                canSendVideos: true,
                canSendDocuments: true,
                canSendAudios: true,
                canSendVoiceNotes: true,
                canSendVideoNotes: true,
                canSendPolls: true,
                canSendOtherMessages: true,
                canPinMessages: rights["can_pin_messages"].boolValue ?? true,
                canManageTopics: dialog.isForum && (rights["can_manage_topics"].boolValue ?? true),
                canInviteUsers: rights["can_invite_users"].boolValue ?? true,
                canChangeInfo: rights["can_change_info"].boolValue ?? false,
                canManageVideoChats: rights["can_manage_video_chats"].boolValue ?? false
            )

        case "chatMemberStatusRestricted":
            let rPerms = status["permissions"]
            func restrictedFlag(_ key: String, baseDefault: Bool = true) -> Bool {
                (rPerms[key].boolValue ?? false) && baseFlag(key, default: baseDefault)
            }
            return EffectivePeerPermissions(
                isMember: isMember,
                isCreator: false,
                isAdminOrCreator: false,
                hasProtectedContent: protectedContent,
                canSendBasicMessages: restrictedFlag("can_send_basic_messages"),
                canSendPhotos: restrictedFlag("can_send_photos"),
                canSendVideos: restrictedFlag("can_send_videos"),
                canSendDocuments: restrictedFlag("can_send_documents"),
                canSendAudios: restrictedFlag("can_send_audios"),
                canSendVoiceNotes: restrictedFlag("can_send_voice_notes"),
                canSendVideoNotes: restrictedFlag("can_send_video_notes"),
                canSendPolls: restrictedFlag("can_send_polls"),
                canSendOtherMessages: restrictedFlag("can_send_other_messages"),
                canPinMessages: restrictedFlag("can_pin_messages", baseDefault: false),
                canManageTopics: dialog.isForum && restrictedFlag("can_manage_topics", baseDefault: false),
                canInviteUsers: restrictedFlag("can_invite_users", baseDefault: false),
                canChangeInfo: restrictedFlag("can_change_info", baseDefault: false),
                canManageVideoChats: false
            )

        case "chatMemberStatusBanned":
            return EffectivePeerPermissions(
                isMember: false,
                isCreator: false,
                isAdminOrCreator: false,
                hasProtectedContent: protectedContent,
                canSendBasicMessages: false,
                canSendPhotos: false,
                canSendVideos: false,
                canSendDocuments: false,
                canSendAudios: false,
                canSendVoiceNotes: false,
                canSendVideoNotes: false,
                canSendPolls: false,
                canSendOtherMessages: false,
                canPinMessages: false,
                canManageTopics: false,
                canInviteUsers: false,
                canChangeInfo: false,
                canManageVideoChats: false
            )

        default:
            let baseSend = dialog.canSendMessages && baseFlag("can_send_basic_messages")
            return EffectivePeerPermissions(
                isMember: isMember,
                isCreator: false,
                isAdminOrCreator: false,
                hasProtectedContent: protectedContent,
                canSendBasicMessages: baseSend,
                canSendPhotos: dialog.canSendMessages && baseFlag("can_send_photos"),
                canSendVideos: dialog.canSendMessages && baseFlag("can_send_videos"),
                canSendDocuments: dialog.canSendMessages && baseFlag("can_send_documents"),
                canSendAudios: dialog.canSendMessages && baseFlag("can_send_audios"),
                canSendVoiceNotes: dialog.canSendMessages && baseFlag("can_send_voice_notes"),
                canSendVideoNotes: dialog.canSendMessages && baseFlag("can_send_video_notes"),
                canSendPolls: dialog.canSendMessages && baseFlag("can_send_polls"),
                canSendOtherMessages: dialog.canSendMessages && baseFlag("can_send_other_messages"),
                canPinMessages: isMember && baseFlag("can_pin_messages", default: false),
                canManageTopics: dialog.isForum && isMember && baseFlag("can_manage_topics", default: true),
                canInviteUsers: isMember && baseFlag("can_invite_users", default: true),
                canChangeInfo: isMember && baseFlag("can_change_info", default: false),
                canManageVideoChats: false
            )
        }
    }

    public func activeSlowModeExpiresAt(for chatId: Int64) -> Date? {
        guard let dialog = dialogsById[chatId],
              dialog.slowModeDelaySeconds > 0,
              !effectivePermissions(for: chatId).isExemptFromSlowMode,
              let exp = slowModeExpiresAtByChatId[chatId],
              exp > Date()
        else {
            return nil
        }
        return exp
    }

    internal func armSlowModeCooldownIfNeeded(for chatId: Int64) {
        guard let dialog = dialogsById[chatId],
              dialog.slowModeDelaySeconds > 0,
              !effectivePermissions(for: chatId).isExemptFromSlowMode
        else {
            return
        }
        let exp = Date().addingTimeInterval(TimeInterval(dialog.slowModeDelaySeconds))
        slowModeExpiresAtByChatId[chatId] = exp
    }

    internal func computeMembershipAndSendRights(
        chatId: Int64,
        kind: PeerKind,
        supergroupId: Int64?,
        basicGroupId: Int64?
    ) -> (isMember: Bool, canSendMessages: Bool) {
        let baseCanSend = chatBaseCanSendByChatId[chatId] ?? true

        if let sgId = supergroupId, let sg = supergroupsById[sgId] {
            let status = sg["status"]
            let isChannel = (sg["is_channel"].boolValue ?? (kind == .channel))
            let isMember = status != .null ? isActiveMemberStatus(status) : true

            if isChannel {
                switch status.typeName {
                case "chatMemberStatusCreator":
                    return (isMember, true)
                case "chatMemberStatusAdministrator":
                    let canPost = status["rights"]["can_post_messages"].boolValue ?? false
                    return (isMember, canPost)
                default:
                    return (isMember, false)
                }
            } else {
                guard isMember else {
                    let joinRequired = sg["join_to_send_messages"].boolValue ?? true
                    return (false, joinRequired ? false : baseCanSend)
                }
                switch status.typeName {
                case "chatMemberStatusCreator", "chatMemberStatusAdministrator":
                    return (true, true)
                case "chatMemberStatusRestricted":
                    let restrictedSend = status["permissions"]["can_send_basic_messages"].boolValue ?? false
                    return (true, restrictedSend && baseCanSend)
                case "chatMemberStatusBanned":
                    return (false, false)
                default:
                    return (true, baseCanSend)
                }
            }
        }

        if let bgId = basicGroupId, let bg = basicGroupsById[bgId] {
            let status = bg["status"]
            let isActive = bg["is_active"].boolValue ?? true
            let isMember = (status != .null ? isActiveMemberStatus(status) : true) && isActive
            guard isMember else { return (false, false) }
            switch status.typeName {
            case "chatMemberStatusCreator", "chatMemberStatusAdministrator":
                return (true, true)
            case "chatMemberStatusRestricted":
                let restrictedSend = status["permissions"]["can_send_basic_messages"].boolValue ?? false
                return (true, restrictedSend && baseCanSend)
            default:
                return (true, baseCanSend)
            }
        }

        if kind == .channel {
            return (true, false)
        }
        return (true, baseCanSend)
    }

    internal func hydrateReplyKeyboardIfNeeded(for chatId: Int64) async {
        guard let markupMsgId = replyMarkupMessageIdByChatId[chatId],
              markupMsgId > 0,
              replyKeyboardsByChatId[chatId] == nil
        else {
            return
        }
        guard let msgJson = try? await engine.send([
            "@type": "getMessage",
            "chat_id": .int(chatId),
            "message_id": .int(markupMsgId)
        ]) else {
            return
        }
        switch TDLibMapper.parseReplyMarkup(msgJson["reply_markup"]) {
        case .showKeyboard(let keyboard):
            replyKeyboardsByChatId[chatId] = keyboard
            if selectedChatId == chatId {
                activeReplyKeyboard = keyboard
            }
        case .removeKeyboard:
            replyKeyboardsByChatId.removeValue(forKey: chatId)
            if selectedChatId == chatId {
                activeReplyKeyboard = nil
            }
        default:
            break
        }
    }

    // MARK: - Bot Chats & In-App Mini Web Apps (`launchBotWebApp`, `closeActiveWebApp`, `sendWebAppData`)

    /// Strips TDLib internal `menu://` and `start://` pseudo-schemes (`BotMenuButton.cpp` / so `openWebApp`, a
    /// `WebAppManager.cpp`) `getWebAppUrl`, and `WKWebView` always receive valid `https://` / `http://` URL and macOS NEVER.
    internal static func sanitizeBotWebAppURLString(_ raw: String?) -> String {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
            return ""
        }
        while true {
            let lower = s.lowercased()
            if lower.hasPrefix("menu://") {
                s = String(s.dropFirst("menu://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if lower.hasPrefix("start://") {
                s = String(s.dropFirst("start://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                break
            }
        }
        return s
    }

    private func makeWebAppOpenParameters(isDark: Bool, shortAppName: String = "") -> TDJSON {
        // Exact TDLib 1.8.71 `td_api::themeParameters` JSON field names (`background_color`, `secondary_background_color`, etc.)
        let theme: TDJSON = if isDark {
            [
                "@type": "themeParameters",
                "background_color": 0x1C1C1E,
                "secondary_background_color": 0x2C2C2E,
                "header_background_color": 0x1C1C1E,
                "bottom_bar_background_color": 0x1C1C1E,
                "section_background_color": 0x242426,
                "section_header_text_color": 0x8E8E93,
                "section_separator_color": 0x38383A,
                "text_color": 0xF5F5F7,
                "accent_text_color": 0x0A84FF,
                "subtitle_text_color": 0x8E8E93,
                "destructive_text_color": 0xFF453A,
                "hint_color": 0x8E8E93,
                "link_color": 0x0A84FF,
                "button_color": 0x0A84FF,
                "button_text_color": 0xFFFFFF
            ]
        } else {
            [
                "@type": "themeParameters",
                "background_color": 0xFFFFFF,
                "secondary_background_color": 0xF2F2F7,
                "header_background_color": 0xFFFFFF,
                "bottom_bar_background_color": 0xF2F2F7,
                "section_background_color": 0xFFFFFF,
                "section_header_text_color": 0x6D6D72,
                "section_separator_color": 0xC6C6C8,
                "text_color": 0x1C1C1E,
                "accent_text_color": 0x007AFF,
                "subtitle_text_color": 0x8E8E93,
                "destructive_text_color": 0xFF3B30,
                "hint_color": 0x8E8E93,
                "link_color": 0x007AFF,
                "button_color": 0x007AFF,
                "button_text_color": 0xFFFFFF
            ]
        }
        return [
            "@type": "webAppOpenParameters",
            "theme": theme,
            "application_name": .string(shortAppName),
            "mode": ["@type": "webAppOpenModeFullSize"]
        ]
    }

    private func makeFallbackWebAppOpenParameters(shortAppName: String = "") -> TDJSON {
        [
            "@type": "webAppOpenParameters",
            "theme": .null,
            "application_name": .string(shortAppName),
            "mode": ["@type": "webAppOpenModeFullSize"]
        ]
    }

    private static func parseWebAppLaunchId(_ json: TDJSON) -> Int64 {
        if let v = json["launch_id"].int64Value, v != 0 { return v }
        if let s = json["launch_id"].stringValue, let v = Int64(s), v != 0 { return v }
        if let v = json["web_app_launch_id"].int64Value, v != 0 { return v }
        if let s = json["web_app_launch_id"].stringValue, let v = Int64(s), v != 0 { return v }
        return 0
    }

    /// Launches a Telegram Bot Mini Web App in-app (`openWebApp` / `getMainWebApp` / `getWebAppUrl`), TDLib's
    /// preserving `"menu://"` prefix into `openWebApp` (`from_bot_menu: true` in `WebAppManager.cpp` / `bot_attach_web_view.cpp.
    public func launchBotWebApp(
        chatId: Int64,
        botUserId: Int64,
        rawURL: String? = nil,
        startParameter: String = "",
        isDark: Bool = true
    ) async {
        var resolvedBotId = botUserId != 0 ? botUserId : (dialogsById[chatId]?.peerId ?? chatId)
        var resolvedChatId = chatId
        if resolvedChatId == 0 && resolvedBotId != 0 {
            resolvedChatId = (await openPrivateChat(userId: resolvedBotId)) ?? resolvedBotId
        }
        if resolvedBotId == 0 && resolvedChatId > 0 {
            resolvedBotId = resolvedChatId
        }
        // Ensure private chat is open in TDLib before `openWebApp` so `DialogManager` resolves `inputPeer` cleanly
        if resolvedChatId == resolvedBotId && resolvedBotId > 0 {
            if let opened = await openPrivateChat(userId: resolvedBotId) {
                resolvedChatId = opened
            }
        }

        let botTitle = usersById[resolvedBotId]?.fullName
            ?? dialogsById[resolvedChatId]?.title
            ?? "Mini App"
        let openParams = makeWebAppOpenParameters(isDark: isDark)
        let minimalParams = makeFallbackWebAppOpenParameters()
        let trimmedRaw = (rawURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitizedURL = Self.sanitizeBotWebAppURLString(trimmedRaw)

        // Helper trying `openWebApp` with themed params first, then minimal params
        func tryOpenWebApp(urlCandidate: String) async -> (url: URL, launchId: Int64)? {
            for params in [openParams, minimalParams] {
                if let resp = try? await engine.send([
                    "@type": "openWebApp",
                    "chat_id": .int(resolvedChatId),
                    "bot_user_id": .int(resolvedBotId),
                    "url": .string(urlCandidate),
                    "topic_id": .null,
                    "reply_to": .null,
                    "parameters": params
                ]),
                let urlStr = Optional(Self.sanitizeBotWebAppURLString(resp["url"].stringValue)),
                !urlStr.isEmpty,
                let resolvedURL = URL(string: urlStr) {
                    return (resolvedURL, Self.parseWebAppLaunchId(resp))
                }
            }
            return nil
        }

        // 1. Explicit WebApp URL: pass `trimmedRaw` (`menu://https://.`) FIRST so TDLib sets `from_bot_menu = true`.
        if !sanitizedURL.isEmpty {
            var candidates: [String] = []
            if !trimmedRaw.isEmpty {
                candidates.append(trimmedRaw)
            }
            if sanitizedURL != trimmedRaw {
                candidates.append(sanitizedURL)
                candidates.append("menu://\(sanitizedURL)")
            }
            for candidate in candidates {
                if let opened = await tryOpenWebApp(urlCandidate: candidate) {
                    activeWebAppSession = ActiveWebAppSession(
                        chatId: resolvedChatId,
                        botUserId: resolvedBotId,
                        botTitle: botTitle,
                        launchId: opened.launchId,
                        url: opened.url
                    )
                    return
                }
            }

            for params in [openParams, minimalParams] {
                if let resp = try? await engine.send([
                    "@type": "getWebAppUrl",
                    "bot_user_id": .int(resolvedBotId),
                    "url": .string(sanitizedURL),
                    "parameters": params
                ]),
                let urlStr = Optional(Self.sanitizeBotWebAppURLString(resp["url"].stringValue)),
                !urlStr.isEmpty,
                let resolvedURL = URL(string: urlStr) {
                    activeWebAppSession = ActiveWebAppSession(
                        chatId: resolvedChatId,
                        botUserId: resolvedBotId,
                        botTitle: botTitle,
                        launchId: 0,
                        url: resolvedURL
                    )
                    return
                }
            }
        }

        // 2. Main Mini App (`getMainWebApp`) or Bot Menu Button (`getMenuButton` -> `openWebApp` with `menu://.`)
        for params in [openParams, minimalParams] {
            if let resp = try? await engine.send([
                "@type": "getMainWebApp",
                "chat_id": .int(resolvedChatId),
                "bot_user_id": .int(resolvedBotId),
                "start_parameter": .string(startParameter),
                "parameters": params
            ]),
            let urlStr = Optional(Self.sanitizeBotWebAppURLString(resp["url"].stringValue)),
            !urlStr.isEmpty,
            let resolvedURL = URL(string: urlStr) {
                activeWebAppSession = ActiveWebAppSession(
                    chatId: resolvedChatId,
                    botUserId: resolvedBotId,
                    botTitle: botTitle,
                    launchId: Self.parseWebAppLaunchId(resp),
                    url: resolvedURL
                )
                return
            }
        }

        if let openedEmpty = await tryOpenWebApp(urlCandidate: "") {
            activeWebAppSession = ActiveWebAppSession(
                chatId: resolvedChatId,
                botUserId: resolvedBotId,
                botTitle: botTitle,
                launchId: openedEmpty.launchId,
                url: openedEmpty.url
            )
            return
        }

        if sanitizedURL.isEmpty {
            if let rawMenuURL = dialogsById[resolvedChatId]?.botMenuButton?.url,
               !Self.sanitizeBotWebAppURLString(rawMenuURL).isEmpty {
                await launchBotWebApp(chatId: resolvedChatId, botUserId: resolvedBotId, rawURL: rawMenuURL, isDark: isDark)
                return
            }

            if let menuResp = try? await engine.send([
                "@type": "getMenuButton",
                "user_id": .int(resolvedBotId)
            ]), let rawMenuURL = menuResp["url"].stringValue,
               !Self.sanitizeBotWebAppURLString(rawMenuURL).isEmpty {
                await launchBotWebApp(chatId: resolvedChatId, botUserId: resolvedBotId, rawURL: rawMenuURL, isDark: isDark)
                return
            }
        }

        if !sanitizedURL.isEmpty,
           let fallbackURL = URL(string: sanitizedURL),
           let sc = fallbackURL.scheme?.lowercased(),
           (sc == "https" || sc == "http") {
            activeWebAppSession = ActiveWebAppSession(
                chatId: resolvedChatId,
                botUserId: resolvedBotId,
                botTitle: botTitle,
                launchId: 0,
                url: fallbackURL
            )
            return
        }

        presentNativeAlert(
            title: botTitle,
            message: "This bot has not configured an active Mini Web App."
        )
    }

    /// Launches a direct-link Mini App (`https://t.me/<bot>/<short_name>?startapp=.` or using TDLib + + /
    /// `https://t.me/<bot>?startapp=.`) `searchPublicChat` `searchWebApp` `getWebAppLinkUrl` `getMainWebApp`.
    public func launchDirectLinkMiniApp(
        botUsername: String,
        appShortName: String?,
        startParameter: String
    ) async -> Bool {
        let cleanBot = botUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@/ "))
        guard !cleanBot.isEmpty,
              let chatJson = try? await engine.send(["@type": "searchPublicChat", "username": .string(cleanBot)]),
              let chatId = chatJson["id"].int64Value,
              chatId != 0
        else {
            return false
        }
        ingestChat(chatJson)
        let botUserId = dialogsById[chatId]?.peerId ?? chatJson["type"]["user_id"].int64Value ?? 0
        guard botUserId > 0 else { return false }

        let isDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let botTitle = usersById[botUserId]?.fullName ?? dialogsById[chatId]?.title ?? cleanBot

        if let appShortName, !appShortName.isEmpty {
            let openParams = makeWebAppOpenParameters(isDark: isDark, shortAppName: appShortName)
            _ = try? await engine.send([
                "@type": "searchWebApp",
                "bot_user_id": .int(botUserId),
                "web_app_short_name": .string(appShortName)
            ])
            if let linkResp = try? await engine.send([
                "@type": "getWebAppLinkUrl",
                "chat_id": .int(selectedChatId ?? chatId),
                "bot_user_id": .int(botUserId),
                "web_app_short_name": .string(appShortName),
                "start_parameter": .string(startParameter),
                "allow_write_access": true,
                "parameters": openParams
            ]),
            let urlStr = Optional(Self.sanitizeBotWebAppURLString(linkResp["url"].stringValue)),
            !urlStr.isEmpty,
            let resolvedURL = URL(string: urlStr) {
                activeWebAppSession = ActiveWebAppSession(
                    chatId: selectedChatId ?? chatId,
                    botUserId: botUserId,
                    botTitle: botTitle,
                    launchId: 0,
                    url: resolvedURL
                )
                return true
            }
        }

        await launchBotWebApp(
            chatId: selectedChatId ?? chatId,
            botUserId: botUserId,
            startParameter: startParameter,
            isDark: isDark
        )
        return activeWebAppSession != nil
    }

    /// Invokes a custom Bot Mini Web App method (`web_app_invoke_custom_method` -> `sendWebAppCustomRequest`,
    /// e.g. `CloudStorage`).
    public func invokeWebAppCustomMethod(botUserId: Int64, method: String, parametersJSON: String) async -> (result: String?, error: String?) {
        do {
            let resp = try await engine.send([
                "@type": "sendWebAppCustomRequest",
                "bot_user_id": .int(botUserId),
                "method": .string(method),
                "parameters": .string(parametersJSON.isEmpty ? "{}" : parametersJSON)
            ])
            return (resp["result"].stringValue ?? "{}", nil)
        } catch {
            return (nil, error.message)
        }
    }

    /// Grants write access to a Mini App bot (`web_app_request_write_access` -> `allowBotToSendMessages`).
    public func allowBotWriteAccess(botUserId: Int64) async -> Bool {
        do {
            _ = try await engine.send([
                "@type": "allowBotToSendMessages",
                "bot_user_id": .int(botUserId)
            ])
            return true
        } catch {
            return false
        }
    }

    /// Closes the active Bot Mini Web App sheet and notifies TDLib (`closeWebApp`) when `launchId .= 0`.
    public func closeActiveWebApp() {
        let launchId = activeWebAppSession?.launchId ?? 0
        activeWebAppSession = nil
        if launchId != 0 {
            Task {
                await engine.sendFireAndForget([
                    "@type": "closeWebApp",
                    "web_app_launch_id": .string(String(launchId))
                ])
            }
        }
    }

    /// Sends result data from a Bot Mini Web App (`web_app_data_send` -> `sendWebAppData`) and closes the Mini
    /// App sheet.
    public func sendWebAppData(botUserId: Int64, buttonText: String, data: String) async {
        closeActiveWebApp()
        do {
            _ = try await engine.send([
                "@type": "sendWebAppData",
                "bot_user_id": .int(botUserId),
                "button_text": .string(buttonText),
                "data": .string(data)
            ])
            outgoingSendScrollTrigger &+= 1
        } catch {
            lastErrorMessage = error.message
            presentToast(error.message, kind: .error)
        }
    }

    /// Executes a bot or channel inline keyboard button (`getCallbackQueryAnswer`, in-app Mini WebApp, URL, or
    /// external inline switch, clipboard copy).
    public func activateInlineKeyboardButton(_ button: InlineKeyboardButtonItem, in message: ChatMessage) async {
        switch button.action {
        case .callback(let dataBase64):
            do {
                let resp = try await engine.send([
                    "@type": "getCallbackQueryAnswer",
                    "chat_id": .int(message.chatId),
                    "message_id": .int(message.id),
                    "payload": [
                        "@type": "callbackQueryPayloadData",
                        "data": .string(dataBase64)
                    ]
                ])
                if let alertText = resp["text"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                   alertText.isEmpty == false {
                    let chatTitle = dialogsById[message.chatId]?.title ?? message.senderName
                    presentNativeAlert(
                        title: chatTitle.isEmpty ? "Telegram" : chatTitle,
                        message: alertText
                    )
                }
                if let urlStr = resp["url"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                   urlStr.isEmpty == false,
                   let url = URL(string: urlStr) {
                    await openTelegramOrExternalURL(url)
                }
            } catch {
                presentNativeAlert(title: "Action Unavailable", message: error.message)
            }

        case .webApp(let webAppURL):
            let botId = message.senderUserId ?? dialogsById[message.chatId]?.peerId ?? 0
            let isDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            await launchBotWebApp(
                chatId: message.chatId,
                botUserId: botId,
                rawURL: webAppURL,
                isDark: isDark
            )

        case .url(let urlString):
            let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed) {
                await openTelegramOrExternalURL(url)
            }

        case .switchInline(let query, let inCurrentChat):
            let rawHandle = message.senderUserId.flatMap { usersById[$0]?.username }
                ?? dialogsById[message.chatId]?.handle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                ?? ""
            let prefix = rawHandle.isEmpty ? "" : "@\(rawHandle) "
            composerText = "\(prefix)\(query)"
            if !inCurrentChat {
                isQuickSwitcherPresented = true
            }

        case .copyText(let textToCopy):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(textToCopy, forType: .string)
            presentToast("Copied to Clipboard", kind: .copied)
        }
    }

    /// Sends a label tapped from a bot's custom `ReplyKeyboardMarkup` and collapses one-time keyboards automatically.
    public func sendReplyKeyboardButton(_ buttonText: String, in chatId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        if replyKeyboardsByChatId[targetChatId]?.isOneTime == true {
            isReplyKeyboardExpanded = false
            replyKeyboardsByChatId.removeValue(forKey: targetChatId)
            if selectedChatId == targetChatId {
                activeReplyKeyboard = nil
            }
        }
        await sendText(buttonText, chatId: targetChatId)
    }

    /// Starts a Telegram bot (`sendBotStartMessage` with deep-link parameter support, falling back cleanly to
    /// `/start`).
    public func startBot(botUserId: Int64, chatId: Int64, parameter: String = "") async {
        let cleanParam = parameter.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanParam.isEmpty == false {
            do {
                let sent = try await engine.send([
                    "@type": "sendBotStartMessage",
                    "bot_user_id": .int(botUserId),
                    "chat_id": .int(chatId),
                    "parameter": .string(cleanParam)
                ])
                if let parsed = parseMessage(sent) {
                    upsertMessage(parsed)
                    if chatId == selectedChatId {
                        outgoingSendScrollTrigger &+= 1
                    }
                }
                return
            } catch {
                await sendText("/start \(cleanParam)", chatId: chatId)
                return
            }
        }

        await sendText("/start", chatId: chatId)
    }

    /// Convenience overload starting the bot in the currently selected conversation.
    public func startBot(parameter: String = "") async {
        guard let dialog = selectedDialog else { return }
        await startBot(botUserId: dialog.peerId, chatId: dialog.id, parameter: parameter)
    }

    // MARK: - Broadcast Channels & Linked Discussion Comments (`openChannelDiscussion`, `joinActiveChat`, `fetchMessageComments`, `sendCommentReply`)

    /// Opens the linked discussion supergroup for a broadcast channel (`getSupergroupFullInfo` -> navigating
    /// `linked_chat_id`), immediately when cached or showing an informative Liquid Glass toast when no discussion chat is linked.
    public func openChannelDiscussion(for chatId: Int64? = nil) async {
        guard let cid = chatId ?? selectedChatId else { return }

        let cachedLinked = dialogsById[cid]?.linkedDiscussionChatId
            ?? ((activePeerFullInfo?.chatId == cid) ? activePeerFullInfo?.linkedChatId : nil)
        if let linkedId = cachedLinked, linkedId != 0 {
            if dialogsById[linkedId] == nil,
               let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(linkedId)]) {
                ingestChat(chatJson)
            }
            selectedChatId = linkedId
            return
        }

        if let sgId = dialogsById[cid]?.supergroupId, sgId != 0 {
            if let full = try? await engine.send(["@type": "getSupergroupFullInfo", "supergroup_id": .int(sgId)]) {
                let linkedId = full["linked_chat_id"].int64Value ?? 0
                if var channelDialog = dialogsById[cid] {
                    channelDialog.linkedDiscussionChatId = linkedId != 0 ? linkedId : nil
                    channelDialog.hasLinkedDiscussion = linkedId != 0
                    dialogsById[cid] = channelDialog
                    if selectedChatId == cid {
                        selectedDialog = channelDialog
                    }
                }
                if linkedId != 0 {
                    if dialogsById[linkedId] == nil,
                       let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(linkedId)]) {
                        ingestChat(chatJson)
                    }
                    selectedChatId = linkedId
                    return
                }
            }
        }

        presentToast(
            "No Discussion Group",
            subtitle: "This channel does not have a linked discussion chat.",
            kind: .info
        )
    }

    public func requiresJoinApproval(for chatId: Int64) -> Bool {
        guard let sgId = dialogsById[chatId]?.supergroupId else { return false }
        return supergroupsById[sgId]?["join_by_request"].boolValue ?? false
    }

    /// Joins the active public channel or supergroup (`joinChat`) and refreshes posting/membership state
    /// (supporting `join_by_request`).
    public func joinActiveChat(chatId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        let needsApproval = requiresJoinApproval(for: targetChatId)
        do {
            _ = try await engine.send([
                "@type": "joinChat",
                "chat_id": .int(targetChatId)
            ])
            if needsApproval {
                presentToast("Request to join sent to admins", kind: .info)
                return
            }
            if var dialog = dialogsById[targetChatId] {
                dialog.isMember = true
                if dialog.kind != .channel {
                    dialog.canSendMessages = chatBaseCanSendByChatId[targetChatId] ?? true
                }
                dialogsById[targetChatId] = dialog
                rebuildFilteredDialogs()
            }
            showTransientStatus("Joined \(dialogsById[targetChatId]?.title ?? "conversation")")
            await loadActivePeerFullInfo(for: targetChatId)
            await loadInitialHistory(for: targetChatId)
        } catch {
            if error.message.localizedCaseInsensitiveContains("INVITE_REQUEST_SENT") {
                presentToast("Request to join sent to admins", kind: .info)
                return
            }
            lastErrorMessage = error.message
            showTransientStatus(error.message)
        }
    }

    // MARK: - Inline `tdesktop`-Style Channel Discussion Thread (`openCommentsThread` / Live Sync / 120Hz Send)

    /// Navigates inline into a channel post's linked discussion thread without opening a modal popup.
    public func openCommentsThread(for post: ChatMessage) {
        let cacheKey = "\(post.chatId):\(post.id)"
        activeCommentsReplyTarget = nil
        activeCommentsChannelPost = post
        if var warmCached = cachedThreadCommentsByKey[cacheKey] {
            sanitizeAndResolveCommentReplies(
                &warmCached,
                rootPost: post,
                discussionThreadId: messageThreadTargets[cacheKey]?.threadId
            )
            activeCommentsThreadMessages = warmCached
            activeCommentsMessagesVersion &+= 1
            isCommentsThreadLoading = false
        } else {
            activeCommentsThreadMessages = []
            activeCommentsMessagesVersion &+= 1
            isCommentsThreadLoading = true
        }
        canLoadOlderCommentsThread = false
        isLoadingOlderCommentsThread = false

        Task { [weak self] in
            await self?.refreshActiveCommentsThread(for: post)
        }
    }

    /// Exits the inline channel comments stage and returns to the parent broadcast channel at its exact scroll offset.
    public func closeCommentsThread() {
        let previousDiscChatId = activeDiscussionThreadTarget?.discussionChatId
        activeDiscussionThreadTarget = nil
        activeCommentsChannelPost = nil
        activeCommentsReplyTarget = nil
        isCommentsThreadLoading = false
        isLoadingOlderCommentsThread = false
        if let discId = previousDiscChatId, discId != 0, discId != selectedChatId {
            Task { [weak self] in
                await self?.engine.sendFireAndForget(["@type": "closeChat", "chat_id": .int(discId)])
            }
        }
    }

    /// Concurrently resolves `getMessageThread` + `getMessageThreadHistory` and subscribes to live discussion updates.
    internal func refreshActiveCommentsThread(for post: ChatMessage) async {
        let cacheKey = "\(post.chatId):\(post.id)"
        async let threadInfoTask = try? engine.send([
            "@type": "getMessageThread",
            "chat_id": .int(post.chatId),
            "message_id": .int(post.id)
        ])
        async let historyTask = try? engine.send([
            "@type": "getMessageThreadHistory",
            "chat_id": .int(post.chatId),
            "message_id": .int(post.id),
            "from_message_id": 0,
            "offset": 0,
            "limit": 80
        ])

        let (threadInfo, historyResp) = await (threadInfoTask, historyTask)
        guard activeCommentsChannelPost?.id == post.id,
              activeCommentsChannelPost?.chatId == post.chatId
        else {
            return
        }

        var discussionChatId: Int64? = messageThreadTargets[cacheKey]?.discussionChatId
        var discussionThreadId: Int64? = messageThreadTargets[cacheKey]?.threadId

        if let threadInfo,
           let discChatId = threadInfo["chat_id"].int64Value,
           let discThreadId = threadInfo["message_thread_id"].int64Value,
           discChatId != 0, discThreadId != 0 {
            discussionChatId = discChatId
            discussionThreadId = discThreadId
            messageThreadTargets[cacheKey] = (discChatId, discThreadId)
        }

        if let discChatId = discussionChatId, let discThreadId = discussionThreadId {
            let prevDiscChatId = activeDiscussionThreadTarget?.discussionChatId
            activeDiscussionThreadTarget = (
                channelChatId: post.chatId,
                channelPostId: post.id,
                discussionChatId: discChatId,
                threadId: discThreadId
            )
            if prevDiscChatId != discChatId {
                await engine.sendFireAndForget(["@type": "openChat", "chat_id": .int(discChatId)])
            }
        }

        var collectedById: [Int64: ChatMessage] = [:]
        if let threadInfo {
            for raw in (threadInfo["messages"].arrayValue ?? []).reversed() {
                harvestFilesRecursively(from: raw)
                if let item = parseMessage(raw, batchLookup: collectedById),
                   item.id != discussionThreadId && item.id != post.id {
                    collectedById[item.id] = item
                }
            }
        }

        var rawBatchCount = 0
        if let historyResp {
            let rawItems = historyResp["messages"].arrayValue ?? []
            rawBatchCount = rawItems.count
            for raw in rawItems.reversed() {
                harvestFilesRecursively(from: raw)
                if let item = parseMessage(raw, batchLookup: collectedById),
                   item.id != discussionThreadId && item.id != post.id {
                    collectedById[item.id] = item
                }
            }
        }

        if collectedById.isEmpty,
           let discChatId = discussionChatId,
           let discThreadId = discussionThreadId,
           let discResp = try? await engine.send([
               "@type": "getMessageThreadHistory",
               "chat_id": .int(discChatId),
               "message_id": .int(discThreadId),
               "from_message_id": 0,
               "offset": 0,
               "limit": 80
           ]) {
            let rawItems = discResp["messages"].arrayValue ?? []
            rawBatchCount = max(rawBatchCount, rawItems.count)
            for raw in rawItems.reversed() {
                harvestFilesRecursively(from: raw)
                if let item = parseMessage(raw, batchLookup: collectedById),
                   item.id != discThreadId && item.id != post.id {
                    collectedById[item.id] = item
                }
            }
        }

        guard activeCommentsChannelPost?.id == post.id,
              activeCommentsChannelPost?.chatId == post.chatId
        else {
            return
        }

        // Preserve any in-flight optimistic negative-ID comments created while the RPC was running
        for existing in activeCommentsThreadMessages where existing.id < 0 {
            collectedById[existing.id] = existing
        }

        var comments = Array(collectedById.values)
        comments.sort(by: Self.isMessageOrderedBefore)
        sanitizeAndResolveCommentReplies(&comments, rootPost: post, discussionThreadId: discussionThreadId)
        recomputeMessageClusters(&comments)
        cachedThreadCommentsByKey[cacheKey] = comments
        activeCommentsThreadMessages = comments
        activeCommentsMessagesVersion &+= 1
        isCommentsThreadLoading = false
        canLoadOlderCommentsThread = rawBatchCount >= 35

        await hydrateMissingCommentAuthors(for: post, discussionThreadId: discussionThreadId)
    }

    /// Paginates older comments upward inside the active channel discussion thread.
    public func loadOlderCommentsInActiveThread() async {
        guard !isLoadingOlderCommentsThread,
              canLoadOlderCommentsThread,
              let post = activeCommentsChannelPost,
              let oldestPositiveId = activeCommentsThreadMessages.first(where: { $0.id > 0 })?.id
        else {
            return
        }
        isLoadingOlderCommentsThread = true
        defer { isLoadingOlderCommentsThread = false }

        let cacheKey = "\(post.chatId):\(post.id)"
        let targetInfo = messageThreadTargets[cacheKey]
        let discThreadId = targetInfo?.threadId

        guard let resp = try? await engine.send([
            "@type": "getMessageThreadHistory",
            "chat_id": .int(post.chatId),
            "message_id": .int(post.id),
            "from_message_id": .int(oldestPositiveId),
            "offset": 0,
            "limit": 60
        ]) else {
            canLoadOlderCommentsThread = false
            return
        }

        guard activeCommentsChannelPost?.id == post.id,
              activeCommentsChannelPost?.chatId == post.chatId
        else {
            return
        }

        let rawArr = resp["messages"].arrayValue ?? []
        if rawArr.isEmpty {
            canLoadOlderCommentsThread = false
            return
        }

        var mergedById: [Int64: ChatMessage] = Dictionary(
            uniqueKeysWithValues: activeCommentsThreadMessages.map { ($0.id, $0) }
        )
        var addedAny = false
        for raw in rawArr.reversed() {
            harvestFilesRecursively(from: raw)
            if let item = parseMessage(raw, batchLookup: mergedById),
               item.id != discThreadId && item.id != post.id && mergedById[item.id] == nil {
                mergedById[item.id] = item
                addedAny = true
            }
        }

        if !addedAny {
            canLoadOlderCommentsThread = false
            return
        }

        var updated = Array(mergedById.values)
        updated.sort(by: Self.isMessageOrderedBefore)
        sanitizeAndResolveCommentReplies(&updated, rootPost: post, discussionThreadId: discThreadId)
        recomputeMessageClusters(&updated)
        cachedThreadCommentsByKey[cacheKey] = updated
        activeCommentsThreadMessages = updated
        activeCommentsMessagesVersion &+= 1
        canLoadOlderCommentsThread = rawArr.count >= 25

        await hydrateMissingCommentAuthors(for: post, discussionThreadId: discThreadId)
    }

    /// Strips redundant root-thread reply headers on top-level comments and resolves nested comment replies in O(1).
    internal func sanitizeAndResolveCommentReplies(
        _ comments: inout [ChatMessage],
        rootPost: ChatMessage,
        discussionThreadId: Int64?
    ) {
        let byId = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
        let channelTitle = dialogsById[rootPost.chatId]?.title ?? rootPost.senderName

        for idx in comments.indices {
            let msg = comments[idx]
            if let avatarId = msg.senderAvatarFileId, avatarId != 0, localFileURLs[avatarId] == nil {
                downloadFile(fileId: avatarId, priority: 12)
            }

            guard let replyId = msg.replyToMessageId, replyId != 0 else { continue }
            let hasExplicitQuote = !(msg.replyPreview?.quoteText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            let isRootReply = (replyId == rootPost.id) || (discussionThreadId != nil && replyId == discussionThreadId)

            if isRootReply {
                if !hasExplicitQuote {
                    comments[idx].replyPreview = nil
                } else {
                    let thumbId = Self.primaryReplyThumbnailFileId(for: rootPost.content)
                    comments[idx].replyPreview = ReplyPreview(
                        chatId: rootPost.chatId,
                        messageId: rootPost.id,
                        senderName: channelTitle,
                        excerpt: Self.replyExcerptText(for: rootPost),
                        quoteText: msg.replyPreview?.quoteText,
                        quoteEntities: msg.replyPreview?.quoteEntities,
                        mediaBadge: rootPost.content.sidebarMediaBadge,
                        thumbnailFileId: thumbId
                    )
                }
            } else if let parent = byId[replyId] {
                let thumbId = Self.primaryReplyThumbnailFileId(for: parent.content)
                comments[idx].replyPreview = ReplyPreview(
                    chatId: parent.chatId,
                    messageId: parent.id,
                    senderName: parent.senderName,
                    excerpt: Self.replyExcerptText(for: parent),
                    quoteText: msg.replyPreview?.quoteText,
                    quoteEntities: msg.replyPreview?.quoteEntities,
                    mediaBadge: parent.content.sidebarMediaBadge,
                    thumbnailFileId: thumbId
                )
            } else if msg.replyPreview?.senderName == "Loading…", msg.id > 0, replyId > 0 {
                scheduleMessageReplyHydration(
                    inChatId: msg.chatId,
                    messageId: msg.id,
                    targetChatId: msg.replyPreview?.chatId ?? msg.chatId,
                    targetMessageId: replyId,
                    quoteText: msg.replyPreview?.quoteText
                )
            }
        }
    }

    /// Hydrates any unloaded comment authors (`getUser` / `getChat`) so names and avatars never stay on placeholder values.
    internal func hydrateMissingCommentAuthors(for post: ChatMessage, discussionThreadId: Int64?) async {
        let current = activeCommentsThreadMessages
        var missingUserIds = Set<Int64>()
        var missingChatIds = Set<Int64>()

        for msg in current {
            if let uid = msg.senderUserId, uid != 0, (usersById[uid] == nil || msg.senderName == "Telegram") {
                missingUserIds.insert(uid)
            }
            if let cid = msg.senderChatId, cid != 0, (dialogsById[cid] == nil || msg.senderName == "Telegram") {
                missingChatIds.insert(cid)
            }
        }

        guard !missingUserIds.isEmpty || !missingChatIds.isEmpty else { return }

        for uid in missingUserIds {
            if let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
               let profile = TDLibMapper.parseUser(uJson) {
                usersById[profile.id] = profile
                if let avId = profile.avatarFileId, avId != 0 {
                    downloadFile(fileId: avId, priority: 14)
                }
            }
        }
        for cid in missingChatIds {
            if let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)]) {
                ingestChatWithoutRebuild(cJson)
                if let avId = dialogsById[cid]?.avatarFileId, avId != 0 {
                    downloadFile(fileId: avId, priority: 14)
                }
            }
        }

        guard activeCommentsChannelPost?.id == post.id,
              activeCommentsChannelPost?.chatId == post.chatId
        else {
            return
        }

        var list = activeCommentsThreadMessages
        var didMutate = false
        for idx in list.indices {
            if let uid = list[idx].senderUserId, let user = usersById[uid] {
                if list[idx].senderName != user.fullName || list[idx].senderAvatarFileId != user.avatarFileId {
                    list[idx].senderName = user.fullName
                    list[idx].senderAvatarFileId = user.avatarFileId
                    list[idx].senderEmojiStatusId = user.emojiStatusCustomEmojiId
                    list[idx].senderIsPremium = user.isPremium
                    didMutate = true
                }
            } else if let cid = list[idx].senderChatId, let chat = dialogsById[cid] {
                if list[idx].senderName != chat.title || list[idx].senderAvatarFileId != chat.avatarFileId {
                    list[idx].senderName = chat.title
                    list[idx].senderAvatarFileId = chat.avatarFileId
                    list[idx].senderEmojiStatusId = chat.emojiStatusCustomEmojiId
                    list[idx].senderIsPremium = chat.isPremium
                    didMutate = true
                }
            }
        }

        if didMutate {
            sanitizeAndResolveCommentReplies(&list, rootPost: post, discussionThreadId: discussionThreadId)
            recomputeMessageClusters(&list)
            let cacheKey = "\(post.chatId):\(post.id)"
            cachedThreadCommentsByKey[cacheKey] = list
            activeCommentsThreadMessages = list
            activeCommentsMessagesVersion &+= 1
        }
    }

    /// Inserts an optimistic comment bubble on Frame 0 with 120Hz throw + `SentMessage.caf` swoosh, then sends to TDLib.
    public func sendCommentReplyOptimistic(text: String, silently: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let post = activeCommentsChannelPost else { return }

        let cacheKey = "\(post.chatId):\(post.id)"
        let cachedTarget = messageThreadTargets[cacheKey]
        let initialDiscussionChatId = cachedTarget?.discussionChatId ?? post.chatId
        let explicitReply = activeCommentsReplyTarget
        activeCommentsReplyTarget = nil

        let parsedFormattedJson = Self.parseOutboundFormattedTextJSON(trimmed)
        let formattedContent = TDLibMapper.parseFormattedText(parsedFormattedJson)

        let tempId = nextOptimisticMessageId
        nextOptimisticMessageId &-= 1
        let now = Date.now
        let optimistic = ChatMessage(
            id: tempId,
            chatId: initialDiscussionChatId,
            senderUserId: currentUser?.id,
            senderName: currentUser?.fullName ?? "You",
            senderAvatarFileId: currentUser?.avatarFileId,
            senderColorSlot: currentUser?.colorSlot ?? .blue,
            isOutgoing: true,
            content: .text(formattedContent, webPage: nil),
            formattedText: formattedContent,
            timestamp: now,
            replyToMessageId: explicitReply?.messageId ?? cachedTarget?.threadId,
            replyPreview: explicitReply,
            deliveryStatus: .sending,
            stableClientId: tempId,
            formattedTimeShort: FastTimeFormatter.shortTime(for: now)
        )

        recordOutgoingSendEntrance(renderId: tempId)
        var nextComments = activeCommentsThreadMessages
        nextComments.append(optimistic)
        recomputeMessageClusters(&nextComments)
        activeCommentsThreadMessages = nextComments
        cachedThreadCommentsByKey[cacheKey] = nextComments
        activeCommentsMessagesVersion &+= 1
        outgoingSendScrollTrigger &+= 1

        if var channelList = messagesByChatId[post.chatId],
           let pIdx = channelList.lastIndex(where: { $0.id == post.id }) {
            channelList[pIdx].replyCommentCount += 1
            messagesByChatId[post.chatId] = channelList
            if activeCommentsChannelPost?.id == post.id {
                activeCommentsChannelPost?.replyCommentCount = channelList[pIdx].replyCommentCount
            }
            if selectedChatId == post.chatId {
                syncActiveChatDerivedMessages()
            }
        }

        Task { [weak self] in
            guard let self else { return }
            var targetDiscussionChatId = cachedTarget?.discussionChatId ?? post.chatId
            var targetThreadRootId = cachedTarget?.threadId ?? post.id

            if cachedTarget == nil,
               let threadInfo = try? await self.engine.send([
                   "@type": "getMessageThread",
                   "chat_id": .int(post.chatId),
                   "message_id": .int(post.id)
               ]),
               let discChatId = threadInfo["chat_id"].int64Value,
               let discThreadId = threadInfo["message_thread_id"].int64Value,
               discChatId != 0, discThreadId != 0 {
                targetDiscussionChatId = discChatId
                targetThreadRootId = discThreadId
                self.messageThreadTargets[cacheKey] = (discChatId, discThreadId)
                if self.activeCommentsChannelPost?.id == post.id {
                    self.activeDiscussionThreadTarget = (post.chatId, post.id, discChatId, discThreadId)
                    await self.engine.sendFireAndForget(["@type": "openChat", "chat_id": .int(discChatId)])
                }
            }

            let replyToMsgId = explicitReply?.messageId ?? targetThreadRootId
            do {
                let sentJson = try await self.engine.send([
                    "@type": "sendMessage",
                    "chat_id": .int(targetDiscussionChatId),
                    "topic_id": [
                        "@type": "messageTopicThread",
                        "message_thread_id": .int(targetThreadRootId)
                    ],
                    "reply_to": [
                        "@type": "inputMessageReplyToMessage",
                        "chat_id": .int(targetDiscussionChatId),
                        "message_id": .int(replyToMsgId)
                    ],
                    "options": [
                        "@type": "messageSendOptions",
                        "disable_notification": .bool(silently),
                        "from_background": false,
                        "update_order_of_installed_sticker_sets": false
                    ],
                    "input_message_content": [
                        "@type": "inputMessageText",
                        "text": parsedFormattedJson,
                        "clear_draft": false
                    ]
                ])

                if var localSent = self.parseMessage(sentJson) {
                    localSent.stableClientId = tempId
                    if explicitReply == nil {
                        localSent.replyPreview = nil
                    } else if localSent.replyPreview == nil || localSent.replyPreview?.senderName == "Loading…" {
                        localSent.replyPreview = explicitReply
                    }
                    var list = self.activeCommentsThreadMessages
                    if let optIdx = list.firstIndex(where: { $0.id == tempId }) {
                        list[optIdx] = localSent
                        list.sort(by: Self.isMessageOrderedBefore)
                        self.sanitizeAndResolveCommentReplies(&list, rootPost: post, discussionThreadId: targetThreadRootId)
                        self.recomputeMessageClusters(&list)
                        self.activeCommentsThreadMessages = list
                        self.cachedThreadCommentsByKey[cacheKey] = list
                        self.activeCommentsMessagesVersion &+= 1
                    }
                }
            } catch {
                var list = self.activeCommentsThreadMessages
                if let optIdx = list.firstIndex(where: { $0.id == tempId }) {
                    list[optIdx].deliveryStatus = .failed
                    self.activeCommentsThreadMessages = list
                    self.cachedThreadCommentsByKey[cacheKey] = list
                    self.activeCommentsMessagesVersion &+= 1
                }
                let errMsg = (error as? TDLibError)?.message ?? error.localizedDescription
                self.lastErrorMessage = errMsg
                self.presentToast(errMsg, kind: .error)
            }
        }
    }

    internal func ingestLiveMessageIntoActiveCommentsThread(
        _ message: ChatMessage,
        rawMessageJson: TDJSON,
        threadTarget: (channelChatId: Int64, channelPostId: Int64, discussionChatId: Int64, threadId: Int64)
    ) {
        let msgThreadId = rawMessageJson["topic_id"]["message_thread_id"].int64Value
            ?? rawMessageJson["message_thread_id"].int64Value
            ?? 0
        let belongsToThread = (msgThreadId == threadTarget.threadId)
            || (message.replyToMessageId == threadTarget.threadId)
            || activeCommentsThreadMessages.contains(where: { $0.id == message.replyToMessageId })
        guard belongsToThread, message.id != threadTarget.threadId else { return }

        harvestFilesRecursively(from: rawMessageJson)
        var incoming = message
        var list = activeCommentsThreadMessages
        if incoming.isOutgoing {
            if let optIdx = list.firstIndex(where: {
                ($0.id < 0 && $0.isOutgoing && $0.text == incoming.text) || $0.id == incoming.id
            }) {
                let prev = list[optIdx]
                incoming.stableClientId = prev.stableClientId ?? prev.id
                incoming.replyPreview = prev.replyPreview
                list.remove(at: optIdx)
            }
        } else if list.contains(where: { $0.id == incoming.id }) == false {
            if abs(incoming.timestamp.timeIntervalSinceNow) < 6.0 {
                MessageEntranceCoordinator.shared.registerIncomingBatch(
                    items: [(renderIdentity: incoming.stableRenderIdentity, messageId: incoming.id)],
                    soundEnabled: soundEffectsEnabled,
                    isNearBottom: true,
                    isLiveScrolling: isUserLiveScrolling
                )
            }
        }

        list.removeAll { $0.id == incoming.id }
        list.append(incoming)
        list.sort(by: Self.isMessageOrderedBefore)
        if let rootPost = activeCommentsChannelPost {
            sanitizeAndResolveCommentReplies(&list, rootPost: rootPost, discussionThreadId: threadTarget.threadId)
        }
        recomputeMessageClusters(&list)

        let cacheKey = "\(threadTarget.channelChatId):\(threadTarget.channelPostId)"
        activeCommentsThreadMessages = list
        cachedThreadCommentsByKey[cacheKey] = list
        activeCommentsMessagesVersion &+= 1

        if incoming.senderName == "Telegram", let rootPost = activeCommentsChannelPost {
            Task { [weak self] in
                await self?.hydrateMissingCommentAuthors(for: rootPost, discussionThreadId: threadTarget.threadId)
            }
        }

        if !incoming.isOutgoing,
           var channelList = messagesByChatId[threadTarget.channelChatId],
           let pIdx = channelList.lastIndex(where: { $0.id == threadTarget.channelPostId }) {
            let nextCount = max(channelList[pIdx].replyCommentCount + 1, list.count)
            channelList[pIdx].replyCommentCount = nextCount
            messagesByChatId[threadTarget.channelChatId] = channelList
            if activeCommentsChannelPost?.id == threadTarget.channelPostId {
                activeCommentsChannelPost?.replyCommentCount = nextCount
            }
            if selectedChatId == threadTarget.channelChatId {
                syncActiveChatDerivedMessages()
            }
        }
    }

    internal func ingestConfirmedSendIntoActiveCommentsThread(
        _ message: ChatMessage,
        oldId: Int64,
        threadTarget: (channelChatId: Int64, channelPostId: Int64, discussionChatId: Int64, threadId: Int64)
    ) {
        var list = activeCommentsThreadMessages
        guard let matchIdx = list.firstIndex(where: {
            $0.id == oldId || ($0.id < 0 && $0.isOutgoing && $0.text == message.text) || $0.id == message.id
        }) else {
            return
        }
        var confirmed = message
        let matched = list[matchIdx]
        confirmed.stableClientId = matched.stableClientId ?? matched.id
        confirmed.replyPreview = matched.replyPreview
        list.removeAll {
            $0.id == oldId || $0.id == confirmed.id || $0.id == matched.id
        }
        list.append(confirmed)
        list.sort(by: Self.isMessageOrderedBefore)
        if let rootPost = activeCommentsChannelPost {
            sanitizeAndResolveCommentReplies(&list, rootPost: rootPost, discussionThreadId: threadTarget.threadId)
        }
        recomputeMessageClusters(&list)

        let cacheKey = "\(threadTarget.channelChatId):\(threadTarget.channelPostId)"
        activeCommentsThreadMessages = list
        cachedThreadCommentsByKey[cacheKey] = list
        activeCommentsMessagesVersion &+= 1
    }

    internal func mutateActiveCommentsThreadMessageIfPresent(
        chatId: Int64,
        messageId: Int64,
        _ body: (inout ChatMessage) -> Void
    ) {
        guard let target = activeDiscussionThreadTarget,
              target.discussionChatId == chatId,
              let idx = activeCommentsThreadMessages.lastIndex(where: { $0.id == messageId })
        else {
            return
        }
        var list = activeCommentsThreadMessages
        body(&list[idx])
        activeCommentsThreadMessages = list
        cachedThreadCommentsByKey["\(target.channelChatId):\(target.channelPostId)"] = list
        activeCommentsMessagesVersion &+= 1
    }

    internal func removeActiveCommentsThreadMessagesIfPresent(chatId: Int64, ids: Set<Int64>) {
        guard let target = activeDiscussionThreadTarget,
              target.discussionChatId == chatId,
              activeCommentsThreadMessages.contains(where: { ids.contains($0.id) })
        else {
            return
        }
        var list = activeCommentsThreadMessages
        list.removeAll { ids.contains($0.id) }
        recomputeMessageClusters(&list)
        activeCommentsThreadMessages = list
        cachedThreadCommentsByKey["\(target.channelChatId):\(target.channelPostId)"] = list
        activeCommentsMessagesVersion &+= 1
    }

    /// Loads chronological linked-discussion comments for a channel post (`getMessageThread` +
    /// `getMessageThreadHistory`).
    public func fetchMessageComments(chatId: Int64, messageId: Int64) async -> [ChatMessage] {
        let cacheKey = "\(chatId):\(messageId)"
        async let threadInfoTask = try? engine.send([
            "@type": "getMessageThread",
            "chat_id": .int(chatId),
            "message_id": .int(messageId)
        ])
        async let historyTask = try? engine.send([
            "@type": "getMessageThreadHistory",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "from_message_id": 0,
            "offset": 0,
            "limit": 50
        ])
        let (threadInfo, resp) = await (threadInfoTask, historyTask)

        var discussionChatId: Int64?
        var discussionThreadId: Int64?
        var seededMessages: [ChatMessage] = []

        if let threadInfo {
            if let discChatId = threadInfo["chat_id"].int64Value,
               let discThreadId = threadInfo["message_thread_id"].int64Value,
               discChatId != 0, discThreadId != 0 {
                discussionChatId = discChatId
                discussionThreadId = discThreadId
                messageThreadTargets[cacheKey] = (discChatId, discThreadId)
            }
            seededMessages = (threadInfo["messages"].arrayValue ?? []).compactMap { parseMessage($0) }
        }

        var collectedById: [Int64: ChatMessage] = [:]
        for item in seededMessages where item.id != discussionThreadId && item.id != messageId {
            collectedById[item.id] = item
        }

        if let resp {
            for item in (resp["messages"].arrayValue ?? []).compactMap({ parseMessage($0) })
            where item.id != discussionThreadId && item.id != messageId {
                collectedById[item.id] = item
            }
        }

        if collectedById.isEmpty,
           let discChatId = discussionChatId,
           let discThreadId = discussionThreadId,
           let discResp = try? await engine.send([
               "@type": "getMessageThreadHistory",
               "chat_id": .int(discChatId),
               "message_id": .int(discThreadId),
               "from_message_id": 0,
               "offset": 0,
               "limit": 50
           ]) {
            for item in (discResp["messages"].arrayValue ?? []).compactMap({ parseMessage($0) })
            where item.id != discThreadId && item.id != messageId {
                collectedById[item.id] = item
            }
        }

        var comments = Array(collectedById.values)
        comments.sort(by: Self.isMessageOrderedBefore)
        recomputeMessageClusters(&comments)
        cachedThreadCommentsByKey[cacheKey] = comments
        return comments
    }

    /// Posts a comment into a channel post's linked discussion thread (`getMessageThread` -> `sendMessage`
    /// into `discussionChatId`).
    public func sendCommentReply(chatId: Int64, threadMessageId: Int64, text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }

        let cacheKey = "\(chatId):\(threadMessageId)"
        var targetDiscussionChatId = chatId
        var targetThreadRootId = threadMessageId

        if let cached = messageThreadTargets[cacheKey] {
            targetDiscussionChatId = cached.discussionChatId
            targetThreadRootId = cached.threadId
        } else if let threadInfo = try? await engine.send([
            "@type": "getMessageThread",
            "chat_id": .int(chatId),
            "message_id": .int(threadMessageId)
        ]),
        let discChatId = threadInfo["chat_id"].int64Value,
        let discThreadId = threadInfo["message_thread_id"].int64Value,
        discChatId != 0, discThreadId != 0 {
            targetDiscussionChatId = discChatId
            targetThreadRootId = discThreadId
            messageThreadTargets[cacheKey] = (discChatId, discThreadId)
        }

        let parsedFormattedJson = Self.parseOutboundFormattedTextJSON(trimmed)
        do {
            _ = try await engine.send([
                "@type": "sendMessage",
                "chat_id": .int(targetDiscussionChatId),
                "topic_id": [
                    "@type": "messageTopicThread",
                    "message_thread_id": .int(targetThreadRootId)
                ],
                "reply_to": [
                    "@type": "inputMessageReplyToMessage",
                    "chat_id": .int(targetDiscussionChatId),
                    "message_id": .int(targetThreadRootId)
                ],
                "input_message_content": [
                    "@type": "inputMessageText",
                    "text": parsedFormattedJson,
                    "clear_draft": false
                ]
            ])

            if var list = messagesByChatId[chatId],
               let idx = list.lastIndex(where: { $0.id == threadMessageId }) {
                list[idx].replyCommentCount += 1
                messagesByChatId[chatId] = list
                if selectedChatId == chatId {
                    syncActiveChatDerivedMessages()
                }
            }
        } catch {
            lastErrorMessage = error.message
            presentToast(error.message, kind: .error)
        }
    }

    // MARK: - Custom Emoji Reactions & `getMessageAvailableReactions`

    /// Toggles a Telegram Premium / VIP custom emoji reaction (`reactionTypeCustomEmoji`) on `message` with
    /// instant optimistic feedback.
    public func toggleCustomEmojiReaction(_ customEmojiId: Int64, on message: ChatMessage) {
        guard customEmojiId != 0 else { return }
        ensureCustomEmojisLoaded([customEmojiId])

        let alreadyChosen = message.reactions.contains { $0.customEmojiId == customEmojiId && $0.isSelectedByMe }
        if !alreadyChosen {
            MessagesSoundEffectsPlayer.shared.playTapback(enabled: soundEffectsEnabled)
        }
        if var list = messagesByChatId[message.chatId],
           let idx = list.lastIndex(where: { $0.id == message.id }) {
            var updated = list[idx].reactions
            if let rIdx = updated.firstIndex(where: { $0.customEmojiId == customEmojiId }) {
                if alreadyChosen {
                    updated[rIdx].isSelectedByMe = false
                    updated[rIdx].count = max(updated[rIdx].count - 1, 0)
                    if updated[rIdx].count == 0 {
                        updated.remove(at: rIdx)
                    }
                } else if !updated[rIdx].isSelectedByMe {
                    updated[rIdx].isSelectedByMe = true
                    updated[rIdx].count += 1
                }
            } else if !alreadyChosen {
                let fallbackEmoji = customEmojiStickers[customEmojiId]?.emoji ?? "✨"
                updated.append(
                    MessageReaction(
                        emoji: fallbackEmoji.isEmpty ? "✨" : fallbackEmoji,
                        customEmojiId: customEmojiId,
                        count: 1,
                        isSelectedByMe: true
                    )
                )
            }
            list[idx].reactions = updated
            messagesByChatId[message.chatId] = list
            if selectedChatId == message.chatId {
                syncActiveChatDerivedMessages()
            }
        }
        mutateActiveCommentsThreadMessageIfPresent(chatId: message.chatId, messageId: message.id) { targetMsg in
            var updated = targetMsg.reactions
            if let rIdx = updated.firstIndex(where: { $0.customEmojiId == customEmojiId }) {
                if alreadyChosen {
                    updated[rIdx].isSelectedByMe = false
                    updated[rIdx].count = max(updated[rIdx].count - 1, 0)
                    if updated[rIdx].count == 0 {
                        updated.remove(at: rIdx)
                    }
                } else if !updated[rIdx].isSelectedByMe {
                    updated[rIdx].isSelectedByMe = true
                    updated[rIdx].count += 1
                }
            } else if !alreadyChosen {
                let fallbackEmoji = customEmojiStickers[customEmojiId]?.emoji ?? "✨"
                updated.append(
                    MessageReaction(
                        emoji: fallbackEmoji.isEmpty ? "✨" : fallbackEmoji,
                        customEmojiId: customEmojiId,
                        count: 1,
                        isSelectedByMe: true
                    )
                )
            }
            targetMsg.reactions = updated
        }

        let reactionType: TDJSON = [
            "@type": "reactionTypeCustomEmoji",
            "custom_emoji_id": .string(String(customEmojiId))
        ]
        Task {
            do throws(TDLibError) {
                if alreadyChosen {
                    _ = try await engine.send([
                        "@type": "removeMessageReaction",
                        "chat_id": .int(message.chatId),
                        "message_id": .int(message.id),
                        "reaction_type": reactionType
                    ])
                } else {
                    _ = try await engine.send([
                        "@type": "addMessageReaction",
                        "chat_id": .int(message.chatId),
                        "message_id": .int(message.id),
                        "reaction_type": reactionType,
                        "is_big": false,
                        "update_recent_reactions": true
                    ])
                }
            } catch {
                lastErrorMessage = error.message
                presentToast(error.message, kind: .error)
            }
        }
    }

    /// Queries allowed Unicode and Custom Emoji reactions for `(chatId, messageId)` via TDLib
    /// `getMessageAvailableReactions`.
    public func fetchAvailableReactions(chatId: Int64, messageId: Int64) async -> [AvailableReactionItem] {
        guard let resp = try? await engine.send([
            "@type": "getMessageAvailableReactions",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "row_size": 8
        ]) else {
            return ["❤️", "👍", "👎", "😂", "🔥", "🎉", "😢"].map { AvailableReactionItem(emoji: $0) }
        }

        var results: [AvailableReactionItem] = []
        var seenIds = Set<String>()
        var customIdsToLoad: [Int64] = []

        for sectionKey in ["top_reactions", "recent_reactions", "popular_reactions"] {
            for entry in resp[sectionKey].arrayValue ?? [] {
                let needsPremium = entry["needs_premium"].boolValue ?? false
                let rType = entry["type"]
                switch rType.typeName {
                case "reactionTypeEmoji":
                    guard let rawEmoji = rType["emoji"].stringValue, rawEmoji.isEmpty == false else { continue }
                    let emoji = TelegramReactionCatalog.colorPresentationEmoji(rawEmoji)
                    let dedupeKey = "emoji:\(TelegramReactionCatalog.tdlibWireReactionEmoji(emoji))"
                    let item = AvailableReactionItem(emoji: emoji, customEmojiId: nil, needsPremium: needsPremium)
                    if seenIds.insert(dedupeKey).inserted {
                        results.append(item)
                    }
                case "reactionTypeCustomEmoji":
                    guard let customId = rType["custom_emoji_id"].int64Value, customId != 0 else { continue }
                    let fallback = customEmojiStickers[customId]?.emoji ?? "✨"
                    let item = AvailableReactionItem(
                        emoji: fallback.isEmpty ? "✨" : fallback,
                        customEmojiId: customId,
                        needsPremium: needsPremium
                    )
                    if seenIds.insert(item.id).inserted {
                        results.append(item)
                        customIdsToLoad.append(customId)
                    }
                default:
                    break
                }
            }
        }

        if customIdsToLoad.isEmpty == false {
            ensureCustomEmojisLoaded(customIdsToLoad)
        }
        if results.isEmpty {
            return ["❤️", "👍", "👎", "😂", "🔥", "🎉", "😢"].map { AvailableReactionItem(emoji: $0) }
        }
        return results
    }

    // MARK: - `@mention` Member Autocomplete (`searchActiveChatMembers`)

    /// Searches group/supergroup participants matching `query` via TDLib `searchChatMembers`
    /// (`chatMembersFilterMention`).
    public func searchActiveChatMembers(query: String, chatId: Int64? = nil) async -> [ContactUserItem] {
        guard let targetChatId = chatId ?? selectedChatId,
              let dialog = dialogsById[targetChatId]
        else {
            return []
        }
        let cleanQuery = query.trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))

        if dialog.kind == .direct || dialog.kind == .bot {
            guard let peer = usersById[dialog.peerId] else { return [] }
            if cleanQuery.isEmpty
                || peer.fullName.localizedStandardContains(cleanQuery)
                || peer.username.localizedStandardContains(cleanQuery) {
                return [peer]
            }
            return []
        }

        var filterObj: [String: TDJSON] = ["@type": "chatMembersFilterMention"]
        if dialog.isForum, let topicId = selectedForumTopicId, topicId != 0 {
            filterObj["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(topicId)
            ]
        }

        guard let resp = try? await engine.send([
            "@type": "searchChatMembers",
            "chat_id": .int(targetChatId),
            "query": .string(cleanQuery),
            "limit": 20,
            "filter": .object(filterObj)
        ]) else {
            return []
        }

        var members: [ContactUserItem] = []
        var seenIds = Set<Int64>()
        for rawMember in resp["members"].arrayValue ?? [] {
            guard let uid = rawMember["member_id"]["user_id"].int64Value,
                  uid != 0,
                  uid != currentUser?.id,
                  seenIds.insert(uid).inserted
            else {
                continue
            }
            if let existing = usersById[uid] {
                if let avatarId = existing.avatarFileId {
                    downloadFile(fileId: avatarId, priority: 8)
                }
                members.append(existing)
            } else if let userJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                      let parsed = TDLibMapper.parseUser(userJson) {
                usersById[uid] = parsed
                if let avatarId = parsed.avatarFileId {
                    downloadFile(fileId: avatarId, priority: 8)
                }
                members.append(parsed)
            }
        }
        return members
    }

    // MARK: - Complete `+` Attachment Sending APIs (`sendAudioFiles`, `sendLocationMessage`, `sendContactMessage`)

    /// Sends one or more audio files as playable Telegram Music attachments (`inputMessageAudio`), extracting
    /// duration, title, and artist metadata via `AVURLAsset`.
    public func sendAudioFiles(_ urls: [URL], caption: String = "", chatId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId, urls.isEmpty == false else { return }
        let replyId = (targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }
        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil

        for (index, url) in urls.enumerated() {
            guard let stagedURL = try? Self.stageUploadFile(url) else {
                presentToast("Unable to read audio file", subtitle: url.lastPathComponent, kind: .error)
                continue
            }
            let asset = AVURLAsset(url: stagedURL)
            let cmDuration = (try? await asset.load(.duration)) ?? .zero
            let durationSeconds = cmDuration.isNumeric ? max(Int(CMTimeGetSeconds(cmDuration).rounded()), 0) : 0

            var resolvedTitle = stagedURL.deletingPathExtension().lastPathComponent
            var resolvedPerformer = ""
            if let metadata = try? await asset.load(.commonMetadata) {
                for item in metadata {
                    if item.commonKey == .commonKeyTitle,
                       let str = try? await item.load(.stringValue),
                       str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                        resolvedTitle = str
                    } else if item.commonKey == .commonKeyArtist,
                              let str = try? await item.load(.stringValue),
                              str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                        resolvedPerformer = str
                    }
                }
            }

            let itemCaption = (index == 0) ? caption : ""
            var req: [String: TDJSON] = [
                "@type": "sendMessage",
                "chat_id": .int(targetChatId),
                "input_message_content": [
                    "@type": "inputMessageAudio",
                    "audio": [
                        "@type": "inputAudio",
                        "audio": [
                            "@type": "inputFileLocal",
                            "path": .string(stagedURL.path(percentEncoded: false))
                        ],
                        "duration": .int(Int64(durationSeconds)),
                        "title": .string(resolvedTitle),
                        "performer": .string(resolvedPerformer)
                    ],
                    "caption": [
                        "@type": "formattedText",
                        "text": .string(itemCaption),
                        "entities": .array([])
                    ]
                ]
            ]
            if let activeTopicId {
                req["topic_id"] = [
                    "@type": "messageTopicForum",
                    "forum_topic_id": .int(activeTopicId)
                ]
            }
            let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
            if replySpec != .null {
                req["reply_to"] = replySpec
            }

            do {
                let sent = try await engine.send(req)
                if let parsed = parseMessage(sent) {
                    upsertMessage(parsed)
                    if targetChatId == selectedChatId {
                        outgoingSendScrollTrigger &+= 1
                    }
                }
            } catch {
                lastErrorMessage = error.message
                presentToast(error.message, kind: .error)
            }
        }
    }

    /// Sends a map coordinate (`inputMessageLocation`), live location (`inputMessageLiveLocation`), or named
    /// place (`inputMessageVenue`) to `chatId`.
    public func sendLocationMessage(
        latitude: Double,
        longitude: Double,
        horizontalAccuracy: Double = 0,
        livePeriodSeconds: Int = 0,
        venueTitle: String? = nil,
        venueAddress: String? = nil,
        disableNotification: Bool = false,
        chatId: Int64? = nil
    ) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        let replyId = (targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }
        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil

        let locationNode: TDJSON = [
            "@type": "location",
            "latitude": .double(latitude),
            "longitude": .double(longitude),
            "horizontal_accuracy": .double(horizontalAccuracy)
        ]

        let cleanVenueTitle = venueTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let content: TDJSON = if livePeriodSeconds > 0 {
            [
                "@type": "inputMessageLiveLocation",
                "live_location": [
                    "@type": "liveLocation",
                    "location": locationNode,
                    "live_period": .int(Int64(livePeriodSeconds)),
                    "heading": 0,
                    "proximity_alert_radius": 0
                ]
            ]
        } else if cleanVenueTitle.isEmpty == false {
            [
                "@type": "inputMessageVenue",
                "venue": [
                    "@type": "venue",
                    "location": locationNode,
                    "title": .string(cleanVenueTitle),
                    "address": .string(venueAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
                    "provider": "",
                    "id": "",
                    "type": ""
                ]
            ]
        } else {
            [
                "@type": "inputMessageLocation",
                "location": locationNode,
                "live_period": 0,
                "heading": 0,
                "proximity_alert_radius": 0
            ]
        }

        var req: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(targetChatId),
            "options": [
                "@type": "messageSendOptions",
                "disable_notification": .bool(disableNotification),
                "from_background": false,
                "update_order_of_installed_sticker_sets": false
            ],
            "input_message_content": content
        ]
        if let activeTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(activeTopicId)
            ]
        }
        let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
        if replySpec != .null {
            req["reply_to"] = replySpec
        }

        do {
            let sent = try await engine.send(req)
            if let parsed = parseMessage(sent) {
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            lastErrorMessage = error.message
            presentToast(error.message, kind: .error)
        }
    }

    /// Sends a shared contact card (`inputMessageContact`) to `chatId`.
    public func sendContactMessage(
        phoneNumber: String,
        firstName: String,
        lastName: String = "",
        userId: Int64 = 0,
        chatId: Int64? = nil
    ) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        let cleanPhone = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFirst = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanPhone.isEmpty == false || cleanFirst.isEmpty == false else { return }

        let replyId = (targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }
        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil

        var req: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(targetChatId),
            "input_message_content": [
                "@type": "inputMessageContact",
                "contact": [
                    "@type": "contact",
                    "phone_number": .string(cleanPhone),
                    "first_name": .string(cleanFirst.isEmpty ? "Contact" : cleanFirst),
                    "last_name": .string(lastName.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "vcard": "",
                    "user_id": .int(userId)
                ]
            ]
        ]
        if let activeTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(activeTopicId)
            ]
        }
        let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
        if replySpec != .null {
            req["reply_to"] = replySpec
        }

        do {
            let sent = try await engine.send(req)
            if let parsed = parseMessage(sent) {
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            lastErrorMessage = error.message
            presentToast(error.message, kind: .error)
        }
    }

    /// Stops sharing an active outgoing Live Location (`editMessageLiveLocation` with `live_location: null`).
    public func stopSharingLiveLocation(chatId: Int64, messageId: Int64) async {
        do {
            let updated = try await engine.send([
                "@type": "editMessageLiveLocation",
                "chat_id": .int(chatId),
                "message_id": .int(messageId),
                "reply_markup": .null,
                "live_location": .null
            ])
            if let parsed = parseMessage(updated) {
                upsertMessage(parsed)
            }
            presentToast("Stopped sharing live location", kind: .info)
        } catch {
            presentToast(error.message, kind: .error)
        }
    }
}

// MARK: - Silent Broadcast (`tdesktop` channel bell) & One-Shot Silent Send

extension GramgramStore {
    internal var silentSendDefaultsKey: String {
        accountSlot <= 0 ? "gramgram.silentSendChatIds" : "gramgram.silentSendChatIds.slot.\(accountSlot)"
    }

    internal func loadSilentSendPreference() {
        let stored = (UserDefaults.standard.array(forKey: silentSendDefaultsKey) as? [Int64]) ?? []
        guard !stored.isEmpty else { return }
        silentSendChatIds = Set(stored)
    }

    public func isSilentBroadcastEnabled(for chatId: Int64) -> Bool {
        silentSendChatIds.contains(chatId)
    }

    /// Chat kinds where a persistent "send silently" mode makes sense (not Saved Messages or secret chats).
    public func supportsSilentMode(for kind: PeerKind) -> Bool {
        switch kind {
        case .channel, .direct, .basicGroup, .supergroup: true
        default: false
        }
    }

    /// Toggles persistent silent delivery for a chat the user can post in (channel bell or 1-on-1 / group).
    public func toggleSilentBroadcast(for chatId: Int64) {
        guard let kind = dialogsById[chatId]?.kind, supportsSilentMode(for: kind) else { return }
        let isChannel = (kind == .channel)
        if silentSendChatIds.contains(chatId) {
            silentSendChatIds.remove(chatId)
            showTransientStatus(isChannel ? "Posts will notify subscribers" : "Messages will notify as usual")
        } else {
            silentSendChatIds.insert(chatId)
            showTransientStatus(isChannel ? "Posts will be sent silently" : "Messages will be sent without sound")
        }
    }

    /// Arms (or clears) a single silent delivery that also covers stickers, GIFs, voice, media and forwards.
    public func armSilentSendOnce(chatId: Int64?) {
        silentOnceArmedChatId = chatId
        Task { await engine.setSilentOnce(chatId: chatId) }
    }
}

// MARK: - Checklists (`inputMessageChecklist`)

extension GramgramStore {
    /// Sends a new to-do list (`inputMessageChecklist`). Telegram requires Premium for sending checklists.
    public func sendChecklist(
        chatId: Int64,
        title: String,
        tasks: [String],
        othersCanAddTasks: Bool,
        othersCanMarkTasksAsDone: Bool
    ) async throws {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTasks = tasks
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleanTitle.isEmpty, !cleanTasks.isEmpty else { return }

        let inputTasks: [TDJSON] = cleanTasks.enumerated().map { index, text in
            [
                "@type": "inputChecklistTask",
                "id": .int(Int64(index + 1)),
                "text": ["@type": "formattedText", "text": .string(text), "entities": .array([])]
            ]
        }
        var request: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(chatId),
            "input_message_content": [
                "@type": "inputMessageChecklist",
                "checklist": [
                    "@type": "inputChecklist",
                    "title": ["@type": "formattedText", "text": .string(cleanTitle), "entities": .array([])],
                    "tasks": .array(inputTasks),
                    "others_can_add_tasks": .bool(othersCanAddTasks),
                    "others_can_mark_tasks_as_done": .bool(othersCanMarkTasksAsDone)
                ]
            ]
        ]
        if chatId == selectedChatId, dialogsById[chatId]?.isForum == true, let topic = selectedForumTopicId {
            request["topic_id"] = ["@type": "messageTopicForum", "forum_topic_id": .int(topic)]
        }
        let sent = try await engine.send(request)
        if var parsed = parseMessage(sent) {
            parsed.stableClientId = parsed.stableClientId ?? parsed.id
            if chatId == selectedChatId {
                recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
            }
            upsertMessage(parsed)
            if chatId == selectedChatId {
                outgoingSendScrollTrigger &+= 1
            }
        }
    }
}

// MARK: - Send Failure Surfacing

extension GramgramStore {
    /// Shows a toast whenever any outgoing send request fails, whatever the content type.
    internal func installSendFailureHandler() {
        let engine = self.engine
        let handler: @Sendable (String) -> Void = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.presentToast("Couldn't send: \(message)", kind: .error)
            }
        }
        let silentConsumed: @Sendable (Int64) -> Void = { [weak self] consumedChatId in
            Task { @MainActor [weak self] in
                guard let self, self.silentOnceArmedChatId == consumedChatId else { return }
                self.silentOnceArmedChatId = nil
            }
        }
        Task {
            await engine.setSendFailureHandler(handler)
            await engine.setSilentOnceConsumedHandler(silentConsumed)
        }
    }
}
