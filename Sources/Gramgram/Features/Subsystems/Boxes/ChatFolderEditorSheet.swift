import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of
/// `tdesktop/Telegram/SourceFiles/boxes/filters/edit_filter_box.cpp`.
public struct ChatFolderEditorSheet: View {
    private static let supportedIconNames: [(name: String, symbol: String)] = [
        ("Custom", "folder"),
        ("Unread", "envelope.badge"),
        ("Bots", "cpu"),
        ("Channels", "megaphone"),
        ("Groups", "person.3"),
        ("Private", "person"),
        ("Favorite", "star"),
        ("Work", "briefcase"),
        ("Study", "book"),
        ("Travel", "airplane"),
        ("Home", "house"),
        ("Game", "gamecontroller"),
        ("Sport", "figure.run"),
        ("Palette", "paintpalette"),
        ("Note", "note.text")
    ]

    private enum ExplicitChatPickerTab: String, CaseIterable, Identifiable {
        case included
        case excluded

        var id: String { rawValue }

        var title: String {
            switch self {
            case .included: "Include"
            case .excluded: "Exclude"
            }
        }
    }

    @Bindable public var store: GramgramStore
    public let editingFolderId: Int32?

    @Environment(\.dismiss) private var dismiss

    @State private var detail = ChatFolderDetail(
        title: "",
        iconName: "Custom",
        excludeArchived: true,
        includeContacts: true,
        includeNonContacts: false,
        includeBots: false,
        includeGroups: true,
        includeChannels: false
    )
    @State private var explicitPickerTab: ExplicitChatPickerTab = .included
    @State private var chatFilterSearch: String = ""
    @State private var isLoadingExisting: Bool = false
    @State private var isSaving: Bool = false
    @State private var isConfirmingDelete: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, editingFolderId: Int32? = nil) {
        self.store = store
        self.editingFolderId = editingFolderId
    }

    private var hasAnyIncludedCriteria: Bool {
        detail.includeContacts
            || detail.includeNonContacts
            || detail.includeGroups
            || detail.includeChannels
            || detail.includeBots
            || !detail.includedChatIds.isEmpty
    }

    private var canSave: Bool {
        let trimmed = detail.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty == false && trimmed.count <= 12 && hasAnyIncludedCriteria && !isSaving
    }

    private var filteredDialogs: [DialogSummary] {
        let needle = chatFilterSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.dialogs.filter { dialog in
            guard needle.isEmpty == false else { return true }
            return dialog.title.localizedStandardContains(needle)
                || dialog.handle.localizedStandardContains(needle)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().opacity(0.45)

            if isLoadingExisting {
                VStack(spacing: GramgramSpacing.sm) {
                    ProgressView()
                    Text("Loading folder…")
                        .font(GramgramTypography.sidebarSecondary)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: GramgramSpacing.lg) {
                        nameAndIconSection

                        chatTypesSection

                        explicitChatsSection

                        if let folderId = editingFolderId {
                            FolderShareLinksSection(
                                store: store,
                                folderId: folderId,
                                includedChatIds: Array(detail.includedChatIds)
                            )
                        }

                        if editingFolderId != nil {
                            Button(role: .destructive) {
                                isConfirmingDelete = true
                            } label: {
                                Text("Delete Folder")
                                    .font(GramgramTypography.rowTitle)
                                    .foregroundStyle(SubsystemTahoeStyle.callHangupRed)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, GramgramSpacing.sm)
                            }
                            .buttonStyle(.plain)
                            .subsystemGroupCard(cornerRadius: 14)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.destructive)
                        }
                    }
                    .padding(GramgramSpacing.lg)
                }
                .scrollContentBackground(.hidden)
                .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
            }
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 540, idealHeight: 640)
        .confirmationDialog(
            "Delete Folder \"\(detail.title)\"?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Folder", role: .destructive) {
                deleteExistingFolder()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deleting a folder removes the filter tab without leaving or deleting any conversations.")
        }
        .task(id: editingFolderId) {
            guard let folderId = editingFolderId else { return }
            isLoadingExisting = true
            if let fetched = await store.fetchChatFolderDetail(folderId: folderId) {
                detail = fetched
            }
            isLoadingExisting = false
        }
    }

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.cancelAction)

                Spacer()

                Text(editingFolderId == nil ? "New Folder" : "Edit Folder")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                if isSaving {
                    ProgressView().controlSize(.small)
                }

                Button("Save") {
                    saveFolder()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.vertical, GramgramSpacing.md)
        }
    }

    private var nameAndIconSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.md) {
            HStack(spacing: GramgramSpacing.sm) {
                TextField("Folder Name (up to 12 characters)", text: $detail.title)
                    .textFieldStyle(.roundedBorder)
                    .font(GramgramTypography.bodyMessage)

                Text("\(detail.title.trimmingCharacters(in: .whitespacesAndNewlines).count)/12")
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(
                        detail.title.trimmingCharacters(in: .whitespacesAndNewlines).count > 12
                            ? GramgramPalette.destructive
                            : GramgramPalette.secondaryLabel
                    )
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: GramgramSpacing.xs), count: 5),
                spacing: GramgramSpacing.xs
            ) {
                ForEach(Self.supportedIconNames, id: \.name) { entry in
                    let isSelected = detail.iconName == entry.name
                    Button {
                        detail.iconName = entry.name
                    } label: {
                        HStack(spacing: GramgramSpacing.xxs) {
                            Image(systemName: entry.symbol)
                                .font(GramgramTypography.controlLabel)
                            Text(entry.name)
                                .font(GramgramTypography.captionMeta)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, GramgramSpacing.xs)
                        .padding(.horizontal, GramgramSpacing.xs)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? SubsystemTahoeStyle.messagesBlue.opacity(0.18) : Color.clear)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    isSelected ? SubsystemTahoeStyle.messagesBlue : Color.primary.opacity(0.08),
                                    lineWidth: 0.75
                                )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private var chatTypesSection: some View {
        HStack(alignment: .top, spacing: GramgramSpacing.md) {
            VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
                Text("Included Types")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Toggle("Contacts", isOn: $detail.includeContacts)
                Toggle("Non-Contacts", isOn: $detail.includeNonContacts)
                Toggle("Groups", isOn: $detail.includeGroups)
                Toggle("Channels", isOn: $detail.includeChannels)
                Toggle("Bots", isOn: $detail.includeBots)
            }
            .font(GramgramTypography.bodyMessage)
            .tint(SubsystemTahoeStyle.messagesBlue)
            .padding(GramgramSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .subsystemGroupCard(cornerRadius: 14)

            VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
                Text("Excluded States")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Toggle("Muted Chats", isOn: $detail.excludeMuted)
                Toggle("Read Chats", isOn: $detail.excludeRead)
                Toggle("Archived Chats", isOn: $detail.excludeArchived)
            }
            .font(GramgramTypography.bodyMessage)
            .tint(SubsystemTahoeStyle.messagesBlue)
            .padding(GramgramSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .subsystemGroupCard(cornerRadius: 14)
        }
    }

    private var explicitChatsSection: some View {
        let dialogs = filteredDialogs
        return VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                SubsystemSearchPill(prompt: "Search Chats", text: $chatFilterSearch)

                Picker("List Mode", selection: $explicitPickerTab) {
                    ForEach(ExplicitChatPickerTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 156)
            }

            VStack(spacing: 0) {
                if dialogs.isEmpty {
                    Text("No conversations match your filter.")
                        .font(GramgramTypography.sidebarSecondary)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(maxWidth: .infinity)
                        .padding(GramgramSpacing.xl)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(dialogs.enumerated()), id: \.element.id) { index, dialog in
                                explicitDialogRow(dialog)
                                if index < dialogs.count - 1 {
                                    Divider()
                                        .opacity(0.40)
                                        .padding(.leading, SubsystemTahoeStyle.avatarRowDividerInset + 20)
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 160, maxHeight: 220)
                }
            }
            .subsystemGroupCard(cornerRadius: 14)
        }
    }

    private func explicitDialogRow(_ dialog: DialogSummary) -> some View {
        let activeSet: [Int64] = explicitPickerTab == .included ? detail.includedChatIds : detail.excludedChatIds
        let isSelected = activeSet.contains(dialog.id)

        return Button {
            toggleDialogSelection(dialog.id)
        } label: {
            HStack(spacing: GramgramSpacing.sm) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? SubsystemTahoeStyle.messagesBlue : GramgramPalette.tertiaryLabel)

                PeerAvatarView(
                    dialog: dialog,
                    avatarURL: store.fileURL(for: dialog.avatarFileId),
                    size: 36
                )

                Text(dialog.title)
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Spacer()
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, GramgramSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleDialogSelection(_ chatId: Int64) {
        switch explicitPickerTab {
        case .included:
            if let idx = detail.includedChatIds.firstIndex(of: chatId) {
                detail.includedChatIds.remove(at: idx)
            } else {
                detail.includedChatIds.append(chatId)
                detail.excludedChatIds.removeAll { $0 == chatId }
            }
        case .excluded:
            if let idx = detail.excludedChatIds.firstIndex(of: chatId) {
                detail.excludedChatIds.remove(at: idx)
            } else {
                detail.excludedChatIds.append(chatId)
                detail.includedChatIds.removeAll { $0 == chatId }
            }
        }
    }

    private func saveFolder() {
        guard canSave else { return }
        errorMessage = nil
        isSaving = true
        Task {
            do {
                if let folderId = editingFolderId {
                    try await store.editChatFolder(folderId: folderId, detail)
                } else {
                    try await store.createChatFolder(detail)
                }
                isSaving = false
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }

    private func deleteExistingFolder() {
        guard let folderId = editingFolderId else { return }
        isSaving = true
        Task {
            do {
                try await store.deleteChatFolder(folderId: folderId)
                isSaving = false
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}
