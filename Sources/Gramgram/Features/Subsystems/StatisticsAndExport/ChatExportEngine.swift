import Foundation

/// Output formats supported by `ChatHistoryExportSheet`, mirroring `tdesktop/Telegram/SourceFiles/export/output/` plus native Markdown.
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

/// Media and metadata filter flags mirroring `Export::MediaSettings` in `tdesktop/Telegram/SourceFiles/export/export_settings.h`.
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


}
