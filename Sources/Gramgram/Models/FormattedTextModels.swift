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

}
