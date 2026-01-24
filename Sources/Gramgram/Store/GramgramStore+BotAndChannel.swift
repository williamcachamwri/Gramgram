import AppKit
import AVFoundation
import Foundation

/// Authoritative resolved role & granular TDLib permissions (`chat.permissions` + `supergroup.status` / `basicGroup.status`)
/// matching `tdesktop`'s `Data::CanSend` & `ChatRestrictions` 1:1.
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

    /// Creators and Administrators are NEVER subject to Slow Mode in Telegram!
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
            let canSend = chatBaseCanSendByChatId[chatId] ?? true
            return EffectivePeerPermissions(
                isMember: true,
                isCreator: dialog.kind == .savedMessages,
                isAdminOrCreator: dialog.kind == .savedMessages,
                hasProtectedContent: protectedContent,
                canSendBasicMessages: canSend,
                canSendPhotos: canSend,
                canSendVideos: canSend,
                canSendDocuments: canSend,
                canSendAudios: canSend,
                canSendVoiceNotes: canSend,
                canSendVideoNotes: canSend,
                canSendPolls: canSend && dialog.kind != .secretChat,
                canSendOtherMessages: canSend,
                canPinMessages: dialog.kind != .replies,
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
                // Regular subscriber in a broadcast channel: read-only!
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


}
