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

}
