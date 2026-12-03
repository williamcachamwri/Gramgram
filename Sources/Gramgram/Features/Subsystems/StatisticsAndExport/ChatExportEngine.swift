import Foundation

/// Output formats supported by `ChatHistoryExportSheet`, mirroring plus native Markdown.
/// `tdesktop/Telegram/SourceFiles/export/output/`
public enum ChatExportFormat: String, CaseIterable, Identifiable, Sendable {
    case html
    case json
    case markdown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .html: "HTML Page (.html)"
        case .json: "Machine-Readable JSON (.json)"
        case .markdown: "Markdown Transcript (.md)"
        }
    }

    public var subtitle: String {
        switch self {
        case .html: "Styled browser archive modeled after Telegram Desktop HTML export"
        case .json: "Structured UTF-8 JSON matching Telegram Desktop schema"
        case .markdown: "Clean plain-text Markdown transcript for notes and repositories"
        }
    }

    public var fileExtension: String {
        switch self {
        case .html: "html"
        case .json: "json"
        case .markdown: "md"
        }
    }

    public var symbolName: String {
        switch self {
        case .html: "globe"
        case .json: "curlybraces"
        case .markdown: "doc.plaintext"
        }
    }
}

/// Media and metadata filter flags mirroring `Export::MediaSettings` in
/// `tdesktop/Telegram/SourceFiles/export/export_settings.h`.
public struct ChatExportOptions: Hashable, Sendable {
    public var format: ChatExportFormat
    public var includeTextMessages: Bool
    public var includeMediaDescriptions: Bool
    public var includeReactions: Bool
    public var includeReplyReferences: Bool
    public var fromDate: Date?
    public var toDate: Date?

    public init(
        format: ChatExportFormat = .html,
        includeTextMessages: Bool = true,
        includeMediaDescriptions: Bool = true,
        includeReactions: Bool = true,
        includeReplyReferences: Bool = true,
        fromDate: Date? = nil,
        toDate: Date? = nil
    ) {
        self.format = format
        self.includeTextMessages = includeTextMessages
        self.includeMediaDescriptions = includeMediaDescriptions
        self.includeReactions = includeReactions
        self.includeReplyReferences = includeReplyReferences
        self.fromDate = fromDate
        self.toDate = toDate
    }
}

/// Normalized, `Sendable` snapshot of a real TDLib message serialized by `ChatExportEngine`.
public struct ExportableMessageItem: Identifiable, Codable, Hashable, Sendable {
    public struct ReactionEntry: Codable, Hashable, Sendable {
        public let emoji: String
        public let count: Int

        public init(emoji: String, count: Int) {
            self.emoji = emoji
            self.count = count
        }
    }

    public let id: Int64
    public let timestamp: Date
    public let editedAt: Date?
    public let senderName: String
    public let senderIdentifier: String
    public let isOutgoing: Bool
    public let text: String
    public let mediaSummary: String?
    public let localMediaPath: String?
    public let replyToMessageId: Int64?
    public let forwardedFrom: String?
    public let reactions: [ReactionEntry]
    public let viewsCount: Int?

    public init(
        id: Int64,
        timestamp: Date,
        editedAt: Date? = nil,
        senderName: String,
        senderIdentifier: String,
        isOutgoing: Bool,
        text: String,
        mediaSummary: String? = nil,
        localMediaPath: String? = nil,
        replyToMessageId: Int64? = nil,
        forwardedFrom: String? = nil,
        reactions: [ReactionEntry] = [],
        viewsCount: Int? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.editedAt = editedAt
        self.senderName = senderName
        self.senderIdentifier = senderIdentifier
        self.isOutgoing = isOutgoing
        self.text = text
        self.mediaSummary = mediaSummary
        self.localMediaPath = localMediaPath
        self.replyToMessageId = replyToMessageId
        self.forwardedFrom = forwardedFrom
        self.reactions = reactions
        self.viewsCount = viewsCount
    }
}

/// Real chat history serializer porting `tdesktop/Telegram/SourceFiles/export/output/` to native Swift 6.
public enum ChatExportEngine {
    private struct JSONExportEnvelope: Codable, Sendable {
        let name: String
        let type: String
        let id: Int64
        let exportedAtISO8601: String
        let messageCount: Int
        let messages: [JSONExportMessage]
    }

    private struct JSONExportMessage: Codable, Sendable {
        let id: Int64
        let type: String
        let date: String
        let dateUnixtime: Int64
        let edited: String?
        let from: String
        let fromId: String
        let replyToMessageId: Int64?
        let forwardedFrom: String?
        let mediaSummary: String?
        let file: String?
        let text: String
        let reactions: [ExportableMessageItem.ReactionEntry]?
        let views: Int?
    }

    /// Filters real messages according to `ChatExportOptions` and sorts chronologically oldest-first.
    public static func filterMessages(
        _ messages: [ExportableMessageItem],
        options: ChatExportOptions
    ) -> [ExportableMessageItem] {
        messages
            .filter { item in
                if let from = options.fromDate, item.timestamp < from {
                    return false
                }
                if let to = options.toDate, item.timestamp > to {
                    return false
                }
                let hasMedia = (item.mediaSummary?.isEmpty == false)
                let hasText = (item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                if hasMedia && !hasText {
                    return options.includeMediaDescriptions
                }
                if hasText && !hasMedia {
                    return options.includeTextMessages
                }
                return options.includeTextMessages || options.includeMediaDescriptions
            }
            .sorted { lhs, rhs in
                if lhs.timestamp != rhs.timestamp {
                    return lhs.timestamp < rhs.timestamp
                }
                return lhs.id < rhs.id
            }
    }

    /// Serializes filtered messages into UTF-8 `Data` in the chosen format.
    public static func serialize(
        chatId: Int64,
        chatTitle: String,
        chatKindLabel: String,
        messages: [ExportableMessageItem],
        options: ChatExportOptions,
        exportedAt: Date = .now
    ) throws -> Data {
        let filtered = filterMessages(messages, options: options)
        switch options.format {
        case .json:
            return try serializeJSON(
                chatId: chatId,
                chatTitle: chatTitle,
                chatKindLabel: chatKindLabel,
                messages: filtered,
                options: options,
                exportedAt: exportedAt
            )
        case .html:
            let html = serializeHTML(
                chatId: chatId,
                chatTitle: chatTitle,
                chatKindLabel: chatKindLabel,
                messages: filtered,
                options: options,
                exportedAt: exportedAt
            )
            return Data(html.utf8)
        case .markdown:
            let md = serializeMarkdown(
                chatId: chatId,
                chatTitle: chatTitle,
                chatKindLabel: chatKindLabel,
                messages: filtered,
                options: options,
                exportedAt: exportedAt
            )
            return Data(md.utf8)
        }
    }

    private static func serializeJSON(
        chatId: Int64,
        chatTitle: String,
        chatKindLabel: String,
        messages: [ExportableMessageItem],
        options: ChatExportOptions,
        exportedAt: Date
    ) throws -> Data {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let items = messages.map { item in
            JSONExportMessage(
                id: item.id,
                type: "message",
                date: iso.string(from: item.timestamp),
                dateUnixtime: Int64(item.timestamp.timeIntervalSince1970),
                edited: item.editedAt.map { iso.string(from: $0) },
                from: item.senderName,
                fromId: item.senderIdentifier,
                replyToMessageId: options.includeReplyReferences ? item.replyToMessageId : nil,
                forwardedFrom: item.forwardedFrom,
                mediaSummary: options.includeMediaDescriptions ? item.mediaSummary : nil,
                file: options.includeMediaDescriptions ? item.localMediaPath : nil,
                text: options.includeTextMessages ? item.text : "",
                reactions: options.includeReactions && !item.reactions.isEmpty ? item.reactions : nil,
                views: item.viewsCount
            )
        }

        let envelope = JSONExportEnvelope(
            name: chatTitle,
            type: chatKindLabel,
            id: chatId,
            exportedAtISO8601: iso.string(from: exportedAt),
            messageCount: items.count,
            messages: items
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(envelope)
    }

    private static func serializeHTML(
        chatId: Int64,
        chatTitle: String,
        chatKindLabel: String,
        messages: [ExportableMessageItem],
        options: ChatExportOptions,
        exportedAt: Date
    ) -> String {
        let escapedTitle = escapeHTML(chatTitle)
        let exportedStamp = exportedAt.formatted(date: .abbreviated, time: .standard)

        var out = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>\(escapedTitle) — Telegram Chat Export</title>
          <style>
            :root { color-scheme: light dark; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; }
            body { margin: 0; padding: 32px 20px; background: Canvas; color: CanvasText; line-height: 1.45; }
            main { max-width: 760px; margin: 0 auto; }
            header { padding-bottom: 16px; margin-bottom: 24px; border-bottom: 1px solid GrayText; }
            h1 { font-size: 20px; margin: 0 0 4px 0; }
            .meta { font-size: 12px; color: GrayText; }
            .msg { padding: 12px 16px; margin-bottom: 12px; border: 1px solid color-mix(in srgb, CanvasText 14%, transparent); border-radius: 10px; }
            .msg-head { display: flex; justify-content: space-between; gap: 12px; font-size: 12px; margin-bottom: 6px; }
            .sender { font-weight: 600; }
            .stamp { color: GrayText; font-variant-numeric: tabular-nums; }
            .aux { font-size: 12px; color: GrayText; margin-bottom: 6px; }
            .body { white-space: pre-wrap; word-break: break-word; font-size: 13px; }
            .media { display: inline-block; margin-top: 6px; padding: 4px 8px; border-radius: 6px; background: color-mix(in srgb, CanvasText 8%, transparent); font-size: 12px; }
            .reactions { margin-top: 8px; display: flex; flex-wrap: wrap; gap: 6px; font-size: 12px; }
            .pill { padding: 2px 8px; border-radius: 999px; border: 1px solid color-mix(in srgb, CanvasText 18%, transparent); }
          </style>
        </head>
        <body>
          <main>
            <header>
              <h1>\(escapedTitle)</h1>
              <div class="meta">\(escapeHTML(chatKindLabel)) · Chat ID \(String(chatId)) · \(messages.count) messages · Exported \(escapeHTML(exportedStamp))</div>
            </header>
        """

        for item in messages {
            let stamp = item.timestamp.formatted(date: .abbreviated, time: .standard)
            out += "\n    <article class=\"msg\" id=\"msg-\(String(item.id))\">\n"
            out += "      <div class=\"msg-head\"><span class=\"sender\">\(escapeHTML(item.senderName))</span><span class=\"stamp\">\(escapeHTML(stamp))</span></div>\n"
            if options.includeReplyReferences, let replyId = item.replyToMessageId {
                out += "      <div class=\"aux\">In reply to <a href=\"#msg-\(String(replyId))\">#\(String(replyId))</a></div>\n"
            }
            if let forwardedFrom = item.forwardedFrom, !forwardedFrom.isEmpty {
                out += "      <div class=\"aux\">Forwarded from \(escapeHTML(forwardedFrom))</div>\n"
            }
            if options.includeTextMessages, !item.text.isEmpty {
                out += "      <div class=\"body\">\(escapeHTML(item.text))</div>\n"
            }
            if options.includeMediaDescriptions, let media = item.mediaSummary, !media.isEmpty {
                out += "      <div class=\"media\">\(escapeHTML(media))</div>\n"
            }
            if options.includeReactions, !item.reactions.isEmpty {
                out += "      <div class=\"reactions\">"
                for reaction in item.reactions {
                    out += "<span class=\"pill\">\(escapeHTML(reaction.emoji)) \(reaction.count)</span>"
                }
                out += "</div>\n"
            }
            out += "    </article>"
        }

        out += "\n  </main>\n</body>\n</html>\n"
        return out
    }

    private static func serializeMarkdown(
        chatId: Int64,
        chatTitle: String,
        chatKindLabel: String,
        messages: [ExportableMessageItem],
        options: ChatExportOptions,
        exportedAt: Date
    ) -> String {
        var lines: [String] = [
            "# \(chatTitle)",
            "",
            "- **Type**: \(chatKindLabel)",
            "- **Chat ID**: `\(String(chatId))`",
            "- **Messages**: \(messages.count)",
            "- **Exported**: \(exportedAt.formatted(date: .abbreviated, time: .standard))",
            "",
            "---",
            ""
        ]

        for item in messages {
            let stamp = item.timestamp.formatted(date: .numeric, time: .standard)
            lines.append("### \(item.senderName) · `\(stamp)`")
            if options.includeReplyReferences, let replyId = item.replyToMessageId {
                lines.append("> Replying to message `#\(String(replyId))`")
            }
            if let forwardedFrom = item.forwardedFrom, !forwardedFrom.isEmpty {
                lines.append("> Forwarded from **\(forwardedFrom)**")
            }
            if options.includeMediaDescriptions, let media = item.mediaSummary, !media.isEmpty {
                lines.append("*\(media)*")
            }
            if options.includeTextMessages, !item.text.isEmpty {
                lines.append("")
                lines.append(item.text)
            }
            if options.includeReactions, !item.reactions.isEmpty {
                let rendered = item.reactions.map { "\($0.emoji) \($0.count)" }.joined(separator: " · ")
                lines.append("")
                lines.append("Reactions: \(rendered)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacing("&", with: "&amp;")
            .replacing("<", with: "&lt;")
            .replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;")
    }
}
