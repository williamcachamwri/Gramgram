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
    @State private var transferOwnershipTarget: (userId: Int64, fullName: String)?
    @State private var transferTwoFactorPassword: String = ""
    @State private var isTransferringOwnership: Bool = false
    @State private var transferOwnershipError: String?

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

    // MARK: - 1. Overview Section (`Name`, `About`, `Public/Private`, `History`, `Topics`, `Linked Group`, `Reactions`, `Delete`)

    @ViewBuilder
    private var overviewSectionContent: some View {
        let canEdit = snapshot?.canChangeInfo ?? false
        let isChannel = (snapshot?.kind == .channel)

        VStack(spacing: 12) {
            // Identity Fields Card
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isChannel ? "Channel Name" : "Group Name")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    TextField(isChannel ? "Channel Name" : "Group Name", text: $draftTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .disabled(!canEdit)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().opacity(0.35).padding(.leading, 14)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Description")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    TextField("Optional description for members…", text: $draftDescription, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(2...5)
                        .font(.system(size: 13))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .disabled(!canEdit)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .messagesInspectorGroupCard(cornerRadius: 12)

            // Type (`Private` vs `Public` + `@username` / Invite Link + Join Requests + Content Protection)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(isChannel ? "Channel Type" : "Group Type")
                        .font(.system(size: 13))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                    Menu {
                        Button("Private") {
                            draftIsPublic = false
                        }
                        Button("Public") {
                            draftIsPublic = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(draftIsPublic ? "Public" : "Private")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(GramgramPalette.tertiaryLabel)
                        }
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(!canEdit)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().opacity(0.35).padding(.leading, 14)

                if draftIsPublic {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 4) {
                            Text("t.me/")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                            TextField("public_username", text: $draftUsername)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .disabled(!canEdit)
                                .onChange(of: draftUsername) { _, nextVal in
                                    scheduleUsernameCheck(nextVal)
                                }
                        }

                        usernameStatusCaption
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                } else {
                    if let link = snapshot?.primaryInviteLink, !link.isEmpty {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Primary Invite Link")
                                    .font(.system(size: 11))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                Text(link)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                store.copyToPasteboard(link)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(GramgramPalette.iMessageBlue.opacity(0.12)))
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .help("Copy Invite Link")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        Divider().opacity(0.35).padding(.leading, 14)
                    }

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Approve New Members")
                                .font(.system(size: 13))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text("Require admin approval before users can join via invite link")
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        Spacer()
                        Toggle("", isOn: $draftJoinByRequest)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(!canEdit)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                Divider().opacity(0.35).padding(.leading, 14)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Restrict Saving Content")
                            .font(.system(size: 13))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Text("Members won't be able to copy, save, or forward messages")
                            .font(.system(size: 11))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    Spacer()
                    Toggle("", isOn: $draftProtectedContent)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(!canEdit)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .messagesInspectorGroupCard(cornerRadius: 12)

            // Group / Supergroup / Channel Capabilities Card
            VStack(alignment: .leading, spacing: 0) {
                if !isChannel {
                    if !draftIsPublic {
                        HStack {
                            Text("Chat History for New Members")
                                .font(.system(size: 13))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Spacer()
                            Menu {
                                Button("Visible") { draftHistoryAvailable = true }
                                Button("Hidden") { draftHistoryAvailable = false }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(draftHistoryAvailable ? "Visible" : "Hidden")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                                }
                            }
                            .menuStyle(.button)
                            .menuIndicator(.hidden)
                            .buttonStyle(.plain)
                            .fixedSize()
                            .disabled(!canEdit)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        Divider().opacity(0.35).padding(.leading, 14)
                    }

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Topics (Forum Mode)")
                                .font(.system(size: 13))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text("Organize group discussions into separate topic threads")
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        Spacer()
                        Toggle("", isOn: $draftIsForum)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(!canEdit)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    Divider().opacity(0.35).padding(.leading, 14)
                } else {
                    // Channel-specific settings: Linked Discussion Group + Sign Messages
                    HStack {
                        Text("Discussion Group")
                            .font(.system(size: 13))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Spacer()
                        let linkedTitle = draftLinkedChatId.flatMap { store.dialogsById[$0]?.title } ?? "Unlinked"
                        Menu {
                            Button("Unlinked (Disable Comments)") {
                                draftLinkedChatId = nil
                            }
                            if !suitableDiscussionChats.isEmpty {
                                Divider()
                                ForEach(suitableDiscussionChats) { grp in
                                    Button(grp.title) {
                                        draftLinkedChatId = grp.id
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(linkedTitle)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                            }
                        }
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(.plain)
                        .fixedSize()
                        .disabled(!canEdit)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    Divider().opacity(0.35).padding(.leading, 14)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sign Messages")
                                .font(.system(size: 13))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text("Add admin signatures under channel posts")
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        Spacer()
                        Toggle("", isOn: $draftSignMessages)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(!canEdit)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    if draftSignMessages {
                        Divider().opacity(0.35).padding(.leading, 14)
                        HStack {
                            Text("Show Author Profiles")
                                .font(.system(size: 13))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Spacer()
                            Toggle("", isOn: $draftShowMessageSender)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .disabled(!canEdit)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }

                    Divider().opacity(0.35).padding(.leading, 14)
                }

                // Reactions Availability
                HStack {
                    Text("Reactions")
                        .font(.system(size: 13))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                    Menu {
                        ForEach(ChatReactionsAvailabilityMode.allCases) { mode in
                            Button(mode.rawValue) {
                                draftReactionsMode = mode
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(draftReactionsMode.rawValue)
                                .font(.system(size: 12.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(GramgramPalette.tertiaryLabel)
                        }
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(!canEdit)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .messagesInspectorGroupCard(cornerRadius: 12)

            if snapshot?.isBasicGroup == true && (draftIsPublic || draftIsForum || draftJoinByRequest || !draftHistoryAvailable) {
                Text("Saving these advanced settings will seamlessly upgrade this group to a Supergroup.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }

            // Recent Admin Actions & Creator Delete
            VStack(alignment: .leading, spacing: 0) {
                if snapshot?.isBasicGroup == false {
                    Button {
                        let cid = currentChatId
                        store.managePeerChatTarget = nil
                        DispatchQueue.main.async {
                            store.adminEventLogChatId = cid
                        }
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                            Text("Recent Admin Actions")
                                .font(.system(size: 13))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(GramgramPalette.tertiaryLabel)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if snapshot?.canDeleteChat == true {
                    if snapshot?.isBasicGroup == false {
                        Divider().opacity(0.35).padding(.leading, 14)
                    }
                    Button(role: .destructive) {
                        isConfirmingDeleteChat = true
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .medium))
                            Text(isChannel ? "Delete Channel" : "Delete Group for Everyone")
                                .font(.system(size: 13, weight: .medium))
                            Spacer()
                        }
                        .foregroundStyle(GramgramPalette.destructive)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 12)
        }
    }

    @ViewBuilder
    private var usernameStatusCaption: some View {
        let clean = draftUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))
        if clean.isEmpty {
            Text("Choose a public link so anyone can find and join via t.me.")
                .font(.system(size: 11))
                .foregroundStyle(GramgramPalette.secondaryLabel)
        } else if clean == snapshot?.publicUsername {
            Text("Current public link: https://t.me/\(clean)")
                .font(.system(size: 11))
                .foregroundStyle(GramgramPalette.secondaryLabel)
        } else {
            switch usernameAvailability {
            case .idle:
                EmptyView()
            case .checking:
                Text("Checking availability…")
                    .font(.system(size: 11))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            case .available:
                Text("✓ @\(clean) is available")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.green)
            case .occupied:
                Text("This username is already taken.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GramgramPalette.destructive)
            case .invalid(let msg):
                Text(msg)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GramgramPalette.destructive)
            }
        }
    }

    // MARK: - 2. Permissions & Slow Mode Section

    private var permissionsSectionContent: some View {
        let canRestrict = snapshot?.canRestrictMembers ?? false
        let slowModeLabel: String = switch draftSlowModeSeconds {
        case 0: "Off"
        case 10: "10s"
        case 30: "30s"
        case 60: "1m"
        case 300: "5m"
        case 900: "15m"
        case 3600: "1h"
        default: "\(draftSlowModeSeconds)s"
        }

        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("What can members do?")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Spacer()
                    Text("\(draftPermissions.enabledCount)/\(EditableChatPermissionsState.totalCount)")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)

                Divider().opacity(0.35)

                permissionToggleRow("Send Text Messages", isOn: $draftPermissions.canSendBasicMessages, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Send Photos", isOn: $draftPermissions.canSendPhotos, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Send Videos", isOn: $draftPermissions.canSendVideos, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Send Voice & Music", isOn: $draftPermissions.canSendAudiosAndVoice, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Send Files", isOn: $draftPermissions.canSendDocuments, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Send Stickers & GIFs", isOn: $draftPermissions.canSendOtherMessages, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Embed Link Previews", isOn: $draftPermissions.canAddLinkPreviews, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Send Polls", isOn: $draftPermissions.canSendPolls, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Add Members", isOn: $draftPermissions.canInviteUsers, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Pin Messages", isOn: $draftPermissions.canPinMessages, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Create Topics", isOn: $draftPermissions.canManageTopics, enabled: canRestrict)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Change Group Info", isOn: $draftPermissions.canChangeInfo, enabled: canRestrict)
            }
            .messagesInspectorGroupCard(cornerRadius: 12)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Slow Mode")
                            .font(.system(size: 13))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Text("Interval members must wait before sending another message")
                            .font(.system(size: 11))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    Spacer()
                    Menu {
                        ForEach([(0, "Off"), (10, "10 Seconds"), (30, "30 Seconds"), (60, "1 Minute"), (300, "5 Minutes"), (900, "15 Minutes"), (3600, "1 Hour")], id: \.0) { sec, title in
                            Button(title) {
                                draftSlowModeSeconds = sec
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(slowModeLabel)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(GramgramPalette.tertiaryLabel)
                        }
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(!canRestrict)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .messagesInspectorGroupCard(cornerRadius: 12)
        }
    }

    private func permissionToggleRow(_ title: String, isOn: Binding<Bool>, enabled: Bool) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(GramgramPalette.primaryLabel)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!enabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
    }

    // MARK: - 3 & 4 & 6. Members, Administrators & Removed Users Section

    private func membersOrAdminsSectionContent(for section: ManagePeerChatSection) -> some View {
        let canInvite = snapshot?.canInviteUsers ?? false
        let canPromote = snapshot?.canPromoteMembers ?? false
        let canRestrict = snapshot?.canRestrictMembers ?? false

        return VStack(spacing: 12) {
            if section != .administrators {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    TextField(
                        section == .removedUsers ? "Search removed users…" : "Search members…",
                        text: $memberSearchQuery
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onChange(of: memberSearchQuery) { _, _ in
                        memberSearchTask?.cancel()
                        memberSearchTask = Task {
                            try? await Task.sleep(for: .milliseconds(220))
                            guard !Task.isCancelled else { return }
                            await reloadMembers(for: section)
                        }
                    }
                    if !memberSearchQuery.isEmpty {
                        Button {
                            memberSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(GramgramPalette.tertiaryLabel)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .messagesInspectorGroupCard(cornerRadius: 10)
            }

            if section == .members && canInvite {
                Button {
                    selectedNewMemberIds.removeAll()
                    addMemberFilterText = ""
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isAddingMembersInline = true
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(snapshot?.kind == .channel ? "Add Subscribers…" : "Add Members…")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .messagesInspectorGroupCard(cornerRadius: 12)
            }

            if section == .administrators && canPromote {
                Menu {
                    let candidates = store.contacts.filter { c in
                        !loadedMembers.contains(where: { $0.userId == c.id && $0.isAdminOrCreator })
                    }
                    let memberCandidates = loadedMembers.filter { !$0.isAdminOrCreator }
                    ForEach(memberCandidates) { m in
                        Button(m.fullName) {
                            editingAdminTarget = (m.userId, m.fullName, EditableAdminRightsState(), false)
                        }
                    }
                    if !candidates.isEmpty {
                        Divider()
                        ForEach(candidates.prefix(25)) { c in
                            Button(c.fullName) {
                                editingAdminTarget = (c.id, c.fullName, EditableAdminRightsState(), false)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Add Administrator…")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14))
                    }
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .messagesInspectorGroupCard(cornerRadius: 12)
            }

            if isLoadingMembers && loadedMembers.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .padding(.vertical, 24)
            } else if loadedMembers.isEmpty {
                Text(section == .removedUsers ? "No removed or banned users." : "No matching members.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .padding(.vertical, 24)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(loadedMembers.enumerated()), id: \.element.id) { idx, member in
                        if idx > 0 {
                            Divider().opacity(0.35).padding(.leading, 54)
                        }
                        memberRowView(member, section: section, canPromote: canPromote, canRestrict: canRestrict)
                    }
                }
                .messagesInspectorGroupCard(cornerRadius: 12)
            }
        }
    }

    private func memberRowView(
        _ member: ManagedChatMemberRow,
        section: ManagePeerChatSection,
        canPromote: Bool,
        canRestrict: Bool
    ) -> some View {
        let avURL = member.avatarFileId.flatMap { store.fileURL(for: $0) }
        let isSelf = (member.userId == store.currentUser?.id)

        return HStack(spacing: 10) {
            PeerAvatarView(
                peerID: member.userId,
                title: member.fullName,
                avatarURL: avURL,
                size: 34,
                isOnline: member.isOnline,
                overridePalette: TelegramPeerColor(slot: member.colorSlot)
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(member.fullName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    if let badge = member.roleBadge {
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
                    }
                }

                let sub = !member.username.isEmpty ? "@\(member.username) · \(member.presenceSubtitle)" : member.presenceSubtitle
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(member.isOnline ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel)
                    .lineLimit(1)
            }

            Spacer()

            if section == .removedUsers {
                Button("Unban") {
                    Task {
                        try? await store.unbanChatMember(chatId: currentChatId, userId: member.userId)
                        await reloadMembers(for: .removedUsers)
                    }
                }
                .buttonStyle(TactilePressButtonStyle())
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)
            } else if !isSelf {
                Menu {
                    Button("Send Message", systemImage: "message") {
                        let uid = member.userId
                        store.managePeerChatTarget = nil
                        Task {
                            if let cid = await store.openPrivateChat(userId: uid) {
                                store.selectedChatId = cid
                            }
                        }
                    }

                    if canPromote {
                        if case .administrator(let existingRights) = member.role {
                            Button("Edit Admin Rights…", systemImage: "crown") {
                                editingAdminTarget = (member.userId, member.fullName, existingRights, true)
                            }
                            Button("Dismiss Admin", systemImage: "person.badge.minus") {
                                Task {
                                    try? await store.demoteChatAdminToMember(chatId: currentChatId, userId: member.userId)
                                    await reloadMembers(for: section)
                                }
                            }
                        } else if case .creator = member.role {
                            // Owner cannot be demoted
                        } else {
                            Button("Promote to Admin…", systemImage: "crown") {
                                editingAdminTarget = (member.userId, member.fullName, EditableAdminRightsState(), false)
                            }
                        }
                    }

                    if canRestrict, !member.isAdminOrCreator {
                        Divider()
                        Button("Remove from \(snapshot?.kind == .channel ? "Channel" : "Group")", systemImage: "person.crop.circle.badge.minus", role: .destructive) {
                            Task {
                                try? await store.removeOrBanChatMember(chatId: currentChatId, userId: member.userId, banPermanently: false)
                                await reloadMembers(for: section)
                                await reloadSnapshot(preserveSection: true)
                            }
                        }
                        if snapshot?.isBasicGroup == false {
                            Button("Ban Permanently", systemImage: "hand.raised.fill", role: .destructive) {
                                Task {
                                    try? await store.removeOrBanChatMember(chatId: currentChatId, userId: member.userId, banPermanently: true)
                                    await reloadMembers(for: section)
                                    await reloadSnapshot(preserveSection: true)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Inline Add Members Picker Card

    private var inlineAddMembersCard: some View {
        let existingIds = Set(loadedMembers.map(\.userId))
        let candidates: [TelegramUserProfile] = {
            var map: [Int64: TelegramUserProfile] = [:]
            for c in store.contacts where !existingIds.contains(c.id) {
                map[c.id] = c
            }
            for u in store.usersById.values where !u.isBot && !existingIds.contains(u.id) && u.id != store.currentUser?.id {
                if map[u.id] == nil { map[u.id] = u }
            }
            let all = Array(map.values).sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
            let q = addMemberFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return all }
            return all.filter {
                $0.fullName.localizedCaseInsensitiveContains(q) || $0.username.localizedCaseInsensitiveContains(q)
            }
        }()

        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Search contacts to add…", text: $addMemberFilterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .messagesInspectorGroupCard(cornerRadius: 10)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(candidates.prefix(50).enumerated()), id: \.element.id) { idx, user in
                    if idx > 0 { Divider().opacity(0.35).padding(.leading, 50) }
                    let isChosen = selectedNewMemberIds.contains(user.id)
                    Button {
                        if isChosen {
                            selectedNewMemberIds.remove(user.id)
                        } else {
                            selectedNewMemberIds.insert(user.id)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(isChosen ? GramgramPalette.iMessageBlue : GramgramPalette.tertiaryLabel)

                            PeerAvatarView(
                                peerID: user.id,
                                title: user.fullName,
                                avatarURL: user.avatarFileId.flatMap { store.fileURL(for: $0) },
                                size: 32,
                                overridePalette: TelegramPeerColor(slot: user.colorSlot)
                            )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(user.fullName)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                if !user.username.isEmpty {
                                    Text("@\(user.username)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 12)

            Button {
                let ids = Array(selectedNewMemberIds)
                Task {
                    do {
                        try await store.addMembersToGroupOrChannel(chatId: currentChatId, userIds: ids)
                        isAddingMembersInline = false
                        await reloadMembers(for: .members)
                        await reloadSnapshot(preserveSection: true)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            } label: {
                Text("Add \(selectedNewMemberIds.count) \(selectedNewMemberIds.count == 1 ? "Member" : "Members")")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(GramgramPalette.iMessageBlue))
            }
            .buttonStyle(TactilePressButtonStyle())
            .disabled(selectedNewMemberIds.isEmpty)
        }
    }

    // MARK: - Inline Granular Admin Rights & Custom Title Editor Card

    private func inlineAdminRightsEditorCard(
        _ target: (userId: Int64, fullName: String, rights: EditableAdminRightsState, isExistingAdmin: Bool)
    ) -> some View {
        let isChannel = (snapshot?.kind == .channel)
        let rightsBinding = Binding<EditableAdminRightsState>(
            get: { editingAdminTarget?.rights ?? target.rights },
            set: { updated in editingAdminTarget?.rights = updated }
        )

        return VStack(spacing: 12) {
            Text("Admin Rights for \(target.fullName)")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                permissionToggleRow(isChannel ? "Change Channel Info" : "Change Group Info", isOn: rightsBinding.canChangeInfo, enabled: true)
                Divider().opacity(0.35).padding(.leading, 14)
                if isChannel {
                    permissionToggleRow("Post Messages", isOn: rightsBinding.canPostMessages, enabled: true)
                    Divider().opacity(0.35).padding(.leading, 14)
                    permissionToggleRow("Edit Messages of Others", isOn: rightsBinding.canEditMessages, enabled: true)
                    Divider().opacity(0.35).padding(.leading, 14)
                }
                permissionToggleRow("Delete Messages", isOn: rightsBinding.canDeleteMessages, enabled: true)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Invite Users via Link", isOn: rightsBinding.canInviteUsers, enabled: true)
                Divider().opacity(0.35).padding(.leading, 14)
                if !isChannel {
                    permissionToggleRow("Ban & Restrict Users", isOn: rightsBinding.canRestrictMembers, enabled: true)
                    Divider().opacity(0.35).padding(.leading, 14)
                    permissionToggleRow("Pin Messages", isOn: rightsBinding.canPinMessages, enabled: true)
                    Divider().opacity(0.35).padding(.leading, 14)
                    permissionToggleRow("Manage Topics", isOn: rightsBinding.canManageTopics, enabled: true)
                    Divider().opacity(0.35).padding(.leading, 14)
                    permissionToggleRow("Remain Anonymous", isOn: rightsBinding.isAnonymous, enabled: true)
                    Divider().opacity(0.35).padding(.leading, 14)
                }
                permissionToggleRow("Manage Video Chats", isOn: rightsBinding.canManageVideoChats, enabled: true)
                Divider().opacity(0.35).padding(.leading, 14)
                permissionToggleRow("Add New Admins", isOn: rightsBinding.canPromoteMembers, enabled: true)
            }
            .messagesInspectorGroupCard(cornerRadius: 12)

            if !isChannel {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Custom Title (Optional, max 16 chars)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    TextField("Admin", text: rightsBinding.customTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .messagesInspectorGroupCard(cornerRadius: 12)
            }

            if snapshot?.isCreator == true && target.userId != store.currentUser?.id {
                Button {
                    transferTwoFactorPassword = ""
                    transferOwnershipError = nil
                    transferOwnershipTarget = (target.userId, target.fullName)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text(isChannel ? "Transfer Channel Ownership…" : "Transfer Group Ownership…")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .messagesInspectorGroupCard(cornerRadius: 12)
                .popover(
                    isPresented: Binding(
                        get: { transferOwnershipTarget?.userId == target.userId },
                        set: { if !$0 { transferOwnershipTarget = nil } }
                    ),
                    arrowEdge: .bottom
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(
                            isChannel ? "Transfer Channel Ownership" : "Transfer Group Ownership",
                            systemImage: "crown.fill"
                        )
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                        Text("This will make \(target.fullName) the full owner of \"\(snapshot?.title ?? "this chat")\". Enter your Two-Step Verification password to confirm.")
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)

                        SecureField("2FA Cloud Password", text: $transferTwoFactorPassword)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13))

                        if let transferOwnershipError {
                            Text(transferOwnershipError)
                                .font(.system(size: 11.5))
                                .foregroundStyle(GramgramPalette.destructive)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack {
                            Button("Cancel") {
                                transferOwnershipTarget = nil
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)

                            Spacer()

                            Button {
                                isTransferringOwnership = true
                                transferOwnershipError = nil
                                Task {
                                    do {
                                        _ = try await store.transferGroupOrChannelOwnership(
                                            chatId: currentChatId,
                                            toUserId: target.userId,
                                            twoFactorPassword: transferTwoFactorPassword
                                        )
                                        isTransferringOwnership = false
                                        transferOwnershipTarget = nil
                                        editingAdminTarget = nil
                                        await reloadSnapshot(preserveSection: true)
                                        await reloadMembers(for: .administrators)
                                    } catch {
                                        transferOwnershipError = (error as? TDLibError)?.message ?? error.localizedDescription
                                        isTransferringOwnership = false
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    if isTransferringOwnership {
                                        ProgressView().controlSize(.mini)
                                    }
                                    Text("Transfer")
                                        .font(.system(size: 12.5, weight: .semibold))
                                }
                            }
                            .buttonStyle(.glassProminent)
                            .tint(.orange)
                            .controlSize(.small)
                            .disabled(isTransferringOwnership || transferTwoFactorPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(14)
                    .frame(width: 296)
                }
            }

            HStack(spacing: 10) {
                if target.isExistingAdmin {
                    Button(role: .destructive) {
                        Task {
                            try? await store.demoteChatAdminToMember(chatId: currentChatId, userId: target.userId)
                            editingAdminTarget = nil
                            await reloadMembers(for: .administrators)
                            await reloadSnapshot(preserveSection: true)
                        }
                    } label: {
                        Text("Dismiss Admin")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(GramgramPalette.destructive)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .functionalGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous), interactive: true)
                }

                Button {
                    let payload = rightsBinding.wrappedValue
                    Task {
                        do {
                            _ = try await store.promoteOrUpdateChatAdmin(
                                chatId: currentChatId,
                                userId: target.userId,
                                rights: payload
                            )
                            editingAdminTarget = nil
                            await reloadSnapshot(preserveSection: true)
                            await reloadMembers(for: .administrators)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                } label: {
                    Text("Save Admin Rights")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(GramgramPalette.iMessageBlue))
                }
                .buttonStyle(TactilePressButtonStyle())
            }
        }
    }

    // MARK: - 5. Invite Links & Pending Join Requests Section

    private var inviteLinksSectionContent: some View {
        let primaryLink = snapshot?.primaryInviteLink ?? ""
        let extraLinks = (store.activeRichPeerExtras?.inviteLinks ?? []).filter { !$0.isPrimary }
        let pendingReqs = store.activeRichPeerExtras?.pendingJoinRequests ?? []

        return VStack(spacing: 12) {
            if !primaryLink.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Primary Invite Link")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                    Text(primaryLink)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .textSelection(.enabled)

                    HStack(spacing: 8) {
                        Button {
                            store.copyToPasteboard(primaryLink)
                        } label: {
                            Label("Copy Link", systemImage: "doc.on.doc")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(GramgramPalette.iMessageBlue))
                        }
                        .buttonStyle(TactilePressButtonStyle())

                        Button {
                            let title = snapshot?.title ?? "Group"
                            store.managePeerChatTarget = nil
                            DispatchQueue.main.async {
                                store.shareBotLinkTarget = ShareBotLinkTarget(botTitle: title, botLinkURL: primaryLink)
                            }
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .functionalGlass(in: RoundedRectangle(cornerRadius: 10, style: .continuous), interactive: true)

                        Button(role: .destructive) {
                            isResettingPrimaryLink = true
                            Task {
                                defer { isResettingPrimaryLink = false }
                                if let newLink = try? await store.resetPrimaryInviteLink(chatId: currentChatId), !newLink.isEmpty {
                                    snapshot?.primaryInviteLink = newLink
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(GramgramPalette.destructive)
                                .frame(width: 34, height: 32)
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .functionalGlass(in: RoundedRectangle(cornerRadius: 10, style: .continuous), interactive: true)
                        .disabled(isResettingPrimaryLink)
                        .help("Revoke & Reset Primary Link")
                    }
                }
                .padding(14)
                .messagesInspectorGroupCard(cornerRadius: 12)
            }

            if !pendingReqs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pending Join Requests (\(pendingReqs.count))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                    Divider().opacity(0.35)

                    ForEach(pendingReqs) { req in
                        HStack(spacing: 10) {
                            PeerAvatarView(
                                peerID: req.userId,
                                title: req.fullName,
                                avatarURL: req.avatarFileId.flatMap { store.fileURL(for: $0) },
                                size: 32,
                                overridePalette: TelegramPeerColor(slot: req.colorSlot)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(req.fullName)
                                    .font(.system(size: 13, weight: .medium))
                                if !req.username.isEmpty {
                                    Text("@\(req.username)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                            }
                            Spacer()
                            Button("Approve") {
                                Task { await store.handleChatJoinRequest(chatId: currentChatId, userId: req.userId, approve: true) }
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(GramgramPalette.iMessageBlue))

                            Button("Dismiss") {
                                Task { await store.handleChatJoinRequest(chatId: currentChatId, userId: req.userId, approve: false) }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                }
                .messagesInspectorGroupCard(cornerRadius: 12)
            }

            // Create Additional Link Card
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isCreatingExtraLink.toggle()
                    }
                } label: {
                    HStack {
                        Label("Create Additional Link", systemImage: "plus.circle.fill")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                        Spacer()
                        Image(systemName: isCreatingExtraLink ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                }
                .buttonStyle(.plain)

                if isCreatingExtraLink {
                    Divider().opacity(0.35)
                    TextField("Link Name (e.g. Twitter Promo)", text: $extraLinkName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))

                    Toggle("Request Admin Approval", isOn: $extraLinkJoinRequest)
                        .font(.system(size: 12.5))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    if !extraLinkJoinRequest {
                        HStack {
                            Text("Member Limit")
                                .font(.system(size: 12.5))
                            Spacer()
                            Menu {
                                ForEach([0, 1, 10, 50, 100, 1000], id: \.self) { lim in
                                    Button(lim == 0 ? "Unlimited" : "\(lim)") { extraLinkMemberLimit = lim }
                                }
                            } label: {
                                Text(extraLinkMemberLimit == 0 ? "Unlimited" : "\(extraLinkMemberLimit)")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        Text("Expires After")
                            .font(.system(size: 12.5))
                        Spacer()
                        Menu {
                            ForEach([(0, "Never"), (1, "1 Hour"), (24, "1 Day"), (168, "7 Days")], id: \.0) { hrs, lbl in
                                Button(lbl) { extraLinkExpHours = hrs }
                            }
                        } label: {
                            Text(extraLinkExpHours == 0 ? "Never" : "\(extraLinkExpHours)h")
                                .font(.system(size: 12.5))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task {
                            _ = try? await store.createAdditionalInviteLink(
                                chatId: currentChatId,
                                name: extraLinkName,
                                memberLimit: extraLinkMemberLimit,
                                expirationHours: extraLinkExpHours,
                                createsJoinRequest: extraLinkJoinRequest
                            )
                            extraLinkName = ""
                            isCreatingExtraLink = false
                        }
                    } label: {
                        Text("Create Invite Link")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(GramgramPalette.iMessageBlue))
                    }
                    .buttonStyle(TactilePressButtonStyle())
                }
            }
            .padding(14)
            .messagesInspectorGroupCard(cornerRadius: 12)

            if !extraLinks.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(extraLinks.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { Divider().opacity(0.35).padding(.leading, 14) }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name.isEmpty ? item.inviteLink : item.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                Text("\(item.memberCount) joined\(item.createsJoinRequest ? " · Approval required" : "")")
                                    .font(.system(size: 11))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                            Spacer()
                            Button {
                                store.copyToPasteboard(item.inviteLink)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(GramgramPalette.iMessageBlue)

                            Button(role: .destructive) {
                                Task {
                                    try? await store.revokeChatInviteLink(chatId: currentChatId, inviteLink: item.inviteLink)
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(GramgramPalette.destructive)
                            .padding(.leading, 6)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                }
                .messagesInspectorGroupCard(cornerRadius: 12)
            }
        }
    }

    // MARK: - Actions & Loaders

    private func reloadSnapshot(preserveSection: Bool) async {
        isLoading = true
        defer { isLoading = false }
        guard let snap = await store.loadManagedPeerChatSnapshot(chatId: currentChatId) else { return }
        snapshot = snap
        draftTitle = snap.title
        draftDescription = snap.descriptionText
        draftIsPublic = snap.isPublic
        draftUsername = snap.publicUsername
        draftHistoryAvailable = snap.isAllHistoryAvailable
        draftIsForum = snap.isForum
        draftJoinByRequest = snap.joinByRequest
        draftProtectedContent = snap.hasProtectedContent
        draftSignMessages = snap.signMessages
        draftShowMessageSender = snap.showMessageSender
        draftLinkedChatId = snap.linkedDiscussionChatId
        draftReactionsMode = snap.reactionsMode
        draftPermissions = snap.permissions
        draftSlowModeSeconds = snap.slowModeSeconds

        if snap.kind == .channel {
            suitableDiscussionChats = await store.fetchSuitableDiscussionGroups()
        }
        if activeSection == .members || activeSection == .administrators || activeSection == .removedUsers {
            await reloadMembers(for: activeSection)
        }
    }

    private func reloadMembers(for section: ManagePeerChatSection) async {
        isLoadingMembers = true
        defer { isLoadingMembers = false }
        loadedMembers = await store.fetchManagedChatMembers(
            chatId: currentChatId,
            section: section,
            query: memberSearchQuery
        )
    }

    private func scheduleUsernameCheck(_ rawValue: String) {
        usernameCheckTask?.cancel()
        let clean = rawValue.trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))
        guard !clean.isEmpty, clean != snapshot?.publicUsername else {
            usernameAvailability = .idle
            return
        }
        usernameAvailability = .checking
        let cid = currentChatId
        usernameCheckTask = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            let result = await store.checkPeerUsernameAvailability(chatId: cid, username: clean)
            guard !Task.isCancelled else { return }
            usernameAvailability = result
        }
    }

    private func commitOverviewSave() async {
        guard let snap = snapshot else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await store.saveManagedPeerOverview(
                original: snap,
                title: draftTitle,
                descriptionText: draftDescription,
                isPublic: draftIsPublic,
                publicUsername: draftUsername,
                isAllHistoryAvailable: draftHistoryAvailable,
                isForum: draftIsForum,
                joinByRequest: draftJoinByRequest,
                hasProtectedContent: draftProtectedContent,
                signMessages: draftSignMessages,
                showMessageSender: draftShowMessageSender,
                linkedDiscussionChatId: draftLinkedChatId,
                reactionsMode: draftReactionsMode
            )
            await reloadSnapshot(preserveSection: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func commitPermissionsSave() async {
        guard let snap = snapshot else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await store.saveManagedChatPermissionsAndSlowMode(
                chatId: currentChatId,
                permissions: draftPermissions,
                slowModeSeconds: draftSlowModeSeconds,
                previousSlowModeSeconds: snap.slowModeSeconds
            )
            await reloadSnapshot(preserveSection: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func chooseNewPeerPhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Set Photo"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    try await store.updateGroupOrChannelPhoto(chatId: currentChatId, imageURL: url)
                    await reloadSnapshot(preserveSection: true)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
