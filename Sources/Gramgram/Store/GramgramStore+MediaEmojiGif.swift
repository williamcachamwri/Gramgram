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
    public func getAnimatedEmoji(emoji: String) async -> StickerItem? {
        guard let resp = try? await engine.send([
            "@type": "getAnimatedEmoji",
            "emoji": .string(emoji)
        ]) else {
            return nil
        }
        harvestFilesRecursively(from: resp)
        let sticker = TDLibMapper.parseSticker(resp["sticker"], isAnimatedEmoji: true)
        if let fileId = sticker?.fileId {
            downloadFile(fileId: fileId, priority: 20)
        }
        return sticker
    }

    /// Sends a single emoji to `chatId` so Telegram renders it as an oversized animated emoji message.
    public func sendAnimatedEmoji(_ emoji: String, chatId: Int64? = nil) async {
        recordEmojiUsage(emoji)
        await sendText(emoji, chatId: chatId, replyToMessageId: activeReplyTarget?.messageId)
        activeReplyTarget = nil
    }

    /// Fetches custom emoji sticker metadata (`getCustomEmojiStickers`) for inline `FormattedTextView` rendering.
    public func loadCustomEmoji(id: Int64) {
        ensureCustomEmojisLoaded([id])
    }

    /// Returns the local `.webp` thumbnail URL (or static `.webp` sticker URL) for `customEmojiId` in `O(1)`.
    public func customEmojiThumbnailURL(for customEmojiId: Int64) -> URL? {
        guard let sticker = customEmojiStickers[customEmojiId] else { return nil }
        if let thumbId = sticker.thumbnailFileId, let thumbURL = localFileURLs[thumbId] {
            return thumbURL
        }
        if sticker.format == .webp, let staticURL = localFileURLs[sticker.fileId] {
            return staticURL
        }
        return nil
    }

    /// Coalesces uncached non-zero custom emoji IDs into `getCustomEmojiStickers` batches of up to 100,
    /// stores `StickerItem` in `customEmojiStickers`, registers `customEmojiFileIds`, and pre-downloads thumbnails & stickers.
    public func ensureCustomEmojisLoaded(_ ids: [Int64]) {
        guard authState.isReady || hasAuthorizedSession else { return }

}
}
