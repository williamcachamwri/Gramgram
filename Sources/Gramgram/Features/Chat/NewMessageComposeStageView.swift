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


}
