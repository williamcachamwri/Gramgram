import AppKit
import Foundation

// MARK: - 1. Group, Supergroup & Channel Management Models (`tdesktop` `EditPeerInfoBox` 1:1 Parity)

public enum ManagePeerChatSection: String, CaseIterable, Identifiable, Equatable, Sendable {
    case overview = "Overview"
    case permissions = "Permissions"
    case administrators = "Admins"
    case members = "Members"
    case inviteLinks = "Invite Links"
    case removedUsers = "Removed"

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .overview: "slider.horizontal.3"
        case .permissions: "lock.shield"
        case .administrators: "crown"
        case .members: "person.2"
        case .inviteLinks: "link"
        case .removedUsers: "person.crop.circle.badge.xmark"
        }
    }
}

public struct ManagePeerChatTarget: Identifiable, Equatable, Sendable {
    public var chatId: Int64
    public var initialSection: ManagePeerChatSection

    public var id: String { "manage-chat-\(chatId)" }

    public init(chatId: Int64, initialSection: ManagePeerChatSection = .overview) {
        self.chatId = chatId
        self.initialSection = initialSection
    }
}

public struct EditableChatPermissionsState: Equatable, Sendable {
    public var canSendBasicMessages: Bool = true
    public var canSendPhotos: Bool = true
    public var canSendVideos: Bool = true
    public var canSendAudiosAndVoice: Bool = true
    public var canSendDocuments: Bool = true
    public var canSendOtherMessages: Bool = true
    public var canAddLinkPreviews: Bool = true
    public var canSendPolls: Bool = true
    public var canInviteUsers: Bool = true
    public var canPinMessages: Bool = false
    public var canManageTopics: Bool = false
    public var canChangeInfo: Bool = false

    public var enabledCount: Int {
        [
            canSendBasicMessages,
            canSendPhotos,
            canSendVideos,
            canSendAudiosAndVoice,
            canSendDocuments,
            canSendOtherMessages,
            canAddLinkPreviews,
            canSendPolls,
            canInviteUsers,
            canPinMessages,
            canManageTopics,
            canChangeInfo
        ].filter { $0 }.count
    }

    public static let totalCount = 12
}

public struct EditableAdminRightsState: Equatable, Sendable {
    public var canManageChat: Bool = true
    public var canChangeInfo: Bool = true
    public var canPostMessages: Bool = true
    public var canEditMessages: Bool = true
    public var canDeleteMessages: Bool = true
    public var canInviteUsers: Bool = true
    public var canRestrictMembers: Bool = true
    public var canPinMessages: Bool = true
    public var canManageTopics: Bool = true
    public var canPromoteMembers: Bool = false
    public var canManageVideoChats: Bool = true
    public var isAnonymous: Bool = false
    public var customTitle: String = ""
}

public struct ManagedChatMemberRow: Identifiable, Equatable, Sendable {
    public enum RoleKind: Equatable, Sendable {
        case creator(customTitle: String, isAnonymous: Bool)
        case administrator(rights: EditableAdminRightsState)
        case member
        case restricted
        case banned
    }

    public let userId: Int64
    public var fullName: String
    public var username: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var presenceSubtitle: String
    public var isOnline: Bool
    public var isBot: Bool
    public var joinedAt: Date?
    public var role: RoleKind

    public var id: Int64 { userId }

    public var roleBadge: String? {
        switch role {
        case .creator(let title, _):
            return title.isEmpty ? "Owner" : title
        case .administrator(let r):
            return r.customTitle.isEmpty ? "Admin" : r.customTitle
        case .restricted:
            return "Restricted"
        case .banned:
            return "Removed"
        case .member:
            return nil
        }
    }

    public var isAdminOrCreator: Bool {
        switch role {
        case .creator, .administrator: true
        default: false
        }
    }
}

public enum ChatReactionsAvailabilityMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all = "All Reactions"
    case curated = "Standard Set"
    case none = "Disabled"

    public var id: String { rawValue }
}

public struct ManagedPeerChatSnapshot: Equatable, Sendable {
    public var chatId: Int64
    public var kind: PeerKind
    public var isBasicGroup: Bool
    public var supergroupId: Int64?
    public var basicGroupId: Int64?
    public var title: String
    public var descriptionText: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var isPublic: Bool
    public var publicUsername: String
    public var primaryInviteLink: String
    public var isAllHistoryAvailable: Bool
    public var isForum: Bool
    public var joinByRequest: Bool
    public var hasProtectedContent: Bool
    public var signMessages: Bool
    public var showMessageSender: Bool
    public var slowModeSeconds: Int
    public var linkedDiscussionChatId: Int64?
    public var reactionsMode: ChatReactionsAvailabilityMode
    public var permissions: EditableChatPermissionsState
    public var memberCount: Int
    public var adminCount: Int
    public var bannedCount: Int
    public var isCreator: Bool
    public var canChangeInfo: Bool
    public var canInviteUsers: Bool
    public var canRestrictMembers: Bool
    public var canPromoteMembers: Bool
    public var canDeleteChat: Bool
}

public enum UsernameAvailabilityResult: Equatable, Sendable {
    case idle
    case checking
    case available
    case occupied
    case invalid(String)
}

// MARK: - 2. GramgramStore Full Group, Supergroup & Channel Administration Engine

extension GramgramStore {

    /// Returns whether the signed-in user can manage settings, permissions, members, or admins of `dialog`.
    public func canManageGroupOrChannel(_ dialog: DialogSummary) -> Bool {
        guard dialog.kind.isGroupOrChannel else { return false }
        if activeRichPeerExtras?.chatId == dialog.id && activeRichPeerExtras?.isAdminOrCreator == true {
            return true
        }
        if let sgId = dialog.supergroupId, let sg = supergroupsById[sgId] {
            let statusType = sg["status"]["@type"].stringValue ?? ""
            if statusType == "chatMemberStatusCreator" || statusType == "chatMemberStatusAdministrator" {
                return true
            }
        }
        if let bgId = dialog.basicGroupId, let bg = basicGroupsById[bgId] {
            let statusType = bg["status"]["@type"].stringValue ?? ""
            if statusType == "chatMemberStatusCreator" || statusType == "chatMemberStatusAdministrator" {
                return true
            }
        }
        return false
    }

    /// Loads the complete authoritative snapshot of a Basic Group, Supergroup, or Channel for `ManageGroupAndChannelSheetView`.
    public func loadManagedPeerChatSnapshot(chatId: Int64) async -> ManagedPeerChatSnapshot? {
        if dialogsById[chatId] == nil {
            if let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
                ingestChat(chatJson)
            }
        }
        guard let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]),
              let dialog = dialogsById[chatId]
        else {
            return nil
        }

        let permsNode = chatJson["permissions"]
        let perms = Self.parseChatPermissions(permsNode)
        let hasProtected = chatJson["has_protected_content"].boolValue ?? false
        let reactionsMode = Self.parseReactionsMode(chatJson["available_reactions"])

        var descText = ""
        var isPublic = false
        var username = ""
        var primaryLink = ""
        var isAllHistoryAvailable = true
        var isForum = dialog.isForum
        var joinByRequest = false
        var signMessages = false
        var showMessageSender = false
        var slowMode = dialog.slowModeDelaySeconds
        var linkedChatId: Int64? = dialog.linkedDiscussionChatId
        var memberCount = 1
        var adminCount = 1
        var bannedCount = 0

        var isCreator = false
        var canChangeInfo = false
        var canInviteUsers = false
        var canRestrictMembers = false
        var canPromoteMembers = false

        if let sgId = dialog.supergroupId {
            let sg = (try? await engine.send(["@type": "getSupergroup", "supergroup_id": .int(sgId)])) ?? supergroupsById[sgId] ?? .null
            if sg != .null {
                supergroupsById[sgId] = sg
            }
            let full = (try? await engine.send(["@type": "getSupergroupFullInfo", "supergroup_id": .int(sgId)])) ?? .null

            let uname = sg["usernames"]["editable_username"].stringValue
                ?? sg["usernames"]["active_usernames"].arrayValue?.first?.stringValue
                ?? ""
            username = uname
            isPublic = !uname.isEmpty
            isForum = sg["is_forum"].boolValue ?? isForum
            joinByRequest = sg["join_by_request"].boolValue ?? false
            signMessages = sg["sign_messages"].boolValue ?? false
            showMessageSender = sg["show_message_sender"].boolValue ?? false

            descText = full["description"].stringValue ?? ""
            primaryLink = full["invite_link"]["invite_link"].stringValue ?? ""
            isAllHistoryAvailable = full["is_all_history_available"].boolValue ?? true
            slowMode = full["slow_mode_delay"].intValue ?? slowMode
            let rawLinked = full["linked_chat_id"].int64Value ?? 0
            linkedChatId = rawLinked != 0 ? rawLinked : nil
            memberCount = max(1, full["member_count"].intValue ?? sg["member_count"].intValue ?? 1)
            adminCount = max(1, full["administrator_count"].intValue ?? 1)
            bannedCount = max(0, full["banned_count"].intValue ?? 0) + max(0, full["restricted_count"].intValue ?? 0)

            let status = sg["status"]
            switch status.typeName {
            case "chatMemberStatusCreator":
                isCreator = true
                canChangeInfo = true
                canInviteUsers = true
                canRestrictMembers = true
                canPromoteMembers = true
            case "chatMemberStatusAdministrator":
                let rights = status["rights"]
                canChangeInfo = rights["can_change_info"].boolValue ?? false
                canInviteUsers = rights["can_invite_users"].boolValue ?? false
                canRestrictMembers = rights["can_restrict_members"].boolValue ?? false
                canPromoteMembers = rights["can_promote_members"].boolValue ?? false
            default:
                canInviteUsers = perms.canInviteUsers
                canChangeInfo = perms.canChangeInfo
            }
        } else if let bgId = dialog.basicGroupId {
            let bg = (try? await engine.send(["@type": "getBasicGroup", "basic_group_id": .int(bgId)])) ?? basicGroupsById[bgId] ?? .null
            if bg != .null {
                basicGroupsById[bgId] = bg
            }
            let full = (try? await engine.send(["@type": "getBasicGroupFullInfo", "basic_group_id": .int(bgId)])) ?? .null
            descText = full["description"].stringValue ?? ""
            primaryLink = full["invite_link"]["invite_link"].stringValue ?? ""
            let membersArr = full["members"].arrayValue ?? []
            memberCount = max(1, bg["member_count"].intValue ?? membersArr.count)
            adminCount = max(
                1,
                membersArr.count { m in
                    let t = m["status"]["@type"].stringValue ?? ""
                    return t == "chatMemberStatusCreator" || t == "chatMemberStatusAdministrator"
                }
            )

            let status = bg["status"]
            switch status.typeName {
            case "chatMemberStatusCreator":
                isCreator = true
                canChangeInfo = true
                canInviteUsers = true
                canRestrictMembers = true
                canPromoteMembers = true
            case "chatMemberStatusAdministrator":
                let rights = status["rights"]
                canChangeInfo = rights["can_change_info"].boolValue ?? true
                canInviteUsers = rights["can_invite_users"].boolValue ?? true
                canRestrictMembers = rights["can_restrict_members"].boolValue ?? true
                canPromoteMembers = rights["can_promote_members"].boolValue ?? false
            default:
                canInviteUsers = perms.canInviteUsers
                canChangeInfo = perms.canChangeInfo
            }
        }

        if primaryLink.isEmpty && canInviteUsers {
            if let created = try? await engine.send([
                "@type": "createChatInviteLink",
                "chat_id": .int(chatId),
                "name": "",
                "expiration_date": 0,
                "member_limit": 0,
                "creates_join_request": false
            ]), let link = created["invite_link"].stringValue {
                primaryLink = link
            }
        }

        return ManagedPeerChatSnapshot(
            chatId: chatId,
            kind: dialog.kind,
            isBasicGroup: dialog.basicGroupId != nil && dialog.supergroupId == nil,
            supergroupId: dialog.supergroupId,
            basicGroupId: dialog.basicGroupId,
            title: dialog.title,
            descriptionText: descText,
            avatarFileId: dialog.avatarFileId,
            colorSlot: dialog.colorSlot,
            isPublic: isPublic,
            publicUsername: username,
            primaryInviteLink: primaryLink,
            isAllHistoryAvailable: isAllHistoryAvailable,
            isForum: isForum,
            joinByRequest: joinByRequest,
            hasProtectedContent: hasProtected,
            signMessages: signMessages,
            showMessageSender: showMessageSender,
            slowModeSeconds: slowMode,
            linkedDiscussionChatId: linkedChatId,
            reactionsMode: reactionsMode,
            permissions: perms,
            memberCount: memberCount,
            adminCount: adminCount,
            bannedCount: bannedCount,
            isCreator: isCreator,
            canChangeInfo: canChangeInfo,
            canInviteUsers: canInviteUsers,
            canRestrictMembers: canRestrictMembers,
            canPromoteMembers: canPromoteMembers,
            canDeleteChat: isCreator
        )
    }

    // MARK: - Seamless `tdesktop` Basic Group -> Supergroup Upgrade (`upgradeBasicGroupChatToSupergroupChat`)

    /// Automatically upgrades a Basic Group to a Supergroup when toggling features that require Supergroup architecture
    /// (Public `@username`, Visible/Hidden History, Forum Topics, Join-by-Request, Slow Mode), keeping `selectedChatId`
    /// and `managePeerChatTarget` seamlessly synchronized.
    public func ensureSupergroupForAdvancedFeature(chatId: Int64) async throws -> (chatId: Int64, supergroupId: Int64) {
        if let sgId = dialogsById[chatId]?.supergroupId {
            return (chatId, sgId)
        }
        let upgradedChat = try await engine.send([
            "@type": "upgradeBasicGroupChatToSupergroupChat",
            "chat_id": .int(chatId)
        ])
        ingestChat(upgradedChat)
        guard let newChatId = upgradedChat["id"].int64Value,
              let newSgId = dialogsById[newChatId]?.supergroupId ?? upgradedChat["type"]["supergroup_id"].int64Value
        else {
            throw TDLibError(code: 500, message: "Could not upgrade group to supergroup.")
        }
        if selectedChatId == chatId {
            selectedChatId = newChatId
        }
        if var target = managePeerChatTarget, target.chatId == chatId {
            target.chatId = newChatId
            managePeerChatTarget = target
        }
        await loadActivePeerFullInfo(for: newChatId)
        await loadRichPeerExtras(for: newChatId)
        return (newChatId, newSgId)
    }

    // MARK: - Overview Mutations (Photo, Title, Description, Public Username, History, Topics, Join Request, Sign, Linked Group, Reactions, Delete)

    public func updateGroupOrChannelPhoto(chatId: Int64, imageURL: URL?) async throws {
        if let imageURL {
            var staged = try Self.stageUploadFile(imageURL)
            staged = try Self.transcodePhotoIfExceedingTelegramLimit(
                staged,
                maxDimension: 1280,
                maxBytes: 8_000_000,
                forceJPEG: true
            )
            _ = try await engine.send([
                "@type": "setChatPhoto",
                "chat_id": .int(chatId),
                "photo": [
                    "@type": "inputChatPhotoStatic",
                    "photo": [
                        "@type": "inputFileLocal",
                        "path": .string(staged.path(percentEncoded: false))
                    ]
                ]
            ])
        } else {
            _ = try await engine.send([
                "@type": "setChatPhoto",
                "chat_id": .int(chatId),
                "photo": .null
            ])
        }
        if let refreshed = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
            ingestChat(refreshed)
        }
    }

    public func checkPeerUsernameAvailability(chatId: Int64, username: String) async -> UsernameAvailabilityResult {
        let clean = username.trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))
        guard !clean.isEmpty else { return .idle }
        if clean.count < 5 {
            return .invalid("Username must have at least 5 characters.")
        }
        let validChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        if clean.unicodeScalars.contains(where: { !validChars.contains($0) }) {
            return .invalid("Use only a–z, 0–9, and underscores.")
        }

        // For basic groups not yet upgraded, check against chat_id = 0 or supergroup target
        let checkTargetChatId: Int64 = dialogsById[chatId]?.supergroupId != nil ? chatId : 0
        do {
            let res = try await engine.send([
                "@type": "checkChatUsername",
                "chat_id": .int(checkTargetChatId),
                "username": .string(clean)
            ])
            switch res.typeName {
            case "checkChatUsernameResultOk":
                return .available
            case "checkChatUsernameResultUsernameOccupied":
                return .occupied
            case "checkChatUsernameResultUsernameInvalid":
                return .invalid("Invalid username format.")
            case "checkChatUsernameResultUsernamePurchasable":
                return .invalid("Collectible username on Fragment.")
            case "checkChatUsernameResultPublicChatsTooMany":
                return .invalid("You manage too many public groups/channels.")
            default:
                return .invalid("Unavailable.")
            }
        } catch {
            return .invalid(error.message)
        }
    }

    /// Saves Overview edits atomically (auto-upgrading Basic Group to Supergroup if Public Username, Forum Topics,
    /// Join-by-Request, or History Visibility is customized). Returns the final `chatId`.
    @discardableResult
    public func saveManagedPeerOverview(
        original: ManagedPeerChatSnapshot,
        title: String,
        descriptionText: String,
        isPublic: Bool,
        publicUsername: String,
        isAllHistoryAvailable: Bool,
        isForum: Bool,
        joinByRequest: Bool,
        hasProtectedContent: Bool,
        signMessages: Bool,
        showMessageSender: Bool,
        linkedDiscussionChatId: Int64?,
        reactionsMode: ChatReactionsAvailabilityMode
    ) async throws -> Int64 {
        var workingChatId = original.chatId
        var workingSgId = original.supergroupId

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty && cleanTitle != original.title {
            _ = try await engine.send([
                "@type": "setChatTitle",
                "chat_id": .int(workingChatId),
                "title": .string(cleanTitle)
            ])
        }

        let cleanDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanDesc != original.descriptionText {
            _ = try await engine.send([
                "@type": "setChatDescription",
                "chat_id": .int(workingChatId),
                "description": .string(cleanDesc)
            ])
        }

        let cleanUsername = isPublic
            ? publicUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))
            : ""
        let needsSupergroupUpgrade = workingSgId == nil && (
            !cleanUsername.isEmpty
            || isForum != original.isForum
            || joinByRequest != original.joinByRequest
            || isAllHistoryAvailable != original.isAllHistoryAvailable
        )
        if needsSupergroupUpgrade {
            let upgraded = try await ensureSupergroupForAdvancedFeature(chatId: workingChatId)
            workingChatId = upgraded.chatId
            workingSgId = upgraded.supergroupId
        }

        if let sgId = workingSgId {
            if cleanUsername != original.publicUsername {
                _ = try await engine.send([
                    "@type": "setSupergroupUsername",
                    "supergroup_id": .int(sgId),
                    "username": .string(cleanUsername)
                ])
            }

            if original.kind != .channel && isAllHistoryAvailable != original.isAllHistoryAvailable && cleanUsername.isEmpty {
                _ = try? await engine.send([
                    "@type": "toggleSupergroupIsAllHistoryAvailable",
                    "supergroup_id": .int(sgId),
                    "is_all_history_available": .bool(isAllHistoryAvailable)
                ])
            }

            if original.kind != .channel && isForum != original.isForum {
                _ = try await engine.send([
                    "@type": "toggleSupergroupIsForum",
                    "supergroup_id": .int(sgId),
                    "is_forum": .bool(isForum),
                    "has_forum_tabs": false
                ])
            }

            if cleanUsername.isEmpty && joinByRequest != original.joinByRequest {
                _ = try? await engine.send([
                    "@type": "toggleSupergroupJoinByRequest",
                    "supergroup_id": .int(sgId),
                    "join_by_request": .bool(joinByRequest)
                ])
            }

            if original.kind == .channel && (signMessages != original.signMessages || showMessageSender != original.showMessageSender) {
                _ = try await engine.send([
                    "@type": "toggleSupergroupSignMessages",
                    "supergroup_id": .int(sgId),
                    "sign_messages": .bool(signMessages),
                    "show_message_sender": .bool(signMessages && showMessageSender)
                ])
            }
        }

        if hasProtectedContent != original.hasProtectedContent {
            _ = try? await engine.send([
                "@type": "toggleChatHasProtectedContent",
                "chat_id": .int(workingChatId),
                "has_protected_content": .bool(hasProtectedContent)
            ])
        }

        if original.kind == .channel && linkedDiscussionChatId != original.linkedDiscussionChatId {
            _ = try await engine.send([
                "@type": "setChatDiscussionGroup",
                "chat_id": .int(workingChatId),
                "discussion_chat_id": .int(linkedDiscussionChatId ?? 0)
            ])
        }

        if reactionsMode != original.reactionsMode {
            let availableSpec: TDJSON = switch reactionsMode {
            case .all:
                [
                    "@type": "chatAvailableReactionsAll",
                    "max_reaction_count": 11
                ]
            case .curated:
                [
                    "@type": "chatAvailableReactionsSome",
                    "reactions": .array(
                        ["👍", "❤️", "🔥", "😂", "😮", "😢", "🎉", "👏"].map { em in
                            ["@type": "reactionTypeEmoji", "emoji": .string(em)]
                        }
                    ),
                    "max_reaction_count": 11
                ]
            case .none:
                [
                    "@type": "chatAvailableReactionsSome",
                    "reactions": .array([]),
                    "max_reaction_count": 11
                ]
            }
            _ = try? await engine.send([
                "@type": "setChatAvailableReactions",
                "chat_id": .int(workingChatId),
                "available_reactions": availableSpec
            ])
        }

        if let refreshed = try? await engine.send(["@type": "getChat", "chat_id": .int(workingChatId)]) {
            ingestChat(refreshed)
        }
        await loadActivePeerFullInfo(for: workingChatId)
        await loadRichPeerExtras(for: workingChatId)
        return workingChatId
    }

    // MARK: - Permissions & Slow Mode (`setChatPermissions` + `setChatSlowModeDelay`)

    @discardableResult
    public func saveManagedChatPermissionsAndSlowMode(
        chatId: Int64,
        permissions: EditableChatPermissionsState,
        slowModeSeconds: Int,
        previousSlowModeSeconds: Int
    ) async throws -> Int64 {
        var workingChatId = chatId
        if slowModeSeconds > 0 && dialogsById[workingChatId]?.supergroupId == nil {
            let upgraded = try await ensureSupergroupForAdvancedFeature(chatId: workingChatId)
            workingChatId = upgraded.chatId
        }

        _ = try await engine.send([
            "@type": "setChatPermissions",
            "chat_id": .int(workingChatId),
            "permissions": Self.encodeChatPermissions(permissions)
        ])

        if slowModeSeconds != previousSlowModeSeconds && dialogsById[workingChatId]?.supergroupId != nil {
            _ = try await engine.send([
                "@type": "setChatSlowModeDelay",
                "chat_id": .int(workingChatId),
                "slow_mode_delay": .int(Int64(slowModeSeconds))
            ])
        }

        if let refreshed = try? await engine.send(["@type": "getChat", "chat_id": .int(workingChatId)]) {
            ingestChat(refreshed)
        }
        await loadActivePeerFullInfo(for: workingChatId)
        return workingChatId
    }

    // MARK: - Members, Administrators & Banned Users (`getSupergroupMembers`, `addChatMembers`, `setChatMemberStatus`)

    public func fetchManagedChatMembers(
        chatId: Int64,
        section: ManagePeerChatSection,
        query: String = ""
    ) async -> [ManagedChatMemberRow] {
        guard let dialog = dialogsById[chatId] else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        if let sgId = dialog.supergroupId {
            let filterPayload: TDJSON = switch section {
            case .administrators:
                ["@type": "supergroupMembersFilterAdministrators"]
            case .removedUsers:
                ["@type": "supergroupMembersFilterBanned", "query": .string(trimmed)]
            default:
                trimmed.isEmpty
                    ? ["@type": "supergroupMembersFilterRecent"]
                    : ["@type": "supergroupMembersFilterSearch", "query": .string(trimmed)]
            }

            guard let resp = try? await engine.send([
                "@type": "getSupergroupMembers",
                "supergroup_id": .int(sgId),
                "filter": filterPayload,
                "offset": 0,
                "limit": 120
            ]) else {
                return []
            }
            return await hydrateChatMemberNodes(resp["members"].arrayValue ?? [])
        } else if let bgId = dialog.basicGroupId {
            guard let full = try? await engine.send(["@type": "getBasicGroupFullInfo", "basic_group_id": .int(bgId)]) else {
                return []
            }
            let allRows = await hydrateChatMemberNodes(full["members"].arrayValue ?? [])
            return allRows.filter { row in
                if section == .administrators && !row.isAdminOrCreator { return false }
                if section == .removedUsers { return false }
                if !trimmed.isEmpty {
                    return row.fullName.localizedCaseInsensitiveContains(trimmed)
                        || row.username.localizedCaseInsensitiveContains(trimmed)
                }
                return true
            }
        }
        return []
    }

    private func hydrateChatMemberNodes(_ rawMembers: [TDJSON]) async -> [ManagedChatMemberRow] {
        var rows: [ManagedChatMemberRow] = []
        rows.reserveCapacity(rawMembers.count)

        for member in rawMembers {
            let memberIdNode = member["member_id"]
            guard let uid = memberIdNode["user_id"].int64Value, uid != 0 else { continue }
            if usersById[uid] == nil,
               let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
               let parsed = TDLibMapper.parseUser(uJson)
            {
                usersById[uid] = parsed
                if let av = parsed.avatarFileId {
                    downloadFile(fileId: av, priority: 12)
                }
            }
            guard let user = usersById[uid] else { continue }
            let joinedTs = member["joined_chat_date"].int64Value ?? 0
            let statusNode = member["status"]
            let role = Self.parseMemberRole(statusNode)

            rows.append(
                ManagedChatMemberRow(
                    userId: uid,
                    fullName: user.fullName,
                    username: user.username,
                    avatarFileId: user.avatarFileId,
                    colorSlot: user.colorSlot,
                    presenceSubtitle: user.isBot ? "bot" : user.presence.subtitle,
                    isOnline: user.presence.isOnlineIndicatorVisible,
                    isBot: user.isBot,
                    joinedAt: joinedTs > 0 ? Date(timeIntervalSince1970: TimeInterval(joinedTs)) : nil,
                    role: role
                )
            )
        }
        return rows
    }

    public func addMembersToGroupOrChannel(chatId: Int64, userIds: [Int64]) async throws {
        guard !userIds.isEmpty else { return }
        if userIds.count == 1, let single = userIds.first {
            _ = try await engine.send([
                "@type": "addChatMember",
                "chat_id": .int(chatId),
                "user_id": .int(single),
                "forward_limit": 50
            ])
        } else {
            _ = try await engine.send([
                "@type": "addChatMembers",
                "chat_id": .int(chatId),
                "user_ids": .array(userIds.map { .int($0) })
            ])
        }
        await loadActivePeerFullInfo(for: chatId)
        await loadRichPeerExtras(for: chatId)
    }

    @discardableResult
    public func promoteOrUpdateChatAdmin(
        chatId: Int64,
        userId: Int64,
        rights: EditableAdminRightsState
    ) async throws -> Int64 {
        var workingChatId = chatId
        // Basic groups only support coarse admin status unless upgraded to Supergroup when customizing granular rights/titles
        if dialogsById[workingChatId]?.supergroupId == nil {
            let upgraded = try await ensureSupergroupForAdvancedFeature(chatId: workingChatId)
            workingChatId = upgraded.chatId
        }

        let cleanTitle = String(rights.customTitle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16))
        _ = try await engine.send([
            "@type": "setChatMemberStatus",
            "chat_id": .int(workingChatId),
            "member_id": ["@type": "messageSenderUser", "user_id": .int(userId)],
            "status": [
                "@type": "chatMemberStatusAdministrator",
                "custom_title": .string(cleanTitle),
                "can_be_edited": true,
                "rights": [
                    "@type": "chatAdministratorRights",
                    "can_manage_chat": .bool(rights.canManageChat),
                    "can_change_info": .bool(rights.canChangeInfo),
                    "can_post_messages": .bool(rights.canPostMessages),
                    "can_edit_messages": .bool(rights.canEditMessages),
                    "can_delete_messages": .bool(rights.canDeleteMessages),
                    "can_invite_users": .bool(rights.canInviteUsers),
                    "can_restrict_members": .bool(rights.canRestrictMembers),
                    "can_pin_messages": .bool(rights.canPinMessages),
                    "can_manage_topics": .bool(rights.canManageTopics),
                    "can_promote_members": .bool(rights.canPromoteMembers),
                    "can_manage_video_chats": .bool(rights.canManageVideoChats),
                    "can_post_stories": .bool(rights.canPostMessages),
                    "can_edit_stories": .bool(rights.canEditMessages),
                    "can_delete_stories": .bool(rights.canDeleteMessages),
                    "is_anonymous": .bool(rights.isAnonymous)
                ]
            ]
        ])
        await loadActivePeerFullInfo(for: workingChatId)
        return workingChatId
    }

    public func demoteChatAdminToMember(chatId: Int64, userId: Int64) async throws {
        _ = try await engine.send([
            "@type": "setChatMemberStatus",
            "chat_id": .int(chatId),
            "member_id": ["@type": "messageSenderUser", "user_id": .int(userId)],
            "status": [
                "@type": "chatMemberStatusMember",
                "member_until_date": 0
            ]
        ])
        await loadActivePeerFullInfo(for: chatId)
    }

    public func removeOrBanChatMember(chatId: Int64, userId: Int64, banPermanently: Bool) async throws {
        if banPermanently && dialogsById[chatId]?.supergroupId != nil {
            _ = try await engine.send([
                "@type": "setChatMemberStatus",
                "chat_id": .int(chatId),
                "member_id": ["@type": "messageSenderUser", "user_id": .int(userId)],
                "status": [
                    "@type": "chatMemberStatusBanned",
                    "banned_until_date": 0
                ]
            ])
        } else {
            _ = try await engine.send([
                "@type": "setChatMemberStatus",
                "chat_id": .int(chatId),
                "member_id": ["@type": "messageSenderUser", "user_id": .int(userId)],
                "status": ["@type": "chatMemberStatusLeft"]
            ])
        }
        await loadActivePeerFullInfo(for: chatId)
    }

    public func unbanChatMember(chatId: Int64, userId: Int64) async throws {
        _ = try await engine.send([
            "@type": "setChatMemberStatus",
            "chat_id": .int(chatId),
            "member_id": ["@type": "messageSenderUser", "user_id": .int(userId)],
            "status": ["@type": "chatMemberStatusLeft"]
        ])
        await loadActivePeerFullInfo(for: chatId)
    }

    // MARK: - Invite Links & Creator Delete Group/Channel (`replacePrimaryChatInviteLink`, `createChatInviteLink`, `revokeChatInviteLink`, `deleteChat`)

    public func resetPrimaryInviteLink(chatId: Int64) async throws -> String {
        let resp = try await engine.send([
            "@type": "replacePrimaryChatInviteLink",
            "chat_id": .int(chatId)
        ])
        await loadActivePeerFullInfo(for: chatId)
        await loadRichPeerExtras(for: chatId)
        return resp["invite_link"].stringValue ?? ""
    }

    public func createAdditionalInviteLink(
        chatId: Int64,
        name: String,
        memberLimit: Int,
        expirationHours: Int,
        createsJoinRequest: Bool
    ) async throws -> ChatInviteLinkItem? {
        let expDate: Int64 = expirationHours > 0
            ? Int64(Date().addingTimeInterval(TimeInterval(expirationHours * 3600)).timeIntervalSince1970)
            : 0
        let resp = try await engine.send([
            "@type": "createChatInviteLink",
            "chat_id": .int(chatId),
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "expiration_date": .int(expDate),
            "member_limit": .int(Int64(createsJoinRequest ? 0 : max(0, memberLimit))),
            "creates_join_request": .bool(createsJoinRequest)
        ])
        await loadRichPeerExtras(for: chatId)
        guard let url = resp["invite_link"].stringValue, !url.isEmpty else { return nil }
        return ChatInviteLinkItem(
            inviteLink: url,
            name: resp["name"].stringValue ?? name,
            memberCount: resp["member_count"].intValue ?? 0,
            pendingJoinRequestCount: resp["pending_join_request_count"].intValue ?? 0,
            isPrimary: resp["is_primary"].boolValue ?? false,
            createsJoinRequest: resp["creates_join_request"].boolValue ?? createsJoinRequest
        )
    }

    public func revokeChatInviteLink(chatId: Int64, inviteLink: String) async throws {
        _ = try await engine.send([
            "@type": "revokeChatInviteLink",
            "chat_id": .int(chatId),
            "invite_link": .string(inviteLink)
        ])
        await loadRichPeerExtras(for: chatId)
    }

    public func deleteOwnedGroupOrChannelForEveryone(chatId: Int64) async throws {
        _ = try await engine.send([
            "@type": "deleteChat",
            "chat_id": .int(chatId)
        ])
        managePeerChatTarget = nil
        dialogsById.removeValue(forKey: chatId)
        messagesByChatId.removeValue(forKey: chatId)
        if selectedChatId == chatId {
            selectedChatId = nil
        }
        rebuildFilteredDialogs()
    }

    /// Eligible groups owned/administered by the user that can be linked as a Channel's Discussion Group (`getSuitableDiscussionChats`).
    public func fetchSuitableDiscussionGroups() async -> [DialogSummary] {
        var result: [DialogSummary] = []
        if let resp = try? await engine.send(["@type": "getSuitableDiscussionChats"]),
           let cids = resp["chat_ids"].arrayValue?.compactMap(\.int64Value)
        {
            for cid in cids {
                if dialogsById[cid] == nil,
                   let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)])
                {
                    ingestChatWithoutRebuild(chatJson)
                }
                if let d = dialogsById[cid] {
                    result.append(d)
                }
            }
        }
        if result.isEmpty {
            result = dialogs.filter { ($0.kind == .supergroup || $0.kind == .basicGroup) && canManageGroupOrChannel($0) }
        }
        return result
    }

    // MARK: - Static Parsers & Encoders

    private static func parseChatPermissions(_ node: TDJSON) -> EditableChatPermissionsState {
        guard node != .null else { return EditableChatPermissionsState() }
        return EditableChatPermissionsState(
            canSendBasicMessages: node["can_send_basic_messages"].boolValue ?? true,
            canSendPhotos: node["can_send_photos"].boolValue ?? true,
            canSendVideos: node["can_send_videos"].boolValue ?? true,
            canSendAudiosAndVoice: (node["can_send_audios"].boolValue ?? true) && (node["can_send_voice_notes"].boolValue ?? true),
            canSendDocuments: node["can_send_documents"].boolValue ?? true,
            canSendOtherMessages: node["can_send_other_messages"].boolValue ?? true,
            canAddLinkPreviews: node["can_add_link_previews"].boolValue ?? true,
            canSendPolls: node["can_send_polls"].boolValue ?? true,
            canInviteUsers: node["can_invite_users"].boolValue ?? true,
            canPinMessages: node["can_pin_messages"].boolValue ?? false,
            canManageTopics: node["can_manage_topics"].boolValue ?? false,
            canChangeInfo: node["can_change_info"].boolValue ?? false
        )
    }

    private static func encodeChatPermissions(_ p: EditableChatPermissionsState) -> TDJSON {
        [
            "@type": "chatPermissions",
            "can_send_basic_messages": .bool(p.canSendBasicMessages),
            "can_send_audios": .bool(p.canSendAudiosAndVoice),
            "can_send_documents": .bool(p.canSendDocuments),
            "can_send_photos": .bool(p.canSendPhotos),
            "can_send_videos": .bool(p.canSendVideos),
            "can_send_video_notes": .bool(p.canSendAudiosAndVoice),
            "can_send_voice_notes": .bool(p.canSendAudiosAndVoice),
            "can_send_polls": .bool(p.canSendPolls),
            "can_send_other_messages": .bool(p.canSendOtherMessages),
            "can_add_link_previews": .bool(p.canAddLinkPreviews),
            "can_change_info": .bool(p.canChangeInfo),
            "can_invite_users": .bool(p.canInviteUsers),
            "can_pin_messages": .bool(p.canPinMessages),
            "can_create_topics": .bool(p.canManageTopics)
        ]
    }

    private static func parseReactionsMode(_ node: TDJSON) -> ChatReactionsAvailabilityMode {
        switch node.typeName {
        case "chatAvailableReactionsAll":
            return .all
        case "chatAvailableReactionsSome":
            let count = node["reactions"].arrayValue?.count ?? 0
            return count == 0 ? .none : .curated
        default:
            return .all
        }
    }

    private static func parseMemberRole(_ statusNode: TDJSON) -> ManagedChatMemberRow.RoleKind {
        switch statusNode.typeName {
        case "chatMemberStatusCreator":
            return .creator(
                customTitle: statusNode["custom_title"].stringValue ?? "",
                isAnonymous: statusNode["is_anonymous"].boolValue ?? false
            )
        case "chatMemberStatusAdministrator":
            let r = statusNode["rights"]
            return .administrator(
                rights: EditableAdminRightsState(
                    canManageChat: r["can_manage_chat"].boolValue ?? true,
                    canChangeInfo: r["can_change_info"].boolValue ?? false,
                    canPostMessages: r["can_post_messages"].boolValue ?? true,
                    canEditMessages: r["can_edit_messages"].boolValue ?? true,
                    canDeleteMessages: r["can_delete_messages"].boolValue ?? true,
                    canInviteUsers: r["can_invite_users"].boolValue ?? true,
                    canRestrictMembers: r["can_restrict_members"].boolValue ?? true,
                    canPinMessages: r["can_pin_messages"].boolValue ?? true,
                    canManageTopics: r["can_manage_topics"].boolValue ?? false,
                    canPromoteMembers: r["can_promote_members"].boolValue ?? false,
                    canManageVideoChats: r["can_manage_video_chats"].boolValue ?? true,
                    isAnonymous: r["is_anonymous"].boolValue ?? false,
                    customTitle: statusNode["custom_title"].stringValue ?? ""
                )
            )
        case "chatMemberStatusRestricted":
            return .restricted
        case "chatMemberStatusBanned":
            return .banned
        default:
            return .member
        }
    }

    /// Checks whether the current account satisfies Telegram's 2FA freshness rules for `transferChatOwnership` (`canTransferOwnership`).
    public func checkCanTransferOwnership() async -> String? {
        guard let resp = try? await engine.send(["@type": "canTransferOwnership"]) else {
            return nil
        }
        switch resp.typeName {
        case "canTransferOwnershipResultOk":
            return nil
        case "canTransferOwnershipResultPasswordNeeded":
            return "Enable Two-Step Verification (Cloud Password) in Telegram Settings before transferring ownership."
        case "canTransferOwnershipResultPasswordTooFresh":
            let retryHours = max(1, (resp["retry_after"].intValue ?? 3600) / 3600)
            return "Your Two-Step Verification password was enabled too recently. Try again in ~\(retryHours)h."
        case "canTransferOwnershipResultSessionTooFresh":
            let retryHours = max(1, (resp["retry_after"].intValue ?? 3600) / 3600)
            return "This login session is too new to transfer ownership. Try again in ~\(retryHours)h."
        default:
            return nil
        }
    }

    /// Transfers creator ownership of a Group, Supergroup, or Channel to `newOwnerUserId` (`transferChatOwnership`),
    /// automatically upgrading a Basic Group to a Supergroup first if required by Telegram (`1:1 tdesktop` `EditAdminBox`).
    @discardableResult
    public func transferGroupOrChannelOwnership(
        chatId: Int64,
        toUserId: Int64,
        twoFactorPassword: String
    ) async throws -> Int64 {
        let cleanPassword = twoFactorPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPassword.isEmpty else {
            throw TDLibError(code: 400, message: "Enter your Two-Step Verification password to confirm ownership transfer.")
        }
        if let blockMsg = await checkCanTransferOwnership() {
            throw TDLibError(code: 400, message: blockMsg)
        }
        var workingChatId = chatId
        if dialogsById[chatId]?.basicGroupId != nil, dialogsById[chatId]?.supergroupId == nil {
            let upgraded = try await ensureSupergroupForAdvancedFeature(chatId: chatId)
            workingChatId = upgraded.chatId
        }
        _ = try await engine.send([
            "@type": "transferChatOwnership",
            "chat_id": .int(workingChatId),
            "user_id": .int(toUserId),
            "password": .string(cleanPassword)
        ])
        await loadActivePeerFullInfo(for: workingChatId)
        presentToast("Ownership transferred", kind: .success)
        return workingChatId
    }
}
