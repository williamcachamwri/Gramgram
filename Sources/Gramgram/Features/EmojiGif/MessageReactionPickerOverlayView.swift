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
public enum ReactionPackSectionTab: String, CaseIterable, Identifiable, Sendable {
    case allRecent
    case vipCustom
    case popular
    case cute
    case laughs
    case party
    case cool
    case spooky

    public var id: String { rawValue }

    public var badgeEmojiOrSymbol: (symbol: String?, emoji: String?) {
        switch self {
        case .allRecent: ("clock", nil)
        case .vipCustom: ("star.fill", nil)
        case .popular: (nil, "❤️")
        case .cute: (nil, "🐥")
        case .laughs: (nil, "😂")
        case .party: (nil, "🎉")
        case .cool: (nil, "😎")
        case .spooky: (nil, "👻")
        }
    }

    public var label: String {
        switch self {
        case .allRecent: "Recent & All"
        case .vipCustom: "Premium & Custom Emojis"
        case .popular: "Top Reactions"
        case .cute: "Cute & Animals"
        case .laughs: "Laughs"
        case .party: "Celebrations"
        case .cool: "Vibes & Gestures"
        case .spooky: "Playful"
        }
    }
}

/// Curated Telegram reaction emoji catalog ordered to match Telegram Desktop's reaction palette.
public enum TelegramReactionCatalog {
    /// Default 7 quick-reaction emojis displayed in the collapsed right-click capsule (`❤️ 😢 👍 👎 🔥 🥰 👏`).
    public static let defaultQuickStrip: [String] = [
        "❤️", "😢", "👍", "👎", "🔥", "🥰", "👏"
    ]

    /// Full ~84+ rich Telegram reaction grid ordered row-by-row for `ExpandedReactionEmojiGridView`.
    public static let allStandardReactions: [String] = [
        "❤️", "😒", "👍", "👎", "🔥", "🥰", "👏", "😁",
        "🤔", "🤯", "😱", "🤬", "🎉", "🤩", "🤮", "💩",
        "🙏", "👌", "🕊️", "🤡", "🥱", "🥴", "😍", "🐳",
        "❤️‍🔥", "🌚", "🌭", "💯", "🤣", "⚡️", "🍌", "🏆",
        "💔", "🤨", "😐", "🍓", "🍾", "💋", "🖕", "😈",
        "😴", "😭", "🤓", "👻", "👨‍💻", "👀", "🎃", "🙈",
        "😇", "😨", "🤝", "✍️", "🤗", "🫡", "🎅", "🎄",
        "⛄️", "💅", "🤪", "🗿", "🆒", "💘", "🙉", "🦄",
        "😘", "💊", "🙊", "😎", "👾", "🤷‍♂️", "🤷", "🤷‍♀️",
        "😡", "😢", "😂", "🥳", "🥺", "🫠", "🙌", "✨"
    ]

    public static func mergedQuickStrip(
        availableReactions: [String] = [],
        recentlyUsedEmojis: [String] = [],
        selectedReactions: Set<String> = [],
        maxCount: Int = 7
    ) -> [String] {
        let targetCount = max(1, maxCount)
        var ordered: [String] = []
        var seen = Set<String>()

        func appendUnique(_ list: [String]) {
            for raw in list {
                let item = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !item.isEmpty else { continue }
                if seen.insert(item).inserted {
                    ordered.append(item)
                    if ordered.count >= targetCount { return }
                }
            }
        }

        if !availableReactions.isEmpty {
            appendUnique(availableReactions)
        }
        if ordered.count < targetCount {
            appendUnique(defaultQuickStrip)
        }
        if ordered.count < targetCount {
            appendUnique(recentlyUsedEmojis)
        }
        for chosen in selectedReactions where !seen.contains(chosen) && !ordered.isEmpty {
            ordered[ordered.count - 1] = chosen
            seen.insert(chosen)
        }
        return Array(ordered.prefix(targetCount))
    }

    public static func emojis(for tab: ReactionPackSectionTab, recents: [String]) -> [String] {
        switch tab {
        case .allRecent, .vipCustom:
            var seen = Set<String>()
            var out: [String] = []
            for item in recents + allStandardReactions {
                let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
                out.append(trimmed)
            }
            return out
        case .popular:
            return Array(allStandardReactions.prefix(24))
        case .cute:
            return ["🥰", "😍", "🕊️", "🐳", "🦄", "🙈", "🙉", "🙊", "🤗", "🥺", "🍓", "🍌", "⛄️", "🎄", "🎅", "🎃"]
        case .laughs:
            return ["😁", "🤣", "😂", "🤪", "🤡", "🥴", "🌚", "🤓", "🤩", "😎", "🙊", "👻", "💩", "🌭", "💯", "🗿"]
        case .party:
            return ["🎉", "🔥", "❤️‍🔥", "⚡️", "🍾", "🏆", "🥳", "✨", "🤩", "👏", "🙌", "💯", "💘", "💋", "🎄", "🎅"]
        case .cool:
            return ["👍", "👎", "👏", "🙏", "👌", "🤝", "🫡", "✍️", "💅", "👨‍💻", "👀", "😎", "🆒", "🗿", "🤷‍♂️", "🤷", "🤷‍♀️"]
        case .spooky:
            return ["👻", "🎃", "😈", "👾", "🤯", "😱", "😨", "🤬", "😡", "🤮", "💩", "💔", "💊", "🌚", "😴", "🥱"]
        }
    }
}

