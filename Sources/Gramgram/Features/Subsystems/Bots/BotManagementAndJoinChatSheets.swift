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


}
