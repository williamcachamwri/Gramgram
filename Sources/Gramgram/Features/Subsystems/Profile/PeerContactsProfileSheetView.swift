import AppKit
import CoreImage
import SwiftUI

/// Native macOS Tahoe `Contacts.app`-styled Peer Profile Modal (`` visual match to combined with **100% +
/// `MyProfileContactsSheetView`) full `ChatInspectorColumnView` `InspectorRichSectionsView` parity** and a prominent primar.
public struct PeerContactsProfileSheetView: View {
    @Bindable public var store: GramgramStore
    public let userId: Int64

    private enum PeerContentTab: String, CaseIterable, Identifiable {
        case inGroup = "In Group"
        case media = "Media"
        case gifs = "GIFs"
        case files = "Files"
        case links = "Links"
        case voice = "Voice"

        var id: String { rawValue }

        var sharedFilter: SharedMediaFilter? {
            switch self {
            case .inGroup: nil
            case .media: .media
            case .gifs: .gifs
            case .files: .files
            case .links: .links
            case .voice: .voice
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var dmDialog: DialogSummary?
    @State private var fullInfo: PeerFullInfo?
    @State private var richExtras: ActiveRichPeerExtras?
    @State private var birthdayLabel: String?
    @State private var isQRCodeExpanded: Bool = false
    @State private var isBlockedLocal: Bool = false

    @State private var selectedTab: PeerContentTab = .media
    @State private var tabMessages: [ChatMessage] = []
    @State private var groupMessagesByMember: [ChatMessage] = []
    @State private var isLoadingTab: Bool = false

    public init(store: GramgramStore, userId: Int64) {
        self.store = store
        self.userId = userId
    }

    private var user: TelegramUserProfile? {
        store.usersById[userId]
    }

    private var activeGroupDialog: DialogSummary? {
        guard let d = store.selectedDialog, d.kind == .basicGroup || d.kind == .supergroup else { return nil }
        return d
    }

    private var availableTabs: [PeerContentTab] {
        if activeGroupDialog != nil {
            return [.inGroup, .media, .gifs, .files, .links, .voice]
        }
        return [.media, .gifs, .files, .links, .voice]
    }

    private var resolvedAvatarURL: URL? {
        if let d = dmDialog {
            let slot = d.avatarFileId.map { store.fileSlot(for: $0) }
            if let url = d.avatarLocalURL ?? slot?.localURL ?? store.fileURL(for: d.avatarFileId) {
                return url
            }
        }
        if let fid = user?.avatarFileId {
            return store.fileSlot(for: fid).localURL ?? store.fileURL(for: fid)
        }
        return nil
    }

    private var resolvedAnimatedAvatarURL: URL? {
        let animId = user?.animatedAvatarFileId ?? dmDialog?.animatedAvatarFileId
        guard let animId, animId != 0 else { return nil }
        return store.fileSlot(for: animId).localURL ?? store.fileURL(for: animId)
    }

    private var displayTitle: String {
        user?.fullName ?? dmDialog?.title ?? "Telegram User"
    }

    private var subtitleLine: String {
        let parts: [String] = {
            var list: [String] = []
            if let count = fullInfo?.botActiveUserCount, count > 0 {
                list.append("\(count.formatted()) monthly users")
            } else if let pres = user?.presence.subtitle, !pres.isEmpty {
                list.append(pres)
            } else if let dPres = dmDialog?.presence.subtitle, !dPres.isEmpty {
                list.append(dPres)
            }
            let uname = (user?.username ?? fullInfo?.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !uname.isEmpty {
                list.append("@\(uname)")
            }
            return list
        }()
        return parts.joined(separator: " · ")
    }

    private var profileShareLink: String {
        let uname = (user?.username ?? fullInfo?.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !uname.isEmpty {
            return "https://t.me/\(uname)"
        }
        return "tg://user?id=\(userId)"
    }

    public var body: some View {
        ZStack(alignment: .top) {
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .top) {
                    AvatarAtmosphericBackdropView(
                        avatarURL: resolvedAvatarURL,
                        fallbackPeerID: userId,
                        fallbackColorSlot: user?.colorSlot ?? dmDialog?.colorSlot,
                        height: 360,
                        intensity: 1.0
                    )
                    .allowsHitTesting(false)

                    VStack(spacing: GramgramSpacing.md) {
                        Spacer()
                            .frame(height: 44)

                        heroHeaderAndSendButtonSection

                        if isQRCodeExpanded {
                            qrCodeCard
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        identityAndBioCard

                        if let dialog = dmDialog, let extras = richExtras {
                            InspectorRichSectionsView(store: store, dialog: dialog, extras: extras)
                        }

                        actionsAndPrivacyCard

                        sharedContentTabsCard
                    }
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.xl)
                }
            }

            floatingTopPillBar
        }
        .frame(minWidth: 460, idealWidth: 490, minHeight: 590, idealHeight: 670)
        .onAppear {
            if activeGroupDialog != nil {
                selectedTab = .inGroup
            }
        }
        .task(id: userId) {
            let bundle = await store.fetchStandalonePeerProfileBundle(userId: userId)
            guard !Task.isCancelled else { return }
            dmDialog = bundle.dialog
            fullInfo = bundle.fullInfo
            richExtras = bundle.extras
            birthdayLabel = bundle.birthdayLabel
            isBlockedLocal = bundle.fullInfo?.isBlocked ?? false

            if let group = activeGroupDialog {
                let msgs = await store.fetchMemberMessagesInChat(groupChatId: group.id, userId: userId)
                guard !Task.isCancelled else { return }
                groupMessagesByMember = msgs
                if msgs.isEmpty && selectedTab == .inGroup {
                    selectedTab = .media
                }
            }
            await reloadSelectedTabMessages()
        }
        .onChange(of: selectedTab) { _, _ in
            Task { await reloadSelectedTabMessages() }
        }
    }

    private func closeSheet() {
        store.inspectedPeerUserId = nil
        dismiss()
    }

    private func openDirectChatAndClose() {
        let targetUid = userId
        closeSheet()
        Task {
            if let cid = await store.openPrivateChat(userId: targetUid) {
                store.selectedChatId = cid
            }
        }
    }

    private func reloadSelectedTabMessages() async {
        if selectedTab == .inGroup {
            if groupMessagesByMember.isEmpty, let group = activeGroupDialog {
                isLoadingTab = true
                groupMessagesByMember = await store.fetchMemberMessagesInChat(groupChatId: group.id, userId: userId)
                isLoadingTab = false
            }
            return
        }
        guard let filter = selectedTab.sharedFilter else { return }
        isLoadingTab = true
        let targetChatId: Int64? = if let d = dmDialog {
            d.id
        } else {
            await store.ensureSilentPrivateChatId(for: userId)
        }
        if let targetChatId {
            tabMessages = await store.fetchStandaloneSharedMedia(chatId: targetChatId, filter: filter)
        } else {
            tabMessages = []
        }
        isLoadingTab = false
    }

    // MARK: - Top Floating Liquid Glass Pill Bar (`Contacts.app` )

    private var floatingTopPillBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.xs) {
                Button {
                    closeSheet()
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

                Spacer()

                if user?.isBot != true {
                    Button {
                        let uid = userId
                        closeSheet()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            store.sendGiftTargetUserId = uid
                        }
                    } label: {
                        Image(systemName: "gift.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .focusEffectDisabled()
                    .help("Send a Gift")
                }

                Button {
                    store.copyToPasteboard(profileShareLink)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .focusEffectDisabled()
                .help("Copy Profile Link")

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
                .tint(isQRCodeExpanded ? GramgramPalette.iMessageBlue : nil)
                .focusEffectDisabled()
                .help("Show Profile QR Code")
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.top, GramgramSpacing.md)
            .padding(.bottom, GramgramSpacing.xs)
        }
    }

    // MARK: - Hero Avatar + Name + Prominent `Send Message` + Quick Action Circles

    private var heroHeaderAndSendButtonSection: some View {
        let palette = (user?.colorSlot ?? dmDialog?.colorSlot).map { TelegramPeerColor(slot: $0) }
        let canVoiceCall = (fullInfo?.canCall == true) || (user?.isBot != true)
        let canVideoCall = (fullInfo?.canVideoCall != false) && (user?.isBot != true)
        let hasMiniApp = (user?.hasMainWebApp == true) || (fullInfo?.hasMainWebApp == true) || (fullInfo?.botMenuButton?.url != nil)
        let isMuted = dmDialog?.isMuted ?? false

        return VStack(spacing: 14) {
            Button {
                guard resolvedAnimatedAvatarURL != nil || resolvedAvatarURL != nil else { return }
                let useVideo = resolvedAnimatedAvatarURL != nil
                let fid = useVideo
                    ? (user?.animatedAvatarFileId ?? dmDialog?.animatedAvatarFileId)
                    : (user?.avatarFileId ?? dmDialog?.avatarFileId)
                let slot = fid.map { store.fileSlot(for: $0) }
                closeSheet()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    MediaLightboxController.shared.present(
                        items: [
                            MediaLightboxItem(
                                id: "peer-modal-avatar-\(userId)",
                                fileID: fid,
                                kind: useVideo ? .video : .photo,
                                localFileURL: resolvedAnimatedAvatarURL ?? resolvedAvatarURL,
                                minithumbnailData: dmDialog?.avatarMinithumbnail?.jpegData,
                                pixelWidth: 640,
                                pixelHeight: 640,
                                caption: displayTitle
                            )
                        ],
                        slots: slot.map { [$0] } ?? []
                    )
                }
            } label: {
                ZStack {
                    PeerAvatarView(
                        peerID: userId,
                        title: displayTitle,
                        avatarURL: resolvedAvatarURL,
                        minithumbnailData: dmDialog?.avatarMinithumbnail?.jpegData,
                        size: 114,
                        isOnline: user?.presence.isOnlineIndicatorVisible ?? false,
                        overridePalette: palette,
                        isDecorative: false
                    )

                    if let animURL = resolvedAnimatedAvatarURL {
                        LoopingVideoProfileAvatarView(videoURL: animURL)
                            .frame(width: 114, height: 114)
                            .clipShape(Circle())
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    Circle()
                        .strokeBorder(
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.52),
                            lineWidth: 1.5
                        )
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.16), radius: 18, x: 0, y: 8)
            }
            .buttonStyle(TactilePressButtonStyle())
            .disabled(resolvedAvatarURL == nil && resolvedAnimatedAvatarURL == nil)

            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Text(displayTitle)
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    if user?.isVerified == true || dmDialog?.isVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }

                    if let ceId = user?.emojiStatusCustomEmojiId ?? dmDialog?.emojiStatusCustomEmojiId {
                        CustomEmojiInlineIconView(
                            store: store,
                            customEmojiId: ceId,
                            size: 19,
                            allowsAnimation: true
                        )
                    } else if user?.isPremium == true || dmDialog?.isPremium == true {
                        TelegramPremiumStarBadge(size: 15)
                    }
                }

                if !subtitleLine.isEmpty {
                    Text(subtitleLine)
                        .font(.system(size: 13))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }
            }

            // Prominent Primary `Send Message` Button + Secondary Circular Contacts Actions
            HStack(spacing: 10) {
                Button {
                    openDirectChatAndClose()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "message.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Send Message")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(height: 40)
                    .background(Capsule().fill(GramgramPalette.iMessageBlue))
                    .shadow(color: GramgramPalette.iMessageBlue.opacity(0.32), radius: 8, y: 3)
                    .contentShape(Capsule())
                }
                .buttonStyle(TactilePressButtonStyle())
                .keyboardShortcut(.defaultAction)

                if hasMiniApp {
                    Button {
                        let targetUid = userId
                        let isDark = (colorScheme == .dark)
                        closeSheet()
                        Task {
                            if let cid = await store.openPrivateChat(userId: targetUid) {
                                store.selectedChatId = cid
                                await store.launchBotWebApp(chatId: cid, botUserId: targetUid, isDark: isDark)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles.rectangle.stack.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text(fullInfo?.botMenuButton?.text ?? "Open App")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .adaptiveFunctionalGlass(
                        in: Capsule(),
                        interactive: true,
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )
                }

                if canVoiceCall {
                    circularActionButton(symbol: "phone.fill", helpText: "Voice Call") {
                        let uid = userId
                        closeSheet()
                        Task { try? await store.startCall(userId: uid, isVideo: false) }
                    }
                }

                if canVideoCall {
                    circularActionButton(symbol: "video.fill", helpText: "Video Call") {
                        let uid = userId
                        closeSheet()
                        Task { try? await store.startCall(userId: uid, isVideo: true) }
                    }
                }

                if let d = dmDialog {
                    circularActionButton(
                        symbol: isMuted ? "bell.slash.fill" : "bell.fill",
                        helpText: isMuted ? "Unmute" : "Mute"
                    ) {
                        Task {
                            await store.toggleMuteDialog(d.id)
                            dmDialog = store.dialogsById[d.id]
                        }
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    private func circularActionButton(
        symbol: String,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .frame(width: 40, height: 40)
        }
        .buttonStyle(TactilePressButtonStyle())
        .messagesCircularActionGlass()
        .help(helpText)
    }

    // MARK: - QR Code Share Card

    private var qrCodeCard: some View {
        VStack(spacing: 8) {
            if let qrImage = Self.generateQRCode(from: profileShareLink) {
                Image(nsImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 148, height: 148)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white))
            }
            Text(profileShareLink)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    // MARK: - Contacts-Styled Identity & Bio Card (`mobile`, `username`, `birthday`, `Bio`)

    private var identityAndBioCard: some View {
        let phone = (user?.phoneNumber ?? fullInfo?.phoneNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let uname = (user?.username ?? fullInfo?.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let bio = (fullInfo?.bioOrDescription ?? user?.bio ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hasAnyRow = !phone.isEmpty || !uname.isEmpty || birthdayLabel != nil || !bio.isEmpty

        return Group {
            if hasAnyRow {
                VStack(alignment: .leading, spacing: 0) {
                    if !phone.isEmpty {
                        infoRow(
                            label: "mobile",
                            value: phone.hasPrefix("+") ? phone : "+\(phone)",
                            valueColor: GramgramPalette.primaryLabel,
                            trailingIcon: "doc.on.doc"
                        ) {
                            store.copyToPasteboard(phone.hasPrefix("+") ? phone : "+\(phone)")
                        }

                        if !uname.isEmpty || birthdayLabel != nil || !bio.isEmpty {
                            cardDivider
                        }
                    }

                    if !uname.isEmpty {
                        infoRow(
                            label: "username",
                            value: "@\(uname)",
                            valueColor: GramgramPalette.iMessageBlue,
                            trailingIcon: "qrcode"
                        ) {
                            store.copyToPasteboard("@\(uname)")
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                isQRCodeExpanded.toggle()
                            }
                        }

                        if birthdayLabel != nil || !bio.isEmpty {
                            cardDivider
                        }
                    }

                    if let bday = birthdayLabel {
                        infoRow(
                            label: "birthday",
                            value: bday,
                            valueColor: GramgramPalette.primaryLabel,
                            trailingIcon: "gift"
                        ) {
                            let uid = userId
                            closeSheet()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                store.sendGiftTargetUserId = uid
                            }
                        }

                        if !bio.isEmpty {
                            cardDivider
                        }
                    }

                    if !bio.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user?.isBot == true ? "about" : "Bio")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.secondaryLabel)

                            Text(bio)
                                .font(.system(size: 13.5))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                    }
                }
                .messagesInspectorGroupCard(cornerRadius: 14)
            }
        }
    }

    private func infoRow(
        label: String,
        value: String,
        valueColor: Color,
        trailingIcon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text(value)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(valueColor)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: trailingIcon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.05)))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions, Alerts Toggle & Block/Report Card

    private var actionsAndPrivacyCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            actionRowButton(title: "Send Direct Message", color: GramgramPalette.iMessageBlue, icon: "paperplane") {
                openDirectChatAndClose()
            }

            cardDivider

            actionRowButton(title: "Copy Profile Link", color: GramgramPalette.iMessageBlue, icon: "link") {
                store.copyToPasteboard(profileShareLink)
            }

            if let d = dmDialog {
                cardDivider

                HStack {
                    Text("Hide Alerts")
                        .font(.system(size: 13.5))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { dmDialog?.isMuted ?? false },
                            set: { _ in
                                Task {
                                    await store.toggleMuteDialog(d.id)
                                    dmDialog = store.dialogsById[d.id]
                                }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            }

            cardDivider

            actionRowButton(
                title: isBlockedLocal ? "Unblock User" : "Block User",
                color: isBlockedLocal ? GramgramPalette.iMessageBlue : GramgramPalette.destructive,
                icon: isBlockedLocal ? "hand.raised.slash" : "hand.raised"
            ) {
                let nextBlocked = !isBlockedLocal
                isBlockedLocal = nextBlocked
                Task {
                    try? await store.setSenderBlocked(id: userId, isChat: false, isBlocked: nextBlocked)
                }
            }
        }
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    private func actionRowButton(
        title: String,
        color: Color,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(color)
                Spacer()
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(color.opacity(0.85))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(GramgramPalette.separator.opacity(0.55))
            .frame(height: 0.5)
            .padding(.leading, 14)
    }

    // MARK: - Full Shared Content Tabs (`In Group`, `Media`, `GIFs`, `Files`, `Links`, `Voice`)

    private var sharedContentTabsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(availableTabs) { tab in
                        let isSelected = (selectedTab == tab)
                        Button {
                            withAnimation(GramgramMotion.resolved(.spring(response: 0.25, dampingFraction: 0.86), reduceMotion: reduceMotion)) {
                                selectedTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : GramgramPalette.primaryLabel)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5.5)
                                .background(
                                    Capsule()
                                        .fill(
                                            isSelected
                                                ? GramgramPalette.iMessageBlue
                                                : Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055)
                                        )
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(TactilePressButtonStyle())
                    }
                }
                .padding(.horizontal, 2)
            }

            if isLoadingTab {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else if selectedTab == .inGroup {
                groupMemberMessagesList
            } else if selectedTab == .media || selectedTab == .gifs {
                mediaSquareGrid
            } else {
                sharedMessageRowsList
            }
        }
        .padding(12)
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    @ViewBuilder
    private var groupMemberMessagesList: some View {
        if groupMessagesByMember.isEmpty {
            emptyTabPlaceholder("No recent messages in this group")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(groupMessagesByMember.prefix(20)) { msg in
                    Button {
                        let cid = msg.chatId
                        let mid = msg.id
                        closeSheet()
                        Task { await store.jumpToMessage(mid, in: cid) }
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(msg.text.isEmpty ? (msg.content.sidebarMediaBadge ?? "Media message") : msg.text)
                                    .font(.system(size: 13))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                Text(msg.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 11))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .padding(.top, 4)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var mediaSquareGrid: some View {
        if tabMessages.isEmpty {
            emptyTabPlaceholder(selectedTab == .gifs ? "No shared GIFs" : "No shared photos or videos")
        } else {
            let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)
            LazyVGrid(columns: cols, spacing: 4) {
                ForEach(tabMessages) { item in
                    mediaGridThumbCell(item)
                }
            }
        }
    }

    private func mediaGridThumbCell(_ item: ChatMessage) -> some View {
        let thumbFileId: Int32? = switch item.content {
        case .photo(let p, _): p.previewVariant?.fileId ?? p.bestDisplayVariant?.fileId
        case .video(let v, _): v.thumbnailFileId
        case .animation(let a, _): a.thumbnailFileId
        default: nil
        }
        let fullFileId: Int32? = switch item.content {
        case .photo(let p, _): p.bestDisplayVariant?.fileId
        case .video(let v, _): v.fileId
        case .animation(let a, _): a.fileId
        default: nil
        }
        let thumbURL = thumbFileId.flatMap { store.fileSlot(for: $0).localURL ?? store.fileURL(for: $0) }

        return Button {
            if let fullFileId {
                store.downloadFile(fileId: fullFileId, priority: 30)
                let cid = item.chatId
                let mid = item.id
                closeSheet()
                Task { await store.jumpToMessage(mid, in: cid) }
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Color.primary.opacity(0.08)
                if let thumbURL, let nsImage = PeerAvatarImageCache.shared.cachedOrImmediateSmallAvatar(for: thumbURL, pointSize: 96) ?? NSImage(contentsOf: thumbURL) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                }
                if case .video(let v, _) = item.content {
                    Text(String(format: "%d:%02d", v.durationSeconds / 60, v.durationSeconds % 60))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        .padding(4)
                }
            }
            .frame(height: 128)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onAppear {
            if thumbURL == nil, let thumbFileId {
                store.downloadFile(fileId: thumbFileId, priority: 28)
            }
        }
    }

    @ViewBuilder
    private var sharedMessageRowsList: some View {
        if tabMessages.isEmpty {
            emptyTabPlaceholder("No shared \(selectedTab.rawValue.lowercased())")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(tabMessages.prefix(24)) { msg in
                    Button {
                        let cid = msg.chatId
                        let mid = msg.id
                        closeSheet()
                        Task { await store.jumpToMessage(mid, in: cid) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: iconForSharedTab(selectedTab))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .frame(width: 34, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(GramgramPalette.iMessageBlue.opacity(0.14))
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(titleForSharedItem(msg))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)
                                Text(msg.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 11))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func iconForSharedTab(_ tab: PeerContentTab) -> String {
        switch tab {
        case .files: "doc.fill"
        case .links: "link"
        case .voice: "waveform"
        default: "photo"
        }
    }

    private func titleForSharedItem(_ msg: ChatMessage) -> String {
        switch msg.content {
        case .document(let doc, _):
            return doc.fileName.isEmpty ? "Document" : doc.fileName
        case .audio(let aud, _):
            return aud.title.isEmpty ? aud.fileName : aud.title
        case .voiceNote(let vn, _):
            return "Voice Message (\(vn.durationSeconds)s)"
        case .text(let ft, let wp):
            return wp?.title.isEmpty == false ? (wp?.title ?? ft.text) : ft.text
        default:
            return msg.text.isEmpty ? "Shared Item" : msg.text
        }
    }

    private func emptyTabPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(GramgramPalette.secondaryLabel)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
    }

    private static func generateQRCode(from string: String) -> NSImage? {
        guard let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator")
        else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }
}
