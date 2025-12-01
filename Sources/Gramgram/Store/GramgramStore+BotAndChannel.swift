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


}
}
