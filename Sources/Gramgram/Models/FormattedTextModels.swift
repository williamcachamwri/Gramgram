import Foundation

/// Rich text markup entity kind matching TDLib `TextEntityType`.
public enum TextEntityKind: Hashable, Codable, Sendable {
    case bold
    case italic
    case underline
    case strikethrough
    case spoiler
    case code
    case pre
    case preCode(language: String)
    case textUrl(url: String)
    case url
    case emailAddress
    case phoneNumber
    case mention
    case mentionName(userId: Int64)
    case hashtag
    case cashtag
    case botCommand
    case blockquote
    case expandableBlockquote
    case customEmoji(customEmojiId: Int64)
}

/// UTF-16 offset and length span inside a TDLib `formattedText` payload.
public struct TextEntitySpan: Identifiable, Hashable, Codable, Sendable {
    public var offset: Int
    public var length: Int
    public var kind: TextEntityKind

    public var id: String {
        "\(offset):\(length):\(String(describing: kind))"
    }

    /// Creates a UTF-16 entity span.
    public init(offset: Int, length: Int, kind: TextEntityKind) {
        self.offset = offset
        self.length = length
        self.kind = kind
    }

    /// Returns the `NSRange` in UTF-16 code units matching TDLib's offset convention.
    public var utf16Range: NSRange {
        NSRange(location: offset, length: length)
    }

    /// Extracts the substring covered by this UTF-16 entity span from `source`, if within bounds.
    public func substring(in source: String) -> String? {
        guard offset >= 0,
              length >= 0,
              offset + length <= source.utf16.count,
              let range = Range(NSRange(location: offset, length: length), in: source)
        else {
            return nil
        }
        return String(source[range])
    }
}

/// Parsed TDLib `formattedText` value carrying plain UTF-8 text and UTF-16 entity spans.
public struct FormattedTextContent: Hashable, Codable, Sendable {
    public var text: String
    public var entities: [TextEntitySpan]

    public static let empty = FormattedTextContent(text: "", entities: [])

    /// Indicates whether no rich formatting spans are present.
    public var isPlain: Bool {
        entities.isEmpty
    }

    /// Indicates whether the formatted content contains at least one spoiler span.
    public var containsSpoiler: Bool {
        entities.contains { $0.kind == .spoiler }
    }

    /// Indicates whether the formatted content contains blockquotes or fenced code blocks.
    public var containsBlockElements: Bool {
        entities.contains { span in
            switch span.kind {
            case .pre, .preCode, .blockquote, .expandableBlockquote:
                true
            default:
                false
            }
        }
    }

    /// Creates a formatted text value.
    public init(text: String, entities: [TextEntitySpan] = []) {
        self.text = text
        self.entities = entities
    }
}
