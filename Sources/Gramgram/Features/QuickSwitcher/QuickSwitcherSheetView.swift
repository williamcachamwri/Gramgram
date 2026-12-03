import SwiftUI

/// Keyboard-driven `⌘K` Quick Switcher sheet for jumping across TDLib conversations, contacts, and
/// `@public` handles.
public struct QuickSwitcherSheetView: View {
    @Bindable public var store: GramgramStore
    @Environment(\.dismiss) private var dismiss

    @State private var filterText = ""
    @State private var highlightedIndex = 0
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var isSearchFieldFocused: Bool

    public init(store: GramgramStore) {
        self.store = store
    }

    private enum SwitcherTarget: Identifiable {
        case dialog(DialogSummary)
        case contact(TelegramUserProfile)

        var id: String {
            switch self {
            case .dialog(let d): "dialog-\(d.id)"
            case .contact(let c): "contact-\(c.id)"
            }
        }
    }

    private var matchingTargets: [SwitcherTarget] {
        let trimmed = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return store.dialogs.prefix(30).map(SwitcherTarget.dialog)
        }

        let localDialogs = store.dialogs.filter {
            $0.title.localizedStandardContains(trimmed)
                || $0.handle.localizedStandardContains(trimmed)
                || $0.lastMessagePreview.localizedStandardContains(trimmed)
        }
        let seenChatIds = Set(localDialogs.map(\.id))
        let seenPeerIds = Set(localDialogs.map(\.peerId))

        let publicDialogs = store.publicSearchDialogs.filter { !seenChatIds.contains($0.id) }
        let matchingContacts = store.contacts.filter { contact in
            !seenPeerIds.contains(contact.id)
                && (contact.fullName.localizedStandardContains(trimmed)
                    || contact.username.localizedStandardContains(trimmed)
                    || contact.phoneNumber.localizedStandardContains(trimmed))
        }

        return localDialogs.map(SwitcherTarget.dialog)
            + matchingContacts.map(SwitcherTarget.contact)
            + publicDialogs.map(SwitcherTarget.dialog)
    }

    public var body: some View {
        let targets = matchingTargets

        VStack(spacing: 0) {
            HStack(spacing: GramgramSpacing.sm) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                TextField("Jump to conversation, contact, or @username…", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFieldFocused)
                    .onSubmit {
                        commitSelection()
                    }

                Button("Esc") {
                    dismiss()
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
            }
            .padding(GramgramSpacing.md)

            Divider()

            if targets.isEmpty {
                VStack(spacing: GramgramSpacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("No Matching Conversations")
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: GramgramSpacing.xxs) {
                            ForEach(Array(targets.enumerated()), id: \.element.id) { idx, target in
                                switcherRow(target, isHighlighted: idx == highlightedIndex)
                                    .id(idx)
                            }
                        }
                        .padding(GramgramSpacing.xs)
                    }
                    .onChange(of: highlightedIndex) { _, newIdx in
                        proxy.scrollTo(newIdx, anchor: .center)
                    }
                }
            }
        }
        .frame(width: 500, height: 380)
        .onAppear {
            isSearchFieldFocused = true
        }
        .onChange(of: filterText) { _, updated in
            highlightedIndex = 0
            searchTask?.cancel()
            let trimmed = updated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { return }
            searchTask = Task {
                try? await Task.sleep(for: .milliseconds(240))
                guard !Task.isCancelled else { return }
                await store.performGlobalChatSearch(trimmed)
            }
        }
        .onKeyPress(.downArrow) {
            let count = targets.count
            if count > 0 {
                highlightedIndex = (highlightedIndex + 1) % count
            }
            return .handled
        }
        .onKeyPress(.upArrow) {
            let count = targets.count
            if count > 0 {
                highlightedIndex = (highlightedIndex - 1 + count) % count
            }
            return .handled
        }
    }

    private func switcherRow(_ target: SwitcherTarget, isHighlighted: Bool) -> some View {
        Button {
            activate(target)
        } label: {
            HStack(spacing: GramgramSpacing.sm) {
                switch target {
                case .dialog(let dialog):
                    PeerAvatarView(
                        dialog: dialog,
                        avatarURL: store.fileURL(for: dialog.avatarFileId),
                        size: 36
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(dialog.title)
                            .font(GramgramTypography.rowTitle)
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)

                        Text(dialog.handle.isEmpty ? dialog.presence.subtitle : dialog.handle)
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }

                    Spacer()

                    if dialog.unreadCount > 0 {
                        Text(dialog.unreadCount, format: .number.grouping(.never))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(GramgramPalette.unreadBadgeFill))
                    }

                case .contact(let contact):
                    PeerAvatarView(
                        peerID: contact.id,
                        title: contact.fullName,
                        avatarURL: store.fileURL(for: contact.avatarFileId),
                        size: 36,
                        isOnline: contact.presence.isOnlineIndicatorVisible,
                        overridePalette: TelegramPeerColor(slot: contact.colorSlot)
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(contact.fullName)
                            .font(GramgramTypography.rowTitle)
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)

                        Text(contact.username.isEmpty ? "Contact" : "@\(contact.username)")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }

                    Spacer()
                }
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, GramgramSpacing.xs)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHighlighted ? GramgramPalette.accent.opacity(0.16) : .clear)
            )
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func commitSelection() {
        let targets = matchingTargets
        guard targets.indices.contains(highlightedIndex) else { return }
        activate(targets[highlightedIndex])
    }

    private func activate(_ target: SwitcherTarget) {
        switch target {
        case .dialog(let dialog):
            if dialog.isArchived {
                store.selectedChatList = .archive
            } else if dialog.sortOrder(in: store.selectedChatList) == 0 {
                store.selectedChatList = .main
            }
            store.selectedChatId = dialog.id
            dismiss()

        case .contact(let contact):
            Task {
                if let chatId = await store.openPrivateChat(userId: contact.id) {
                    store.selectedChatList = .main
                    store.selectedChatId = chatId
                    dismiss()
                }
            }
        }
    }
}
