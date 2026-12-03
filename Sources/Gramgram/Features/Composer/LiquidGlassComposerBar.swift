import AppKit
import AVFoundation
import CoreLocation
import MapKit
import SwiftUI
import UniformTypeIdentifiers

/// Armed send modifier selected from the composer's `+` **Send Later** menu.
private enum ArmedSendDeliveryOption: Equatable {
    case standard
    case silent
    case whenOnline
    case scheduled(Date)

    var badgeLabel: String? {
        switch self {
        case .standard:
            return nil
        case .silent:
            return "Send Without Sound"
        case .whenOnline:
            return "Send When Online"
        case .scheduled(let date):
            return "Send \(date.formatted(date: .abbreviated, time: .shortened))"
        }
    }
}

/// Sub-page inside the Apple Messages `+` Liquid Glass popover card (`#100` Item 5 — ).
private enum PlusPopoverSubpage: Equatable {
    case root
    case music
    case location
    case contact
    case sendLater
    case messageEffects
}

/// Live `MKLocalSearch` place search item for sharing real venues/addresses (`0%` hardcoded city presets).
private struct MapSearchPlaceItem: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
}

/// Razor-sharp high-contrast Apple Messages + Telegram Desktop Liquid Glass composer bar wrapped in
/// `GlassEffectContainer`.
public struct LiquidGlassComposerBar: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter
    public var focusRequestTick: Int

    @FocusState private var isTextFieldFocused: Bool
    @State private var draftInput: String = ""
    @State private var voiceRecorder = VoiceRecorderController()
    @State private var isPlusPopoverPresented = false
    @State private var plusPopoverPage: PlusPopoverSubpage = .root
    @State private var customScheduleDate: Date = Date().addingTimeInterval(3600)
    @State private var armedDeliveryOption: ArmedSendDeliveryOption = .standard
    @State private var isEmojiPopoverPresented = false
    @State private var initialEmojiTab: EmojiGifTabMode = .emoji
    @State private var isSlashCommandsPinnedOpen = false
    @State private var mentionResults: [ContactUserItem] = []
    @State private var shortcodeResults: [AppleEmojiEntry] = []
    @State private var stickerSuggestions: [StickerItem] = []
    @State private var stickerSuggestionTask: Task<Void, Never>?
    @State private var sendPulseTrigger = 0
    @State private var emojiWinkTrigger = 0
    @State private var storeSyncDebounceTask: Task<Void, Never>?
    @State private var draftSaveTask: Task<Void, Never>?
    @State private var inlineGifDebounceTask: Task<Void, Never>?
    @State private var mentionSearchTask: Task<Void, Never>?
    @State private var lastTypingSentAt: Date = .distantPast

    // Location Subpage State
    @State private var locationSearchQuery: String = ""
    @State private var locationSearchResults: [MapSearchPlaceItem] = []
    @State private var locationSearchTask: Task<Void, Never>?
    @State private var locationLatitudeText: String = "10.7769"
    @State private var locationLongitudeText: String = "106.7009"
    @State private var locationVenueTitle: String = ""
    @State private var locationVenueAddress: String = ""
    @State private var locationCameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009),
            span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
        )
    )
    @State private var locationHelper = OneShotMacLocationFetcher()

    // Contact Subpage State
    @State private var contactSearchQuery: String = ""
    @State private var customContactFirstName: String = ""
    @State private var customContactLastName: String = ""
    @State private var customContactPhone: String = ""

    // Music Subpage State
    @State private var musicSearchQuery: String = ""
    @State private var musicTrackMessages: [ChatMessage] = []
    @State private var isLoadingMusicTracks = false
    @State private var musicSearchDebounceTask: Task<Void, Never>?
    @State private var previewingAudioFileId: Int32?
    @State private var musicPreviewPlayer: AVPlayer?
    @State private var pasteKeyMonitor: Any?
    @State private var slowModeShakeTrigger: Int = 0
    @State private var isFormatToolbarPinnedOpen: Bool = false
    @State private var hasActiveComposerSelection: Bool = false
    @State private var isInsertLinkCardVisible: Bool = false
    @State private var pendingLinkLabel: String = ""
    @State private var pendingLinkURL: String = ""
    @State private var pendingLinkSelectionRange: NSRange?
    @State private var linkPreviewDebounceTask: Task<Void, Never>?
    @State private var isRoundVideoRecorderPresented: Bool = false

    @Namespace private var composerGlassNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        focusRequestTick: Int = 0
    ) {
        self.store = store
        self.router = router
        self.focusRequestTick = focusRequestTick
    }

    private var hasTextToSend: Bool {
        !draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var composerPlaceholder: String {
        if let customPlaceholder = store.activeReplyKeyboard?.placeholder,
           !customPlaceholder.isEmpty {
            return customPlaceholder
        }
        if let dialog = store.selectedDialog {
            if dialog.kind == .channel {
                return "Broadcast"
            }
            if dialog.kind == .secretChat && dialog.secretChatState == .pending {
                return "Message (queued until online…)"
            }
        }
        return "Message"
    }

    private var activeInlineGifBotQuery: String? {
        let raw = draftInput
        let lowered = raw.lowercased()
        if lowered == "@gif" {
            return ""
        }
        if lowered.hasPrefix("@gif ") {
            return String(raw.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private var activeGroupMentionToken: String? {
        guard let dialog = store.selectedDialog,
              dialog.kind.isGroupOrChannel && dialog.kind != .channel,
              activeInlineGifBotQuery == nil else {
            return nil
        }
        let raw = draftInput
        guard !raw.isEmpty, let atIdx = raw.lastIndex(of: "@") else { return nil }
        if atIdx > raw.startIndex {
            let prevChar = raw[raw.index(before: atIdx)]
            if !prevChar.isWhitespace && prevChar != "\n" {
                return nil
            }
        }
        let afterAt = String(raw[raw.index(after: atIdx)...])
        if afterAt.contains(where: \.isWhitespace) || afterAt.count > 32 {
            return nil
        }
        return afterAt
    }

    private var matchingBotCommands: [BotCommandSummary] {
        let allCommands = store.activePeerFullInfo?.botCommands ?? []
        guard !allCommands.isEmpty else { return [] }

        let raw = draftInput
        if raw.hasPrefix("/") && !raw.contains(" ") && !raw.contains("\n") {
            let typed = String(raw.dropFirst()).lowercased()
            if typed.isEmpty {
                return allCommands
            }
            return allCommands.filter {
                $0.command.lowercased().hasPrefix(typed) || $0.summary.lowercased().contains(typed)
            }
        }
        return isSlashCommandsPinnedOpen ? allCommands : []
    }

    public var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                if store.isSelectingMessages {
                    multiSelectBatchToolbar
                        .glassEffectID("composer-multiselect-bar", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                } else if let dialog = store.selectedDialog, dialog.kind == .channel && !dialog.canSendMessages {
                    broadcastChannelSubscriberBar(for: dialog)
                        .glassEffectID("composer-channel-subscriber-bar", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                } else if let dialog = store.selectedDialog, !dialog.isMember && !dialog.canSendMessages {
                    unjoinedGroupBottomBar(for: dialog)
                        .glassEffectID("composer-join-group-bar", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                } else if let dialog = store.selectedDialog, dialog.kind == .secretChat && dialog.secretChatState == .closed {
                    closedSecretChatBottomBar(for: dialog)
                        .glassEffectID("composer-closed-secret-bar", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                } else if let dialog = store.selectedDialog, !dialog.canSendMessages {
                    restrictedGroupNoticeBar
                        .glassEffectID("composer-restricted-bar", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                } else if let closedTopic = activeClosedForumTopicLockedForUser {
                    closedForumTopicNoticeBar(topicName: closedTopic.name)
                        .glassEffectID("composer-closed-topic-bar", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                } else {
                    interactiveComposerStack
                }
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
        .onAppear {
            if draftInput != store.composerText {
                draftInput = store.composerText
            }
            installClipboardPasteMonitorIfNeeded()
            if !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                DispatchQueue.main.async {
                    isTextFieldFocused = true
                }
            }
        }
        .onDisappear {
            if let monitor = pasteKeyMonitor {
                NSEvent.removeMonitor(monitor)
                pasteKeyMonitor = nil
            }
        }
        .onChange(of: focusRequestTick) { _, _ in
            if !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                isTextFieldFocused = true
            }
        }
        .onChange(of: store.composerText) { _, externalText in
            if draftInput != externalText {
                storeSyncDebounceTask?.cancel()
                draftInput = externalText
            }
        }
        .onChange(of: draftInput) { _, newValue in
            handleLocalDraftChanged(newValue)
        }
        .onChange(of: store.selectedChatId) { _, newChatId in
            storeSyncDebounceTask?.cancel()
            linkPreviewDebounceTask?.cancel()
            draftInput = store.composerText
            armedDeliveryOption = .standard
            isSlashCommandsPinnedOpen = false
            isInsertLinkCardVisible = false
            hasActiveComposerSelection = false
            store.composerLinkPreview = nil
            mentionResults = []
            if !draftInput.isEmpty {
                let initialDraft = draftInput
                linkPreviewDebounceTask = Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    await store.refreshComposerLinkPreview(for: initialDraft)
                }
            }
            if newChatId != nil && !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                DispatchQueue.main.async {
                    isTextFieldFocused = true
                }
            }
        }
        .task(id: isTextFieldFocused) {
            guard isTextFieldFocused else {
                hasActiveComposerSelection = false
                return
            }
            while !Task.isCancelled && isTextFieldFocused {
                if let tv = NSApp.keyWindow?.firstResponder as? NSTextView {
                    let hasSel = tv.selectedRange().length > 0
                    if hasActiveComposerSelection != hasSel {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            hasActiveComposerSelection = hasSel
                        }
                    }
                } else if hasActiveComposerSelection {
                    hasActiveComposerSelection = false
                }
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }

    // MARK: - Standard Interactive Composer Stack

    @ViewBuilder
    private var interactiveComposerStack: some View {
        if case .failed(let micError) = voiceRecorder.state {
            microphoneErrorBanner(micError)
        }

        if armedDeliveryOption != .standard || store.composerSendWithSpoiler {
            armedSendModifiersStrip
        }

        if store.editingMessageId != nil || store.activeReplyTarget != nil {
            contextHeaderBanner
                .glassEffectID("composer-context-banner", in: composerGlassNamespace)
                .glassEffectTransition(.matchedGeometry)
        }

        if let lpState = store.composerLinkPreview, !lpState.isDisabled {
            ComposerLinkPreviewBannerView(store: store, state: lpState)
                .glassEffectID("composer-link-preview-banner", in: composerGlassNamespace)
                .glassEffectTransition(.materialize)
        }

        if isInsertLinkCardVisible {
            ComposerInsertLinkCard(
                linkLabel: $pendingLinkLabel,
                linkURL: $pendingLinkURL,
                onConfirm: {
                    commitInsertComposerLink()
                },
                onCancel: {
                    isInsertLinkCardVisible = false
                    isTextFieldFocused = true
                }
            )
            .glassEffectID("composer-insert-link-card", in: composerGlassNamespace)
            .glassEffectTransition(.materialize)
        } else if isFormatToolbarPinnedOpen || hasActiveComposerSelection {
            ComposerFormatToolbarStrip(
                onApplyFormat: { kind in
                    applyComposerRichFormat(kind)
                },
                onClose: {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        isFormatToolbarPinnedOpen = false
                        hasActiveComposerSelection = false
                    }
                }
            )
            .glassEffectID("composer-rich-format-strip", in: composerGlassNamespace)
            .glassEffectTransition(.materialize)
        }

        if !shortcodeResults.isEmpty {
            EmojiShortcodeStrip(entries: shortcodeResults) { entry in
                pickShortcodeEmoji(entry)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        } else if !stickerSuggestions.isEmpty {
            StickerSuggestionStrip(store: store, stickers: stickerSuggestions) { sticker in
                sendSuggestedSticker(sticker)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }

        if !matchingBotCommands.isEmpty {
            botSlashCommandAutocompleteCard(commands: matchingBotCommands)
                .glassEffectID("composer-slash-commands", in: composerGlassNamespace)
                .glassEffectTransition(.materialize)
        } else if !mentionResults.isEmpty && activeGroupMentionToken != nil {
            groupMentionAutocompleteCard(members: mentionResults)
                .glassEffectID("composer-mention-picker", in: composerGlassNamespace)
                .glassEffectTransition(.materialize)
        } else if let inlineQuery = activeInlineGifBotQuery {
            inlineGifBotStrip(query: inlineQuery)
                .glassEffectID("composer-inline-gif-strip", in: composerGlassNamespace)
                .glassEffectTransition(.materialize)
        } else if let botSession = store.composerInlineBotSession,
                  GramgramStore.parseInlineBotInvocation(from: draftInput) != nil
        {
            ComposerInlineBotResultsCardView(
                store: store,
                session: botSession,
                onSelectResult: { picked in
                    guard let cid = store.selectedChatId else { return }
                    let qId = botSession.queryId
                    storeSyncDebounceTask?.cancel()
                    draftInput = ""
                    store.composerText = ""
                    store.clearComposerInlineBotSession()
                    Task {
                        await store.sendComposerInlineBotResult(
                            queryId: qId,
                            resultId: picked.id,
                            chatId: cid
                        )
                    }
                }
            )
            .glassEffectID("composer-general-inline-bot", in: composerGlassNamespace)
            .glassEffectTransition(.materialize)
        }

        if isRoundVideoRecorderPresented, let chatId = store.selectedChatId {
            RoundVideoRecorderBarView(
                store: store,
                chatId: chatId,
                onFinish: {
                    isRoundVideoRecorderPresented = false
                    isTextFieldFocused = true
                }
            )
            .glassEffectID("composer-video-note-bar", in: composerGlassNamespace)
            .glassEffectTransition(.matchedGeometry)
        } else if voiceRecorder.isRecording || voiceRecorder.state == .requestingPermission {
            VoiceRecordingComposerBarView(
                store: store,
                recorder: voiceRecorder,
                onCancel: {
                    isTextFieldFocused = true
                }
            )
            .glassEffectID("composer-voice-bar", in: composerGlassNamespace)
            .glassEffectTransition(.matchedGeometry)
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                attachmentPlusPopoverButton

                if let dialog = store.selectedDialog, showsBotMenuCapsule(for: dialog) {
                    botLeadingMenuCapsuleButton(for: dialog)
                }

                inputCapsuleWithInlineAction

                emojiPickerTriggerButton
            }

            if let replyKeyboard = store.activeReplyKeyboard,
               !replyKeyboard.rows.isEmpty,
               store.isReplyKeyboardExpanded {
                botReplyKeyboardGrid(replyKeyboard)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - Leading Bot `Menu` Pill (`#100` Item 3 — & )

    private func showsBotMenuCapsule(for dialog: DialogSummary) -> Bool {
        guard dialog.kind == .bot else { return false }
        let fullInfo = store.activePeerFullInfo
        return dialog.botMenuButton != nil
            || fullInfo?.botMenuButton != nil
            || dialog.hasMainWebApp
            || (fullInfo?.hasMainWebApp == true)
            || !(fullInfo?.botCommands ?? []).isEmpty
    }

    private func botLeadingMenuCapsuleButton(for dialog: DialogSummary) -> some View {
        let fullInfo = store.activePeerFullInfo
        let menuInfo = dialog.botMenuButton ?? fullInfo?.botMenuButton
        let menuURL = menuInfo?.url?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasWebAppURL = (menuURL != nil && !(menuURL ?? "").isEmpty)
        let hasCommands = !(fullInfo?.botCommands ?? []).isEmpty
        let opensMainWebApp = !hasWebAppURL && !hasCommands && (dialog.hasMainWebApp || fullInfo?.hasMainWebApp == true)
        let rawTitle = (menuInfo?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let buttonTitle = rawTitle.isEmpty ? (opensMainWebApp ? "Open" : "Menu") : rawTitle
        let iconName = (hasWebAppURL || opensMainWebApp) ? "macwindow" : (isSlashCommandsPinnedOpen ? "xmark" : "line.3.horizontal")

        return Button {
            if let menuURL, !menuURL.isEmpty {
                let isDark = (colorScheme == .dark)
                Task {
                    await store.launchBotWebApp(
                        chatId: dialog.id,
                        botUserId: dialog.peerId,
                        rawURL: menuURL,
                        isDark: isDark
                    )
                }
            } else if opensMainWebApp {
                let isDark = (colorScheme == .dark)
                Task {
                    await store.launchBotWebApp(
                        chatId: dialog.id,
                        botUserId: dialog.peerId,
                        isDark: isDark
                    )
                }
            } else {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    isSlashCommandsPinnedOpen.toggle()
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: iconName)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(buttonTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            tint: GramgramPalette.iMessageBlue,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .glassEffectID("composer-bot-menu-pill", in: composerGlassNamespace)
        .help((hasWebAppURL || opensMainWebApp) ? "Open \(dialog.title) Mini App" : "Bot Commands Menu")
    }

    // MARK: - Symmetrical 2-Button Broadcast Channel `Mute` & `Discussion` Liquid Glass Bar

    @ViewBuilder
    private func broadcastChannelSubscriberBar(for dialog: DialogSummary) -> some View {
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)
        let hasDiscussion = dialog.hasLinkedDiscussion
            || (dialog.linkedDiscussionChatId ?? 0) != 0
            || (store.activePeerFullInfo?.linkedChatId ?? 0) != 0

        if !dialog.isMember {
            let needsApproval = store.requiresJoinApproval(for: dialog.id)
            Button {
                Task { await store.joinActiveChat() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: needsApproval ? "person.crop.circle.badge.clock" : "plus.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(needsApproval ? "Request to Join Channel" : "Join Channel")
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(GramgramPalette.iMessageBlue)
            .focusEffectDisabled()
        } else {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        Task { await store.toggleMuteDialog(dialog.id) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: dialog.isMuted ? "bell.fill" : "bell.slash.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text(dialog.isMuted ? "Unmute" : "Mute")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(chromeFg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .adaptiveFunctionalGlass(
                        in: Capsule(),
                        variant: .regular,
                        interactive: true,
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )

                    Button {
                        Task { await store.openChannelDiscussion(for: dialog.id) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(hasDiscussion ? GramgramPalette.iMessageBlue : chromeFg)
                            Text("Discussion")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(chromeFg)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .adaptiveFunctionalGlass(
                        in: Capsule(),
                        variant: .regular,
                        interactive: true,
                        tint: hasDiscussion ? GramgramPalette.iMessageBlue.opacity(0.18) : nil,
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )
                }
            }
        }
    }

    private func unjoinedGroupBottomBar(for dialog: DialogSummary) -> some View {
        let needsApproval = store.requiresJoinApproval(for: dialog.id)
        let ctaLabel: String = if needsApproval {
            dialog.kind == .channel ? "Request to Join Channel" : "Request to Join Group"
        } else {
            dialog.kind == .channel ? "Join Channel" : "Join Group"
        }
        return Button {
            Task { await store.joinActiveChat() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: needsApproval ? "person.crop.circle.badge.clock" : "person.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                Text(ctaLabel)
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .tint(GramgramPalette.iMessageBlue)
        .focusEffectDisabled()
    }

    private func closedSecretChatBottomBar(for dialog: DialogSummary) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.slash.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            Text("Secret chat cancelled")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                Task {
                    await store.clearChatHistory(dialog.id, removeFromChatList: true, revoke: false)
                }
            } label: {
                Text("Delete Chat")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.destructive)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glass)
            .focusEffectDisabled()

            if dialog.peerId != 0 {
                Button {
                    Task {
                        await store.startSecretChat(withUserId: dialog.peerId, forceCreateNew: true)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("New Secret Chat")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .focusEffectDisabled()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private var activeClosedForumTopicLockedForUser: ForumTopicSummary? {
        guard let dialog = store.selectedDialog,
              dialog.isForum,
              let topicId = store.selectedForumTopicId,
              let topic = store.activeForumTopics.first(where: { $0.id == topicId }),
              topic.isClosed,
              !store.effectivePermissions(for: dialog.id).canManageTopics
        else {
            return nil
        }
        return topic
    }

    private func closedForumTopicNoticeBar(topicName: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            Text("Topic \"\(topicName)\" is closed")
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private var restrictedGroupNoticeBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            Text("Sending messages is restricted in this group")
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Bot `/` Command Autocomplete, Persistent `ReplyKeyboardMarkup` & `@mention` Picker

    private func botSlashCommandAutocompleteCard(commands: [BotCommandSummary]) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(commands.prefix(10)) { cmd in
                    Button {
                        isSlashCommandsPinnedOpen = false
                        let slashCmd = cmd.command.hasPrefix("/") ? cmd.command : "/\(cmd.command)"
                        if store.selectedDialog?.kind == .bot {
                            draftInput = ""
                            store.composerText = ""
                            if let chatId = store.selectedChatId {
                                Task { await store.sendText(slashCmd, chatId: chatId) }
                            }
                        } else {
                            let inserted = "\(slashCmd) "
                            draftInput = inserted
                            store.composerText = inserted
                            isTextFieldFocused = true
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Text(cmd.command.hasPrefix("/") ? cmd.command : "/\(cmd.command)")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(GramgramPalette.iMessageBlue)

                            Text(cmd.summary)
                                .font(.system(size: 12))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .lineLimit(1)

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
            .padding(6)
        }
        .frame(maxHeight: 184)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 14),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private func groupMentionAutocompleteCard(members: [ContactUserItem]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(members.prefix(7)) { member in
                    let avatarURL = member.avatarFileId.flatMap { store.fileURL(for: $0) }
                    Button {
                        applySelectedMention(member)
                    } label: {
                        HStack(spacing: 8) {
                            PeerAvatarView(
                                peerID: member.id,
                                title: member.fullName,
                                avatarURL: avatarURL,
                                size: 24,
                                overridePalette: TelegramPeerColor(slot: member.colorSlot),
                                isDecorative: true
                            )

                            Text(member.fullName)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                                .lineLimit(1)

                            if !member.username.isEmpty {
                                Text("@\(member.username)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
            .padding(6)
        }
        .frame(maxHeight: 180)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 14),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private func applySelectedMention(_ member: ContactUserItem) {
        let replacement = member.username.isEmpty ? "\(member.firstName) " : "@\(member.username) "
        if let atIdx = draftInput.lastIndex(of: "@") {
            draftInput.replaceSubrange(atIdx..<draftInput.endIndex, with: replacement)
        } else {
            draftInput += replacement
        }
        store.composerText = draftInput
        mentionResults = []
        isTextFieldFocused = true
    }

    private func botReplyKeyboardGrid(_ markup: ReplyKeyboardMarkup) -> some View {
        GlassEffectContainer(spacing: 5) {
            VStack(spacing: 5) {
                ForEach(Array(markup.rows.prefix(5).enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 5) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, buttonLabel in
                            Button {
                                Task { await store.sendReplyKeyboardButton(buttonLabel) }
                            } label: {
                                Text(buttonLabel)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesBotInlineGlassButton(cornerRadius: 10)
                        }
                    }
                }
            }
        }
        .padding(6)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 14),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Multi-Select Batch Action Bar

    private var multiSelectBatchToolbar: some View {
        let selectedIds = store.selectedMessageIds
        let selectedMessages = store.activeMessages.filter { selectedIds.contains($0.id) }
        let downloadableMessages = selectedMessages.filter { GramgramStore.primaryDownloadableFileInfo(for: $0) != nil }
        let photoOnlyMessages = selectedMessages.filter {
            GramgramStore.primaryDownloadableFileInfo(for: $0)?.isPhoto == true
        }
        // Explicitly requested: Copy Image is ONLY enabled when exactly 1 photo is selected (turns off when >= 2 selected.)
        let canCopySingleImage = (selectedMessages.count == 1 && photoOnlyMessages.count == 1)

        return HStack(spacing: 10) {
            Text("\(selectedIds.count) Selected")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))

            Spacer()

            if canCopySingleImage, let singlePhotoMsg = photoOnlyMessages.first {
                Button {
                    store.endSelectingMessages()
                    Task { await store.copySingleSelectedPhoto(singlePhotoMsg) }
                } label: {
                    Label("Copy Image", systemImage: "photo.on.rectangle")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .focusEffectDisabled()
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }

            if !downloadableMessages.isEmpty {
                Button {
                    let batch = downloadableMessages
                    store.endSelectingMessages()
                    Task { await store.downloadSelectedMessageFiles(batch) }
                } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .focusEffectDisabled()
                .help("Download all selected files")

                Button {
                    let batch = downloadableMessages
                    store.endSelectingMessages()
                    Task { await store.saveSelectedMessagesToDownloads(batch) }
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .focusEffectDisabled()
                .help("Save selected photos and files to Downloads")
            }

            if selectedMessages.contains(where: { !$0.text.isEmpty }) {
                Button {
                    let combinedText = selectedMessages
                        .map(\.text)
                        .filter { !$0.isEmpty }
                        .joined(separator: "\n\n")
                    if !combinedText.isEmpty {
                        store.copyToPasteboard(combinedText)
                    }
                    store.endSelectingMessages()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .focusEffectDisabled()
            }

            Button {
                let toForward = selectedMessages
                store.endSelectingMessages()
                store.beginForwarding(toForward)
            } label: {
                Label("Forward", systemImage: "arrowshape.turn.up.right")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .focusEffectDisabled()
            .disabled(selectedMessages.isEmpty)

            let canRevokeSelected = !selectedMessages.isEmpty && selectedMessages.allSatisfy(\.canBeDeletedForAllUsers)
            if canRevokeSelected {
                Menu {
                    Button(role: .destructive) {
                        if let chatId = store.selectedChatId {
                            let ids = Array(selectedIds)
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.endSelectingMessages()
                            }
                            Task { await store.deleteMessages(chatId: chatId, messageIds: ids, revoke: true) }
                        }
                    } label: {
                        Label("Unsend for Everyone", systemImage: "arrow.uturn.backward.circle")
                    }

                    Button(role: .destructive) {
                        if let chatId = store.selectedChatId {
                            let ids = Array(selectedIds)
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                store.endSelectingMessages()
                            }
                            Task { await store.deleteMessages(chatId: chatId, messageIds: ids, revoke: false) }
                        }
                    } label: {
                        Label("Delete Only for Me", systemImage: "trash")
                    }
                } label: {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .tint(GramgramPalette.destructive)
                .controlSize(.small)
                .focusEffectDisabled()
                .disabled(selectedIds.isEmpty)
            } else {
                Button(role: .destructive) {
                    if let chatId = store.selectedChatId {
                        let ids = Array(selectedIds)
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            store.endSelectingMessages()
                        }
                        Task { await store.deleteMessages(chatId: chatId, messageIds: ids, revoke: false) }
                    }
                } label: {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.glass)
                .tint(GramgramPalette.destructive)
                .controlSize(.small)
                .focusEffectDisabled()
                .disabled(selectedIds.isEmpty)
            }

            Button("Done") {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.endSelectingMessages()
                }
            }
            .buttonStyle(.glassProminent)
            .tint(GramgramPalette.iMessageBlue)
            .controlSize(.small)
            .focusEffectDisabled()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Armed Send Later / Silent / Spoiler Chips

    private var armedSendModifiersStrip: some View {
        HStack(spacing: 6) {
            if let label = armedDeliveryOption.badgeLabel {
                HStack(spacing: 4) {
                    Image(systemName: armedDeliveryOption == .silent ? "bell.slash.fill" : (armedDeliveryOption == .whenOnline ? "person.wave.2.fill" : "clock.fill"))
                        .font(.system(size: 10, weight: .bold))
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                    Button {
                        armedDeliveryOption = .standard
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(red: 0.20, green: 0.68, blue: 0.90)))
            }

            if store.composerSendWithSpoiler {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .bold))
                    Text("Spoiler Effect")
                        .font(.system(size: 11, weight: .semibold))
                    Button {
                        store.composerSendWithSpoiler = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
                .foregroundStyle(.black.opacity(0.88))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(red: 1.0, green: 0.84, blue: 0.04)))
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Morphing Reply / Edit Context Banner

    private var contextHeaderBanner: some View {
        let isEditing = store.editingMessageId != nil
        let editingMessage: ChatMessage? = if let editId = store.editingMessageId {
            store.activeMessages.first(where: { $0.id == editId })
        } else {
            nil
        }
        let canReplaceEditedMedia: Bool = if let editingMessage {
            switch editingMessage.content {
            case .photo, .video, .document, .audio, .animation:
                true
            default:
                false
            }
        } else {
            false
        }
        let title: String = if isEditing {
            "Editing Message"
        } else if let extTitle = store.activeReplyTarget?.externalSourceChatTitle {
            "Replying to \(store.activeReplyTarget?.senderName ?? "Message") in \(extTitle)"
        } else if store.activeReplyTarget?.quoteText != nil {
            "Quoting \(store.activeReplyTarget?.senderName ?? "Message")"
        } else {
            "Replying to \(store.activeReplyTarget?.senderName ?? "Message")"
        }
        let subtitle = isEditing
            ? "Return to save · Esc to cancel"
            : (store.activeReplyTarget?.quoteText ?? store.activeReplyTarget?.excerpt ?? "")

        let replyThumbSlot = store.activeReplyTarget?.thumbnailFileId.map { store.fileSlot(for: $0) }
        let replyThumbURL = replyThumbSlot?.localURL ?? store.fileURL(for: store.activeReplyTarget?.thumbnailFileId)

        return HStack(spacing: GramgramSpacing.xs) {
            Button {
                if let reply = store.activeReplyTarget {
                    Task { await store.jumpToMessage(reply.messageId, in: reply.chatId) }
                } else if let editId = store.editingMessageId {
                    Task { await store.jumpToMessage(editId, in: store.selectedChatId) }
                }
            } label: {
                HStack(spacing: GramgramSpacing.xs) {
                    Capsule()
                        .fill(GramgramPalette.iMessageBlue)
                        .frame(width: 2.5, height: 26)

                    if !isEditing,
                       let replyThumbURL,
                       let nsImg = MinithumbnailImageDecoder.cachedImage(at: replyThumbURL, maxPixelSize: 64) ?? NSImage(contentsOf: replyThumbURL)
                    {
                        Image(nsImage: nsImg)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 26, height: 26)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(GramgramTypography.sectionLabel)
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .lineLimit(1)

                        Text(subtitle)
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()

            if canReplaceEditedMedia, let editId = store.editingMessageId, let chatId = store.selectedChatId {
                Button {
                    pickReplacementMediaForEditing(chatId: chatId, messageId: editId)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Replace Media")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help("Replace photo, video, or file in this message")
            }

            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.cancelTransientInteraction()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13.5))
                    .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .help("Cancel")
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, 6)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 14),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Live `@gif` Inline Bot Strip

    private func inlineGifBotStrip(query: String) -> some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "photo.badge.play")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)

                Text(query.isEmpty ? "Live @gif — type an emoji or keyword…" : "Live @gif results for \"\(query)\"")
                    .font(GramgramTypography.sectionLabel)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                if store.isSearchingInlineGifs {
                    ProgressView()
                        .controlSize(.mini)
                }
            }

            if !store.inlineGifResults.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: GramgramSpacing.xs) {
                        ForEach(store.inlineGifResults.prefix(16)) { result in
                            InlineGifStripCellView(
                                store: store,
                                result: result,
                                onSelect: {
                                    storeSyncDebounceTask?.cancel()
                                    draftInput = ""
                                    store.composerText = ""
                                    if let chatId = store.selectedChatId {
                                        store.saveDraft(for: chatId, text: "", replyToMessageId: nil)
                                    }
                                    Task { await store.sendInlineGif(result) }
                                }
                            )
                        }
                    }
                }
            }
        }
        .padding(GramgramSpacing.sm)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 14),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private func microphoneErrorBanner(_ message: String) -> some View {
        HStack(spacing: GramgramSpacing.xs) {
            Image(systemName: "mic.slash.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GramgramPalette.destructive)

            Text(message)
                .font(GramgramTypography.captionMeta)
                .foregroundStyle(GramgramPalette.primaryLabel)
                .lineLimit(2)

            Spacer()

            Button("Dismiss", systemImage: "xmark") {
                voiceRecorder.clearError()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .foregroundStyle(GramgramPalette.secondaryLabel)
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, GramgramSpacing.xs)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 12),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Complete `+` Liquid Glass Attachment Popover (`#100` Item 5 — )

    private var attachmentPlusPopoverButton: some View {
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)

        return Button {
            plusPopoverPage = .root
            isPlusPopoverPresented.toggle()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 15.5, weight: .medium))
                .rotationEffect(.degrees(isPlusPopoverPresented ? 45 : 0))
                .foregroundStyle(isPlusPopoverPresented ? GramgramPalette.iMessageBlue : chromeFg)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .adaptiveFunctionalGlass(
            in: Circle(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .glassEffectID("composer-attach-trigger", in: composerGlassNamespace)
        .help("Photos, Files, Music, Poll, Location, Contact, Stickers, #images, Send Later & Effects")
        .accessibilityLabel("Open composer attachment and effects menu")
        .popover(isPresented: $isPlusPopoverPresented, arrowEdge: .bottom) {
            plusPopoverCardContent
        }
    }

    @ViewBuilder
    private var plusPopoverCardContent: some View {
        let popoverWidth: CGFloat = switch plusPopoverPage {
        case .music: 312
        case .location, .contact: 284
        case .root, .sendLater, .messageEffects: 236
        }

        let perms = store.selectedChatId.map { store.effectivePermissions(for: $0) } ?? EffectivePeerPermissions()
        let canMedia = perms.canSendPhotos || perms.canSendVideos

        VStack(alignment: .leading, spacing: 3) {
            switch plusPopoverPage {
            case .root:
                PlusMenuRowButton(title: "Photos & Videos", isRestricted: !canMedia) {
                    ApplePhotosFlowerBadgeIcon()
                } action: {
                    guard canMedia else { return }
                    isPlusPopoverPresented = false
                    DispatchQueue.main.async {
                        pickMediaForPreSendEditor()
                    }
                }

                PlusMenuRowButton(title: "Document / File", isRestricted: !perms.canSendDocuments) {
                    Circle()
                        .fill(GramgramPalette.iMessageBlue)
                        .frame(width: 28, height: 28)
                        .overlay {
                            Image(systemName: "doc.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                } action: {
                    guard perms.canSendDocuments else { return }
                    isPlusPopoverPresented = false
                    DispatchQueue.main.async {
                        pickFilesToSendDirectly()
                    }
                }

                PlusMenuRowButton(title: "Music", isRestricted: !perms.canSendAudios) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 1.0, green: 0.36, blue: 0.52), Color(red: 0.96, green: 0.18, blue: 0.38)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                } action: {
                    guard perms.canSendAudios else { return }
                    musicSearchQuery = ""
                    loadMusicTracks(query: "")
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        plusPopoverPage = .music
                    }
                }

                if let chatId = store.selectedChatId {
                    PlusMenuRowButton(title: "Poll", isRestricted: !perms.canSendPolls) {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 1.0, green: 0.68, blue: 0.14), Color(red: 1.0, green: 0.56, blue: 0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 28, height: 28)
                            .overlay {
                                Image(systemName: "chart.bar.fill")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                    } action: {
                        guard perms.canSendPolls else { return }
                        isPlusPopoverPresented = false
                        router.present(.createPoll(chatId: chatId))
                    }
                }

                if let chatId = store.selectedChatId {
                    PlusMenuRowButton(title: "Checklist", isRestricted: !perms.canSendOtherMessages || store.selectedDialog?.kind == .secretChat) {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.36, green: 0.80, blue: 0.62), Color(red: 0.18, green: 0.66, blue: 0.48)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 28, height: 28)
                            .overlay {
                                Image(systemName: "checklist")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                    } action: {
                        guard perms.canSendOtherMessages, store.selectedDialog?.kind != .secretChat else { return }
                        isPlusPopoverPresented = false
                        router.present(.createChecklist(chatId: chatId))
                    }
                }

                PlusMenuRowButton(title: "Location", isRestricted: !perms.canSendBasicMessages) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.22, green: 0.84, blue: 0.44), Color(red: 0.14, green: 0.68, blue: 0.34)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 28, height: 28)
                        .overlay {
                            Image(systemName: "location.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        }
                } action: {
                    guard perms.canSendBasicMessages else { return }
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        plusPopoverPage = .location
                    }
                }

                PlusMenuRowButton(title: "Contact", isRestricted: !perms.canSendBasicMessages) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.42, green: 0.48, blue: 0.96), Color(red: 0.30, green: 0.36, blue: 0.88)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 28, height: 28)
                        .overlay {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                } action: {
                    guard perms.canSendBasicMessages else { return }
                    if store.contacts.isEmpty {
                        Task { await store.loadContacts() }
                    }
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        plusPopoverPage = .contact
                    }
                }

                PlusMenuRowButton(title: "Stickers", isRestricted: !perms.canSendOtherMessages) {
                    AppleStickersPeelBadgeIcon()
                } action: {
                    guard perms.canSendOtherMessages else { return }
                    isPlusPopoverPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        initialEmojiTab = .stickers
                        isEmojiPopoverPresented = true
                    }
                }

                PlusMenuRowButton(title: "#images", isRestricted: !perms.canSendOtherMessages) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 1.0, green: 0.34, blue: 0.48), Color(red: 1.0, green: 0.18, blue: 0.36)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                        .overlay {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        }
                } action: {
                    guard perms.canSendOtherMessages else { return }
                    isPlusPopoverPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        initialEmojiTab = .gifs
                        isEmojiPopoverPresented = true
                    }
                }

                PlusMenuRowButton(title: "Send Later") {
                    AppleSendLaterClockBadgeIcon()
                } action: {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        customScheduleDate = Date().addingTimeInterval(3600)
                        plusPopoverPage = .sendLater
                    }
                }

                if let chatId = store.selectedChatId, store.selectedDialog?.hasScheduledMessages == true {
                    PlusMenuRowButton(title: "Scheduled Queue") {
                        Circle()
                            .fill(Color(red: 0.20, green: 0.68, blue: 0.92))
                            .frame(width: 28, height: 28)
                            .overlay {
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                    } action: {
                        isPlusPopoverPresented = false
                        store.scheduledMessagesSheetChatId = chatId
                    }
                }

                PlusMenuRowButton(title: "Message Effects") {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 1.0, green: 0.86, blue: 0.18), Color(red: 1.0, green: 0.72, blue: 0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 28, height: 28)
                        .overlay {
                            Image(systemName: "sparkles")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                } action: {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        plusPopoverPage = .messageEffects
                    }
                }

            case .music:
                musicSubpageContent

            case .location:
                locationSubpageContent

            case .contact:
                contactSubpageContent

            case .sendLater:
                sendLaterSubpageContent

            case .messageEffects:
                messageEffectsSubpageContent
            }
        }
        .padding(8)
        .frame(width: popoverWidth)
        .onDisappear {
            stopMusicPreview()
        }
    }

    // MARK: - `+` Music Subpage (`Choose from files…` + `Your chats` Audio Search & Preview)

    private var musicSubpageContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    stopMusicPreview()
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        plusPopoverPage = .root
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("Music")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Cancel") {
                    stopMusicPreview()
                    isPlusPopoverPresented = false
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .focusEffectDisabled()
            }
            .padding(.horizontal, 2)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                TextField("Search", text: $musicSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .onChange(of: musicSearchQuery) { _, updated in
                        musicSearchDebounceTask?.cancel()
                        musicSearchDebounceTask = Task {
                            try? await Task.sleep(for: .milliseconds(200))
                            guard !Task.isCancelled else { return }
                            loadMusicTracks(query: updated)
                        }
                    }

                if !musicSearchQuery.isEmpty {
                    Button {
                        musicSearchQuery = ""
                        loadMusicTracks(query: "")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )

            Button {
                stopMusicPreview()
                isPlusPopoverPresented = false
                DispatchQueue.main.async {
                    pickAudioFilesToSend()
                }
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(GramgramPalette.iMessageBlue.opacity(0.16))
                        .frame(width: 34, height: 34)
                        .overlay {
                            Image(systemName: "doc.badge.plus")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                        }

                    Text("Choose from files…")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()

            HStack {
                Text("Your chats")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Spacer()

                if isLoadingMusicTracks {
                    ProgressView()
                        .controlSize(.mini)
                }
            }
            .padding(.horizontal, 4)

            if musicTrackMessages.isEmpty && !isLoadingMusicTracks {
                VStack(spacing: 4) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                    Text("No audio tracks found in chats")
                        .font(.system(size: 12))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(musicTrackMessages) { msg in
                            if case .audio(let audio, _) = msg.content {
                                musicChatTrackRow(audio: audio)
                            }
                        }
                    }
                }
                .frame(maxHeight: 224)
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func musicChatTrackRow(audio: AudioAttachment) -> some View {
        let slot = store.fileSlot(for: audio.fileId)
        let localURL = slot.localURL
        let isPlayingThis = (previewingAudioFileId == audio.fileId)
        let rawTitle = audio.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = rawTitle.isEmpty ? (audio.fileName.isEmpty ? "Audio Track" : audio.fileName) : rawTitle
        let performer = audio.performer.trimmingCharacters(in: .whitespacesAndNewlines)
        let mins = max(0, audio.durationSeconds) / 60
        let secs = max(0, audio.durationSeconds) % 60
        let durationStr = String(format: "%02d:%02d", mins, secs)
        let sizeStr = MediaCompactByteFormatter.string(fromByteCount: audio.byteSize)
        let subtitle = performer.isEmpty ? "\(durationStr) · \(sizeStr)" : "\(performer) · \(durationStr) · \(sizeStr)"

        return HStack(spacing: 10) {
            Button {
                toggleMusicTrackPreview(audio: audio, localURL: localURL)
            } label: {
                ZStack {
                    Circle()
                        .fill(GramgramPalette.iMessageBlue)
                        .frame(width: 38, height: 38)

                    if slot.state.isDownloadingActive && localURL == nil {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: isPlayingThis ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: isPlayingThis ? 0 : 1)
                    }
                }
                .frame(width: 40, height: 40)
            }
            .buttonStyle(TactilePressButtonStyle())
            .focusEffectDisabled()
            .help(isPlayingThis ? "Pause Preview" : "Preview Track")

            Button {
                let caption = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let chatId = store.selectedChatId
                stopMusicPreview()
                storeSyncDebounceTask?.cancel()
                draftInput = ""
                store.composerText = ""
                isPlusPopoverPresented = false
                Task {
                    await store.sendExistingAudio(audio, caption: caption, chatId: chatId)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 11, weight: .regular).monospacedDigit())
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
    }

    private func loadMusicTracks(query: String) {
        isLoadingMusicTracks = true
        Task {
            let results = await store.searchAudioTracksInChats(query: query, limit: 40)
            musicTrackMessages = results
            isLoadingMusicTracks = false
        }
    }

    private func toggleMusicTrackPreview(audio: AudioAttachment, localURL: URL?) {
        if previewingAudioFileId == audio.fileId {
            stopMusicPreview()
            return
        }
        stopMusicPreview()
        guard let localURL else {
            store.downloadFile(fileId: audio.fileId, priority: 28)
            return
        }
        let player = AVPlayer(url: localURL)
        musicPreviewPlayer = player
        previewingAudioFileId = audio.fileId
        player.play()
    }

    private func stopMusicPreview() {
        musicPreviewPlayer?.pause()
        musicPreviewPlayer = nil
        previewingAudioFileId = nil
    }

    // MARK: - `+` Location Subpage (`MapKit` Live Preview + Current Mac Location + Venue)

    private var parsedPinCoordinate: CLLocationCoordinate2D {
        let lat = min(90, max(-90, Double(locationLatitudeText) ?? 37.3349))
        let lon = min(180, max(-180, Double(locationLongitudeText) ?? -122.0090))
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private var locationSubpageContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            subpageBackHeader(title: "Share Location")

            Map(position: $locationCameraPosition, interactionModes: [.pan, .zoom]) {
                Marker(
                    locationVenueTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Selected Pin"
                        : locationVenueTitle,
                    coordinate: parsedPinCoordinate
                )
                .tint(GramgramPalette.iMessageBlue)
            }
            .frame(height: 128)
            .clipShape(.rect(cornerRadius: 12))

            Button {
                locationHelper.requestCurrentCoordinate { coord in
                    guard let coord else { return }
                    applyLocationCoordinate(
                        lat: coord.latitude,
                        lon: coord.longitude,
                        venue: "Current Location",
                        address: ""
                    )
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("Use Current Mac Location")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(GramgramPalette.iMessageBlue.opacity(0.12))
                )
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Search places or addresses…", text: $locationSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit { triggerMapPlaceSearch(locationSearchQuery) }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.05))
            )
            .onChange(of: locationSearchQuery) { _, q in
                locationSearchTask?.cancel()
                let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 2 else {
                    locationSearchResults = []
                    return
                }
                locationSearchTask = Task {
                    try? await Task.sleep(for: .milliseconds(280))
                    guard !Task.isCancelled else { return }
                    triggerMapPlaceSearch(trimmed)
                }
            }

            if !locationSearchResults.isEmpty {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(locationSearchResults) { place in
                            Button {
                                applyLocationCoordinate(
                                    lat: place.latitude,
                                    lon: place.longitude,
                                    venue: place.title,
                                    address: place.subtitle
                                )
                                locationSearchResults = []
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(place.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    if !place.subtitle.isEmpty {
                                        Text(place.subtitle)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 108)
            }

            HStack(spacing: 6) {
                TextField("Latitude", text: $locationLatitudeText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.system(size: 11.5).monospacedDigit())
                    .onSubmit { recenterLocationMap() }

                TextField("Longitude", text: $locationLongitudeText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.system(size: 11.5).monospacedDigit())
                    .onSubmit { recenterLocationMap() }
            }

            TextField("Venue Title (optional)", text: $locationVenueTitle)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(size: 12))

            TextField("Address (optional)", text: $locationVenueAddress)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(size: 12))

            HStack(spacing: 6) {
                Button {
                    let coord = parsedPinCoordinate
                    let venue = locationVenueTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let addr = locationVenueAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                    let chatId = store.selectedChatId
                    let silent = (armedDeliveryOption == .silent)
                    isPlusPopoverPresented = false
                    Task {
                        await store.sendLocationMessage(
                            latitude: coord.latitude,
                            longitude: coord.longitude,
                            venueTitle: venue.isEmpty ? nil : venue,
                            venueAddress: addr.isEmpty ? nil : addr,
                            disableNotification: silent,
                            chatId: chatId
                        )
                    }
                } label: {
                    Text("Send Pin")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .controlSize(.small)

                Menu {
                    ForEach([(900, "For 15 Minutes"), (3600, "For 1 Hour"), (28800, "For 8 Hours")], id: \.0) { seconds, label in
                        Button {
                            let coord = parsedPinCoordinate
                            let chatId = store.selectedChatId
                            let silent = (armedDeliveryOption == .silent)
                            isPlusPopoverPresented = false
                            Task {
                                await store.sendLocationMessage(
                                    latitude: coord.latitude,
                                    longitude: coord.longitude,
                                    livePeriodSeconds: seconds,
                                    disableNotification: silent,
                                    chatId: chatId
                                )
                            }
                        } label: {
                            Label(label, systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                } label: {
                    Label("Live", systemImage: "dot.radiowaves.left.and.right")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Share Live Location")
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func applyLocationCoordinate(lat: Double, lon: Double, venue: String, address: String) {
        locationLatitudeText = String(format: "%.5f", lat)
        locationLongitudeText = String(format: "%.5f", lon)
        locationVenueTitle = venue
        locationVenueAddress = address
        recenterLocationMap()
    }

    private func triggerMapPlaceSearch(_ query: String) {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = query
        req.region = MKCoordinateRegion(
            center: parsedPinCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 2.0, longitudeDelta: 2.0)
        )
        MKLocalSearch(request: req).start { resp, _ in
            guard let items = resp?.mapItems else { return }
            let mapped: [MapSearchPlaceItem] = items.prefix(6).map { item in
                let coord = item.location.coordinate
                let name = item.name ?? query
                let subtitle = item.address?.shortAddress ?? item.address?.fullAddress ?? ""
                return MapSearchPlaceItem(
                    title: name,
                    subtitle: subtitle,
                    latitude: coord.latitude,
                    longitude: coord.longitude
                )
            }
            Task { @MainActor in
                locationSearchResults = mapped
            }
        }
    }

    private func recenterLocationMap() {
        let coord = parsedPinCoordinate
        locationCameraPosition = .region(
            MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
            )
        )
    }

    // MARK: - `+` Contact Subpage (Telegram Contacts Search + Custom Contact Card)

    private var filteredContactsForShare: [TelegramUserProfile] {
        let q = contactSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Array(store.contacts.prefix(30)) }
        return store.contacts.filter {
            $0.fullName.localizedStandardContains(q)
                || $0.username.localizedStandardContains(q)
                || $0.phoneNumber.localizedStandardContains(q)
        }
    }

    private var contactSubpageContent: some View {
        let canSendCustom = !customContactFirstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !customContactPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 7) {
            subpageBackHeader(title: "Share Contact")

            if !store.contacts.isEmpty {
                TextField("Search contacts…", text: $contactSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.system(size: 12))

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredContactsForShare) { contact in
                            Button {
                                let phone = contact.phoneNumber.isEmpty
                                    ? (contact.username.isEmpty ? "+\(contact.id)" : "@\(contact.username)")
                                    : (contact.phoneNumber.hasPrefix("+") ? contact.phoneNumber : "+\(contact.phoneNumber)")
                                let first = contact.firstName.isEmpty ? contact.fullName : contact.firstName
                                let last = contact.lastName
                                let uid = contact.id
                                let chatId = store.selectedChatId
                                isPlusPopoverPresented = false
                                Task {
                                    await store.sendContactMessage(
                                        phoneNumber: phone,
                                        firstName: first,
                                        lastName: last,
                                        userId: uid,
                                        chatId: chatId
                                    )
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    PeerAvatarView(
                                        peerID: contact.id,
                                        title: contact.fullName,
                                        avatarURL: store.fileURL(for: contact.avatarFileId),
                                        size: 28,
                                        overridePalette: TelegramPeerColor(slot: contact.colorSlot),
                                        isDecorative: true
                                    )

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(contact.fullName)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(GramgramPalette.primaryLabel)
                                            .lineLimit(1)
                                        Text(
                                            !contact.phoneNumber.isEmpty
                                                ? "+\(contact.phoneNumber.trimmingCharacters(in: CharacterSet(charactersIn: "+")))"
                                                : (contact.username.isEmpty ? "Telegram Contact" : "@\(contact.username)")
                                        )
                                        .font(.system(size: 11))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                        .lineLimit(1)
                                    }

                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 152)

                Divider().padding(.vertical, 2)
            }

            Text("Custom Phone Contact")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            HStack(spacing: 6) {
                TextField("First Name", text: $customContactFirstName)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.system(size: 12))

                TextField("Last Name", text: $customContactLastName)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.system(size: 12))
            }

            TextField("Phone (+1 555 0100)", text: $customContactPhone)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(size: 12))

            Button {
                let first = customContactFirstName.trimmingCharacters(in: .whitespacesAndNewlines)
                let last = customContactLastName.trimmingCharacters(in: .whitespacesAndNewlines)
                let phone = customContactPhone.trimmingCharacters(in: .whitespacesAndNewlines)
                let chatId = store.selectedChatId
                customContactFirstName = ""
                customContactLastName = ""
                customContactPhone = ""
                isPlusPopoverPresented = false
                Task {
                    await store.sendContactMessage(
                        phoneNumber: phone,
                        firstName: first,
                        lastName: last,
                        userId: 0,
                        chatId: chatId
                    )
                }
            } label: {
                Text("Send Contact")
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(GramgramPalette.iMessageBlue)
            .controlSize(.small)
            .disabled(!canSendCustom)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func subpageBackHeader(title: String) -> some View {
        HStack {
            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    plusPopoverPage = .root
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(GramgramPalette.iMessageBlue)
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
    }

    private var sendLaterSubpageContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            subpageBackHeader(title: "Send Later")

            PlusSubmenuOptionRow(
                title: "Send Without Sound",
                subtitle: "Silent notification",
                symbolName: "bell.slash.fill",
                tint: Color(red: 0.20, green: 0.68, blue: 0.90)
            ) {
                applyOrSendWithDeliveryOption(.silent)
            }

            if store.selectedDialog?.kind == .direct {
                PlusSubmenuOptionRow(
                    title: "When Online",
                    subtitle: "Delivered as soon as they open Telegram",
                    symbolName: "person.wave.2.fill",
                    tint: Color(red: 0.20, green: 0.68, blue: 0.90)
                ) {
                    applyOrSendWithDeliveryOption(.whenOnline)
                }
            }

            PlusSubmenuOptionRow(
                title: "In 10 Minutes",
                subtitle: Date().addingTimeInterval(600).formatted(date: .omitted, time: .shortened),
                symbolName: "clock",
                tint: Color(red: 0.20, green: 0.68, blue: 0.90)
            ) {
                applyOrSendWithDeliveryOption(.scheduled(Date().addingTimeInterval(600)))
            }

            PlusSubmenuOptionRow(
                title: "In 1 Hour",
                subtitle: Date().addingTimeInterval(3600).formatted(date: .omitted, time: .shortened),
                symbolName: "clock.badge",
                tint: Color(red: 0.20, green: 0.68, blue: 0.90)
            ) {
                applyOrSendWithDeliveryOption(.scheduled(Date().addingTimeInterval(3600)))
            }

            let tomorrowMorning = Calendar.current.nextDate(
                after: Date(),
                matching: DateComponents(hour: 9, minute: 0),
                matchingPolicy: .nextTime
            ) ?? Date().addingTimeInterval(3600 * 18)

            PlusSubmenuOptionRow(
                title: "Tomorrow Morning",
                subtitle: tomorrowMorning.formatted(date: .abbreviated, time: .shortened),
                symbolName: "sunrise.fill",
                tint: .orange
            ) {
                applyOrSendWithDeliveryOption(.scheduled(tomorrowMorning))
            }

            Divider().padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 6) {
                DatePicker(
                    "Custom",
                    selection: $customScheduleDate,
                    in: Date().addingTimeInterval(60)...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .datePickerStyle(.compact)
                .controlSize(.small)

                Button {
                    applyOrSendWithDeliveryOption(.scheduled(customScheduleDate))
                } label: {
                    Text(hasTextToSend ? "Send at Scheduled Time" : "Arm Schedule")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .controlSize(.small)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
        }
    }

    private var messageEffectsSubpageContent: some View {
        let isPrivateDirectChat = (store.selectedDialog?.kind == .direct)

        return VStack(alignment: .leading, spacing: 6) {
            subpageBackHeader(title: "Message Effects")

            PlusSubmenuOptionRow(
                title: store.composerSendWithSpoiler ? "Disable Invisible Ink" : "Invisible Ink (Spoiler)",
                subtitle: "Hides message under shimmering particles",
                symbolName: "sparkles",
                tint: Color(red: 1.0, green: 0.78, blue: 0.08)
            ) {
                store.composerSendWithSpoiler.toggle()
                isPlusPopoverPresented = false
                isTextFieldFocused = true
            }

            if isPrivateDirectChat {
                Divider().padding(.vertical, 2)

                Text(hasTextToSend ? "Send Current Message With Animated Effect" : "Send With Animated Effect")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .padding(.horizontal, 8)

                HStack(spacing: 6) {
                    ForEach(["🔥", "👍", "👎", "❤️", "🎉", "💩"], id: \.self) { emoji in
                        Button {
                            isPlusPopoverPresented = false
                            guard let chatId = store.selectedChatId else { return }
                            let typed = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            let textToSend = typed.isEmpty ? emoji : typed
                            let replyId = store.activeReplyTarget?.messageId
                            let replyQuote = store.activeReplyTarget?.quoteText
                            let spoiler = store.composerSendWithSpoiler
                            storeSyncDebounceTask?.cancel()
                            draftInput = ""
                            store.composerText = ""
                            store.composerSendWithSpoiler = false
                            store.cancelTransientInteraction()
                            Task {
                                await store.sendTextScheduledOrSilent(
                                    textToSend,
                                    chatId: chatId,
                                    hasSpoiler: spoiler,
                                    effectEmoji: emoji,
                                    replyToMessageId: replyId,
                                    replyQuoteText: replyQuote
                                )
                            }
                        } label: {
                            Text(emoji)
                                .font(.system(size: 19))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                                )
                        }
                        .buttonStyle(TactilePressButtonStyle())
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
            }
        }
    }

    private func applyOrSendWithDeliveryOption(_ option: ArmedSendDeliveryOption) {
        isPlusPopoverPresented = false
        if hasTextToSend && store.editingMessageId == nil {
            armedDeliveryOption = option
            submitComposerText()
        } else {
            armedDeliveryOption = option
            isTextFieldFocused = true
        }
    }

    // MARK: - Full-Width Crisp High-Contrast Capsule Input (`@State draftInput` 120Hz Fast-Path)

    private var inputCapsuleWithInlineAction: some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let hasBotCommands = !(store.activePeerFullInfo?.botCommands ?? []).isEmpty
        let hasReplyKeyboard = (store.activeReplyKeyboard?.rows.isEmpty == false)
        let secondaryChromeFg = GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme)

        return HStack(alignment: .bottom, spacing: 6) {
            if let sendAsChatId = store.selectedChatId, store.editingMessageId == nil {
                SendAsPickerButton(store: store, chatId: sendAsChatId)
                    .padding(.bottom, 1)
            }

            TextField(
                "",
                text: $draftInput,
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(GramgramTypography.bodyMessage)
            .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
            .lineLimit(1...6)
            .focused($isTextFieldFocused)
            .padding(.vertical, 2)
            .overlay(alignment: .leading) {
                if draftInput.isEmpty {
                    Text(composerPlaceholder)
                        .font(GramgramTypography.bodyMessage)
                        .foregroundStyle(GramgramPalette.composerPlaceholder(for: colorScheme))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
            }
            .onKeyPress(.return, phases: .down) { keyPress in
                if keyPress.modifiers.contains(.shift) || !store.sendWithReturnKey {
                    return .ignored
                }
                if keyPress.modifiers.contains(.option) {
                    armedDeliveryOption = .silent
                }
                submitComposerText()
                return .handled
            }
            .onKeyPress(.tab, phases: .down) { _ in
                guard let first = shortcodeResults.first else { return .ignored }
                pickShortcodeEmoji(first)
                return .handled
            }
            .onKeyPress(.escape) {
                if !shortcodeResults.isEmpty || !stickerSuggestions.isEmpty {
                    shortcodeResults = []
                    stickerSuggestions = []
                    return .handled
                }
                if isSlashCommandsPinnedOpen || !mentionResults.isEmpty {
                    isSlashCommandsPinnedOpen = false
                    mentionResults = []
                    return .handled
                }
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.cancelTransientInteraction()
                }
                return .handled
            }
            .onKeyPress(.upArrow, phases: .down) { keyPress in
                guard draftInput.isEmpty, keyPress.modifiers.isEmpty else { return .ignored }
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.beginEditing()
                }
                return .handled
            }

            if hasTextToSend {
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        isFormatToolbarPinnedOpen.toggle()
                    }
                } label: {
                    Image(systemName: "textformat")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isFormatToolbarPinnedOpen ? GramgramPalette.iMessageBlue : secondaryChromeFg)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help("Rich Text Formatting (⌘B, ⌘I, ⌘U, ⌘K…)")
            }

            if hasBotCommands && !hasTextToSend {
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        isSlashCommandsPinnedOpen.toggle()
                    }
                } label: {
                    Text("/")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSlashCommandsPinnedOpen ? GramgramPalette.iMessageBlue : secondaryChromeFg)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Bot Commands")
            }

            if let dialog = store.selectedDialog,
               store.supportsSilentMode(for: dialog.kind),
               dialog.canSendMessages,
               store.editingMessageId == nil {
                let isSilentBroadcast = store.isSilentBroadcastEnabled(for: dialog.id)
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        store.toggleSilentBroadcast(for: dialog.id)
                    }
                } label: {
                    Image(systemName: isSilentBroadcast ? "bell.slash.fill" : "bell")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSilentBroadcast ? GramgramPalette.iMessageBlue : secondaryChromeFg)
                        .frame(width: 24, height: 24)
                        .contentTransition(.symbolEffect(.replace))
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help(
                    dialog.kind == .channel
                        ? (isSilentBroadcast ? "Silent Broadcast is on — posts don't notify subscribers" : "Silent Broadcast")
                        : (isSilentBroadcast ? "Silent mode is on — messages are sent without sound" : "Send Without Sound")
                )
                .accessibilityLabel("Silent broadcast")
            }

            if let dialog = store.selectedDialog, dialog.hasScheduledMessages {
                Button {
                    store.scheduledMessagesSheetChatId = dialog.id
                } label: {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help("Scheduled Messages Queue")
            }

            if hasReplyKeyboard {
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        store.isReplyKeyboardExpanded.toggle()
                    }
                } label: {
                    Image(systemName: store.isReplyKeyboardExpanded ? "keyboard.chevron.compact.down" : "square.grid.2x2")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(store.isReplyKeyboardExpanded ? GramgramPalette.iMessageBlue : secondaryChromeFg)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .help(store.isReplyKeyboardExpanded ? "Hide Bot Keyboard" : "Show Bot Keyboard")
            }

            if let dialog = store.selectedDialog,
               let expiresAt = store.activeSlowModeExpiresAt(for: dialog.id),
               store.editingMessageId == nil
            {
                SlowModeInlineCountdownRingView(
                    expiresAt: expiresAt,
                    totalDelaySeconds: max(1, dialog.slowModeDelaySeconds),
                    shakeTrigger: slowModeShakeTrigger,
                    onTapLocked: {
                        slowModeShakeTrigger &+= 1
                    },
                    onExpired: {
                        store.slowModeExpiresAtByChatId.removeValue(forKey: dialog.id)
                    }
                )
            } else {
                let perms = store.selectedChatId.map { store.effectivePermissions(for: $0) } ?? EffectivePeerPermissions()
                let canRecordVoice = perms.canSendVoiceNotes
                let canRecordVideoNote = perms.canSendVideoNotes
                let isVideoNoteMode = store.composerRecordVideoNoteMode && canRecordVideoNote

                if !hasTextToSend && canRecordVoice && canRecordVideoNote {
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            if store.composerRecordVideoNoteMode {
                                store.composerRecordVideoNoteMode = false
                            } else {
                                store.composerRecordVideoNoteMode = true
                                isRoundVideoRecorderPresented = true
                            }
                        }
                    } label: {
                        Image(systemName: store.composerRecordVideoNoteMode ? "mic.fill" : "video.circle")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(secondaryChromeFg)
                            .frame(width: 24, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                    .help(store.composerRecordVideoNoteMode ? "Switch to Voice Message" : "Record Round Video Note")
                }

                Button {
                    if hasTextToSend {
                        submitComposerText()
                    } else if isVideoNoteMode {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            isRoundVideoRecorderPresented = true
                        }
                    } else if canRecordVoice {
                        Task { await voiceRecorder.startRecording() }
                    } else if canRecordVideoNote {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            store.composerRecordVideoNoteMode = true
                            isRoundVideoRecorderPresented = true
                        }
                    } else {
                        store.presentNativeAlert(
                            title: "Voice & Video Messages Restricted",
                            message: "Group administrators have disabled voice and video messages in this chat."
                        )
                    }
                } label: {
                    Group {
                        if !hasTextToSend && !canRecordVoice && !canRecordVideoNote {
                            Image(systemName: "mic.slash.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        } else if !hasTextToSend && isVideoNoteMode {
                            Image(systemName: "video.circle.fill")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .contentTransition(.symbolEffect(.replace))
                        } else {
                            ComposerActionMorphIcon(
                                hasSendableContent: hasTextToSend,
                                isEditingMessage: store.editingMessageId != nil,
                                sendTrigger: sendPulseTrigger,
                                size: 23
                            )
                        }
                    }
                    .frame(width: 28, height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .contextMenu {
                    if hasTextToSend && store.editingMessageId == nil {
                        Button {
                            armedDeliveryOption = .silent
                            submitComposerText()
                        } label: {
                            Label("Send Without Sound", systemImage: "bell.slash.fill")
                        }

                        Button {
                            customScheduleDate = Date().addingTimeInterval(3600)
                            plusPopoverPage = .sendLater
                            isPlusPopoverPresented = true
                        } label: {
                            Label("Schedule Message…", systemImage: "calendar.badge.clock")
                        }
                    } else {
                        if canRecordVideoNote {
                            Button {
                                isRoundVideoRecorderPresented = true
                            } label: {
                                Label("Record Round Video Note", systemImage: "video.circle.fill")
                            }
                        }
                        if canRecordVoice {
                            Button {
                                Task { await voiceRecorder.startRecording() }
                            } label: {
                                Label("Record Voice Message", systemImage: "waveform")
                            }
                        }
                        Divider()
                        Button {
                            armedDeliveryOption = (armedDeliveryOption == .silent) ? .standard : .silent
                        } label: {
                            Label(
                                armedDeliveryOption == .silent ? "Disable Silent Mode" : "Send Next Message Silently",
                                systemImage: "bell.slash.fill"
                            )
                        }
                    }
                }
                .help(
                    hasTextToSend
                        ? (store.editingMessageId != nil ? "Save Edited Message" : "Send Message")
                        : (isVideoNoteMode ? "Record Round Video Note" : (canRecordVoice ? "Record Voice Message" : "Voice messages restricted"))
                )
                .accessibilityLabel(
                    hasTextToSend
                        ? (store.editingMessageId != nil ? "Save edited message" : "Send message")
                        : (isVideoNoteMode ? "Record round video note" : "Record voice message")
                )
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .frame(minHeight: 34)
        .adaptiveFunctionalGlass(
            in: shape,
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .glassEffectID("composer-input-field", in: composerGlassNamespace)
        .task(id: store.selectedChatId) {
            if let chatId = store.selectedChatId {
                await store.loadSendAsOptions(for: chatId)
            }
        }
        .onChange(of: armedDeliveryOption) { _, option in
            store.armSilentSendOnce(chatId: option == .silent ? store.selectedChatId : nil)
        }
        .onChange(of: store.silentOnceArmedChatId) { _, armedChatId in
            if armedChatId == nil, armedDeliveryOption == .silent {
                armedDeliveryOption = .standard
            }
        }
    }

    // MARK: - Trailing Crisp Circular `face.smiling` Emoji / GIF / Sticker Trigger

    private var emojiPickerTriggerButton: some View {
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)

        return Button {
            storeSyncDebounceTask?.cancel()
            if store.composerText != draftInput {
                store.composerText = draftInput
            }
            emojiWinkTrigger &+= 1
            initialEmojiTab = .emoji
            isEmojiPopoverPresented.toggle()
        } label: {
            AnimatedSymbolIcon(
                systemName: "face.smiling",
                preset: .emojiWink,
                trigger: emojiWinkTrigger,
                size: 16.5,
                weight: .medium,
                foreground: isEmojiPopoverPresented ? GramgramPalette.iMessageBlue : chromeFg
            )
            .frame(width: 32, height: 32)
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .adaptiveFunctionalGlass(
            in: Circle(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .glassEffectID("composer-emoji-trigger", in: composerGlassNamespace)
        .help("Emoji, Emoji → GIF, and Stickers")
        .accessibilityLabel("Open Emoji, GIF, and Sticker Picker")
        .popover(isPresented: $isEmojiPopoverPresented, arrowEdge: .bottom) {
            EmojiGifStickerPopoverView(
                store: store,
                initialTab: initialEmojiTab,
                closesAfterSendingMedia: true,
                onDismiss: {
                    isEmojiPopoverPresented = false
                }
            )
        }
    }

    private func submitComposerText() {
        guard hasTextToSend else { return }
        if store.editingMessageId == nil,
           let chatId = store.selectedChatId,
           store.activeSlowModeExpiresAt(for: chatId) != nil,
           case .standard = armedDeliveryOption
        {
            slowModeShakeTrigger &+= 1
            return
        }
        storeSyncDebounceTask?.cancel()
        sendPulseTrigger &+= 1
        isSlashCommandsPinnedOpen = false
        mentionResults = []

        let usesSpecialSend = (armedDeliveryOption != .standard || store.composerSendWithSpoiler)
            && store.editingMessageId == nil

        if usesSpecialSend, let chatId = store.selectedChatId {
            let trimmed = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let replyId = store.activeReplyTarget?.messageId
            let replyQuote = store.activeReplyTarget?.quoteText
            let spoiler = store.composerSendWithSpoiler
            let delivery = armedDeliveryOption

            draftInput = ""
            store.composerText = ""
            store.composerSendWithSpoiler = false
            armedDeliveryOption = .standard
            store.cancelTransientInteraction()
            store.saveDraft(for: chatId, text: "", replyToMessageId: nil)

            let isSilent: Bool
            let scheduledDate: Date?
            var whenOnline = false
            switch delivery {
            case .standard:
                isSilent = false
                scheduledDate = nil
            case .silent:
                isSilent = true
                scheduledDate = nil
            case .whenOnline:
                isSilent = false
                scheduledDate = nil
                whenOnline = true
            case .scheduled(let date):
                isSilent = false
                scheduledDate = date
            }

            Task {
                await store.sendTextScheduledOrSilent(
                    trimmed,
                    chatId: chatId,
                    disableNotification: isSilent,
                    scheduleDate: scheduledDate,
                    sendWhenOnline: whenOnline,
                    hasSpoiler: spoiler,
                    replyToMessageId: replyId,
                    replyQuoteText: replyQuote
                )
            }
        } else {
            storeSyncDebounceTask?.cancel()
            store.composerText = draftInput
            draftInput = ""
            store.commitComposerSubmission()
        }
    }

    // MARK: - `:shortcode` Emoji & Sticker Suggestions

    private func updateComposerSuggestions(for text: String, chatId: Int64) {
        stickerSuggestionTask?.cancel()

        if store.editingMessageId == nil, let query = ComposerSuggestionParsing.shortcodeQuery(in: text) {
            let matches = AppleEmojiCatalog.search(query: query).prefix(8)
            let next = Array(matches)
            if next != shortcodeResults {
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    shortcodeResults = next
                }
            }
            stickerSuggestions = []
            return
        }
        if !shortcodeResults.isEmpty { shortcodeResults = [] }

        let perms = store.effectivePermissions(for: chatId)
        guard store.editingMessageId == nil,
              perms.canSendOtherMessages,
              store.selectedDialog?.kind != .secretChat,
              let emoji = ComposerSuggestionParsing.singleEmoji(in: text)
        else {
            if !stickerSuggestions.isEmpty { stickerSuggestions = [] }
            return
        }
        stickerSuggestionTask = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, store.selectedChatId == chatId else { return }
            let found = await store.searchStickers(emoji: emoji, limit: 14)
            guard !Task.isCancelled,
                  ComposerSuggestionParsing.singleEmoji(in: draftInput) == emoji
            else { return }
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                stickerSuggestions = found
            }
        }
    }

    private func pickShortcodeEmoji(_ entry: AppleEmojiEntry) {
        draftInput = ComposerSuggestionParsing.replacingShortcode(in: draftInput, with: entry.emoji)
        AppleEmojiCatalog.recordEmojiUse(entry.emoji)
        shortcodeResults = []
        isTextFieldFocused = true
    }

    private func sendSuggestedSticker(_ sticker: StickerItem) {
        storeSyncDebounceTask?.cancel()
        draftInput = ""
        store.composerText = ""
        stickerSuggestions = []
        if let chatId = store.selectedChatId {
            store.saveDraft(for: chatId, text: "", replyToMessageId: nil)
        }
        Task { await store.sendSticker(sticker) }
    }

    // MARK: - Debounced Store Sync, Draft Save, `@gif`, `@mention`, & File/Audio Pickers

    private func handleLocalDraftChanged(_ updatedText: String) {
        guard let chatId = store.selectedChatId else { return }

        if !updatedText.isEmpty && !updatedText.hasPrefix("/") {
            isSlashCommandsPinnedOpen = false
        }

        storeSyncDebounceTask?.cancel()
        if updatedText.isEmpty
            || updatedText.hasPrefix("/")
            || updatedText.lowercased().hasPrefix("@gif") {
            if store.composerText != updatedText {
                store.composerText = updatedText
            }
        } else {
            storeSyncDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, store.selectedChatId == chatId else { return }
                if store.composerText != updatedText {
                    store.composerText = updatedText
                }
            }
        }

        inlineGifDebounceTask?.cancel()
        if let gifQuery = activeInlineGifBotQuery {
            store.clearComposerInlineBotSession()
            inlineGifDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                _ = await store.searchInlineGifs(queryOrEmoji: gifQuery)
            }
        } else if let invocation = GramgramStore.parseInlineBotInvocation(from: updatedText) {
            inlineGifDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(240))
                guard !Task.isCancelled, store.selectedChatId == chatId else { return }
                await store.queryComposerInlineBot(
                    botHandle: invocation.botHandle,
                    query: invocation.query,
                    chatId: chatId
                )
            }
        } else {
            store.clearComposerInlineBotSession()
        }

        updateComposerSuggestions(for: updatedText, chatId: chatId)

        mentionSearchTask?.cancel()
        if let mentionToken = activeGroupMentionToken {
            mentionSearchTask = Task {
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled, store.selectedChatId == chatId else { return }
                let matches = await store.searchActiveChatMembers(query: mentionToken, chatId: chatId)
                guard !Task.isCancelled, activeGroupMentionToken == mentionToken else { return }
                mentionResults = matches
            }
        } else if !mentionResults.isEmpty {
            mentionResults = []
        }

        if !updatedText.isEmpty && store.editingMessageId == nil {
            let now = Date()
            if now.timeIntervalSince(lastTypingSentAt) > 4.0 {
                lastTypingSentAt = now
                store.sendTypingAction(in: chatId)
            }
        }

        if store.editingMessageId == nil {
            draftSaveTask?.cancel()
            let replyId = store.activeReplyTarget?.messageId
            draftSaveTask = Task {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, store.selectedChatId == chatId, store.editingMessageId == nil else { return }
                store.saveDraft(for: chatId, text: updatedText, replyToMessageId: replyId)
            }
        }

        // Live URL detection & `linkPreviewOptions` preview fetch (`tdesktop`)
        linkPreviewDebounceTask?.cancel()
        if updatedText.contains("http://") || updatedText.contains("https://") {
            linkPreviewDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled, store.selectedChatId == chatId else { return }
                await store.refreshComposerLinkPreview(for: updatedText)
            }
        } else if store.composerLinkPreview != nil {
            store.composerLinkPreview = nil
        }
    }

    private func pickFilesToSendDirectly() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Send"
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            let caption = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
            storeSyncDebounceTask?.cancel()
            draftInput = ""
            store.composerText = ""
            Task { await store.sendFiles(panel.urls, caption: caption) }
        }
    }

    private func pickAudioFilesToSend() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        panel.prompt = "Send Audio"
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            let caption = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
            storeSyncDebounceTask?.cancel()
            draftInput = ""
            store.composerText = ""
            Task { await store.sendAudioFiles(panel.urls, caption: caption) }
        }
    }

    private func pickMediaForPreSendEditor() {
        guard let chatId = store.selectedChatId else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .movie]
        panel.prompt = "Edit & Send"
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            let caption = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
            storeSyncDebounceTask?.cancel()
            draftInput = ""
            store.composerText = ""
            let stagedURLs = panel.urls.map { rawURL in
                (try? GramgramStore.stageUploadFile(rawURL)) ?? rawURL
            }
            router.presentMediaEditor(chatId: chatId, urls: stagedURLs, initialCaption: caption)
        }
    }

    // MARK: - P0.2 `⌘V` Clipboard Screenshot / Image / File Paste & P1.7 Replace Media

    private func pickReplacementMediaForEditing(chatId: Int64, messageId: Int64) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .movie, .audio, .data]
        panel.prompt = "Replace"
        if panel.runModal() == .OK, let rawURL = panel.url {
            let stagedURL = (try? GramgramStore.stageUploadFile(rawURL)) ?? rawURL
            let caption = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
            storeSyncDebounceTask?.cancel()
            draftInput = ""
            store.composerText = ""
            store.cancelTransientInteraction()
            Task {
                try? await store.replaceEditedMessageMedia(
                    chatId: chatId,
                    messageId: messageId,
                    newMediaURL: stagedURL,
                    caption: caption
                )
            }
        }
    }

    private func installClipboardPasteMonitorIfNeeded() {
        guard pasteKeyMonitor == nil else { return }
        pasteKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard isTextFieldFocused,
                  let chatId = store.selectedChatId,
                  let dialog = store.selectedDialog,
                  dialog.canSendMessages
            else {
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // `⌘V` Clipboard Screenshot / Image / File Paste
            if flags == .command && key == "v" {
                if handlePasteboardImageOrFileIfPresent(for: chatId) {
                    return nil
                }
                return event
            }

            // `tdesktop` Rich Markdown Formatting Shortcuts (`⌘B`, `⌘I`, `⌘U`, `⌘K`, `⌘⇧X`, `⌘⇧M`, `⌘⇧P`, `⌘⇧.`)
            if flags == .command && (key == "b" || key == "i" || key == "u" || key == "k") {
                switch key {
                case "b":
                    applyComposerRichFormat(.bold)
                    return nil
                case "i":
                    applyComposerRichFormat(.italic)
                    return nil
                case "u":
                    applyComposerRichFormat(.underline)
                    return nil
                case "k":
                    applyComposerRichFormat(.link)
                    return nil
                default:
                    break
                }
            } else if flags == [.command, .shift] && (key == "x" || key == "m" || key == "p" || key == "." || key == ">") {
                switch key {
                case "x":
                    applyComposerRichFormat(.strikethrough)
                    return nil
                case "m":
                    applyComposerRichFormat(.monospace)
                    return nil
                case "p":
                    applyComposerRichFormat(.spoiler)
                    return nil
                default:
                    applyComposerRichFormat(.quote)
                    return nil
                }
            }
            return event
        }
    }

    private func applyComposerRichFormat(_ kind: ComposerRichFormatKind) {
        if kind == .link {
            if let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
                let r = textView.selectedRange()
                pendingLinkSelectionRange = r
                if r.length > 0, let swiftRange = Range(r, in: textView.string) {
                    pendingLinkLabel = String(textView.string[swiftRange])
                } else {
                    pendingLinkLabel = ""
                }
            } else {
                pendingLinkSelectionRange = nil
                pendingLinkLabel = ""
            }
            pendingLinkURL = ""
            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                isInsertLinkCardVisible = true
            }
            return
        }

        let pair: (open: String, close: String) = switch kind {
        case .bold: ("**", "**")
        case .italic: ("__", "__")
        case .underline: ("++", "++")
        case .strikethrough: ("~~", "~~")
        case .monospace: ("`", "`")
        case .spoiler: ("||", "||")
        case .quote: ("> ", "")
        case .expandableQuote: ("<expandable>", "</expandable>")
        case .link: ("", "")
        }

        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
            let range = textView.selectedRange()
            if range.length > 0, let swiftRange = Range(range, in: textView.string) {
                let selected = String(textView.string[swiftRange])
                let wrapped: String = if kind == .quote {
                    selected
                        .components(separatedBy: "\n")
                        .map { $0.hasPrefix("> ") ? $0 : "> \($0)" }
                        .joined(separator: "\n")
                } else {
                    "\(pair.open)\(selected)\(pair.close)"
                }
                if textView.shouldChangeText(in: range, replacementString: wrapped) {
                    textView.replaceCharacters(in: range, with: wrapped)
                    textView.didChangeText()
                    draftInput = textView.string
                    return
                }
            } else {
                let insertion = kind == .quote ? "> " : "\(pair.open)\(pair.close)"
                let loc = range.location != NSNotFound ? range.location : (textView.string as NSString).length
                let targetRange = NSRange(location: min(loc, (textView.string as NSString).length), length: 0)
                if textView.shouldChangeText(in: targetRange, replacementString: insertion) {
                    textView.replaceCharacters(in: targetRange, with: insertion)
                    textView.didChangeText()
                    let cursorOffset = (pair.open as NSString).length
                    textView.setSelectedRange(NSRange(location: targetRange.location + cursorOffset, length: 0))
                    draftInput = textView.string
                    return
                }
            }
        }

        // Fallback when `NSTextView` is not active firstResponder (e.g. clicked toolbar button)
        if draftInput.isEmpty {
            draftInput = kind == .quote ? "> " : "\(pair.open)\(pair.close)"
        } else if kind == .quote {
            draftInput = draftInput
                .components(separatedBy: "\n")
                .map { $0.hasPrefix("> ") ? $0 : "> \($0)" }
                .joined(separator: "\n")
        } else {
            draftInput = "\(pair.open)\(draftInput)\(pair.close)"
        }
        isTextFieldFocused = true
    }

    private func commitInsertComposerLink() {
        var cleanURL = pendingLinkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        if !cleanURL.contains("://") {
            cleanURL = "https://\(cleanURL)"
        }
        let cleanLabel = pendingLinkLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = cleanLabel.isEmpty ? cleanURL : cleanLabel
        let markdownLink = "[\(label)](\(cleanURL))"

        if let selRange = pendingLinkSelectionRange,
           selRange.location != NSNotFound,
           let swiftRange = Range(selRange, in: draftInput)
        {
            draftInput.replaceSubrange(swiftRange, with: markdownLink)
        } else if draftInput.isEmpty {
            draftInput = markdownLink
        } else {
            draftInput += (draftInput.hasSuffix(" ") ? markdownLink : " \(markdownLink)")
        }
        isInsertLinkCardVisible = false
        pendingLinkSelectionRange = nil
        isTextFieldFocused = true
    }

    private func handlePasteboardImageOrFileIfPresent(for chatId: Int64) -> Bool {
        let pb = NSPasteboard.general
        let perms = store.effectivePermissions(for: chatId)

        // 1. Copied file URLs from Finder (`NSURL`)
        if let fileURLs = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !fileURLs.isEmpty {
            let validFiles = fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
            if !validFiles.isEmpty {
                let imageOrVideoExts: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "gif", "tiff", "mp4", "mov", "m4v"]
                let allVisual = validFiles.allSatisfy { imageOrVideoExts.contains($0.pathExtension.lowercased()) }
                let caption = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if allVisual && (perms.canSendPhotos || perms.canSendVideos) {
                    let staged = validFiles.map { (try? GramgramStore.stageUploadFile($0)) ?? $0 }
                    storeSyncDebounceTask?.cancel()
                    draftInput = ""
                    store.composerText = ""
                    router.presentMediaEditor(
                        chatId: chatId,
                        urls: staged,
                        initialCaption: caption,
                        replyToMessageId: store.activeReplyTarget?.messageId
                    )
                    return true
                } else if perms.canSendDocuments {
                    storeSyncDebounceTask?.cancel()
                    draftInput = ""
                    store.composerText = ""
                    Task { await store.sendFiles(validFiles, chatId: chatId, caption: caption) }
                    return true
                }
            }
        }

        // 2. Direct screenshot (`⌃⌘⇧4`) or browser-copied image (`NSPasteboard.PasteboardType.png` / `.tiff` / `NSImage`)
        let hasPlainString = (pb.string(forType: .string)?.isEmpty == false)
        let pngData = pb.data(forType: .png)
        let tiffData = pb.data(forType: .tiff)
        // If clipboard contains image bitmap data (and is not a rich-text snippet whose primary representation is plain.
        if pngData != nil || tiffData != nil, (!hasPlainString || pb.types?.first == .png || pb.types?.first == .tiff) {
            guard perms.canSendPhotos else { return false }
            let encodedPNG: Data? = if let pngData {
                pngData
            } else if let tiffData, let rep = NSBitmapImageRep(data: tiffData) {
                rep.representation(using: .png, properties: [:])
            } else {
                nil
            }
            if let encodedPNG, !encodedPNG.isEmpty {
                let stamp = Int(Date().timeIntervalSince1970 * 1000)
                let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent("gramgram-paste-\(stamp).png")
                if (try? encodedPNG.write(to: tempURL, options: .atomic)) != nil {
                    let staged = (try? GramgramStore.stageUploadFile(tempURL)) ?? tempURL
                    let caption = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    storeSyncDebounceTask?.cancel()
                    draftInput = ""
                    store.composerText = ""
                    router.presentMediaEditor(
                        chatId: chatId,
                        urls: [staged],
                        initialCaption: caption,
                        replyToMessageId: store.activeReplyTarget?.messageId
                    )
                    return true
                }
            }
        }

        return false
    }
}

/// Sleek inline circular Slow Mode countdown button rendered inside the composer capsule (`tdesktop` + + /
/// Tahoe Liquid Glass). Minimalist `tdesktop` `SendButton::paintSlowmode` (`send_button.cpp:401`) Apple HIG tabular countdo.
private struct SlowModeInlineCountdownRingView: View {
    let expiresAt: Date
    let totalDelaySeconds: Int
    let shakeTrigger: Int
    let onTapLocked: () -> Void
    let onExpired: () -> Void

    @State private var shakePhase: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme

    private static func formatClock(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%d:%02d", mins, secs)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remRaw = expiresAt.timeIntervalSince(context.date)
            let remSec = max(0, Int(ceil(remRaw)))

            Button(action: onTapLocked) {
                Text(Self.formatClock(remSec))
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.spring(duration: 0.22, bounce: 0.0), value: remSec)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .padding(.horizontal, 7.5)
                    .frame(height: 23)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.05))
                    )
                    .offset(x: shakePhase)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Slow mode — next message available in \(Self.formatClock(remSec))")
            .onChange(of: remSec) { _, nextVal in
                if nextVal <= 0 {
                    onExpired()
                }
            }
            .onChange(of: shakeTrigger) { _, _ in
                withAnimation(.spring(duration: 0.10, bounce: 0.55)) {
                    shakePhase = -3.5
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                    withAnimation(.spring(duration: 0.20, bounce: 0.35)) {
                        shakePhase = 0
                    }
                }
            }
        }
    }
}

// MARK: - Lightweight One-Shot Mac Location Helper (`CLLocationManager`)

@MainActor
private final class OneShotMacLocationFetcher: NSObject, CLLocationManagerDelegate {
    private var manager: CLLocationManager?
    private var completion: ((CLLocationCoordinate2D?) -> Void)?

    func requestCurrentCoordinate(_ onResult: @escaping (CLLocationCoordinate2D?) -> Void) {
        self.completion = onResult
        let mgr = manager ?? CLLocationManager()
        mgr.delegate = self
        self.manager = mgr

        if let cached = mgr.location?.coordinate {
            onResult(cached)
            self.completion = nil
            return
        }
        mgr.requestWhenInUseAuthorization()
        mgr.requestLocation()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coord = locations.last?.coordinate
        Task { @MainActor [weak self] in
            self?.completion?(coord)
            self?.completion = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.completion?(nil)
            self?.completion = nil
        }
    }
}

// MARK: - Apple Messages `+` Popover Row & Custom `28×28pt` Circular Badges

private struct PlusMenuRowButton<Badge: View>: View {
    let title: String
    var isRestricted: Bool = false
    @ViewBuilder let badge: () -> Badge
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                badge()
                    .frame(width: 28, height: 28)
                    .opacity(isRestricted ? 0.42 : 1.0)

                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(isRestricted ? GramgramPalette.secondaryLabel : GramgramPalette.primaryLabel)

                Spacer(minLength: 0)

                if isRestricted {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isHovered && !isRestricted ? Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065) : .clear)
            )
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(isRestricted)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct PlusSubmenuOptionRow: View {
    let title: String
    let subtitle: String
    let symbolName: String
    let tint: Color
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle()
                    .fill(tint.opacity(0.18))
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: symbolName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(tint)
                    }

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065) : .clear)
            )
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// Multicolor 8-petal Apple Photos flower badge on a crisp white `28×28pt` circle.
private struct ApplePhotosFlowerBadgeIcon: View {
    private static let petalColors: [Color] = [
        Color(red: 1.00, green: 0.58, blue: 0.00),
        Color(red: 1.00, green: 0.82, blue: 0.05),
        Color(red: 0.36, green: 0.82, blue: 0.28),
        Color(red: 0.18, green: 0.78, blue: 0.72),
        Color(red: 0.16, green: 0.58, blue: 0.98),
        Color(red: 0.48, green: 0.38, blue: 0.94),
        Color(red: 0.84, green: 0.32, blue: 0.76),
        Color(red: 1.00, green: 0.27, blue: 0.34)
    ]

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .shadow(color: .black.opacity(0.14), radius: 1.5, y: 0.5)

            ForEach(0..<8, id: \.self) { index in
                Capsule()
                    .fill(Self.petalColors[index].opacity(0.84))
                    .frame(width: 6.2, height: 10.2)
                    .offset(y: -4.8)
                    .rotationEffect(.degrees(Double(index) * 45.0))
            }
        }
        .frame(width: 28, height: 28)
    }
}

/// Iridescent peeled-sticker `28×28pt` circular badge.
private struct AppleStickersPeelBadgeIcon: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.56, green: 0.58, blue: 0.98),
                            Color(red: 0.36, green: 0.78, blue: 0.98)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .trim(from: 0.62, to: 0.92)
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(0.95), Color(white: 0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .rotationEffect(.degrees(18))
                .padding(2)
        }
        .frame(width: 28, height: 28)
    }
}

/// Cyan dashed-ring clock `28×28pt` badge.
private struct AppleSendLaterClockBadgeIcon: View {
    var body: some View {
        let cyan = Color(red: 0.20, green: 0.68, blue: 0.92)

        ZStack {
            Circle()
                .fill(cyan.opacity(0.18))

            Circle()
                .strokeBorder(
                    cyan,
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 2.6])
                )
                .padding(1.5)

            Circle()
                .fill(cyan)
                .padding(5.5)

            Image(systemName: "clock.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(cyan, .black.opacity(0.75))
        }
        .frame(width: 28, height: 28)
    }
}

/// Per-file `FileTransferSlot` leaf cell for `@gif` inline results so `LiquidGlassComposerBar` never to
/// subscribes global file maps.
private struct InlineGifStripCellView: View {
    let result: InlineGifResult
    let mainSlot: FileTransferSlot?
    let thumbSlot: FileTransferSlot?
    let onRequestDownload: () -> Void
    let onSelect: () -> Void

    init(
        store: GramgramStore,
        result: InlineGifResult,
        onSelect: @escaping () -> Void
    ) {
        self.result = result
        self.mainSlot = result.animation.map { store.fileSlot(for: $0.fileId) }
        self.thumbSlot = result.animation?.thumbnailFileId.map { store.fileSlot(for: $0) }
        self.onRequestDownload = {
            if let anim = result.animation {
                store.downloadFile(fileId: anim.fileId, priority: 20)
            }
        }
        self.onSelect = onSelect
    }

    var body: some View {
        Button(action: onSelect) {
            NativeLoopingGifView(
                inlineGif: result,
                localFileURL: mainSlot?.localURL,
                thumbnailURL: thumbSlot?.localURL,
                contentMode: .fill,
                onRequestDownload: onRequestDownload
            )
            .frame(width: 112, height: 80)
            .clipShape(.rect(cornerRadius: 10))
            .allowsHitTesting(false)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressButtonStyle())
    }
}
