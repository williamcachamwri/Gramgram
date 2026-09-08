import SwiftUI

/// Quick-filter mood pills embedded inside the trailing side of `ExpandedReactionEmojiGridView`'s Search bar.
public enum ReactionQuickMoodFilter: String, CaseIterable, Identifiable, Sendable {
    case love
    case thumbsUp
    case thumbsDown
    case celebration
    case smileys

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .love: "heart"
        case .thumbsUp: "hand.thumbsup"
        case .thumbsDown: "hand.thumbsdown"
        case .celebration: "party.popper"
        case .smileys: "face.smiling"
        }
    }

    public var accessibilityTitle: String {
        switch self {
        case .love: "Love reactions"
        case .thumbsUp: "Positive reactions"
        case .thumbsDown: "Dislike and skeptical reactions"
        case .celebration: "Celebration reactions"
        case .smileys: "Smiley reactions"
        }
    }

    public var matchingEmojis: Set<String> {
        switch self {
        case .love:
            ["❤️", "🥰", "😍", "❤️‍🔥", "💔", "💋", "💘", "😘", "🤗", "🫶"]
        case .thumbsUp:
            ["👍", "👏", "🙏", "👌", "🤝", "🫡", "💯", "🏆", "✍️", "💅", "🆒"]
        case .thumbsDown:
            ["👎", "😒", "🤔", "🤨", "😐", "🤮", "💩", "🤬", "😡", "🖕", "😴", "🥱", "🤷‍♂️", "🤷", "🤷‍♀️"]
        case .celebration:
            ["🎉", "🔥", "🤩", "⚡️", "🍾", "🏆", "🎅", "🎄", "⛄️", "🎃", "🦄", "🐳", "🍓", "🌭", "🍌"]
        case .smileys:
            ["😁", "🤣", "😢", "😭", "😱", "🤯", "🤡", "🥴", "😇", "😨", "🤓", "👻", "😈", "🤪", "😎", "🙈", "🙉", "🙊"]
        }
    }
}

/// Top category tabs inside `ExpandedReactionEmojiGridView`.
