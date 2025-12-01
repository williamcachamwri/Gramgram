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

}
