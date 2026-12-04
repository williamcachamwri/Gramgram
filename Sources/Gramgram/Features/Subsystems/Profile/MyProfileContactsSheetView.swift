import AppKit
import CoreImage
import SwiftUI
import UniformTypeIdentifiers

/// Native macOS Tahoe `Contacts.app`-styled My Profile sheet combining Telegram Desktop's My Profile QR a
/// capabilities (`setName`, `setBio`, `setUsername`, `setProfilePhoto`, `postStory`.
public struct MyProfileContactsSheetView: View {
    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var systemDismiss
    @Environment(\.railPageClose) private var railClose

    private func dismiss() { if let railClose { railClose() } else { systemDismiss() } }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isEditing: Bool = false
    @State private var draftFirstName: String = ""
    @State private var draftLastName: String = ""
    @State private var draftUsername: String = ""
    @State private var draftBio: String = ""

    @State private var isHoveringAvatar: Bool = false
    @State private var isSavingProfile: Bool = false
    @State private var isUpdatingPhoto: Bool = false
    @State private var isPostingStory: Bool = false
    @State private var pendingStoryURL: URL?
    @State private var pendingStoryCaption: String = ""

    @State private var isQRCodeExpanded: Bool = false
    @State private var isPrivacySheetPresented: Bool = false
    @State private var isBusinessSheetPresented: Bool = false
    @State private var isBusinessAutomationPresented: Bool = false
    @State private var businessSummary: BusinessProfileDraft?
    @State private var inlineErrorMessage: String?

    public init(store: GramgramStore) {
        self.store = store
    }

    private var user: TelegramUserProfile? {
        store.currentUser
    }

    private var profileShareLink: String {
        if let uname = user?.username.trimmingCharacters(in: .whitespacesAndNewlines),
           uname.isEmpty == false {
            return "https://t.me/\(uname)"
        }
        let fallbackId = user?.id ?? 0
        return fallbackId != 0 ? "tg://user?id=\(fallbackId)" : "https://telegram.org"
    }

    public var body: some View {
        ZStack(alignment: .top) {
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .top) {
                    AvatarAtmosphericBackdropView(
                        avatarURL: store.currentUserAvatarURL,
                        fallbackPeerID: user?.id ?? 0,
                        fallbackColorSlot: user?.colorSlot,
                        height: 360,
                        intensity: 1.0
                    )
                    .allowsHitTesting(false)

                    VStack(spacing: GramgramSpacing.md) {
                        Spacer()
                            .frame(height: 44)

                        heroHeaderSection

                        if isQRCodeExpanded {
                            qrCodeShareCard
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        if let storyURL = pendingStoryURL {
                            storyComposerCard(for: storyURL)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if let inlineErrorMessage {
                            Text(inlineErrorMessage)
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.destructive)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, GramgramSpacing.lg)
                        }

                        profilePhotoAndStoryCard

                        contactDetailsAndBioCard

                        if store.canEditBusinessProfile {
                            businessProfileCard
                        }

                        quickActionsCard
                    }
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.xl)
                }
            }

            floatingTopPillBar
        }
        .frame(minWidth: 460, idealWidth: 490, minHeight: 580, idealHeight: 640)
        .task {
            await store.refreshMyFullProfile()
            syncDraftsFromCurrentUser()
            businessSummary = await store.loadMyBusinessProfile()
        }
        .sheet(isPresented: $isPrivacySheetPresented) {
            BlockAndPrivacyBoxSheet(store: store)
        }
        .sheet(isPresented: $isBusinessAutomationPresented) {
            BusinessAutomationSheet(store: store)
        }
        .sheet(isPresented: $isBusinessSheetPresented, onDismiss: {
            Task { businessSummary = await store.loadMyBusinessProfile() }
        }) {
            BusinessProfileEditorSheet(store: store)
        }
    }

    // MARK: - Top Floating Liquid Glass Pill Bar (`Contacts.app` )

    private var floatingTopPillBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.xs) {
                Button {
                    closeProfileSheet()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .focusEffectDisabled()
                .keyboardShortcut(.cancelAction)
                .help("Close Profile")
                .accessibilityLabel("Close Profile")

                Spacer()

                if isEditing {
                    Button("Cancel") {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            syncDraftsFromCurrentUser()
                            inlineErrorMessage = nil
                            isEditing = false
                        }
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .disabled(isSavingProfile)

                    Button {
                        commitProfileEdits()
                    } label: {
                        HStack(spacing: 6) {
                            if isSavingProfile {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text("Done")
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSavingProfile || draftFirstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    Button("Edit") {
                        syncDraftsFromCurrentUser()
                        inlineErrorMessage = nil
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            isEditing = true
                        }
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .help("Edit Profile")
                }

                Menu {
                    Button {
                        pickAndUpdateProfilePhoto()
                    } label: {
                        Label("Set Profile Photo…", systemImage: "camera")
                    }

                    Button {
                        pickStoryMediaFile()
                    } label: {
                        Label("Post Story…", systemImage: "plus.circle")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .menuIndicator(.hidden)
                .focusEffectDisabled()
                .help("Set Photo or Post Story")
                .accessibilityLabel("Set Photo or Post Story")

                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isQRCodeExpanded.toggle()
                    }
                } label: {
                    Image(systemName: "qrcode")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .tint(isQRCodeExpanded ? SubsystemTahoeStyle.messagesBlue : nil)
                .focusEffectDisabled()
                .help("Show Profile QR Code")
                .accessibilityLabel("Show Profile QR Code")
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.top, GramgramSpacing.md)
            .padding(.bottom, GramgramSpacing.xs)
        }
    }

    // MARK: - Centered `Contacts.app` Hero (`118×118pt` Avatar + `24pt` Bold Name + VIP Emoji Status)

    private var heroHeaderSection: some View {
        let displayTitle = user?.fullName ?? "My Profile"
        let peerID = user?.id ?? 0
        let palette = user.map { TelegramPeerColor(slot: $0.colorSlot) }
        let myAnimAvatarSlot = user?.animatedAvatarFileId.map { store.fileSlot(for: $0) }
        let myAnimAvatarURL = myAnimAvatarSlot?.localURL ?? store.fileURL(for: user?.animatedAvatarFileId)

        return VStack(spacing: GramgramSpacing.sm) {
            Button {
                pickAndUpdateProfilePhoto()
            } label: {
                ZStack {
                    ZStack {
                        PeerAvatarView(
                            peerID: peerID,
                            title: displayTitle,
                            avatarURL: store.currentUserAvatarURL,
                            size: 118,
                            isOnline: false,
                            overridePalette: palette,
                            isDecorative: false
                        )

                        if let myAnimAvatarURL {
                            LoopingVideoProfileAvatarView(videoURL: myAnimAvatarURL)
                                .frame(width: 118, height: 118)
                                .clipShape(Circle())
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(
                                Color.white.opacity(colorScheme == .dark ? 0.24 : 0.48),
                                lineWidth: 1.5
                            )
                    }
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.16), radius: 18, x: 0, y: 8)

                    if isHoveringAvatar || isUpdatingPhoto {
                        Circle()
                            .fill(Color.black.opacity(0.46))
                            .frame(width: 118, height: 118)
                            .overlay {
                                if isUpdatingPhoto {
                                    ProgressView()
                                        .controlSize(.regular)
                                        .tint(.white)
                                } else {
                                    VStack(spacing: 4) {
                                        Image(systemName: "camera.fill")
                                            .font(.system(size: 20, weight: .semibold))
                                        Text("Set Photo")
                                            .font(.system(size: 11.5, weight: .semibold))
                                    }
                                    .foregroundStyle(.white)
                                }
                            }
                            .transition(.opacity)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.15)) {
                    isHoveringAvatar = hovering
                }
            }
            .disabled(isUpdatingPhoto)
            .help("Set Profile Photo…")

            if isEditing {
                VStack(spacing: GramgramSpacing.xs) {
                    HStack(spacing: GramgramSpacing.xs) {
                        TextField("First name", text: $draftFirstName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 16, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, GramgramSpacing.sm)
                            .padding(.vertical, 7)
                            .subsystemGroupCard(cornerRadius: 10)

                        TextField("Last name", text: $draftLastName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 16, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, GramgramSpacing.sm)
                            .padding(.vertical, 7)
                            .subsystemGroupCard(cornerRadius: 10)
                    }
                    .frame(maxWidth: 340)
                }
                .padding(.top, 2)
            } else {
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Text(displayTitle)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)

                        if let customEmojiId = user?.emojiStatusCustomEmojiId, customEmojiId != 0 {
                            CustomEmojiInlineIconView(
                                store: store,
                                customEmojiId: customEmojiId,
                                size: 20,
                                allowsAnimation: true
                            )
                        } else if user?.isPremium == true {
                            TelegramPremiumStarBadge(size: 16)
                        }
                    }

                    Text(heroSubtitleText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    private var heroSubtitleText: String {
        guard let user else { return "online" }
        let presencePart = user.presence == .offline ? "online" : user.presence.subtitle
        let uname = user.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if uname.isEmpty == false {
            return "\(presencePart) · @\(uname)"
        }
        return presencePart
    }

    // MARK: - Inline QR Share Card & Story Composer Card

    private var qrCodeShareCard: some View {
        VStack(spacing: GramgramSpacing.sm) {
            if let qrImage = Self.makeCrispQRCodeImage(for: profileShareLink, pointSize: 148) {
                Image(nsImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 148, height: 148)
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: Color.black.opacity(0.14), radius: 10, y: 4)
            }

            Text(profileShareLink)
                .font(GramgramTypography.tabularMeta)
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .lineLimit(1)

            HStack(spacing: GramgramSpacing.sm) {
                Button {
                    copyToClipboard(profileShareLink, toastTitle: "Profile Link Copied")
                } label: {
                    Label("Copy Link", systemImage: "doc.on.doc")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)

                Button("Hide") {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isQRCodeExpanded = false
                    }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(GramgramSpacing.md)
        .frame(maxWidth: .infinity)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private func storyComposerCard(for fileURL: URL) -> some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                if let preview = NSImage(contentsOf: fileURL) {
                    Image(nsImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Image(systemName: "film.stack")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                        .frame(width: 48, height: 48)
                        .background(SubsystemTahoeStyle.messagesBlue.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("New Story")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Text(fileURL.lastPathComponent)
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    pendingStoryURL = nil
                    pendingStoryCaption = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
                .buttonStyle(.plain)
                .disabled(isPostingStory)
            }

            TextField("Add a story caption…", text: $pendingStoryCaption, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.plain)
                .font(GramgramTypography.bodyMessage)
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            HStack {
                Spacer()
                Button {
                    publishPendingStory(url: fileURL)
                } label: {
                    HStack(spacing: 6) {
                        if isPostingStory {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Publish Story")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .disabled(isPostingStory)
            }
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    // MARK: - Card 1 (`Profile Photo & Story` — matching `"Shared Name and Photo ›"` in `Contacts.app`)

    private var profilePhotoAndStoryCard: some View {
        Menu {
            Button {
                pickAndUpdateProfilePhoto()
            } label: {
                Label("Change Profile Photo…", systemImage: "camera")
            }

            Button {
                pickStoryMediaFile()
            } label: {
                Label("Post Photo or Video Story…", systemImage: "plus.circle")
            }
        } label: {
            HStack(spacing: GramgramSpacing.sm) {
                PeerAvatarView(
                    peerID: user?.id ?? 0,
                    title: user?.fullName ?? "Me",
                    avatarURL: store.currentUserAvatarURL,
                    size: 32,
                    overridePalette: user.map { TelegramPeerColor(slot: $0.colorSlot) }
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Profile Photo & Story")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Text("Click to change photo or post a story")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .subsystemGroupCard(cornerRadius: 14)
    }

    // MARK: - Card 2 (`mobile`, `username` & `Bio / Notes` — matching `Contacts.app` Details Card)

    private var contactDetailsAndBioCard: some View {
        let formattedPhone = Self.formatPhoneNumber(user?.phoneNumber ?? "")
        let currentUsername = user?.username.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let currentBio = user?.bio.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return VStack(alignment: .leading, spacing: 0) {
            // 1. Mobile row
            HStack(spacing: GramgramSpacing.sm) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("mobile")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                    Button {
                        if formattedPhone.isEmpty == false {
                            copyToClipboard(formattedPhone, toastTitle: "Phone Number Copied")
                        }
                    } label: {
                        Text(formattedPhone.isEmpty ? "Hidden" : formattedPhone)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                    }
                    .buttonStyle(.plain)
                    .help("Click to copy phone number")
                }

                Spacer()

                Button {
                    if formattedPhone.isEmpty == false {
                        copyToClipboard(formattedPhone, toastTitle: "Phone Number Copied")
                    }
                } label: {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Copy Phone Number")
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, 12)

            Divider()
                .padding(.leading, GramgramSpacing.md)
                .opacity(0.55)

            // 2. Username row
            HStack(spacing: GramgramSpacing.sm) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("username")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                    if isEditing {
                        HStack(spacing: 2) {
                            Text("@")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                            TextField("username", text: $draftUsername)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14, weight: .medium))
                        }
                    } else if currentUsername.isEmpty == false {
                        Button {
                            copyToClipboard("@\(currentUsername)", toastTitle: "Username Copied")
                        } label: {
                            Text("@\(currentUsername)")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                        }
                        .buttonStyle(.plain)
                        .help("Click to copy @\(currentUsername)")
                    } else {
                        Button {
                            syncDraftsFromCurrentUser()
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                isEditing = true
                            }
                        } label: {
                            Text("Set a @username…")
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(GramgramPalette.tertiaryLabel)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                if !isEditing {
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            isQRCodeExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: "qrcode")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isQRCodeExpanded ? SubsystemTahoeStyle.messagesBlue : GramgramPalette.secondaryLabel)
                            .frame(width: 28, height: 28)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Show QR Code")
                }
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, 12)

            Divider()
                .padding(.leading, GramgramSpacing.md)
                .opacity(0.55)

            // 3. Bio (`Notes` section in `Contacts.app`)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Bio")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                    Spacer()

                    if isEditing {
                        Text("\(max(0, 70 - draftBio.count))")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(draftBio.count > 70 ? GramgramPalette.destructive : GramgramPalette.tertiaryLabel)
                    }
                }

                if isEditing {
                    TextField("Add a few words about yourself…", text: $draftBio, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                } else if currentBio.isEmpty == false {
                    Text(currentBio)
                        .font(.system(size: 14))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button {
                        syncDraftsFromCurrentUser()
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            isEditing = true
                        }
                    } label: {
                        Text("Add a few words about yourself…")
                            .font(.system(size: 14))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .subsystemGroupCard(cornerRadius: 14)
    }

    // MARK: - Card 3 (`Quick Actions` — matching `Send Message / Share Contact` at bottom of `Contacts.app`)

    private var businessProfileCard: some View {
        let b = businessSummary
        let openDays = b?.days.filter(\.isOpen).count ?? 0
        return Button {
            isBusinessSheetPresented = true
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Business Profile", systemImage: "briefcase.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                    Text("Edit")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                }
                if let b, b.hasAnyContent {
                    if !b.address.isEmpty {
                        Label(b.address, systemImage: "mappin.and.ellipse")
                            .font(.system(size: 12.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    if !b.hoursEnabled {
                        Label("Opening hours: not set", systemImage: "clock")
                            .font(.system(size: 12.5))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    } else {
                        Label("Open \(openDays) days a week", systemImage: "clock")
                            .font(.system(size: 12.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    if !b.startPageTitle.isEmpty {
                        Label(b.startPageTitle, systemImage: "text.bubble")
                            .font(.system(size: 12.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                } else {
                    Text("Add location, opening hours and a start page.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(GramgramSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            quickActionButtonRow(title: "Open Saved Messages") {
                Task {
                    await store.openSavedMessages()
                    dismiss()
                }
            }

            Divider()
                .padding(.leading, GramgramSpacing.md)
                .opacity(0.55)

            quickActionButtonRow(title: "Copy Profile Link") {
                copyToClipboard(profileShareLink, toastTitle: "Profile Link Copied")
            }

            Divider()
                .padding(.leading, GramgramSpacing.md)
                .opacity(0.55)

            if store.canEditBusinessProfile {
                quickActionButtonRow(title: "Business Profile…", showsDisclosure: true) {
                    isBusinessSheetPresented = true
                }

                Divider()
                    .padding(.leading, GramgramSpacing.md)
                    .opacity(0.55)

                quickActionButtonRow(title: "Quick Replies, Greeting & Chatbot…", showsDisclosure: true) {
                    isBusinessAutomationPresented = true
                }

                Divider()
                    .padding(.leading, GramgramSpacing.md)
                    .opacity(0.55)
            }

            quickActionButtonRow(title: "Privacy & Active Sessions…", showsDisclosure: true) {
                isPrivacySheetPresented = true
            }
        }
        .subsystemGroupCard(cornerRadius: 14)
    }

    private func quickActionButtonRow(
        title: String,
        showsDisclosure: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                if showsDisclosure {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions & Helpers

    private func closeProfileSheet() {
        store.isMyProfilePresented = false
        dismiss()
    }

    private func syncDraftsFromCurrentUser() {
        guard let user else { return }
        draftFirstName = user.firstName
        draftLastName = user.lastName
        draftUsername = user.username
        draftBio = user.bio
    }

    private func commitProfileEdits() {
        let cleanFirst = draftFirstName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanFirst.isEmpty == false, !isSavingProfile else { return }
        let cleanLast = draftLastName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBio = String(draftBio.trimmingCharacters(in: .whitespacesAndNewlines).prefix(70))
        let cleanUsername = draftUsername
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))

        inlineErrorMessage = nil
        isSavingProfile = true
        Task {
            do {
                try await store.updateMyProfile(
                    firstName: cleanFirst,
                    lastName: cleanLast,
                    bio: cleanBio,
                    username: cleanUsername
                )
                isSavingProfile = false
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    isEditing = false
                }
            } catch {
                inlineErrorMessage = error.localizedDescription
                isSavingProfile = false
            }
        }
    }

    private func pickAndUpdateProfilePhoto() {
        guard !isUpdatingPhoto else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose Profile Photo"
        panel.prompt = "Set Photo"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]

        guard panel.runModal() == .OK, let pickedURL = panel.url else { return }
        inlineErrorMessage = nil
        isUpdatingPhoto = true
        Task {
            do {
                try await store.updateMyProfilePhoto(pickedURL)
                isUpdatingPhoto = false
            } catch {
                inlineErrorMessage = error.localizedDescription
                isUpdatingPhoto = false
            }
        }
    }

    private func pickStoryMediaFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose Photo or Video for Story"
        panel.prompt = "Continue"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .movie]

        guard panel.runModal() == .OK, let pickedURL = panel.url else { return }
        inlineErrorMessage = nil
        do {
            let staged = try GramgramStore.stageUploadFile(pickedURL)
            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                pendingStoryURL = staged
                pendingStoryCaption = ""
            }
        } catch {
            inlineErrorMessage = error.localizedDescription
        }
    }

    private func publishPendingStory(url: URL) {
        guard !isPostingStory else { return }
        inlineErrorMessage = nil
        isPostingStory = true
        let caption = pendingStoryCaption.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            do {
                try await store.postMyPhotoStory(url, caption: caption)
                isPostingStory = false
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    pendingStoryURL = nil
                    pendingStoryCaption = ""
                }
            } catch {
                inlineErrorMessage = error.localizedDescription
                isPostingStory = false
            }
        }
    }

    private func copyToClipboard(_ value: String, toastTitle: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        store.presentToast(toastTitle, subtitle: value, kind: .success)
    }

    private static func formatPhoneNumber(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return "" }
        if trimmed.hasPrefix("+") {
            return trimmed
        }
        return "+\(trimmed)"
    }

    private static func makeCrispQRCodeImage(for string: String, pointSize: CGFloat) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(string.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }

        let targetPixels = max(256, pointSize * 2.0)
        let scaleX = floor(targetPixels / max(output.extent.width, 1))
        let scaleY = floor(targetPixels / max(output.extent.height, 1))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: max(scaleX, 1), y: max(scaleY, 1)))

        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: pointSize, height: pointSize))
    }
}
