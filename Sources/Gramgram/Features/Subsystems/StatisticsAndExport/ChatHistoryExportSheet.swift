import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Native macOS Tahoe Liquid Glass port of `tdesktop/Telegram/SourceFiles/export/` (`export_settings.h`, `export_output_html.cpp`, `export_output_json.cpp`).
///
/// Exports real chronological TDLib messages from the selected conversation (`store.fetchMessagesForExport(chatId:limit:)`)
/// to `.html`, `.json`, or `.md` archives via `NSSavePanel`.
public struct ChatHistoryExportSheet: View {
    private static let fetchLimitChoices: [Int] = [100, 250, 500, 1000]

    @Bindable public var store: GramgramStore
    public let chatId: Int64?

    @Environment(\.dismiss) private var dismiss

    @State private var options = ChatExportOptions()
    @State private var fetchLimit: Int = 250
    @State private var restrictDateRange: Bool = false
    @State private var startDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var endDate: Date = .now
    @State private var fetchedMessages: [ChatMessage] = []
    @State private var isFetchingHistory: Bool = false
    @State private var isWritingArchive: Bool = false
    @State private var exportedFileURL: URL?
    @State private var errorMessage: String?

    public init(store: GramgramStore, chatId: Int64? = nil) {
        self.store = store
        self.chatId = chatId
    }

    private var resolvedChatId: Int64? {
        chatId ?? store.selectedChatId
    }

    private var resolvedDialog: DialogSummary? {
        guard let id = resolvedChatId else { return nil }
        return store.dialogsById[id]
    }

    private var effectiveOptions: ChatExportOptions {
        var resolved = options
        if restrictDateRange {
            resolved.fromDate = Calendar.current.startOfDay(for: startDate)
            resolved.toDate = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: endDate) ?? endDate
        } else {
            resolved.fromDate = nil
            resolved.toDate = nil
        }
        return resolved
    }

    private var exportableItems: [ExportableMessageItem] {
        fetchedMessages.map(convertMessage(_:))
    }

    private var filteredPreviewCount: Int {
        ChatExportEngine.filterMessages(exportableItems, options: effectiveOptions).count
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().opacity(0.45)

            if resolvedChatId == nil {
                ContentUnavailableView(
                    "No Conversation Selected",
                    systemImage: "square.and.arrow.up",
                    description: Text("Open a conversation first to export its message history.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: GramgramSpacing.lg) {
                        formatPickerSection

                        scopeAndFiltersSection

                        dateFilterSection

                        if let exportedFileURL {
                            exportSuccessBanner(for: exportedFileURL)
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
        .frame(minWidth: 520, idealWidth: 560, minHeight: 520, idealHeight: 600)
        .task(id: FetchKey(chatId: resolvedChatId, limit: fetchLimit)) {
            await refreshExportMessages()
        }
    }

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.cancelAction)

                Spacer()

                VStack(spacing: 2) {
                    Text("Export Chat")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    if let dialog = resolvedDialog {
                        Text("\(dialog.title) · \(filteredPreviewCount) messages")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if isFetchingHistory {
                    ProgressView().controlSize(.small)
                }

                Button("Export…") {
                    presentSavePanelAndWrite()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(resolvedChatId == nil || isFetchingHistory || isWritingArchive || filteredPreviewCount == 0)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.vertical, GramgramSpacing.md)
        }
    }

    private var formatPickerSection: some View {
        VStack(spacing: 0) {
            ForEach(Array(ChatExportFormat.allCases.enumerated()), id: \.element.id) { index, format in
                let isSelected = options.format == format
                Button {
                    options.format = format
                } label: {
                    HStack(spacing: GramgramSpacing.sm) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isSelected ? SubsystemTahoeStyle.messagesBlue : GramgramPalette.tertiaryLabel)

                        Image(systemName: format.symbolName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(format.title)
                                .font(GramgramTypography.rowTitle)
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text(format.subtitle)
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }

                        Spacer()
                    }
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.vertical, GramgramSpacing.sm)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if index < ChatExportFormat.allCases.count - 1 {
                    Divider()
                        .opacity(0.40)
                        .padding(.leading, 56)
                }
            }
        }
        .subsystemGroupCard(cornerRadius: 14)
    }

    private var scopeAndFiltersSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.md) {
            HStack {
                Text("History Limit")
                    .font(GramgramTypography.bodyMessage)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                Picker("Message Limit", selection: $fetchLimit) {
                    ForEach(Self.fetchLimitChoices, id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            Divider().opacity(0.45)

            Toggle("Text Messages", isOn: $options.includeTextMessages)
                .font(GramgramTypography.bodyMessage)
                .tint(SubsystemTahoeStyle.messagesBlue)

            Toggle("Media & Attachment Metadata", isOn: $options.includeMediaDescriptions)
                .font(GramgramTypography.bodyMessage)
                .tint(SubsystemTahoeStyle.messagesBlue)

            Toggle("Emoji Reactions", isOn: $options.includeReactions)
                .font(GramgramTypography.bodyMessage)
                .tint(SubsystemTahoeStyle.messagesBlue)

            Toggle("Reply Thread Links", isOn: $options.includeReplyReferences)
                .font(GramgramTypography.bodyMessage)
                .tint(SubsystemTahoeStyle.messagesBlue)
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private var dateFilterSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            Toggle("Restrict Date Range", isOn: $restrictDateRange)
                .font(GramgramTypography.bodyMessage)
                .tint(SubsystemTahoeStyle.messagesBlue)

            if restrictDateRange {
                HStack(spacing: GramgramSpacing.lg) {
                    DatePicker("From", selection: $startDate, displayedComponents: .date)
                        .font(GramgramTypography.bodyMessage)
                    DatePicker("To", selection: $endDate, displayedComponents: .date)
                        .font(GramgramTypography.bodyMessage)
                }
            }
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private func exportSuccessBanner(for url: URL) -> some View {
        HStack(spacing: GramgramSpacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(SubsystemTahoeStyle.callAcceptGreen)

            VStack(alignment: .leading, spacing: 2) {
                Text("Export Saved")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Text(url.path)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)
            }

            Spacer()

            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            .font(GramgramTypography.controlLabel)
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private func refreshExportMessages() async {
        guard let targetId = resolvedChatId else {
            fetchedMessages = []
            return
        }
        isFetchingHistory = true
        fetchedMessages = await store.fetchMessagesForExport(chatId: targetId, limit: fetchLimit)
        isFetchingHistory = false
    }

    private func convertMessage(_ msg: ChatMessage) -> ExportableMessageItem {
        let senderId: String = if let uid = msg.senderUserId {
            "user\(uid)"
        } else if let cid = msg.senderChatId {
            "channel\(abs(cid))"
        } else {
            "peer\(abs(msg.chatId))"
        }

        let localPath: String? = switch msg.content {
        case .photo(let photo, _):
            store.fileURL(for: photo.bestDisplayVariant?.fileId)?.path
        case .animation(let anim, _):
            store.fileURL(for: anim.fileId)?.path
        case .sticker(let sticker), .animatedEmoji(let sticker, _):
            store.fileURL(for: sticker.fileId)?.path
        case .video(let video, _):
            store.fileURL(for: video.fileId)?.path
        case .videoNote(let vnote):
            store.fileURL(for: vnote.fileId)?.path
        case .voiceNote(let voice, _):
            store.fileURL(for: voice.fileId)?.path
        case .audio(let audio, _):
            store.fileURL(for: audio.fileId)?.path
        case .document(let doc, _):
            store.fileURL(for: doc.fileId)?.path
        default:
            nil
        }

        return ExportableMessageItem(
            id: msg.id,
            timestamp: msg.timestamp,
            editedAt: msg.editedAt,
            senderName: msg.senderName,
            senderIdentifier: senderId,
            isOutgoing: msg.isOutgoing,
            text: msg.text,
            mediaSummary: msg.content.sidebarMediaBadge,
            localMediaPath: localPath,
            replyToMessageId: msg.replyToMessageId,
            forwardedFrom: msg.forwardInfo?.senderTitle,
            reactions: msg.reactions.map { ExportableMessageItem.ReactionEntry(emoji: $0.emoji, count: $0.count) },
            viewsCount: msg.viewsCount
        )
    }

    private func presentSavePanelAndWrite() {
        guard let targetId = resolvedChatId else { return }
        let title = resolvedDialog?.title ?? "telegram-chat-\(abs(targetId))"
        let kindLabel = resolvedDialog?.kind.rawValue ?? "chat"
        let safeSlug = title
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let defaultName = "\(safeSlug.isEmpty ? "chat-export" : safeSlug).\(options.format.fileExtension)"

        let savePanel = NSSavePanel()
        savePanel.canCreateDirectories = true
        savePanel.nameFieldStringValue = defaultName
        switch options.format {
        case .html:
            savePanel.allowedContentTypes = [.html]
        case .json:
            savePanel.allowedContentTypes = [.json]
        case .markdown:
            savePanel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        }

        guard savePanel.runModal() == .OK, let destinationURL = savePanel.url else {
            return
        }

        errorMessage = nil
        isWritingArchive = true
        do {
            let archiveData = try ChatExportEngine.serialize(
                chatId: targetId,
                chatTitle: title,
                chatKindLabel: kindLabel,
                messages: exportableItems,
                options: effectiveOptions
            )
            try archiveData.write(to: destinationURL, options: .atomic)
            exportedFileURL = destinationURL
        } catch {
            errorMessage = error.localizedDescription
        }
        isWritingArchive = false
    }
}

private struct FetchKey: Equatable {
    let chatId: Int64?
    let limit: Int
}
