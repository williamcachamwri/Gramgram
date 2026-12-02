import AppKit
import SwiftUI

/// 1:1 Apple Messages Contact Info Right Inspector on macOS 26 Tahoe with full Telegram Desktop parity:
/// - **Top-left** circular `.messagesCircularActionGlass()` `✕` (`xmark`) close button.
/// - Centered `80pt` tappable `PeerAvatarView`, bold `19pt` title + VIP Custom Emoji / Premium badge,
///   `"2,971 monthly users"` / live presence subtitle, and **4 circular `44pt` dark-glass icon-only buttons**
///   (`phone.fill`, `video.fill`, `magnifyingglass`, `ellipsis`) inside `GlassEffectContainer(spacing: 14)`.
/// - Prominent full-width `#0A84FF` **`Open App`** button for Bots with Mini Web Apps (`hasMainWebApp` / `botMenuButton.url`).
/// - **4 rounded `14pt` translucent grouped cards (`.messagesInspectorGroupCard(cornerRadius: 14)`)**:
///   1. Identity card (`phone` / `username` + circular copy/call icon + `bio` / `members`).
///   2. iMessage Blue (`#0A84FF`) action rows (`Show Forum Topics`, `Channel Statistics`, `Export Chat History`, `Bot Commands`).
///   3. `Hide Alerts` row with a trailing native macOS `Toggle("", isOn: muteBinding)` switch.
///   4. Standalone Apple Red (`#FF453A`) destructive card (`Block Contact` / `Leave Group` / `Leave Channel`).
/// - Morphing `GlassEffectContainer` tabs (`Media`, `GIFs`, `Files`, `Links`, `Voice`):
///   - `Media` / `GIFs`: strict `1:1` clipped square grids,
///   - `Files`: 100% leading-aligned date-grouped cards (`40×40pt` rounded-square badge + `115 KB · TXT · 10:01`),
///   - `Links`: 1:1 `tdesktop` date-grouped rich link cards (`42×42pt` webpage thumbnail or 7-slot monogram square + Title + 2-line excerpt + `#0A84FF` URL).
public struct ChatInspectorColumnView: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter
    @Binding public var isForumTopicsColumnVisible: Bool

    @State private var selectedFilter: SharedMediaFilter = .media
    @State private var isConfirmingClearHistory = false
    @State private var isConfirmingLeave = false
    @State private var isUsernameQRPresented = false
    @Namespace private var inspectorGlassNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        isForumTopicsColumnVisible: Binding<Bool> = .constant(false)
    ) {
        self.store = store
        self.router = router
        self._isForumTopicsColumnVisible = isForumTopicsColumnVisible
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        inspectorInnerContent
                        Spacer(minLength: 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
                }
            } else {
                ScrollView {
                    inspectorInnerContent
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            // Top-left circular Liquid Glass `✕` close button
            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.isInspectorVisible = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(TactilePressButtonStyle())
            .messagesCircularActionGlass()
            .padding(.leading, 12)
            .padding(.top, 12)
            .help("Close Conversation Info (⌥⌘I)")
            .accessibilityLabel("Close Inspector")
        }
        .frame(width: 304)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .messagesFloatingSidebarGlass(cornerRadius: 18)
    }

    @ViewBuilder
    private var inspectorInnerContent: some View {
        if let dialog = store.selectedDialog {
            let fullInfo = store.activePeerFullInfo
            let avatarSlot = dialog.avatarFileId.map { store.fileSlot(for: $0) }
            let resolvedAvatarURL = dialog.avatarLocalURL ?? avatarSlot?.localURL
            let menuURL = dialog.botMenuButton?.url ?? fullInfo?.botMenuButton?.url
            let hasMiniApp = dialog.hasMainWebApp
                || (fullInfo?.hasMainWebApp == true)
                || (menuURL != nil && !(menuURL ?? "").isEmpty)

            ZStack(alignment: .top) {
                AvatarAtmosphericBackdropView(
                    avatarURL: resolvedAvatarURL,
                    fallbackPeerID: dialog.peerId,
                    fallbackColorSlot: dialog.colorSlot,
                    height: 290
                )
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 12) {
                    peerHeroAndCircularActions(for: dialog, fullInfo: fullInfo)

                    if hasMiniApp {
                        openBotMiniAppProminentButton(for: dialog, fullInfo: fullInfo, menuURL: menuURL)
                    }

                    identityDetailsCard(for: dialog)

                    if let extras = store.activeRichPeerExtras, extras.chatId == dialog.id {
                        InspectorRichSectionsView(store: store, dialog: dialog, extras: extras)
                    }

                    blueActionRowsCard(for: dialog)

                    if dialog.kind != .savedMessages {
                        hideAlertsSwitchCard(for: dialog)
                    }

                    destructiveActionCard(for: dialog)

                    sharedMediaTabsSection(for: dialog)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 24)
                .padding(.bottom, 20)
            }
            .task(id: InspectorLoadKey(chatId: dialog.id, filter: selectedFilter)) {
                await store.loadSharedMedia(filter: selectedFilter, chatId: dialog.id)
            }
            .task(id: dialog.id) {
                if store.activeRichPeerExtras?.chatId != dialog.id {
                    // Let the inspector column's 120fps Liquid Glass spring slide-in finish cleanly before hydrating rich extras
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    await store.loadRichPeerExtras(for: dialog.id)
                }
            }
        } else {
            VStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "info.circle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                Text("No Conversation Selected")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, GramgramSpacing.xxl)
        }
    }

    // MARK: - Centered `80pt` Avatar + `19pt` Bold Title + VIP Badge + 4 Circular `44pt` Dark-Glass Icon Buttons

    private func peerHeroAndCircularActions(for dialog: DialogSummary, fullInfo: PeerFullInfo?) -> some View {
        let avatarSlot = dialog.avatarFileId.map { store.fileSlot(for: $0) }
        let resolvedAvatarURL = dialog.avatarLocalURL ?? avatarSlot?.localURL
        let animAvatarSlot = dialog.animatedAvatarFileId.map { store.fileSlot(for: $0) }
        let resolvedAnimAvatarURL = animAvatarSlot?.localURL ?? store.fileURL(for: dialog.animatedAvatarFileId)
        let canVoiceCall = (dialog.kind == .direct) || (fullInfo?.canCall == true)
        let canVideoCall = (dialog.kind == .direct) && (fullInfo?.canVideoCall != false)
        let activeUsersCount = max(dialog.botActiveUserCount, fullInfo?.botActiveUserCount ?? 0)
        let subtitleText: String = activeUsersCount > 0
            ? "\(activeUsersCount.formatted()) monthly users"
            : dialog.presence.subtitle

        return VStack(spacing: 12) {
            Button {
                if resolvedAnimAvatarURL != nil || resolvedAvatarURL != nil || dialog.avatarMinithumbnail != nil {
                    if let animFid = dialog.animatedAvatarFileId {
                        store.downloadFile(fileId: animFid, priority: 28)
                    } else if let fileId = dialog.avatarFileId {
                        store.downloadFile(fileId: fileId, priority: 28)
                    }
                    let useVideo = resolvedAnimAvatarURL != nil
                    MediaLightboxController.shared.present(
                        items: [
                            MediaLightboxItem(
                                id: "peer-avatar-\(dialog.id)",
                                fileID: useVideo ? dialog.animatedAvatarFileId : dialog.avatarFileId,
                                kind: useVideo ? .video : .photo,
                                localFileURL: resolvedAnimAvatarURL ?? resolvedAvatarURL,
                                minithumbnailData: dialog.avatarMinithumbnail?.jpegData,
                                pixelWidth: 640,
                                pixelHeight: 640,
                                caption: dialog.title
                            )
                        ],
                        slots: (useVideo ? animAvatarSlot : avatarSlot).map { [$0] } ?? []
                    )
                }
            } label: {
                ZStack {
                    PeerAvatarView(
                        dialog: dialog,
                        avatarURL: resolvedAvatarURL,
                        size: 84,
                        isDecorative: false
                    )

                    if let animURL = resolvedAnimAvatarURL {
                        LoopingVideoProfileAvatarView(videoURL: animURL)
                            .frame(width: 84, height: 84)
                            .clipShape(Circle())
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    Circle()
                        .strokeBorder(
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.65),
                            lineWidth: 1.5
                        )
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.40 : 0.14), radius: 10, y: 4)
            }
            .buttonStyle(TactilePressButtonStyle())
            .disabled(resolvedAvatarURL == nil && dialog.avatarMinithumbnail == nil)
            .help("Click to view profile photo")

            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Text(dialog.title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    if dialog.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 13.5))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }

                    if let customEmojiId = dialog.emojiStatusCustomEmojiId {
                        CustomEmojiInlineIconView(
                            store: store,
                            customEmojiId: customEmojiId,
                            size: 17,
                            allowsAnimation: true
                        )
                    } else if dialog.isPremium {
                        TelegramPremiumStarBadge(size: 14)
                    }

                    if dialog.isScam || dialog.isFake {
                        Text(dialog.isScam ? "SCAM" : "FAKE")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(GramgramPalette.destructive))
                    }
                }

                Text(subtitleText)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(
                        (dialog.presence.isOnlineIndicatorVisible || dialog.presence.isActiveChatAction) && activeUsersCount == 0
                            ? GramgramPalette.iMessageBlue
                            : GramgramPalette.secondaryLabel
                    )
                    .lineLimit(1)
            }

            // Circular `44pt` Liquid Glass Action Row (including `[🎁 Gift]` on Direct Users & `[⚙️ Manage]` on Owned Bots!)
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    if dialog.kind == .bot {
                        circular44IconButton(
                            systemImage: dialog.isMuted ? "bell.slash.fill" : "bell.fill",
                            helpText: dialog.isMuted ? "Unmute Bot" : "Mute Bot",
                            isEnabled: true,
                            isHighlighted: dialog.isMuted
                        ) {
                            Task { await store.toggleMuteDialog(dialog.id) }
                        }

                        circular44IconButton(
                            systemImage: "magnifyingglass",
                            helpText: "Find in Conversation (⌘F)",
                            isEnabled: true,
                            isHighlighted: store.sidebarSearchScope == .chat(dialog.id)
                        ) {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.activateScopedSearchInChat(dialog.id)
                            }
                        }

                        if store.activeRichPeerExtras?.botCanBeEdited == true && dialog.peerId != 0 {
                            circular44IconButton(
                                systemImage: "slider.horizontal.3",
                                helpText: "Manage Bot",
                                isEnabled: true,
                                isHighlighted: false
                            ) {
                                store.manageBotTargetUserId = dialog.peerId
                            }
                        }

                        more44CircularMenuButton(for: dialog, fullInfo: fullInfo)
                    } else if dialog.kind.isGroupOrChannel {
                        circular44IconButton(
                            systemImage: dialog.isMuted ? "bell.slash.fill" : "bell.fill",
                            helpText: dialog.isMuted ? "Unmute" : "Mute",
                            isEnabled: true,
                            isHighlighted: dialog.isMuted
                        ) {
                            Task { await store.toggleMuteDialog(dialog.id) }
                        }

                        circular44IconButton(
                            systemImage: "person.2.fill",
                            helpText: dialog.kind == .channel ? "Subscribers" : "Members",
                            isEnabled: true,
                            isHighlighted: false
                        ) {
                            store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .members)
                        }

                        circular44IconButton(
                            systemImage: "magnifyingglass",
                            helpText: "Find in Conversation (⌘F)",
                            isEnabled: true,
                            isHighlighted: store.sidebarSearchScope == .chat(dialog.id)
                        ) {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.activateScopedSearchInChat(dialog.id)
                            }
                        }

                        if store.canManageGroupOrChannel(dialog) {
                            circular44IconButton(
                                systemImage: "slider.horizontal.3",
                                helpText: dialog.kind == .channel ? "Manage Channel" : "Manage Group",
                                isEnabled: true,
                                isHighlighted: false
                            ) {
                                store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .overview)
                            }
                        }

                        more44CircularMenuButton(for: dialog, fullInfo: fullInfo)
                    } else {
                        circular44IconButton(
                            systemImage: "phone.fill",
                            helpText: "Voice Call",
                            isEnabled: canVoiceCall,
                            isHighlighted: false
                        ) {
                            Task { try? await store.startCall(userId: dialog.peerId, isVideo: false) }
                        }

                        circular44IconButton(
                            systemImage: "video.fill",
                            helpText: "Video Call",
                            isEnabled: canVideoCall,
                            isHighlighted: false
                        ) {
                            Task { try? await store.startCall(userId: dialog.peerId, isVideo: true) }
                        }

                        if dialog.kind == .direct && dialog.peerId != 0 {
                            circular44IconButton(
                                systemImage: "gift.fill",
                                helpText: "Send a Gift",
                                isEnabled: true,
                                isHighlighted: false
                            ) {
                                store.sendGiftTargetUserId = dialog.peerId
                            }
                        }

                        circular44IconButton(
                            systemImage: "magnifyingglass",
                            helpText: "Find in Conversation (⌘F)",
                            isEnabled: true,
                            isHighlighted: store.sidebarSearchScope == .chat(dialog.id)
                        ) {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.activateScopedSearchInChat(dialog.id)
                            }
                        }

                        more44CircularMenuButton(for: dialog, fullInfo: fullInfo)
                    }
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .confirmationDialog(
            "Clear chat history in \"\(dialog.title)\"?",
            isPresented: $isConfirmingClearHistory,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                Task { await store.clearChatHistory(dialog.id) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            dialog.kind == .channel ? "Leave \"\(dialog.title)\"?" : "Leave group \"\(dialog.title)\"?",
            isPresented: $isConfirmingLeave,
            titleVisibility: .visible
        ) {
            Button(dialog.kind == .channel ? "Leave Channel" : "Leave Group", role: .destructive) {
                Task { await store.leaveChat(dialog.id) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func openBotMiniAppProminentButton(
        for dialog: DialogSummary,
        fullInfo: PeerFullInfo?,
        menuURL: String?
    ) -> some View {
        let usesMainWebApp = dialog.hasMainWebApp || (fullInfo?.hasMainWebApp == true)
        let buttonTitle: String = {
            if usesMainWebApp {
                return "Open App"
            }
            let customLabel = (dialog.botMenuButton?.text ?? fullInfo?.botMenuButton?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return customLabel.isEmpty ? "Open App" : customLabel
        }()

        return Button {
            let isDark = (colorScheme == .dark)
            Task {
                await store.launchBotWebApp(
                    chatId: dialog.id,
                    botUserId: dialog.peerId,
                    rawURL: usesMainWebApp ? nil : menuURL,
                    isDark: isDark
                )
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "macwindow")
                    .font(.system(size: 13.5, weight: .semibold))
                Text(buttonTitle)
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(GramgramPalette.iMessageBlue)
            )
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .help("Launch \(dialog.title) Mini Web App")
    }

    private func circular44IconButton(
        systemImage: String,
        helpText: String,
        isEnabled: Bool,
        isHighlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(
                    !isEnabled
                        ? GramgramPalette.tertiaryLabel
                        : (isHighlighted ? GramgramPalette.iMessageBlue : GramgramPalette.primaryLabel)
                )
                .frame(width: 44, height: 44)
        }
        .buttonStyle(TactilePressButtonStyle())
        .disabled(!isEnabled)
        .messagesCircularActionGlass(interactive: isEnabled)
        .help(helpText)
        .accessibilityLabel(helpText)
    }

    private func more44CircularMenuButton(for dialog: DialogSummary, fullInfo: PeerFullInfo?) -> some View {
        Menu {
            if dialog.kind.isGroupOrChannel && store.canManageGroupOrChannel(dialog) {
                Button {
                    store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .overview)
                } label: {
                    Label(dialog.kind == .channel ? "Manage Channel…" : "Manage Group…", systemImage: "slider.horizontal.3")
                }
            }

            if dialog.kind.isGroupOrChannel && fullInfo?.canGetStatistics == true {
                Button {
                    router.present(.channelStatistics(chatId: dialog.id))
                } label: {
                    Label("Statistics…", systemImage: "chart.xyaxis.line")
                }
            }

            Button {
                router.present(.exportChatHistory(chatId: dialog.id))
            } label: {
                Label("Export Chat History…", systemImage: "square.and.arrow.up")
            }

            if !dialog.handle.isEmpty {
                let clean = dialog.handle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                Button {
                    store.copyToPasteboard("https://t.me/\(clean)")
                } label: {
                    Label("Copy Profile Link", systemImage: "link")
                }
            }

            Divider()

            if dialog.kind != .savedMessages {
                Button(role: .destructive) {
                    store.reportTargetChatId = dialog.id
                } label: {
                    Label("Report…", systemImage: "exclamationmark.circle")
                }
            }

            Button(role: .destructive) {
                isConfirmingClearHistory = true
            } label: {
                Label("Clear History…", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .messagesCircularActionGlass()
        .help("More Actions")
        .accessibilityLabel("More Actions")
    }

    // MARK: - Card 1: Contact Identity Card (`phone` / `username` + Circular Copy/Call Icon + `bio` / `members`)

    @ViewBuilder
    private func identityDetailsCard(for dialog: DialogSummary) -> some View {
        let info = store.activePeerFullInfo
        let resolvedUsername: String = {
            if let uname = info?.username, !uname.isEmpty {
                return uname.hasPrefix("@") ? uname : "@\(uname)"
            }
            return dialog.handle
        }()
        let rawPhone = info?.phoneNumber ?? ""
        let formattedPhone = rawPhone.isEmpty ? "" : (rawPhone.hasPrefix("+") ? rawPhone : "+\(rawPhone)")
        let bio = info?.bioOrDescription.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let inviteLink = info?.inviteLink ?? ""
        let memberCount = info?.memberCount
        let adminCount = info?.administratorCount

        let hasRows = !formattedPhone.isEmpty
            || !resolvedUsername.isEmpty
            || !bio.isEmpty
            || !inviteLink.isEmpty
            || (memberCount ?? 0) > 0

        if hasRows {
            VStack(alignment: .leading, spacing: 0) {
                var needsDivider = false

                if !formattedPhone.isEmpty {
                    let _ = { needsDivider = true }()
                    identityCopyRow(
                        caption: "phone",
                        badgeTag: "RECENT",
                        value: formattedPhone,
                        trailingSymbol: "phone.fill",
                        onAction: {
                            store.copyToPasteboard(formattedPhone)
                        }
                    )
                }

                if !resolvedUsername.isEmpty {
                    if needsDivider { insetCardDivider }
                    let _ = { needsDivider = true }()
                    HStack(spacing: 8) {
                        Button {
                            store.copyToPasteboard(resolvedUsername)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("username")
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                Text(resolvedUsername)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            isUsernameQRPresented.toggle()
                        } label: {
                            Image(systemName: "qrcode")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(GramgramPalette.iMessageBlue.opacity(0.12)))
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .popover(isPresented: $isUsernameQRPresented, arrowEdge: .bottom) {
                            let bare = resolvedUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                            PeerLinkQRCodePopoverView(title: dialog.title, linkURL: "https://t.me/\(bare)")
                        }
                        .help("Show QR Code")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                if !bio.isEmpty {
                    if needsDivider { insetCardDivider }
                    let _ = { needsDivider = true }()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(dialog.kind.isGroupOrChannel ? "about" : "bio")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Text(bio)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                if !inviteLink.isEmpty {
                    if needsDivider { insetCardDivider }
                    let _ = { needsDivider = true }()
                    identityCopyRow(
                        caption: "invite link",
                        badgeTag: nil,
                        value: inviteLink,
                        trailingSymbol: "link",
                        onAction: {
                            store.copyToPasteboard(inviteLink)
                        }
                    )
                }

                if let memberCount, memberCount > 0 {
                    if needsDivider { insetCardDivider }
                    Button {
                        store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .members)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                let labelNoun: String = if dialog.kind == .channel {
                                    memberCount == 1 ? "subscriber" : "subscribers"
                                } else {
                                    memberCount == 1 ? "member" : "members"
                                }
                                Text(labelNoun)
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                let adminNoun = (adminCount ?? 0) == 1 ? "admin" : "admins"
                                let detailText: String = if let adminCount, adminCount > 0 {
                                    "\(memberCount.formatted()) · \(adminCount.formatted()) \(adminNoun)"
                                } else {
                                    "\(memberCount.formatted())"
                                }
                                Text(detailText)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                            }
                            Spacer()
                            Image(systemName: "person.2.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(GramgramPalette.iMessageBlue.opacity(0.12)))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(dialog.kind == .channel ? "View Subscribers" : "View & Add Members")
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 14)
        }
    }

    private func identityCopyRow(
        caption: String,
        badgeTag: String?,
        value: String,
        trailingSymbol: String,
        onAction: @escaping () -> Void
    ) -> some View {
        Button(action: onAction) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(caption)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(GramgramPalette.secondaryLabel)

                        if let badgeTag {
                            Text(badgeTag)
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08))
                                )
                        }
                    }

                    Text(value)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: trailingSymbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07))
                    )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Click to copy \(caption)")
    }

    // MARK: - Card 2: iMessage Blue (`#0A84FF`) Action Rows Card

    @ViewBuilder
    private func blueActionRowsCard(for dialog: DialogSummary) -> some View {
        let info = store.activePeerFullInfo
        let botCommands = info?.botCommands ?? []

        VStack(alignment: .leading, spacing: 0) {
            var needsDivider = false

            if dialog.kind == .bot {
                if store.activeRichPeerExtras?.botCanBeEdited == true && dialog.peerId != 0 {
                    let _ = { needsDivider = true }()
                    botInspectorIconRow(
                        title: "Manage Bot",
                        systemImage: "slider.horizontal.3",
                        tint: GramgramPalette.iMessageBlue
                    ) {
                        store.manageBotTargetUserId = dialog.peerId
                    }
                }

                let bareHandle = (info?.username ?? dialog.handle).trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
                if !bareHandle.isEmpty {
                    if needsDivider { insetCardDivider }
                    let _ = { needsDivider = true }()
                    botInspectorIconRow(
                        title: "Invite to Bot",
                        systemImage: "person.badge.plus",
                        tint: GramgramPalette.iMessageBlue
                    ) {
                        store.shareBotLinkTarget = ShareBotLinkTarget(
                            botTitle: dialog.title,
                            botLinkURL: "https://t.me/\(bareHandle)"
                        )
                    }
                }

                if dialog.peerId != 0 && (store.activeRichPeerExtras?.botCanJoinGroups ?? true) {
                    if needsDivider { insetCardDivider }
                    let _ = { needsDivider = true }()
                    botInspectorIconRow(
                        title: "Add to Group",
                        systemImage: "person.2.badge.plus",
                        tint: GramgramPalette.primaryLabel
                    ) {
                        store.addBotToGroupTargetUserId = dialog.peerId
                    }
                }

                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                botInspectorIconRow(
                    title: "Bot Privacy Policy",
                    systemImage: "checkmark.shield",
                    tint: GramgramPalette.primaryLabel
                ) {
                    let rawURL = store.activeRichPeerExtras?.botPrivacyPolicyUrl ?? "https://telegram.org/privacy-tpa"
                    if let url = URL(string: rawURL) {
                        NSWorkspace.shared.open(url)
                    }
                }
            }

            if dialog.kind.isGroupOrChannel && store.canManageGroupOrChannel(dialog) {
                let manageTitle: String = switch dialog.kind {
                case .channel: "Manage Channel"
                case .supergroup: "Manage Supergroup"
                default: "Manage Group"
                }
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                botInspectorIconRow(
                    title: manageTitle,
                    systemImage: "slider.horizontal.3",
                    tint: GramgramPalette.iMessageBlue
                ) {
                    store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .overview)
                }

                if dialog.kind != .channel {
                    insetCardDivider
                    botInspectorIconRow(
                        title: "Permissions & Slow Mode",
                        systemImage: "lock.shield",
                        tint: GramgramPalette.primaryLabel
                    ) {
                        store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .permissions)
                    }
                }

                insetCardDivider
                botInspectorIconRow(
                    title: "Administrators",
                    systemImage: "crown",
                    tint: GramgramPalette.primaryLabel
                ) {
                    store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .administrators)
                }

                insetCardDivider
                botInspectorIconRow(
                    title: dialog.kind == .channel ? "Subscribers & Invite Links" : "Members & Invite Links",
                    systemImage: "person.badge.plus",
                    tint: GramgramPalette.primaryLabel
                ) {
                    store.managePeerChatTarget = ManagePeerChatTarget(chatId: dialog.id, initialSection: .members)
                }
            }

            if dialog.isForum {
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                blueActionRow(
                    title: isForumTopicsColumnVisible ? "Hide Forum Topics" : "Show Forum Topics"
                ) {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isForumTopicsColumnVisible.toggle()
                    }
                }
            }

            if dialog.kind.isGroupOrChannel && info?.canGetStatistics == true {
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                blueActionRow(title: dialog.kind == .channel ? "Channel Statistics" : "Group Statistics") {
                    router.present(.channelStatistics(chatId: dialog.id))
                }
            }

            if let linkedChatId = info?.linkedChatId, linkedChatId != 0 {
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                blueActionRow(title: "Open Discussion Group") {
                    store.selectedChatId = linkedChatId
                }
            }

            if dialog.kind.isGroupOrChannel
                && ((dialog.activeGroupCallId ?? 0) != 0 || store.effectivePermissions(for: dialog.id).canManageVideoChats)
            {
                let isLive = (dialog.activeGroupCallId ?? 0) != 0
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                botInspectorIconRow(
                    title: isLive ? "Join Live Voice Chat" : "Start Voice Chat",
                    systemImage: "waveform.circle.fill",
                    tint: isLive ? Color.green : GramgramPalette.iMessageBlue
                ) {
                    store.activeGroupVoiceChatId = dialog.id
                }
            }

            if dialog.kind == .direct && dialog.peerId != 0 {
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                botInspectorIconRow(
                    title: "Start Secret Chat",
                    systemImage: "lock.fill",
                    tint: Color.green
                ) {
                    Task { await store.startSecretChat(withUserId: dialog.peerId) }
                }
            } else if dialog.kind == .secretChat, let scId = dialog.secretChatId {
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                botInspectorIconRow(
                    title: "End-to-End Encryption Key",
                    systemImage: "lock.shield.fill",
                    tint: Color.green
                ) {
                    Task {
                        if let hex = await store.fetchSecretChatKeyHashHex(secretChatId: scId) {
                            store.presentNativeAlert(title: "Secret Chat Encryption Key", message: hex)
                        }
                    }
                }

                if dialog.secretChatState != .closed {
                    insetCardDivider
                    botInspectorIconRow(
                        title: "Close Secret Chat",
                        systemImage: "lock.slash.fill",
                        tint: GramgramPalette.destructive
                    ) {
                        Task { await store.closeActiveSecretChat(chatId: dialog.id) }
                    }
                }
            }

            if !store.effectivePermissions(for: dialog.id).hasProtectedContent {
                if needsDivider { insetCardDivider }
                let _ = { needsDivider = true }()
                blueActionRow(title: "Export Chat History") {
                    router.present(.exportChatHistory(chatId: dialog.id))
                }
            }

            if !botCommands.isEmpty {
                if needsDivider { insetCardDivider }
                DisclosureGroup("Bot Commands (\(botCommands.count))") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(botCommands.prefix(12)) { cmd in
                            Button {
                                Task { await store.sendText("/\(cmd.command)", chatId: dialog.id) }
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("/\(cmd.command)")
                                        .font(GramgramTypography.inlineCode)
                                        .foregroundStyle(GramgramPalette.iMessageBlue)
                                    if !cmd.summary.isEmpty {
                                        Text(cmd.summary)
                                            .font(GramgramTypography.captionMeta)
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                            .lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    private func blueActionRow(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Card 3: `Hide Alerts` Native macOS Switch Card

    private func hideAlertsSwitchCard(for dialog: DialogSummary) -> some View {
        let muteBinding = Binding<Bool>(
            get: { dialog.isMuted },
            set: { _ in
                Task { await store.toggleMuteDialog(dialog.id) }
            }
        )

        return HStack {
            Text("Hide Alerts")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(GramgramPalette.primaryLabel)

            Spacer()

            Toggle("Hide Alerts", isOn: muteBinding)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    // MARK: - Card 4: Standalone Apple Red (`#FF453A`) Destructive Card

    private func botInspectorIconRow(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(tint)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func destructiveActionCard(for dialog: DialogSummary) -> some View {
        let fullInfo = store.activePeerFullInfo

        if dialog.kind == .bot {
            let blocked = fullInfo?.isBlocked ?? false
            VStack(alignment: .leading, spacing: 0) {
                botInspectorIconRow(
                    title: "Report",
                    systemImage: "exclamationmark.circle",
                    tint: GramgramPalette.destructive
                ) {
                    store.reportTargetChatId = dialog.id
                }

                insetCardDivider

                botInspectorIconRow(
                    title: blocked ? "Restart and Unblock Bot" : "Stop and Block Bot",
                    systemImage: blocked ? "arrow.clockwise.circle" : "hand.raised",
                    tint: blocked ? GramgramPalette.iMessageBlue : GramgramPalette.destructive
                ) {
                    Task {
                        await store.stopAndBlockBot(
                            botUserId: dialog.peerId,
                            chatId: dialog.id,
                            currentlyBlocked: blocked
                        )
                    }
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 14)
        } else if dialog.kind == .direct {
            let blocked = fullInfo?.isBlocked ?? false
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    store.reportTargetChatId = dialog.id
                } label: {
                    HStack {
                        Text("Report Contact")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(GramgramPalette.destructive)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                insetCardDivider

                Button {
                    Task {
                        try? await store.setSenderBlocked(
                            id: dialog.peerId,
                            isChat: false,
                            isBlocked: !blocked
                        )
                    }
                } label: {
                    HStack {
                        Text(blocked ? "Unblock Contact" : "Block Contact")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(blocked ? GramgramPalette.iMessageBlue : GramgramPalette.destructive)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .messagesInspectorGroupCard(cornerRadius: 14)
        } else if dialog.kind.isGroupOrChannel {
            Button {
                isConfirmingLeave = true
            } label: {
                HStack {
                    Text(dialog.kind == .channel ? "Leave Channel" : "Leave Group")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.destructive)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .messagesInspectorGroupCard(cornerRadius: 14)
        } else {
            Button {
                isConfirmingClearHistory = true
            } label: {
                HStack {
                    Text("Clear Chat History")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.destructive)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .messagesInspectorGroupCard(cornerRadius: 14)
        }
    }

    private var insetCardDivider: some View {
        Rectangle()
            .fill(GramgramPalette.separator.opacity(0.55))
            .frame(height: 0.5)
            .padding(.leading, 14)
    }

    // MARK: - Morphing Liquid Glass Segmented Capsule Bar + Shared Media Lists

    private func sharedMediaTabsSection(for dialog: DialogSummary) -> some View {
        let items = store.sharedMediaByFilter[selectedFilter] ?? []

        return VStack(alignment: .leading, spacing: 10) {
            morphingCategoryCapsuleBar

            if store.isLoadingSharedMedia && items.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .controlSize(.small)
                    Spacer()
                }
                .padding(.vertical, GramgramSpacing.xl)
            } else if items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: emptySymbol(for: selectedFilter))
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                    Text("No Shared \(selectedFilter.title)")
                        .font(GramgramTypography.controlLabel)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, GramgramSpacing.xl)
                .messagesInspectorGroupCard(cornerRadius: 14)
            } else {
                switch selectedFilter {
                case .media:
                    sharedPhotosAndVideosGrid(items, chatId: dialog.id)
                case .gifs:
                    sharedGifsGrid(items, chatId: dialog.id)
                case .files:
                    sharedFilesList(items)
                case .links:
                    sharedLinksList(items)
                case .voice:
                    sharedVoiceNotesList(items)
                }
            }
        }
        .padding(.top, 2)
    }

    private var morphingCategoryCapsuleBar: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(SharedMediaFilter.allCases) { filter in
                    let isSelected = (selectedFilter == filter)
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            selectedFilter = filter
                        }
                    } label: {
                        Text(filter.title)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .white : GramgramPalette.secondaryLabel)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(GramgramPalette.iMessageBlue)
                                        .matchedGeometryEffect(id: "inspector-active-tab", in: inspectorGlassNamespace)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
    }

    /// Strict 3-column `1:1` fixed-dimension square grid (`0` nested `LazyVGrid` height estimation jitter!).
    private func sharedPhotosAndVideosGrid(_ messages: [ChatMessage], chatId: Int64) -> some View {
        let columns = Array(repeating: GridItem(.fixed(91), spacing: 2.5), count: 3)

        return LazyVGrid(columns: columns, spacing: 2.5) {
            ForEach(messages) { msg in
                InspectorMediaTileView(
                    store: store,
                    message: msg,
                    galleryMessages: messages,
                    tileAspectRatio: 1.0,
                    cornerRadius: 4
                )
                .frame(width: 91, height: 91)
                .contextMenu {
                    Button("Show in Conversation", systemImage: "arrow.forward.circle") {
                        Task { await store.jumpToMessage(msg.id, in: chatId) }
                    }
                }
            }
        }
        .clipShape(.rect(cornerRadius: 12))
    }

    /// Strict 2-column fixed-dimension clipped GIF grid (`0` height oscillation during Inspector scroll).
    private func sharedGifsGrid(_ messages: [ChatMessage], chatId: Int64) -> some View {
        let columns = Array(repeating: GridItem(.fixed(136), spacing: 4), count: 2)

        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(messages) { msg in
                InspectorMediaTileView(
                    store: store,
                    message: msg,
                    galleryMessages: messages,
                    tileAspectRatio: 1.0,
                    cornerRadius: 6,
                    autoPlayGif: true
                )
                .frame(width: 136, height: 136)
                .contextMenu {
                    if case .animation(let anim, _) = msg.content {
                        Button("Send GIF Again", systemImage: "paperplane") {
                            Task {
                                await store.sendAnimation(
                                    fileId: anim.fileId,
                                    remoteFileId: anim.remoteFileId,
                                    width: anim.width,
                                    height: anim.height,
                                    duration: anim.durationSeconds
                                )
                            }
                        }
                        Button("Save to GIFs", systemImage: "star") {
                            Task { await store.addSavedAnimation(fileId: anim.fileId) }
                        }
                    }
                    Button("Show in Conversation", systemImage: "arrow.forward.circle") {
                        Task { await store.jumpToMessage(msg.id, in: chatId) }
                    }
                }
            }
        }
        .clipShape(.rect(cornerRadius: 12))
    }

    // MARK: - 100% Leading-Aligned Date-Grouped Shared Files List (`0` Nested `LazyVStack` Height Bounce!)

    private func sharedFilesList(_ messages: [ChatMessage]) -> some View {
        let docMessages = messages.filter {
            if case .document = $0.content { return true }
            return false
        }
        let sections = groupMessagesByDateHeader(docMessages)

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 5) {
                    Text(section.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.horizontal, 4)

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(section.messages.enumerated()), id: \.element.id) { idx, msg in
                            if case .document(let doc, _) = msg.content {
                                InspectorSharedFileRowView(
                                    store: store,
                                    message: msg,
                                    document: doc
                                )

                                if idx + 1 < section.messages.count {
                                    Rectangle()
                                        .fill(GramgramPalette.separator.opacity(0.55))
                                        .frame(height: 0.5)
                                        .padding(.leading, 62)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .messagesInspectorGroupCard(cornerRadius: 14)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 1:1 `tdesktop` Date-Grouped Rich Shared Links Cards (`0` Nested `LazyVStack` Height Bounce!)

    private func sharedLinksList(_ messages: [ChatMessage]) -> some View {
        let sections = groupMessagesByDateHeader(messages)

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 5) {
                    Text(section.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.horizontal, 4)

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(section.messages.enumerated()), id: \.element.id) { idx, msg in
                            InspectorSharedLinkRowView(
                                store: store,
                                router: router,
                                message: msg,
                                resolvedURLString: extractURLString(from: msg)
                            )

                            if idx + 1 < section.messages.count {
                                Rectangle()
                                    .fill(GramgramPalette.separator.opacity(0.55))
                                    .frame(height: 0.5)
                                    .padding(.leading, 64)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .messagesInspectorGroupCard(cornerRadius: 14)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sharedVoiceNotesList(_ messages: [ChatMessage]) -> some View {
        let sections = groupMessagesByDateHeader(messages)

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 5) {
                    Text(section.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.horizontal, 4)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(section.messages) { msg in
                            if case .voiceNote(let vn, _) = msg.content {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(msg.senderName)
                                            .font(GramgramTypography.sectionLabel)
                                            .foregroundStyle(GramgramPalette.primaryLabel)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(msg.formattedTimeShort)
                                            .font(GramgramTypography.tabularMeta)
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                    }

                                    VoiceNoteAttachmentView(
                                        store: store,
                                        message: msg,
                                        voiceNote: vn
                                    )
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .messagesInspectorGroupCard(cornerRadius: 14)
                                .contextMenu {
                                    Button("Show in Conversation", systemImage: "arrow.forward.circle") {
                                        Task { await store.jumpToMessage(msg.id, in: msg.chatId) }
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func groupMessagesByDateHeader(_ messages: [ChatMessage]) -> [InspectorDateSection] {
        guard !messages.isEmpty else { return [] }
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        var sections: [InspectorDateSection] = []

        for msg in messages {
            let comps = calendar.dateComponents([.year, .month, .day], from: msg.timestamp)
            let key = "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
            if let lastIdx = sections.indices.last, sections[lastIdx].id == key {
                sections[lastIdx].messages.append(msg)
            } else {
                let msgYear = comps.year ?? currentYear
                let title: String
                if msgYear == currentYear {
                    title = msg.timestamp.formatted(.dateTime.month(.wide).day())
                } else {
                    title = msg.timestamp.formatted(.dateTime.month(.wide).day().year())
                }
                sections.append(InspectorDateSection(id: key, title: title, messages: [msg]))
            }
        }
        return sections
    }

    private func extractURLString(from msg: ChatMessage) -> String? {
        if case .text(_, let webPage?) = msg.content, !webPage.url.isEmpty {
            return webPage.url
        }
        for span in msg.formattedText.entities {
            switch span.kind {
            case .textUrl(let raw):
                return raw
            case .url:
                if let sub = span.substring(in: msg.formattedText.text) {
                    return sub.hasPrefix("http") ? sub : "https://\(sub)"
                }
            default:
                break
            }
        }
        return nil
    }

    private func emptySymbol(for filter: SharedMediaFilter) -> String {
        switch filter {
        case .media: "photo.on.rectangle"
        case .gifs: "photo.badge.play"
        case .files: "doc"
        case .links: "link"
        case .voice: "waveform"
        }
    }
}

private struct InspectorDateSection: Identifiable {
    let id: String
    let title: String
    var messages: [ChatMessage]
}

private struct InspectorLoadKey: Equatable {
    let chatId: Int64
    let filter: SharedMediaFilter
}

// MARK: - 100% Leading-Aligned Inspector Shared File Row (`40×40pt` Rounded-Square Badge + Progress + Quick Look)

private struct InspectorSharedFileRowView: View {
    let store: GramgramStore
    let message: ChatMessage
    let document: DocumentAttachment
    let primarySlot: FileTransferSlot
    let thumbSlot: FileTransferSlot?

    @State private var isHovered = false
    @State private var decodedThumbImage: NSImage?
    @Environment(\.colorScheme) private var colorScheme

    init(store: GramgramStore, message: ChatMessage, document: DocumentAttachment) {
        self.store = store
        self.message = message
        self.document = document
        self.primarySlot = store.fileSlot(for: document.fileId)
        self.thumbSlot = document.thumbnailFileId.map { store.fileSlot(for: $0) }
    }

    private var badgeTint: Color {
        let ext = document.extensionBadge.lowercased()
        switch ext {
        case "zip", "rar", "7z", "tar", "gz", "dmg":
            return Color(red: 1.0, green: 0.62, blue: 0.04)
        case "csv", "xls", "xlsx", "numbers":
            return Color(red: 0.19, green: 0.82, blue: 0.35)
        case "pdf", "ppt", "pptx", "key":
            return Color(red: 1.0, green: 0.27, blue: 0.23)
        case "mp3", "m4a", "flac", "wav", "ogg":
            return Color(red: 0.75, green: 0.35, blue: 0.95)
        default:
            return GramgramPalette.iMessageBlue
        }
    }

    var body: some View {
        let localURL = primarySlot.localURL
        let transfer = primarySlot.state
        let isDownloading = transfer.isDownloadingActive && localURL == nil
        let progress = max(0.05, min(1.0, transfer.progress))
        let compactSize = MediaCompactByteFormatter.string(fromByteCount: document.byteSize)
        let metaLine = message.formattedTimeShort.isEmpty
            ? "\(compactSize) · \(document.extensionBadge)"
            : "\(compactSize) · \(document.extensionBadge) · \(message.formattedTimeShort)"

        Button {
            if let localURL {
                MediaQuickLookCoordinator.shared.presentQuickLook(for: [localURL])
            } else if isDownloading {
                store.cancelDownloadFile(fileId: document.fileId)
            } else {
                if let thumbId = document.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 18)
                }
                store.downloadFile(fileId: document.fileId, priority: 28)
            }
        } label: {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    if let thumb = decodedThumbImage {
                        Image(nsImage: thumb)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 40, height: 40)
                            .clipShape(.rect(cornerRadius: 10))
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(badgeTint)
                            .frame(width: 40, height: 40)
                    }

                    if isDownloading {
                        ZStack {
                            if decodedThumbImage != nil {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.black.opacity(0.45))
                            }
                            Circle()
                                .stroke(Color.white.opacity(0.28), lineWidth: 2.2)
                                .frame(width: 24, height: 24)
                            Circle()
                                .trim(from: 0, to: progress)
                                .stroke(Color.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 24, height: 24)
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    } else if localURL == nil {
                        if decodedThumbImage != nil {
                            Circle()
                                .fill(Color.black.opacity(0.55))
                                .frame(width: 22, height: 22)
                                .overlay {
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                        } else {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    } else if decodedThumbImage == nil {
                        VStack(spacing: 1) {
                            Image(systemName: "doc.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text(String(document.extensionBadge.prefix(4)))
                                .font(.system(size: 7.5, weight: .bold))
                        }
                        .foregroundStyle(.white)
                    }
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(document.fileName.isEmpty ? "Document" : document.fileName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(metaLine)
                        .font(.system(size: 11.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                isHovered
                    ? Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04)
                    : Color.clear
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .task(id: thumbSlot?.localURL) {
            if let thumbURL = thumbSlot?.localURL {
                decodedThumbImage = await MinithumbnailImageDecoder.decodeAsync(
                    at: thumbURL,
                    maxPixelSize: 96
                )
            } else if let mini = document.minithumbnail?.jpegData {
                decodedThumbImage = await MinithumbnailImageDecoder.decodeDataAsync(
                    mini,
                    cacheKey: "insp-doc-\(document.fileId)"
                )
                if let thumbId = document.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 14)
                }
            }
        }
        .contextMenu {
            if let localURL {
                Button("Open", systemImage: "arrow.up.forward.app") {
                    NSWorkspace.shared.open(localURL)
                }
                Button("Quick Look", systemImage: "eye") {
                    MediaQuickLookCoordinator.shared.presentQuickLook(for: [localURL])
                }
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([localURL])
                }
            } else {
                Button("Download File", systemImage: "arrow.down.circle") {
                    store.downloadFile(fileId: document.fileId, priority: 28)
                }
            }
            Divider()
            Button("Show in Conversation", systemImage: "arrow.forward.circle") {
                Task { await store.jumpToMessage(message.id, in: message.chatId) }
            }
        }
    }
}

// MARK: - 1:1 `tdesktop` Rich Shared Link Row (`42×42pt` Thumbnail / Monogram + Title + 2-Line Excerpt + `#0A84FF` URL)

private struct InspectorSharedLinkRowView: View {
    let store: GramgramStore
    let router: WorkspaceSheetRouter
    let message: ChatMessage
    let resolvedURLString: String?

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var webPage: WebPagePreview? {
        if case .text(_, let preview) = message.content {
            return preview
        }
        return nil
    }

    private var cleanHostDomain: String {
        guard let raw = resolvedURLString, let url = URL(string: raw), let host = url.host, !host.isEmpty else {
            return ""
        }
        var stripped = host.lowercased()
        for prefix in ["www.", "m.", "vt.", "vm.", "tools."] where stripped.hasPrefix(prefix) {
            stripped = String(stripped.dropFirst(prefix.count))
        }
        let core = stripped.split(separator: ".").first.map(String.init) ?? stripped
        guard let first = core.first else { return host }
        if first.isNumber {
            return stripped
        }
        return String(first).uppercased() + core.dropFirst()
    }

    private var displayTitle: String {
        if let title = webPage?.title.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        if let site = webPage?.siteName.trimmingCharacters(in: .whitespacesAndNewlines), !site.isEmpty {
            return site
        }
        if let raw = resolvedURLString, raw.contains("t.me/call/") {
            return "Call Link"
        }
        if !cleanHostDomain.isEmpty {
            return cleanHostDomain
        }
        return message.senderName.isEmpty ? "Shared Link" : message.senderName
    }

    private var descriptionExcerpt: String? {
        if let summary = webPage?.summary.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            return summary
        }
        let rawText = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else { return nil }
        if let urlStr = resolvedURLString, rawText == urlStr {
            return nil
        }
        return rawText
    }

    private var monogramCharacter: String {
        let trimmed = displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        for scalar in trimmed {
            if scalar.isLetter || scalar.isNumber {
                return String(scalar).uppercased()
            }
        }
        return "L"
    }

    private var deterministicColorSlot: PeerColorSlot {
        var hash: UInt64 = 5381
        for byte in displayTitle.lowercased().utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return PeerColorSlot(rawValue: Int(hash % 7)) ?? .blue
    }

    var body: some View {
        let linkDisplay = resolvedURLString ?? webPage?.displayUrl ?? message.text

        Button {
            if let raw = resolvedURLString, let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
            } else {
                Task { await store.jumpToMessage(message.id, in: message.chatId) }
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                if let photo = webPage?.photo {
                    InspectorLinkPhotoSquareView(
                        store: store,
                        photo: photo,
                        fallbackLetter: monogramCharacter,
                        fallbackSlot: deterministicColorSlot
                    )
                } else {
                    monogramSquareView
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    if let excerpt = descriptionExcerpt {
                        Text(excerpt)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if !linkDisplay.isEmpty {
                        Text(linkDisplay)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                isHovered
                    ? Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04)
                    : Color.clear
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .contextMenu {
            if let raw = resolvedURLString {
                Button("Open Link", systemImage: "safari") {
                    if let url = URL(string: raw) {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("Copy Link", systemImage: "doc.on.doc") {
                    store.copyToPasteboard(raw)
                }
            }
            if let preview = webPage, !preview.summary.isEmpty && !preview.url.contains("/call/") {
                Button("Instant View", systemImage: "bolt.fill") {
                    router.present(.instantView(url: preview.url))
                }
            }
            Divider()
            Button("Show in Conversation", systemImage: "arrow.forward.circle") {
                Task { await store.jumpToMessage(message.id, in: message.chatId) }
            }
        }
    }

    private var monogramSquareView: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(inspectorPeerSlotLinearGradient(deterministicColorSlot))
            .frame(width: 42, height: 42)
            .overlay {
                Text(monogramCharacter)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
    }
}

private func inspectorPeerSlotLinearGradient(_ slot: PeerColorSlot) -> LinearGradient {
    let colors: [Color] = switch slot {
    case .red:
        [Color(red: 1.00, green: 0.44, blue: 0.38), Color(red: 0.90, green: 0.24, blue: 0.28)]
    case .orange:
        [Color(red: 1.00, green: 0.66, blue: 0.26), Color(red: 0.94, green: 0.45, blue: 0.14)]
    case .violet:
        [Color(red: 0.64, green: 0.46, blue: 0.98), Color(red: 0.45, green: 0.30, blue: 0.90)]
    case .green:
        [Color(red: 0.34, green: 0.84, blue: 0.46), Color(red: 0.18, green: 0.66, blue: 0.34)]
    case .cyan:
        [Color(red: 0.24, green: 0.80, blue: 0.88), Color(red: 0.14, green: 0.60, blue: 0.78)]
    case .blue:
        [Color(red: 0.26, green: 0.64, blue: 0.98), Color(red: 0.12, green: 0.46, blue: 0.92)]
    case .pink:
        [Color(red: 0.98, green: 0.44, blue: 0.72), Color(red: 0.88, green: 0.24, blue: 0.56)]
    }
    return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
}

private struct InspectorLinkPhotoSquareView: View {
    let store: GramgramStore
    let photo: PhotoAttachment
    let fallbackLetter: String
    let fallbackSlot: PeerColorSlot
    let previewSlot: FileTransferSlot?
    let bestSlot: FileTransferSlot?

    @State private var loadedImage: NSImage?

    init(
        store: GramgramStore,
        photo: PhotoAttachment,
        fallbackLetter: String,
        fallbackSlot: PeerColorSlot
    ) {
        self.store = store
        self.photo = photo
        self.fallbackLetter = fallbackLetter
        self.fallbackSlot = fallbackSlot
        self.previewSlot = photo.previewVariant.map { store.fileSlot(for: $0.fileId) }
        self.bestSlot = photo.bestDisplayVariant.map { store.fileSlot(for: $0.fileId) }
    }

    var body: some View {
        let resolvedURL = previewSlot?.localURL ?? bestSlot?.localURL

        ZStack {
            if let loadedImage {
                Image(nsImage: loadedImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 42, height: 42)
                    .clipShape(.rect(cornerRadius: 10))
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(inspectorPeerSlotLinearGradient(fallbackSlot))
                    .frame(width: 42, height: 42)
                    .overlay {
                        Text(fallbackLetter)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: 42, height: 42)
        .task(id: resolvedURL) {
            if let resolvedURL {
                loadedImage = await MinithumbnailImageDecoder.decodeAsync(
                    at: resolvedURL,
                    maxPixelSize: 112
                )
            } else {
                if let mini = photo.minithumbnail?.jpegData {
                    loadedImage = await MinithumbnailImageDecoder.decodeDataAsync(
                        mini,
                        cacheKey: "insp-link-\(photo.previewVariant?.fileId ?? 0)"
                    )
                }
                if let previewId = photo.previewVariant?.fileId {
                    store.downloadFile(fileId: previewId, priority: 18)
                } else if let bestId = photo.bestDisplayVariant?.fileId {
                    store.downloadFile(fileId: bestId, priority: 16)
                }
            }
        }
    }
}
