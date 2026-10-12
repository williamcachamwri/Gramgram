import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of `tdesktop/Telegram/SourceFiles/boxes/peer_list_box.cpp` and `share_box.cpp`.
///
/// Forwards real TDLib messages (`forwardMessages`) over native translucent Liquid Glass sheet surfaces
/// with a rounded iMessage `Search` pill, `40pt` `PeerAvatarView` rows, `64pt` inset hairlines, and copy/caption options.
public struct ForwardDestinationSheet: View {
    @Bindable public var store: GramgramStore
    private let explicitMessages: [ChatMessage]?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText: String = ""
    @State private var selectedTargetChatIds: Set<Int64> = []
    @State private var optionalComment: String = ""
    @State private var hideSenderName: Bool = false
    @State private var removeCaptions: Bool = false
    @State private var isForwarding: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, messagesToForward: [ChatMessage]? = nil) {
        self.store = store
        self.explicitMessages = messagesToForward
    }

    private var messages: [ChatMessage] {
        let source = explicitMessages ?? store.forwardingMessages
        return source.filter(\.canBeForwarded)
    }

    private var destinationDialogs: [DialogSummary] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.dialogs
            .filter { dialog in
                // Exclude read-only channels & restricted groups where the user lacks send permission (`1:1 tdesktop` `ShareBox`)
                guard dialog.kind == .savedMessages || store.effectivePermissions(for: dialog.id).canSendBasicMessages else {
                    return false
                }
                guard trimmed.isEmpty == false else { return true }
                return dialog.title.localizedStandardContains(trimmed)
                    || dialog.handle.localizedStandardContains(trimmed)
            }
            .sorted { lhs, rhs in
                if (lhs.kind == .savedMessages) != (rhs.kind == .savedMessages) {
                    return lhs.kind == .savedMessages
                }
                return lhs.lastActivityAt > rhs.lastActivityAt
            }
    }

    private var canForward: Bool {
        !messages.isEmpty && !selectedTargetChatIds.isEmpty && !isForwarding
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            SubsystemSearchPill(prompt: "Search", text: $searchText)
                .padding(.horizontal, GramgramSpacing.lg)
                .padding(.bottom, GramgramSpacing.sm)

            Divider().opacity(0.45)

            destinationList

            Divider().opacity(0.45)

            optionsAndCommentSection
                .padding(.horizontal, GramgramSpacing.lg)
                .padding(.vertical, GramgramSpacing.md)
        }
        .frame(minWidth: 480, idealWidth: 520, minHeight: 500, idealHeight: 580)
    }

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                Button("Cancel") {
                    store.isForwardSheetPresented = false
                    dismiss()
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.cancelAction)

                Spacer()

                VStack(spacing: 2) {
                    Text(messages.count == 1 ? "Forward Message" : "Forward \(messages.count) Messages")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    if selectedTargetChatIds.isEmpty == false {
                        Text("\(selectedTargetChatIds.count) destination\(selectedTargetChatIds.count == 1 ? "" : "s") selected")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                    }
                }

                Spacer()

                Button("Send") {
                    performForward()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(!canForward)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.top, GramgramSpacing.md)
            .padding(.bottom, GramgramSpacing.sm)
        }
    }

    @ViewBuilder
    private var destinationList: some View {
        let dialogs = destinationDialogs
        if messages.isEmpty {
            ContentUnavailableView(
                "No Forwardable Messages",
                systemImage: "arrowshape.turn.up.right",
                description: Text("Select one or more forwardable messages in a conversation first.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if dialogs.isEmpty {
            ContentUnavailableView(
                searchText.isEmpty ? "No Conversations" : "No Results",
                systemImage: "magnifyingglass",
                description: Text("Try another conversation title or @username.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(dialogs.enumerated()), id: \.element.id) { index, dialog in
                        destinationRow(for: dialog)

                        if index < dialogs.count - 1 {
                            Divider()
                                .opacity(0.40)
                                .padding(.leading, SubsystemTahoeStyle.avatarRowDividerInset + 28)
                        }
                    }
                }
                .padding(.horizontal, GramgramSpacing.md)
                .padding(.vertical, GramgramSpacing.xs)
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        }
    }

    private func destinationRow(for dialog: DialogSummary) -> some View {
        let isSelected = selectedTargetChatIds.contains(dialog.id)
        return Button {
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                if isSelected {
                    selectedTargetChatIds.remove(dialog.id)
                } else {
                    selectedTargetChatIds.insert(dialog.id)
                }
            }
        } label: {
            HStack(spacing: GramgramSpacing.sm) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? SubsystemTahoeStyle.messagesBlue : GramgramPalette.tertiaryLabel)
                    .contentTransition(.symbolEffect(.replace))

                PeerAvatarView(
                    dialog: dialog,
                    avatarURL: store.fileURL(for: dialog.avatarFileId),
                    size: 40
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(dialog.title)
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)
                    Text(dialog.presence.subtitle)
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }

                Spacer()
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, GramgramSpacing.xs)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? SubsystemTahoeStyle.messagesBlue.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: dialog.avatarFileId) {
            if let fileId = dialog.avatarFileId, store.fileURL(for: fileId) == nil {
                store.downloadFile(fileId: fileId)
            }
        }
    }

    private var optionsAndCommentSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.lg) {
                Toggle("Hide Sender Name", isOn: $hideSenderName)
                    .font(GramgramTypography.controlLabel)
                    .tint(SubsystemTahoeStyle.messagesBlue)

                Toggle("Remove Captions", isOn: $removeCaptions)
                    .font(GramgramTypography.controlLabel)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                    .disabled(!hideSenderName)
            }
            .onChange(of: hideSenderName) { _, newValue in
                if !newValue {
                    removeCaptions = false
                }
            }

            TextField("Add a comment…", text: $optionalComment)
                .textFieldStyle(.roundedBorder)
                .font(GramgramTypography.bodyMessage)

            if let errorMessage {
                Text(errorMessage)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.destructive)
            }
        }
    }

    private func performForward() {
        guard canForward else { return }
        let groupedByOrigin = Dictionary(grouping: messages, by: \.chatId)
        let targets = Array(selectedTargetChatIds)
        let sendCopy = hideSenderName
        let stripCaption = hideSenderName && removeCaptions
        let comment = optionalComment.trimmingCharacters(in: .whitespacesAndNewlines)

        errorMessage = nil
        isForwarding = true
        Task {
            do {
                for targetChatId in targets {
                    var didSendComment = false
                    for (originChatId, items) in groupedByOrigin {
                        let ids = items.map(\.id)
                        try await store.forwardMessages(
                            fromChatId: originChatId,
                            toChatId: targetChatId,
                            messageIds: ids,
                            sendCopy: sendCopy,
                            removeCaption: stripCaption,
                            comment: didSendComment ? nil : (comment.isEmpty ? nil : comment)
                        )
                        didSendComment = true
                    }
                    if targets.count == 1 {
                        store.selectedChatId = targetChatId
                    }
                }
                isForwarding = false
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isForwarding = false
            }
        }
    }
}
