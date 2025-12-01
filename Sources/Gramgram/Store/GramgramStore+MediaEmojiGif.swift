import Foundation

extension GramgramStore {
    // MARK: - Emojis & Animated Telegram Emojis

    /// Records a recently used emoji and persists the MRU list in `UserDefaults`.
    public func recordEmojiUsage(_ emoji: String) {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }
        recentlyUsedEmojis.removeAll { $0 == trimmed }
        recentlyUsedEmojis.insert(trimmed, at: 0)
        if recentlyUsedEmojis.count > 32 {
            recentlyUsedEmojis = Array(recentlyUsedEmojis.prefix(32))
        }
        UserDefaults.standard.set(recentlyUsedEmojis, forKey: "gramgram.pref.recentEmojis")
    }

    /// Searches emojis matching `text` via TDLib `searchEmojis`.
    public func searchEmojis(text: String) async -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return recentlyUsedEmojis }
        guard let resp = try? await engine.send([
            "@type": "searchEmojis",
            "text": .string(trimmed),
            "input_language_codes": .array(["en"])
        ]) else {
            return []
        }
        let keywords = resp["emoji_keywords"].arrayValue ?? []
        var found: [String] = []
        for item in keywords {
            if let emoji = item["emoji"].stringValue, found.contains(emoji) == false {
                found.append(emoji)
            }
        }
        if found.isEmpty, let directList = resp["emojis"].arrayValue?.compactMap(\.stringValue) {
            found = directList
        }
        return found
    }

    /// Resolves the oversized animated Telegram emoji sticker (`getAnimatedEmoji`) for `emoji`.

}
