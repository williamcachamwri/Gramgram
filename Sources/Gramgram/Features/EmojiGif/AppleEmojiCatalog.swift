import Foundation

/// Standard Unicode emoji category tabs inside `EmojiGifStickerPopoverView`.
public enum AppleEmojiCategory: String, CaseIterable, Identifiable, Sendable {
    case frequentlyUsed
    case smileys
    case people
    case nature
    case food
    case activity
    case travel
    case objects
    case symbols

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .frequentlyUsed: "Frequently Used"
        case .smileys: "Smileys & Emotion"
        case .people: "People & Gestures"
        case .nature: "Animals & Nature"
        case .food: "Food & Drink"
        case .activity: "Activity"
        case .travel: "Travel & Places"
        case .objects: "Objects"
        case .symbols: "Symbols"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .frequentlyUsed: "clock"
        case .smileys: "face.smiling"
        case .people: "hand.raised"
        case .nature: "leaf"
        case .food: "fork.knife"
        case .activity: "figure.run"
        case .travel: "airplane"
        case .objects: "lightbulb"
        case .symbols: "number"
        }
    }
}

/// Single Unicode Apple emoji descriptor with CLDR name and search keywords.
public struct AppleEmojiEntry: Identifiable, Hashable, Sendable {
    public let emoji: String
    public let name: String
    public let category: AppleEmojiCategory
    public let keywords: [String]

    public var id: String { emoji }

    public init(
        emoji: String,
        name: String,
        category: AppleEmojiCategory,
        keywords: [String]
    ) {
        self.emoji = emoji
        self.name = name
        self.category = category
        self.keywords = keywords
    }
}

/// Native Unicode Apple Emoji catalog and `UserDefaults`-backed Frequently Used tracker.
public enum AppleEmojiCatalog {
    private static let recentDefaultsKey = "gramgram.emoji.frequentlyUsed.v1"

    /// Loads real user-clicked recent emojis from `UserDefaults` (empty until the user selects emojis).
    public static func loadFrequentlyUsed(limit: Int = 24) -> [String] {
        let saved = UserDefaults.standard.stringArray(forKey: recentDefaultsKey) ?? []
        return Array(saved.prefix(limit))
    }

    /// Records a user emoji selection at the front of the MRU list in `UserDefaults`.
    public static func recordEmojiUse(_ emoji: String) {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = UserDefaults.standard.stringArray(forKey: recentDefaultsKey) ?? []
        list.removeAll { $0 == trimmed }
        list.insert(trimmed, at: 0)
        if list.count > 32 {
            list = Array(list.prefix(32))
        }
        UserDefaults.standard.set(list, forKey: recentDefaultsKey)
    }

    /// Instant local Unicode name + keyword search, optionally merged with TDLib `searchEmojis` strings.
    public static func search(query: String, remoteMatches: [String] = []) -> [AppleEmojiEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return allEntries }

        var seen = Set<String>()
        var results: [AppleEmojiEntry] = []

        // Exact emoji character input first (e.g. pasting 😂 or 🔥)
        for entry in allEntries where entry.emoji == trimmed {
            if seen.insert(entry.emoji).inserted {
                results.append(entry)
            }
        }

        // Local Unicode CLDR name & keyword matches
        for entry in allEntries {
            let matchesName = entry.name.localizedCaseInsensitiveContains(trimmed)
            let matchesKeyword = entry.keywords.contains { $0.localizedCaseInsensitiveContains(trimmed) }
            if matchesName || matchesKeyword {
                if seen.insert(entry.emoji).inserted {
                    results.append(entry)
                }
            }
        }

        // Merge any additional TDLib localized `searchEmojis` results
        for remoteEmoji in remoteMatches where !remoteEmoji.isEmpty {
            if seen.insert(remoteEmoji).inserted {
                if let known = entryByEmoji[remoteEmoji] {
                    results.append(known)
                } else {
                    results.append(
                        AppleEmojiEntry(
                            emoji: remoteEmoji,
                            name: "Telegram emoji match",
                            category: .smileys,
                            keywords: [trimmed]
                        )
                    )
                }
            }
        }

        return results
    }


}
