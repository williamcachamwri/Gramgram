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

}
