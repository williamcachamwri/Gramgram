import AppKit
import SwiftUI

/// 1:1 Apple `Messages.app` macOS Tahoe inline "New Message" (`"To:"` / `"Đến:"`) stage:
/// - **Top**: Full-width `.adaptiveFunctionalGlass` capsule with `"To:"` prompt, live `@username / name / phone`
///   field, keyboard-navigable (`↑` / `↓` / `Return` / `Esc`) selection, and trailing circular `+` directory/group trigger.
/// - **Floating Dropdown Card**: Pure `.messagesFloatingSidebarGlass(cornerRadius: 16)` autocomplete card matching
///   `Messages.app` 1:1 (`#0A84FF` active row pill, `32pt` circular avatar, name + handle/phone, trailing `>` info button).
/// - **Bottom**: Identical Apple `Messages.app` Liquid Glass composer bar (`+` `[Message]` `😄`) so typing a message
///   and pressing `Return` immediately resolves the `"To:"` recipient, opens the chat, and sends with fly-up spring motion.
struct NewMessageComposeStageView: View {
    @Bindable var store: GramgramStore
    var router: WorkspaceSheetRouter
    @Binding var isSidebarVisible: Bool
    @Binding var composerFocusTick: Int

    @State private var highlightedIndex: Int = 0
    @State private var isPlusDirectoryPopoverPresented = false
    @State private var draftMessageText: String = ""
    @State private var isResolvingAndSending = false

    @FocusState private var isToFieldFocused: Bool
    @FocusState private var isDraftFieldFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var trimmedQuery: String {
        store.newMessageRecipientQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var candidates: [NewMessageRecipientCandidate] {
        store.resolvedNewMessageCandidates(for: store.newMessageRecipientQuery)
    }

    private var shouldShowDropdown: Bool {
        store.newMessageLockedRecipient == nil && !trimmedQuery.isEmpty && !candidates.isEmpty
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Subtle click-background to dismiss dropdown focus if needed
            Color.clear
                .contentShape(Rectangle())

            VStack(spacing: 0) {
                topToRecipientBar
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.top, 10)

                Spacer(minLength: 0)

                bottomDraftComposerBar
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.bottom, 10)
            }

            if shouldShowDropdown {
                recipientAutocompleteDropdown
                    .padding(.top, 54)
                    .padding(.leading, isSidebarVisible ? 26 : 96)
                    .transition(
                        .asymmetric(
                            insertion: .opacity
                                .combined(with: .scale(scale: 0.96, anchor: .topLeading))
                                .combined(with: .offset(y: -4)),
                            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .topLeading))
                        )
                    )
                    .zIndex(80)
            }
        }
        .animation(
            GramgramMotion.resolved(.spring(response: 0.28, dampingFraction: 0.86), reduceMotion: reduceMotion),
            value: shouldShowDropdown
        )
        .onAppear {
            highlightedIndex = 0
            DispatchQueue.main.async {
                isToFieldFocused = true
            }
        }
        .onChange(of: store.newMessageRecipientQuery) { _, _ in
            highlightedIndex = 0
        }
    }

    // MARK: - Top `"To:"` Liquid Glass Capsule Bar (1:1 Apple Messages Image 2 & Image 3)

    private var topToRecipientBar: some View {
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)

        return HStack(spacing: 8) {
            if !isSidebarVisible {
                Color.clear
                    .frame(width: 66, height: 32)

                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isSidebarVisible = true
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(chromeFg)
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
            }

            HStack(spacing: 8) {
                Text("To:")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                if let locked = store.newMessageLockedRecipient {
                    lockedRecipientChip(locked)
                }

                TextField("", text: $store.newMessageRecipientQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .focused($isToFieldFocused)
                    .onKeyPress(.downArrow) {
                        guard shouldShowDropdown else { return .ignored }
                        withAnimation(.interactiveSpring(response: 0.20, dampingFraction: 0.88)) {
                            highlightedIndex = min(candidates.count - 1, highlightedIndex + 1)
                        }
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        guard shouldShowDropdown else { return .ignored }
                        withAnimation(.interactiveSpring(response: 0.20, dampingFraction: 0.88)) {
                            highlightedIndex = max(0, highlightedIndex - 1)
                        }
                        return .handled
                    }
                    .onKeyPress(.return) {
                        guard !candidates.isEmpty else { return .ignored }
                        let clamped = min(max(0, highlightedIndex), candidates.count - 1)
                        selectCandidate(candidates[clamped], openInspector: false)
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            if !store.newMessageRecipientQuery.isEmpty {
                                store.newMessageRecipientQuery = ""
                            } else {
                                store.cancelComposingNewMessage()
                            }
                        }
                        return .handled
                    }

                Spacer(minLength: 4)

                Button {
                    isPlusDirectoryPopoverPresented.toggle()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(chromeFg)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.07))
                        )
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help("Choose Contact, New Group, or New Channel")
                .popover(isPresented: $isPlusDirectoryPopoverPresented, arrowEdge: .bottom) {
                    plusDirectoryPopover
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 7)
            .frame(height: 38)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
    }

    private func lockedRecipientChip(_ recipient: NewMessageRecipientCandidate) -> some View {
        HStack(spacing: 5) {
            PeerAvatarView(
                peerID: recipient.avatarPeerId,
                title: recipient.title,
                avatarURL: store.fileURL(for: recipient.avatarFileId),
                size: 18,
                overridePalette: TelegramPeerColor(slot: recipient.colorSlot),
                isDecorative: true
            )

            Text(recipient.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)

            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    store.newMessageLockedRecipient = nil
                    isToFieldFocused = true
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 4)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(GramgramPalette.iMessageBlue))
    }

    // MARK: - Floating Autocomplete Dropdown Card (1:1 Apple Messages Image 3)

    private var recipientAutocompleteDropdown: some View {
        let list = candidates

        return ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, candidate in
                    recipientDropdownRow(
                        candidate: candidate,
                        isHighlighted: index == highlightedIndex,
                        onHoverChanged: { hovering in
                            if hovering && highlightedIndex != index {
                                highlightedIndex = index
                            }
                        }
                    )
                }
            }
            .padding(6)
        }
        .frame(width: 344)
        .frame(maxHeight: min(416, CGFloat(list.count) * 52 + 16))
        .messagesFloatingSidebarGlass(cornerRadius: 16)
    }

    private func recipientDropdownRow(
        candidate: NewMessageRecipientCandidate,
        isHighlighted: Bool,
        onHoverChanged: @escaping (Bool) -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Button {
                selectCandidate(candidate, openInspector: false)
            } label: {
                HStack(spacing: 10) {
                    if candidate.isRawLookup {
                        ZStack {
                            Circle()
                                .fill(isHighlighted ? Color.white.opacity(0.24) : Color.secondary.opacity(0.26))
                            Image(systemName: "person.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 32, height: 32)
                    } else {
                        PeerAvatarView(
                            peerID: candidate.avatarPeerId,
                            title: candidate.title,
                            avatarURL: store.fileURL(for: candidate.avatarFileId),
                            size: 32,
                            isOnline: candidate.isOnline,
                            overridePalette: TelegramPeerColor(slot: candidate.colorSlot),
                            isDecorative: true
                        )
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(candidate.title)
                                .font(.system(size: 13.5, weight: isHighlighted ? .semibold : .medium))
                                .foregroundStyle(isHighlighted ? Color.white : GramgramPalette.iMessageBlue)
                                .lineLimit(1)

                            if candidate.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(isHighlighted ? Color.white : GramgramPalette.iMessageBlue)
                            }
                        }

                        if !candidate.subtitle.isEmpty {
                            Text(candidate.subtitle)
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(
                                    isHighlighted
                                        ? Color.white.opacity(0.90)
                                        : GramgramPalette.iMessageBlue.opacity(0.82)
                                )
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !candidate.isRawLookup {
                Button {
                    selectCandidate(candidate, openInspector: true)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isHighlighted ? Color.white : GramgramPalette.secondaryLabel)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(
                                    isHighlighted
                                        ? Color.white.opacity(0.24)
                                        : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06)
                                )
                        )
                }
                .buttonStyle(TactilePressButtonStyle())
                .opacity(isHighlighted ? 1.0 : 0.72)
                .help("Open Conversation Details")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            if isHighlighted {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(GramgramPalette.iMessageBlue)
            }
        }
        .onHover(perform: onHoverChanged)
    }

    // MARK: - Trailing `+` Popover (Telegram Group / Channel Creation + Quick Contacts Picker)

    private var plusDirectoryPopover: some View {
        let quickContacts = store.resolvedNewMessageCandidates(for: "")

        return VStack(alignment: .leading, spacing: 4) {
            Button {
                isPlusDirectoryPopoverPresented = false
                store.cancelComposingNewMessage()
                router.present(.createGroupOrChannel(mode: .basicGroup))
            } label: {
                popoverActionLabel(title: "New Group…", symbol: "person.2.fill")
            }
            .buttonStyle(.plain)

            Button {
                isPlusDirectoryPopoverPresented = false
                store.cancelComposingNewMessage()
                router.present(.createGroupOrChannel(mode: .channel))
            } label: {
                popoverActionLabel(title: "New Channel…", symbol: "megaphone.fill")
            }
            .buttonStyle(.plain)

            if !quickContacts.isEmpty {
                Divider()
                    .padding(.vertical, 3)

                Text("Suggested")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 2)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(quickContacts.prefix(24)) { item in
                            Button {
                                isPlusDirectoryPopoverPresented = false
                                selectCandidate(item, openInspector: false)
                            } label: {
                                HStack(spacing: 8) {
                                    PeerAvatarView(
                                        peerID: item.avatarPeerId,
                                        title: item.title,
                                        avatarURL: store.fileURL(for: item.avatarFileId),
                                        size: 28,
                                        isOnline: item.isOnline,
                                        overridePalette: TelegramPeerColor(slot: item.colorSlot),
                                        isDecorative: true
                                    )

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(GramgramPalette.primaryLabel)
                                            .lineLimit(1)
                                        if !item.subtitle.isEmpty {
                                            Text(item.subtitle)
                                                .font(.system(size: 11))
                                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(8)
        .frame(width: 268)
    }

    private func popoverActionLabel(title: String, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)
                .frame(width: 22)

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(GramgramPalette.primaryLabel)

            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Bottom Composer Bar (`+` `[Message]` `😄` — 1:1 Apple Messages Image 2)

    private var bottomDraftComposerBar: some View {
        let chromeFg = GramgramPalette.floatingChromeIcon(for: colorScheme)
        let hasText = !draftMessageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(alignment: .bottom, spacing: 8) {
            Button {
                isPlusDirectoryPopoverPresented.toggle()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(chromeFg)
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

            HStack(spacing: 8) {
                TextField("Message", text: $draftMessageText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($isDraftFieldFocused)
                    .onSubmit {
                        sendDraftToActiveCandidate()
                    }

                Button {
                    if hasText {
                        sendDraftToActiveCandidate()
                    }
                } label: {
                    if hasText {
                        Image(systemName: "arrow.up.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, GramgramPalette.iMessageBlue)
                            .font(.system(size: 22, weight: .semibold))
                    } else {
                        Image(systemName: "waveform")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                            .frame(width: 22, height: 22)
                    }
                }
                .buttonStyle(TactilePressButtonStyle())
                .disabled(isResolvingAndSending)
            }
            .padding(.leading, 13)
            .padding(.trailing, 6)
            .padding(.vertical, 5)
            .frame(minHeight: 34)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )

            Button {
                isDraftFieldFocused = true
                NSApp.orderFrontCharacterPalette(nil)
            } label: {
                Image(systemName: "face.smiling")
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(chromeFg)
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
        }
    }

    // MARK: - Recipient Activation & Direct Send

    private func selectCandidate(_ candidate: NewMessageRecipientCandidate, openInspector: Bool) {
        let carryDraft = draftMessageText
        Task {
            if let chatId = await store.activateNewMessageRecipient(candidate, openInspector: openInspector) {
                if !carryDraft.isEmpty && store.composerText.isEmpty {
                    store.composerText = carryDraft
                }
                if store.selectedChatId == chatId {
                    composerFocusTick &+= 1
                }
            }
        }
    }

    private func sendDraftToActiveCandidate() {
        let messageToSend = draftMessageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !messageToSend.isEmpty, !isResolvingAndSending else { return }

        let targetCandidate: NewMessageRecipientCandidate? = store.newMessageLockedRecipient
            ?? (!candidates.isEmpty ? candidates[min(max(0, highlightedIndex), candidates.count - 1)] : nil)

        guard let targetCandidate else {
            isToFieldFocused = true
            return
        }

        isResolvingAndSending = true
        Task {
            defer { isResolvingAndSending = false }
            if let chatId = await store.activateNewMessageRecipient(targetCandidate, openInspector: false) {
                draftMessageText = ""
                await store.sendText(messageToSend, chatId: chatId)
                composerFocusTick &+= 1
            }
        }
    }
}
