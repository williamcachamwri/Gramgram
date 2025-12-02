import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 1:1 Apple `Messages.app` / `Contacts.app` Liquid Glass Group, Supergroup & Channel Administration Sheet
/// porting 100% of `tdesktop`'s `EditPeerInfoBox` (`Overview`, `Permissions`, `Admins`, `Members`, `Invite Links`, `Removed`).
public struct ManageGroupAndChannelSheetView: View {
    @Bindable public var store: GramgramStore
    public let initialTarget: ManagePeerChatTarget

    @State private var activeSection: ManagePeerChatSection
    @State private var snapshot: ManagedPeerChatSnapshot?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    // Overview Draft State
    @State private var draftTitle: String = ""
    @State private var draftDescription: String = ""
    @State private var draftIsPublic: Bool = false
    @State private var draftUsername: String = ""
    @State private var usernameAvailability: UsernameAvailabilityResult = .idle
    @State private var usernameCheckTask: Task<Void, Never>?
    @State private var draftHistoryAvailable: Bool = true
    @State private var draftIsForum: Bool = false
    @State private var draftJoinByRequest: Bool = false
    @State private var draftProtectedContent: Bool = false
    @State private var draftSignMessages: Bool = false
    @State private var draftShowMessageSender: Bool = false
    @State private var draftLinkedChatId: Int64? = nil
    @State private var draftReactionsMode: ChatReactionsAvailabilityMode = .all
    @State private var suitableDiscussionChats: [DialogSummary] = []

    // Permissions & Slow Mode Draft State
    @State private var draftPermissions = EditableChatPermissionsState()
    @State private var draftSlowModeSeconds: Int = 0

    // Members / Admins / Removed State
    @State private var memberSearchQuery: String = ""
    @State private var memberSearchTask: Task<Void, Never>?
    @State private var loadedMembers: [ManagedChatMemberRow] = []
    @State private var isLoadingMembers = false
    @State private var isAddingMembersInline = false
    @State private var addMemberFilterText: String = ""
    @State private var selectedNewMemberIds: Set<Int64> = []
    @State private var editingAdminTarget: (userId: Int64, fullName: String, rights: EditableAdminRightsState, isExistingAdmin: Bool)?

    // Invite Links State
    @State private var isCreatingExtraLink = false
    @State private var extraLinkName: String = ""
    @State private var extraLinkMemberLimit: Int = 0
    @State private var extraLinkExpHours: Int = 0
    @State private var extraLinkJoinRequest: Bool = false
    @State private var isResettingPrimaryLink = false
    @State private var isConfirmingDeleteChat = false

    @Namespace private var sectionStripNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore, target: ManagePeerChatTarget) {
        self.store = store
        self.initialTarget = target
        self._activeSection = State(initialValue: target.initialSection)
    }

    private var currentChatId: Int64 {
        store.managePeerChatTarget?.chatId ?? snapshot?.chatId ?? initialTarget.chatId
    }

    private var availableSections: [ManagePeerChatSection] {
        guard let snap = snapshot else { return [.overview] }
        var tabs: [ManagePeerChatSection] = [.overview]
        if snap.kind != .channel {
            tabs.append(.permissions)
        }
        tabs.append(.administrators)
        tabs.append(.members)
        if snap.canInviteUsers || !snap.primaryInviteLink.isEmpty {
            tabs.append(.inviteLinks)
        }
        if !snap.isBasicGroup && snap.canRestrictMembers {
            tabs.append(.removedUsers)
        }
        return tabs
    }


}
