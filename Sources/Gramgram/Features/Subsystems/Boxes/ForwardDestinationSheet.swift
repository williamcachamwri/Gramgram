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
    @State private var customCaptionOverride: String = ""
    @State private var isEditingCustomCaption: Bool = false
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
                .padding(.bottom, GramgramSpacing.xs)

            if !selectedTargetChatIds.isEmpty {
                selectedRecipientsStrip
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.xs)
            }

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

    private var hasCaptionedMedia: Bool {
        messages.contains { msg in
            switch msg.content {
            case .photo(_, let cap), .video(_, let cap), .document(_, let cap), .animation(_, let cap), .audio(_, let cap), .voiceNote(_, let cap):
                return !cap.text.isEmpty || true
            default:
                return false
            }
        }
    }

    private var forwardModeSummaryLabel: String {
        let countLabel = messages.count == 1 ? "1 message" : "\(messages.count) messages"
        var details: [String] = [countLabel]
        if hideSenderName || removeCaptions || isEditingCustomCaption {
            details.append("Sender hidden")
        } else {
            details.append("Shows original sender")
        }
        if isEditingCustomCaption && !customCaptionOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            details.append("Custom caption")
        } else if removeCaptions {
            details.append("Captions hidden")
        }
        return details.joined(separator: " · ")
    }

    private var selectedRecipientsStrip: some View {
        let picked = store.dialogs.filter { selectedTargetChatIds.contains($0.id) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(picked) { dialog in
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            _ = selectedTargetChatIds.remove(dialog.id)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            PeerAvatarView(
                                dialog: dialog,
                                avatarURL: store.fileURL(for: dialog.avatarFileId),
                                size: 18
                            )
                            Text(dialog.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .lineLimit(1)
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule()
                                .fill(SubsystemTahoeStyle.messagesBlue.opacity(0.13))
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var optionsAndCommentSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            // `1:1 tdesktop` `ForwardOptionsBox` summary & independent toggles
            HStack(spacing: 6) {
                Image(systemName: (hideSenderName || removeCaptions || isEditingCustomCaption) ? "eye.slash.fill" : "arrowshape.turn.up.right.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                Text(forwardModeSummaryLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)
                Spacer()
            }

            HStack(spacing: GramgramSpacing.md) {
                Toggle("Hide Sender Name", isOn: $hideSenderName)
                    .font(GramgramTypography.controlLabel)
                    .tint(SubsystemTahoeStyle.messagesBlue)

                if hasCaptionedMedia {
                    Toggle("Hide Captions", isOn: $removeCaptions)
                        .font(GramgramTypography.controlLabel)
                        .tint(SubsystemTahoeStyle.messagesBlue)
                        .onChange(of: removeCaptions) { _, enabled in
                            if enabled {
                                hideSenderName = true
                                isEditingCustomCaption = false
                            }
                        }

                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            isEditingCustomCaption.toggle()
                            if isEditingCustomCaption {
                                hideSenderName = true
                                removeCaptions = false
                                if customCaptionOverride.isEmpty {
                                    customCaptionOverride = messages.first(where: { !$0.text.isEmpty })?.text ?? ""
                                }
                            }
                        }
                    } label: {
                        Label(
                            isEditingCustomCaption ? "Keep Caption" : "Edit Caption",
                            systemImage: "character.cursor.ibeam"
                        )
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
            }

            if isEditingCustomCaption && hasCaptionedMedia {
                TextField("Custom media caption…", text: $customCaptionOverride)
                    .textFieldStyle(.roundedBorder)
                    .font(GramgramTypography.bodyMessage)
            }

            TextField("Add a message above forwarded items…", text: $optionalComment)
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
        let cleanCustomCap = isEditingCustomCaption
            ? customCaptionOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            : nil
        let sendCopy = hideSenderName || removeCaptions || (cleanCustomCap != nil)
        let stripCaption = removeCaptions || (cleanCustomCap != nil)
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
                            customCaption: cleanCustomCap,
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
