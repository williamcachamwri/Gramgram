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

    private var peerKindLabel: String {
        guard let snap = snapshot else { return "Group" }
        switch snap.kind {
        case .channel: return "Channel"
        case .supergroup: return snap.isForum ? "Forum Supergroup" : "Supergroup"
        default: return "Group"
        }
    }

    private var hasUnsavedOverviewChanges: Bool {
        guard let snap = snapshot else { return false }
        let cleanTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDesc = draftDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUname = draftIsPublic ? draftUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n")) : ""
        return (!cleanTitle.isEmpty && cleanTitle != snap.title)
            || cleanDesc != snap.descriptionText
            || cleanUname != snap.publicUsername
            || draftHistoryAvailable != snap.isAllHistoryAvailable
            || draftIsForum != snap.isForum
            || draftJoinByRequest != snap.joinByRequest
            || draftProtectedContent != snap.hasProtectedContent
            || draftSignMessages != snap.signMessages
            || draftShowMessageSender != snap.showMessageSender
            || draftLinkedChatId != snap.linkedDiscussionChatId
            || draftReactionsMode != snap.reactionsMode
    }

    private var hasUnsavedPermissionChanges: Bool {
        guard let snap = snapshot else { return false }
        return draftPermissions != snap.permissions || draftSlowModeSeconds != snap.slowModeSeconds
    }

    public var body: some View {
        let dialog = store.dialogsById[currentChatId]
        let avatarSlot = (dialog?.avatarFileId ?? snapshot?.avatarFileId).map { store.fileSlot(for: $0) }
        let resolvedAvatarURL = dialog?.avatarLocalURL ?? avatarSlot?.localURL

        ZStack(alignment: .top) {
            GramgramPalette.windowBackground
                .ignoresSafeArea()

            AvatarAtmosphericBackdropView(
                avatarURL: resolvedAvatarURL,
                fallbackPeerID: currentChatId,
                fallbackColorSlot: dialog?.colorSlot ?? snapshot?.colorSlot ?? .blue,
                height: 248
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar

                ScrollView {
                    VStack(spacing: 14) {
                        heroAvatarAndTitleHeader(dialog: dialog, avatarURL: resolvedAvatarURL)

                        sectionSegmentedStrip

                        if let errorMessage, !errorMessage.isEmpty {
                            Text(errorMessage)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(GramgramPalette.destructive)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                        }

                        if isLoading && snapshot == nil {
                            ProgressView()
                                .controlSize(.regular)
                                .padding(.vertical, 36)
                        } else if let editingAdmin = editingAdminTarget {
                            inlineAdminRightsEditorCard(editingAdmin)
                        } else if isAddingMembersInline {
                            inlineAddMembersCard
                        } else {
                            switch activeSection {
                            case .overview:
                                overviewSectionContent
                            case .permissions:
                                permissionsSectionContent
                            case .administrators:
                                membersOrAdminsSectionContent(for: .administrators)
                            case .members:
                                membersOrAdminsSectionContent(for: .members)
                            case .inviteLinks:
                                inviteLinksSectionContent
                            case .removedUsers:
                                membersOrAdminsSectionContent(for: .removedUsers)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 22)
                }
            }
        }
        .frame(width: 468, height: 640)
        .task(id: currentChatId) {
            await reloadSnapshot(preserveSection: true)
        }
        .onChange(of: activeSection) { _, nextSec in
            editingAdminTarget = nil
            isAddingMembersInline = false
            memberSearchQuery = ""
            if nextSec == .members || nextSec == .administrators || nextSec == .removedUsers {
                Task { await reloadMembers(for: nextSec) }
            } else if nextSec == .inviteLinks {
                Task { await store.loadRichPeerExtras(for: currentChatId) }
            }
        }
        .confirmationDialog(
            snapshot?.kind == .channel
                ? "Delete channel \"\(snapshot?.title ?? "")\" for all subscribers?"
                : "Delete group \"\(snapshot?.title ?? "")\" for all members?",
            isPresented: $isConfirmingDeleteChat,
            titleVisibility: .visible
        ) {
            Button(
                snapshot?.kind == .channel ? "Delete Channel" : "Delete Group for Everyone",
                role: .destructive
            ) {
                Task {
                    try? await store.deleteOwnedGroupOrChannelForEveryone(chatId: currentChatId)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This action permanently deletes all messages and cannot be undone.")
        }
    }

    // MARK: - Top Chrome Bar

    private var topBar: some View {
        HStack {
            Button {
                if editingAdminTarget != nil {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        editingAdminTarget = nil
                    }
                } else if isAddingMembersInline {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isAddingMembersInline = false
                    }
                } else {
                    store.managePeerChatTarget = nil
                }
            } label: {
                Image(systemName: (editingAdminTarget != nil || isAddingMembersInline) ? "chevron.left" : "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(TactilePressButtonStyle())
            .messagesCircularActionGlass()

            Spacer()

            Text("Manage \(peerKindLabel)")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)

            Spacer()

            if activeSection == .overview && hasUnsavedOverviewChanges {
                Button {
                    Task { await commitOverviewSave() }
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small).frame(width: 48, height: 28)
                    } else {
                        Text("Save")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 28)
                    }
                }
                .buttonStyle(TactilePressButtonStyle())
                .functionalGlass(in: Capsule(), interactive: true, tint: GramgramPalette.iMessageBlue)
                .disabled(isSaving)
            } else if activeSection == .permissions && hasUnsavedPermissionChanges {
                Button {
                    Task { await commitPermissionsSave() }
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small).frame(width: 48, height: 28)
                    } else {
                        Text("Save")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 28)
                    }
                }
                .buttonStyle(TactilePressButtonStyle())
                .functionalGlass(in: Capsule(), interactive: true, tint: GramgramPalette.iMessageBlue)
                .disabled(isSaving)
            } else {
                Button {
                    store.managePeerChatTarget = nil
                } label: {
                    Text("Done")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                }
                .buttonStyle(TactilePressButtonStyle())
                .functionalGlass(in: Capsule(), interactive: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    // MARK: - Centered `84pt` Avatar + Camera Picker + Title Summary

    private func heroAvatarAndTitleHeader(dialog: DialogSummary?, avatarURL: URL?) -> some View {
        let canEditPhoto = snapshot?.canChangeInfo ?? true
        let count = snapshot?.memberCount ?? 1
        let memberNoun: String = if snapshot?.kind == .channel {
            count == 1 ? "subscriber" : "subscribers"
        } else {
            count == 1 ? "member" : "members"
        }

        return VStack(spacing: 8) {
            Menu {
                Button("Choose Photo…", systemImage: "photo") {
                    chooseNewPeerPhoto()
                }
                if avatarURL != nil || snapshot?.avatarFileId != nil {
                    Button("Remove Photo", systemImage: "trash", role: .destructive) {
                        Task {
                            try? await store.updateGroupOrChannelPhoto(chatId: currentChatId, imageURL: nil)
                            await reloadSnapshot(preserveSection: true)
                        }
                    }
                }
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    PeerAvatarView(
                        peerID: currentChatId,
                        title: draftTitle.isEmpty ? (snapshot?.title ?? "Group") : draftTitle,
                        avatarURL: avatarURL,
                        minithumbnailData: dialog?.avatarMinithumbnail?.jpegData,
                        size: 84,
                        overridePalette: TelegramPeerColor(slot: snapshot?.colorSlot ?? .blue),
                        isDecorative: false
                    )
                    .overlay {
                        Circle()
                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.65), lineWidth: 1.5)
                    }
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 10, y: 4)

                    if canEditPhoto {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(GramgramPalette.iMessageBlue))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                    }
                }
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .disabled(!canEditPhoto)

            VStack(spacing: 2) {
                Text(draftTitle.isEmpty ? (snapshot?.title ?? "Group") : draftTitle)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Text("\(peerKindLabel) · \(count.formatted()) \(memberNoun)")
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Horizontal Liquid Glass Section Strip

    private var sectionSegmentedStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(availableSections) { sec in
                        let isSelected = (activeSection == sec)
                        let tabLabel: String = if sec == .members && snapshot?.kind == .channel {
                            "Subscribers"
                        } else {
                            sec.rawValue
                        }
                        Button {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                activeSection = sec
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: sec.sfSymbol)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tabLabel)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            }
                            .foregroundStyle(isSelected ? .white : GramgramPalette.primaryLabel)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(GramgramPalette.iMessageBlue)
                                        .matchedGeometryEffect(id: "manage-peer-sec-pill", in: sectionStripNamespace)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .functionalGlass(in: Capsule(), interactive: true)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }


}
