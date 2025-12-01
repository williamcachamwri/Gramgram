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

}
