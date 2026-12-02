import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. 1:1 `Contacts.app`-Styled Manage Owned Bot Sheet (Image 3 Content × Image 4 Design)

public struct ManageOwnedBotSheetView: View {
    @Bindable public var store: GramgramStore
    public let botUserId: Int64

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var draftName: String = ""
    @State private var botUsername: String = ""
    @State private var draftShortDescription: String = ""
    @State private var draftDescription: String = ""
    @State private var affiliateActive: Bool = false
    @State private var commands: [BotCommandSummary] = []
    @State private var editCommandsLink: String?
    @State private var editSettingsLink: String?

    @State private var isLoading: Bool = true
    @State private var isSaving: Bool = false
    @State private var isUpdatingPhoto: Bool = false
    @State private var isHoveringAvatar: Bool = false
    @State private var isCommandsExpanded: Bool = false
    @State private var isQRCodeVisible: Bool = false
    @State private var didSaveSuccess: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, botUserId: Int64) {
        self.store = store
        self.botUserId = botUserId
    }

    private var botDialog: DialogSummary? {
        store.dialogsById.values.first { $0.peerId == botUserId && $0.kind == .bot }
    }

    private var botAvatarURL: URL? {
        if let d = botDialog {
            return d.avatarLocalURL ?? store.fileURL(for: d.avatarFileId)
        }
        return store.fileURL(for: store.usersById[botUserId]?.avatarFileId)
    }

    private var publicBotLink: String {
        let clean = botUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        return clean.isEmpty ? "https://telegram.org" : "https://t.me/\(clean)"
    }

    public var body: some View {
        ZStack(alignment: .top) {
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .top) {
                    AvatarAtmosphericBackdropView(
                        avatarURL: botAvatarURL,
                        fallbackPeerID: botUserId,
                        fallbackColorSlot: botDialog?.colorSlot ?? .from(peerId: botUserId),
                        height: 350,
                        intensity: 1.0
                    )
                    .allowsHitTesting(false)

                    VStack(spacing: GramgramSpacing.md) {
                        Spacer()
                            .frame(height: 44)

                        heroBotHeader

                        if isQRCodeVisible && !botUsername.isEmpty {
                            PeerLinkQRCodePopoverView(
                                title: draftName.isEmpty ? "Bot" : draftName,
                                linkURL: publicBotLink
                            )
                            .messagesInspectorGroupCard(cornerRadius: 16)
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.destructive)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, GramgramSpacing.lg)
                        }

                        editableIdentityAndBioCard

                        botManagementActionsCard

                        botFatherCaptionRow

                        communityAddCard
                    }
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.xl)
                }
            }

            floatingTopPillBar
        }
        .frame(minWidth: 460, idealWidth: 492, minHeight: 590, idealHeight: 650)
        .task(id: botUserId) {
            let snap = await store.loadOwnedBotEditableSnapshot(botUserId: botUserId)
            draftName = snap.name
            botUsername = snap.username
            draftShortDescription = snap.shortDescription
            draftDescription = snap.description
            affiliateActive = snap.affiliateActive
            commands = snap.commands
            editCommandsLink = snap.editCommandsLink
            editSettingsLink = snap.editSettingsLink
            isLoading = false
        }
    }

    private var floatingTopPillBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.xs) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .focusEffectDisabled()
                .keyboardShortcut(.cancelAction)
                .help("Close")

                Spacer()

                Button {
                    saveChanges()
                } label: {
                    HStack(spacing: 5) {
                        if isSaving {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else if didSaveSuccess {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11.5, weight: .bold))
                        }
                        Text(didSaveSuccess ? "Saved" : "Save")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(didSaveSuccess ? Color.green : GramgramPalette.iMessageBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving || isLoading || draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
        }
    }

    private var heroBotHeader: some View {
        VStack(spacing: 10) {
            Button {
                pickNewBotPhoto()
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    PeerAvatarView(
                        peerID: botUserId,
                        title: draftName.isEmpty ? "Bot" : draftName,
                        avatarURL: botAvatarURL,
                        size: 86,
                        overridePalette: TelegramPeerColor(slot: botDialog?.colorSlot ?? .from(peerId: botUserId)),
                        isDecorative: true
                    )
                    .overlay {
                        Circle()
                            .strokeBorder(
                                Color.white.opacity(colorScheme == .dark ? 0.24 : 0.65),
                                lineWidth: 1.5
                            )
                    }
                    .overlay {
                        if isHoveringAvatar || isUpdatingPhoto {
                            ZStack {
                                Circle().fill(Color.black.opacity(0.42))
                                if isUpdatingPhoto {
                                    ProgressView().controlSize(.small).tint(.white)
                                } else {
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                    }
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.14), radius: 10, y: 4)

                    ZStack {
                        Circle()
                            .fill(GramgramPalette.iMessageBlue)
                            .frame(width: 26, height: 26)
                        Image(systemName: "camera.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                }
            }
            .buttonStyle(TactilePressButtonStyle())
            .onHover { hovering in
                isHoveringAvatar = hovering
            }
            .help("Set Bot Profile Photo")

            VStack(spacing: 3) {
                Text(draftName.isEmpty ? "Edit Bot" : draftName)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Text(botUsername.isEmpty ? "bot" : "bot · @\(botUsername)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
        }
    }

    private var editableIdentityAndBioCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("bot name")
                    .font(.system(size: 11))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Bot Name", text: $draftName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.primaryLabel)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.35).padding(.leading, 14)

            VStack(alignment: .leading, spacing: 3) {
                Text("about")
                    .font(.system(size: 11))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Short bio shown on bot profile…", text: $draftShortDescription)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GramgramPalette.primaryLabel)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.35).padding(.leading, 14)

            VStack(alignment: .leading, spacing: 3) {
                Text("description (what can this bot do?)")
                    .font(.system(size: 11))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Introductory message shown before starting the bot…", text: $draftDescription, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .lineLimit(2...5)
                    .foregroundStyle(GramgramPalette.primaryLabel)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    private var botManagementActionsCard: some View {
        let shortLink = botUsername.isEmpty ? "telegram.org" : "t.me/\(botUsername)"

        return VStack(alignment: .leading, spacing: 0) {
            if !botUsername.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        store.copyToPasteboard(publicBotLink)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "link")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .frame(width: 20)
                            Text("Public Link")
                                .font(.system(size: 13.5))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Spacer()
                            Text(shortLink)
                                .font(.system(size: 13))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            isQRCodeVisible.toggle()
                        }
                    } label: {
                        Image(systemName: "qrcode")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(GramgramPalette.iMessageBlue.opacity(0.12)))
                    }
                    .buttonStyle(TactilePressButtonStyle())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().opacity(0.35).padding(.leading, 44)
            }

            Button {
                Task {
                    await store.openBotFatherInApp(initialCommand: "/mybots")
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 20)
                    Text("Affiliate Program")
                        .font(.system(size: 13.5))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                    Text(affiliateActive ? "On" : "Off")
                        .font(.system(size: 13))
                        .foregroundStyle(affiliateActive ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().opacity(0.35).padding(.leading, 44)

            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    isCommandsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 20)
                    Text("Edit Commands")
                        .font(.system(size: 13.5))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                    if !commands.isEmpty {
                        Text("\(commands.count)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    Image(systemName: isCommandsExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isCommandsExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if commands.isEmpty {
                        Text("No slash commands configured yet.")
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    } else {
                        ForEach(commands.prefix(12)) { cmd in
                            HStack(alignment: .top, spacing: 8) {
                                Text("/\(cmd.command)")
                                    .font(GramgramTypography.inlineCode)
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                Text(cmd.summary)
                                    .font(.system(size: 12))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                        }
                    }

                    Button {
                        if let link = editCommandsLink, let url = URL(string: link) {
                            dismiss()
                            Task { await store.openTelegramOrExternalURL(url) }
                        } else {
                            dismiss()
                            Task { await store.openBotFatherInApp(initialCommand: "/setcommands") }
                        }
                    } label: {
                        Text("Update Commands in @BotFather")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                .padding(.leading, 44)
                .padding(.trailing, 14)
                .padding(.bottom, 10)
            }

            Divider().opacity(0.35).padding(.leading, 44)

            Button {
                if let link = editSettingsLink, let url = URL(string: link) {
                    dismiss()
                    Task { await store.openTelegramOrExternalURL(url) }
                } else {
                    dismiss()
                    Task { await store.openBotFatherInApp(initialCommand: "/mybots") }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 20)
                    Text("Change Bot Settings")
                        .font(.system(size: 13.5))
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
        }
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    private var botFatherCaptionRow: some View {
        HStack(spacing: 4) {
            Text("Use")
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
            Button("@BotFather") {
                dismiss()
                Task { await store.openBotFatherInApp(initialCommand: nil) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(GramgramPalette.iMessageBlue)
            Text("to manage the bot.")
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
            Spacer()
        }
        .padding(.horizontal, 6)
    }

    private var communityAddCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                let uid = botUserId
                store.manageBotTargetUserId = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    store.addBotToGroupTargetUserId = uid
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "person.2.badge.plus")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .frame(width: 20)
                    Text("Add Bot to a Group or Community")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .messagesInspectorGroupCard(cornerRadius: 14)

            Text("Make your bot a part of a group or community with shared member access.")
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .padding(.horizontal, 6)
        }
    }

    private func pickNewBotPhoto() {
        let panel = NSOpenPanel()
        panel.title = "Choose Bot Profile Photo"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isUpdatingPhoto = true
        errorMessage = nil
        Task {
            do {
                try await store.updateOwnedBotProfilePhoto(botUserId: botUserId, imageURL: url)
                isUpdatingPhoto = false
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isUpdatingPhoto = false
            }
        }
    }

    private func saveChanges() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await store.saveOwnedBotEdits(
                    botUserId: botUserId,
                    name: draftName,
                    shortDescription: draftShortDescription,
                    description: draftDescription
                )
                isSaving = false
                withAnimation(GramgramMotion.resolved(.spring(response: 0.34, dampingFraction: 0.78), reduceMotion: reduceMotion)) {
                    didSaveSuccess = true
                }
                try? await Task.sleep(for: .milliseconds(480))
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isSaving = false
            }
        }
    }
}

// MARK: - 2. Add Bot to Group / Invite to Bot Liquid Glass Sheet (Images 2, 4, 5)

public struct AddBotToGroupSheetView: View {
    @Bindable public var store: GramgramStore
    public let botUserId: Int64

    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery: String = ""
    @State private var isAdding: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, botUserId: Int64) {
        self.store = store
        self.botUserId = botUserId
    }

    private var eligibleGroups: [DialogSummary] {
        let all = store.dialogsById.values.filter { d in
            (d.kind == .basicGroup || d.kind == .supergroup || d.kind == .channel) && d.isMember
        }
        .sorted { $0.lastActivityAt > $1.lastActivityAt }

        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.handle.localizedCaseInsensitiveContains(q) }
    }

    public var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)

                Spacer()

                Text("Add Bot to Group")
                    .font(.system(size: 15, weight: .semibold))

                Spacer()

                Color.clear.frame(width: 28, height: 28)
            }

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Search groups & channels…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .functionalGlass(in: Capsule())

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.destructive)
                    .multilineTextAlignment(.center)
            }

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(eligibleGroups) { group in
                        Button {
                            selectGroup(group)
                        } label: {
                            HStack(spacing: 10) {
                                PeerAvatarView(
                                    dialog: group,
                                    avatarURL: group.avatarLocalURL,
                                    size: 36,
                                    isDecorative: true
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.title)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    Text(group.kind == .channel ? "Channel" : (group.kind == .supergroup ? "Supergroup" : "Group"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 17))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isAdding)

                        Divider().opacity(0.3).padding(.leading, 60)
                    }
                }
                .messagesInspectorGroupCard(cornerRadius: 14)
            }
        }
        .padding(18)
        .frame(width: 420, height: 480)
    }

    private func selectGroup(_ group: DialogSummary) {
        guard !isAdding else { return }
        isAdding = true
        errorMessage = nil
        Task {
            do {
                try await store.addBotToGroupOrChannel(botUserId: botUserId, targetChatId: group.id)
                isAdding = false
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isAdding = false
            }
        }
    }
}

// MARK: - 3. Liquid Glass Report Peer / Bot Sheet (Images 2, 4, 5)

public struct ReportPeerSheetView: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64

    @Environment(\.dismiss) private var dismiss
    @State private var selectedReasonIndex: Int = 0
    @State private var additionalComment: String = ""
    @State private var isSubmitting: Bool = false
    @State private var didSubmit: Bool = false
    @State private var errorMessage: String?

    private struct ReasonItem: Identifiable {
        let id: Int
        let title: String
        let icon: String
        let keywords: [String]
    }

    private let reasons: [ReasonItem] = [
        ReasonItem(id: 0, title: "Spam or Unwanted Messages", icon: "exclamationmark.bubble", keywords: ["spam", "scam"]),
        ReasonItem(id: 1, title: "Fake Account or Impersonation", icon: "person.crop.circle.badge.exclamationmark", keywords: ["fake", "impersonat"]),
        ReasonItem(id: 2, title: "Violence or Threats", icon: "flame", keywords: ["violence", "threat"]),
        ReasonItem(id: 3, title: "Copyright Infringement", icon: "c.circle", keywords: ["copyright"]),
        ReasonItem(id: 4, title: "Illegal Content or Other", icon: "flag", keywords: ["other", "illegal"])
    ]

    public init(store: GramgramStore, chatId: Int64) {
        self.store = store
        self.chatId = chatId
    }

    public var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)

                Spacer()

                Text("Report")
                    .font(.system(size: 15, weight: .semibold))

                Spacer()

                Button {
                    submitReport()
                } label: {
                    Text(didSubmit ? "Sent" : (isSubmitting ? "Sending…" : "Submit"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(didSubmit ? Color.green : GramgramPalette.destructive)
                .disabled(isSubmitting || didSubmit)
            }

            VStack(spacing: 0) {
                ForEach(reasons) { item in
                    Button {
                        selectedReasonIndex = item.id
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.icon)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(selectedReasonIndex == item.id ? GramgramPalette.destructive : GramgramPalette.secondaryLabel)
                                .frame(width: 20)

                            Text(item.title)
                                .font(.system(size: 13.5))
                                .foregroundStyle(GramgramPalette.primaryLabel)

                            Spacer()

                            if selectedReasonIndex == item.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(GramgramPalette.destructive)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if item.id != reasons.last?.id {
                        Divider().opacity(0.35).padding(.leading, 44)
                    }
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 14)

            VStack(alignment: .leading, spacing: 4) {
                Text("additional details (optional)")
                    .font(.system(size: 11))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Describe what happened…", text: $additionalComment, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(2...4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .messagesInspectorGroupCard(cornerRadius: 14)

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.destructive)
            }
        }
        .padding(18)
        .frame(width: 410)
    }

    private func submitReport() {
        guard !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        let picked = reasons[min(max(0, selectedReasonIndex), reasons.count - 1)]
        Task {
            do {
                try await store.submitChatReport(
                    chatId: chatId,
                    reasonKeywords: picked.keywords,
                    comment: additionalComment.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                isSubmitting = false
                didSubmit = true
                try? await Task.sleep(for: .milliseconds(450))
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isSubmitting = false
            }
        }
    }
}

// MARK: - 4. `tdesktop` Group / Supergroup / Channel Preview & Join Sheet (1:1 Image 4 Profile Liquid Glass)

public struct JoinGroupOrChannelPreviewSheetView: View {
    @Bindable public var store: GramgramStore
    public let preview: PendingJoinChatPreviewInfo

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isJoining: Bool = false
    @State private var joinCompletedMessage: String?
    @State private var errorMessage: String?

    public init(store: GramgramStore, preview: PendingJoinChatPreviewInfo) {
        self.store = store
        self.preview = preview
    }

    private var avatarURL: URL? {
        guard let fid = preview.avatarFileId else { return nil }
        let slot = store.fileSlot(for: fid)
        return slot.localURL ?? store.fileURL(for: fid)
    }

    private var formattedCountLine: String {
        let noun = preview.kindBadge == .channel
            ? (preview.memberCount == 1 ? "subscriber" : "subscribers")
            : (preview.memberCount == 1 ? "member" : "members")
        if preview.memberCount > 0 {
            return "\(preview.memberCount.formatted()) \(noun)"
        }
        return preview.kindBadge.rawValue
    }

    private var primaryCTA: String {
        if let joinCompletedMessage {
            return joinCompletedMessage
        }
        if preview.createsJoinRequest {
            return preview.kindBadge == .channel ? "Request to Join Channel" : "Request to Join Group"
        }
        return "Join \(preview.kindBadge.rawValue)"
    }

    private var joinRequestApprovalNote: String {
        if preview.kindBadge == .channel {
            return "This channel accepts new subscribers only after they are approved by its admins."
        }
        return "This group accepts new members only after they are approved by its admins."
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .top) {
                    AvatarAtmosphericBackdropView(
                        avatarURL: avatarURL,
                        fallbackPeerID: preview.publicChatId ?? Int64(abs(preview.title.hashValue)),
                        fallbackColorSlot: preview.colorSlot,
                        height: 330,
                        intensity: 1.0
                    )
                    .allowsHitTesting(false)

                    VStack(spacing: GramgramSpacing.md) {
                        Spacer()
                            .frame(height: 38)

                        // Centered `88pt` Group / Channel Avatar + Title + Member Count
                        VStack(spacing: 10) {
                            PeerAvatarView(
                                peerID: preview.publicChatId ?? Int64(abs(preview.title.hashValue)),
                                title: preview.title,
                                avatarURL: avatarURL,
                                size: 88,
                                overridePalette: TelegramPeerColor(slot: preview.colorSlot),
                                isDecorative: true
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        Color.white.opacity(colorScheme == .dark ? 0.24 : 0.65),
                                        lineWidth: 1.5
                                    )
                            }
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.14), radius: 10, y: 4)

                            VStack(spacing: 4) {
                                HStack(spacing: 5) {
                                    Text(preview.title)
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)

                                    if preview.isVerified {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(GramgramPalette.iMessageBlue)
                                    }
                                }

                                Text(formattedCountLine)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }

                            if !preview.previewMemberIds.isEmpty {
                                HStack(spacing: -8) {
                                    ForEach(preview.previewMemberIds, id: \.self) { uid in
                                        let u = store.usersById[uid]
                                        PeerAvatarView(
                                            peerID: uid,
                                            title: u?.fullName ?? "Member",
                                            avatarURL: store.fileURL(for: u?.avatarFileId),
                                            size: 28,
                                            overridePalette: u.map { TelegramPeerColor(slot: $0.colorSlot) },
                                            isDecorative: true
                                        )
                                        .overlay {
                                            Circle().strokeBorder(Color(white: colorScheme == .dark ? 0.14 : 0.96), lineWidth: 1.5)
                                        }
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }

                        if !preview.descriptionText.isEmpty || preview.publicUsername != nil {
                            VStack(alignment: .leading, spacing: 0) {
                                if let uname = preview.publicUsername {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("link")
                                            .font(.system(size: 11))
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                        Text(uname)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(GramgramPalette.iMessageBlue)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                }

                                if !preview.descriptionText.isEmpty {
                                    if preview.publicUsername != nil {
                                        Divider().opacity(0.35).padding(.leading, 14)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("about")
                                            .font(.system(size: 11))
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                        Text(preview.descriptionText)
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(GramgramPalette.primaryLabel)
                                            .textSelection(.enabled)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .messagesInspectorGroupCard(cornerRadius: 14)
                        }

                        if preview.createsJoinRequest {
                            Text("An administrator will review your request before you can view messages.")
                                .font(.system(size: 12))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 12))
                                .foregroundStyle(GramgramPalette.destructive)
                                .multilineTextAlignment(.center)
                        }

                        Button {
                            performJoin()
                        } label: {
                            HStack(spacing: 7) {
                                if isJoining {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else if joinCompletedMessage != nil {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 15, weight: .semibold))
                                } else {
                                    Image(systemName: preview.kindBadge == .channel ? "megaphone.fill" : "person.2.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                }
                                Text(primaryCTA)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.capsule)
                        .tint(joinCompletedMessage != nil ? Color.green : GramgramPalette.iMessageBlue)
                        .disabled(isJoining || joinCompletedMessage != nil)
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.xl)
                }
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .padding(14)
            .keyboardShortcut(.cancelAction)
        }
        .frame(width: 440)
        .frame(minHeight: 380, maxHeight: 560)
    }

    private func performJoin() {
        guard !isJoining else { return }
        isJoining = true
        errorMessage = nil
        Task {
            do {
                let joinedImmediately = try await store.confirmJoinFromPreview(preview)
                isJoining = false
                withAnimation(GramgramMotion.resolved(.spring(response: 0.34, dampingFraction: 0.78), reduceMotion: reduceMotion)) {
                    joinCompletedMessage = joinedImmediately ? "Joined" : "Join Request Sent"
                }
                try? await Task.sleep(for: .milliseconds(450))
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isJoining = false
            }
        }
    }
}

// MARK: - 5. Invite Friend / Chat to Bot Picker Sheet (`Invite to Bot` in Images 2 & 5)

public struct ShareBotLinkPickerSheetView: View {
    @Bindable public var store: GramgramStore
    public let botTitle: String
    public let botLinkURL: String

    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery: String = ""
    @State private var sentToChatId: Int64?

    public init(store: GramgramStore, botTitle: String, botLinkURL: String) {
        self.store = store
        self.botTitle = botTitle
        self.botLinkURL = botLinkURL
    }

    private var candidateChats: [DialogSummary] {
        let base = store.filteredDialogs.filter { $0.canSendMessages }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.handle.localizedCaseInsensitiveContains(q) }
    }

    public var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)

                Spacer()

                Text("Invite to \(botTitle)")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)

                Spacer()

                Button("Copy Link") {
                    store.copyToPasteboard(botLinkURL)
                    dismiss()
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .font(.system(size: 12.5, weight: .semibold))
            }

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Search chats…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .functionalGlass(in: Capsule())

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(candidateChats.prefix(60)) { chat in
                        Button {
                            sentToChatId = chat.id
                            Task {
                                await store.sendText(botLinkURL, chatId: chat.id)
                                try? await Task.sleep(for: .milliseconds(320))
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 10) {
                                PeerAvatarView(
                                    dialog: chat,
                                    avatarURL: chat.avatarLocalURL,
                                    size: 34,
                                    isDecorative: true
                                )
                                Text(chat.title)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: sentToChatId == chat.id ? "checkmark.circle.fill" : "paperplane.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(sentToChatId == chat.id ? Color.green : GramgramPalette.iMessageBlue)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Divider().opacity(0.3).padding(.leading, 58)
                    }
                }
                .messagesInspectorGroupCard(cornerRadius: 14)
            }
        }
        .padding(18)
        .frame(width: 410, height: 460)
    }
}
