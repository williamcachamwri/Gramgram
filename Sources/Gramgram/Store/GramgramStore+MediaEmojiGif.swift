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

    /// Coalesces uncached non-zero custom emoji IDs into `getCustomEmojiStickers` batches of up to 200,
    /// stores `StickerItem` in `customEmojiStickers`, registers `customEmojiFileIds`, and pre-downloads BOTH thumbnails & animated stickers.
    public func ensureCustomEmojisLoaded(_ ids: [Int64]) {
        guard authState.isReady || hasAuthorizedSession else { return }
        var addedAny = false
        for id in ids where id != 0 {
            if let existing = customEmojiStickers[id] {
                if let thumbId = existing.thumbnailFileId, thumbId != 0, localFileURLs[thumbId] == nil {
                    customEmojiFileIds.insert(thumbId)
                    downloadFile(fileId: thumbId, priority: 30)
                }
                if existing.fileId != 0, localFileURLs[existing.fileId] == nil {
                    customEmojiFileIds.insert(existing.fileId)
                    downloadFile(fileId: existing.fileId, priority: 28)
                }
                continue
            }
            if inFlightCustomEmojiIds.contains(id) || pendingCustomEmojiIds.contains(id) {
                continue
            }
            pendingCustomEmojiIds.insert(id)
            addedAny = true
        }

        guard addedAny, customEmojiCoalesceTask == nil else { return }
        customEmojiCoalesceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(12))
            guard Task.isCancelled == false, let self else { return }
            self.customEmojiCoalesceTask = nil
            await self.flushPendingCustomEmojiRequests()
        }
    }

    private func flushPendingCustomEmojiRequests() async {
        guard authState.isReady, pendingCustomEmojiIds.isEmpty == false else { return }
        let allPending = Array(pendingCustomEmojiIds)
        pendingCustomEmojiIds.removeAll(keepingCapacity: true)

        var offset = 0
        while offset < allPending.count {
            let end = min(offset + 200, allPending.count)
            let chunk = Array(allPending[offset..<end])
            offset = end
            inFlightCustomEmojiIds.formUnion(chunk)

            let idPayloads: [TDJSON] = chunk.map { .string(String($0)) }
            if let resp = try? await engine.send([
                "@type": "getCustomEmojiStickers",
                "custom_emoji_ids": .array(idPayloads)
            ]) {
                harvestFilesRecursively(from: resp)
                let rawStickers = resp["stickers"].arrayValue ?? []
                var didIngestAny = false

                for (idx, rawSticker) in rawStickers.enumerated() {
                    guard let parsed = TDLibMapper.parseSticker(rawSticker, isAnimatedEmoji: true) else { continue }
                    let explicitCustomId = rawSticker["full_type"]["custom_emoji_id"].int64Value
                    let resolvedId: Int64 = if let explicitCustomId, explicitCustomId != 0 {
                        explicitCustomId
                    } else if idx < chunk.count {
                        chunk[idx]
                    } else {
                        parsed.stickerId
                    }
                    guard resolvedId != 0 else { continue }

                    customEmojiStickers[resolvedId] = parsed
                    didIngestAny = true
                    if let thumbId = parsed.thumbnailFileId, thumbId != 0 {
                        customEmojiFileIds.insert(thumbId)
                        if localFileURLs[thumbId] != nil {
                            didResolveAnyURL = true
                        } else {
                            downloadFile(fileId: thumbId, priority: 30)
                        }
                    }
                    if parsed.format == .webp || parsed.thumbnailFileId == nil {
                        customEmojiFileIds.insert(parsed.fileId)
                        if localFileURLs[parsed.fileId] != nil {
                            didResolveAnyURL = true
                        } else {
                            downloadFile(fileId: parsed.fileId, priority: 24)
                        }
                    }
                }
                if didResolveAnyURL {
                    scheduleCustomEmojiRenderVersionBump()
                }
            }

            for id in chunk {
                inFlightCustomEmojiIds.remove(id)
            }
        }
    }

    // MARK: - Native Emoji -> GIF & Live `@gif` Inline Engine + Saved GIFs

    /// Loads the user's real Saved GIFs (`getSavedAnimations`) from TDLib.
    @discardableResult
    public func getSavedAnimations() async -> [AnimationAttachment] {
        guard authState.isReady,
              let resp = try? await engine.send(["@type": "getSavedAnimations"])
        else {
            return savedAnimations
        }
        harvestFilesRecursively(from: resp)
        let parsed = (resp["animations"].arrayValue ?? []).compactMap { TDLibMapper.parseAnimation($0) }
        savedAnimations = parsed
        for anim in parsed.prefix(16) {
            if let thumbId = anim.thumbnailFileId {
                downloadFile(fileId: thumbId, priority: 12)
            }
            downloadFile(fileId: anim.fileId, priority: 8)
        }
        return parsed
    }

    /// Saves an animation to the user's Saved GIFs (`addSavedAnimation`).
    public func addSavedAnimation(fileId: Int32) async {
        do {
            _ = try await engine.send([
                "@type": "addSavedAnimation",
                "animation": [
                    "@type": "inputFileId",
                    "id": .int(Int64(fileId))
                ]
            ])
            _ = await getSavedAnimations()
            showTransientStatus("Saved to GIFs")
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Removes an animation from the user's Saved GIFs (`removeSavedAnimation`).
    public func removeSavedAnimation(fileId: Int32) async {
        do {
            _ = try await engine.send([
                "@type": "removeSavedAnimation",
                "animation": [
                    "@type": "inputFileId",
                    "id": .int(Int64(fileId))
                ]
            ])
            savedAnimations.removeAll { $0.fileId == fileId }
        } catch {
            lastErrorMessage = error.message
        }
    }

    private func resolveGifInlineBotUserId() async -> Int64? {
        if let cachedGifBotUserId {
            return cachedGifBotUserId
        }
        guard let chatResp = try? await engine.send([
            "@type": "searchPublicChat",
            "username": "gif"
        ]) else {
            return nil
        }
        let botUserId = chatResp["type"]["user_id"].int64Value ?? chatResp["id"].int64Value
        if let botUserId, botUserId > 0 {
            cachedGifBotUserId = botUserId
            return botUserId
        }
        return nil
    }

    /// Queries Telegram's live `@gif` inline bot (`searchPublicChat("gif")` + `getInlineQueryResults`)
    /// for any native emoji (e.g. `"😂"`, `"🔥"`, `"❤️"`) or keyword, returning real looping MP4/GIF animations.
    @discardableResult
    public func searchInlineGifs(queryOrEmoji: String, offset: String = "") async -> [InlineGifResult] {
        guard authState.isReady else { return [] }
        isSearchingInlineGifs = true
        defer { isSearchingInlineGifs = false }

        guard let botUserId = await resolveGifInlineBotUserId() else {
            return []
        }

        let contextChatId = selectedChatId ?? currentUser?.id ?? 0
        guard let resp = try? await engine.send([
            "@type": "getInlineQueryResults",
            "bot_user_id": .int(botUserId),
            "chat_id": .int(contextChatId),
            "query": .string(queryOrEmoji.trimmingCharacters(in: .whitespacesAndNewlines)),
            "offset": .string(offset)
        ]) else {
            return []
        }

        harvestFilesRecursively(from: resp)
        let queryId = resp["inline_query_id"].int64Value ?? 0
        let rawResults = resp["results"].arrayValue ?? []
        var items: [InlineGifResult] = []
        items.reserveCapacity(rawResults.count)

        for entry in rawResults {
            guard let resultId = entry["id"].stringValue else { continue }
            switch entry.typeName {
            case "inlineQueryResultAnimation":
                let anim = TDLibMapper.parseAnimation(entry["animation"])
                if let anim {
                    if let thumb = anim.thumbnailFileId { downloadFile(fileId: thumb, priority: 14) }
                    downloadFile(fileId: anim.fileId, priority: 16)
                }
                items.append(
                    InlineGifResult(
                        id: resultId,
                        queryId: queryId,
                        title: entry["title"].stringValue ?? "",
                        animation: anim,
                        mimeType: anim?.mimeType ?? "video/mp4",
                        width: anim?.width ?? 320,
                        height: anim?.height ?? 240
                    )
                )
            case "inlineQueryResultVideo":
                let v = entry["video"]
                if let vFileId = v["video"]["id"].int32Value {
                    let anim = AnimationAttachment(
                        fileId: vFileId,
                        remoteFileId: v["video"]["remote"]["id"].stringValue,
                        fileName: v["file_name"].stringValue ?? "gif.mp4",
                        mimeType: v["mime_type"].stringValue ?? "video/mp4",
                        width: v["width"].intValue ?? 320,
                        height: v["height"].intValue ?? 240,
                        durationSeconds: v["duration"].intValue ?? 0,
                        byteSize: v["video"]["expected_size"].int64Value ?? 0,
                        thumbnailFileId: v["thumbnail"]["file"]["id"].int32Value,
                        minithumbnail: TDLibMapper.parseMinithumbnail(v["minithumbnail"])
                    )
                    downloadFile(fileId: vFileId, priority: 16)
                    items.append(
                        InlineGifResult(
                            id: resultId,
                            queryId: queryId,
                            title: entry["title"].stringValue ?? "",
                            animation: anim,
                            mimeType: anim.mimeType,
                            width: anim.width,
                            height: anim.height
                        )
                    )
                }
            default:
                break
            }
        }

        if offset.isEmpty {
            inlineGifResults = items
        } else {
            inlineGifResults.append(contentsOf: items)
        }
        return items
    }

    /// Sends a live `@gif` inline query result directly into `chatId` (`sendInlineQueryResultMessage`).
    public func sendInlineGif(_ result: InlineGifResult, chatId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        let replyId = (targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }

        if result.queryId != 0, result.id.isEmpty == false {
            var req: [String: TDJSON] = [
                "@type": "sendInlineQueryResultMessage",
                "chat_id": .int(targetChatId),
                "message_thread_id": 0,
                "query_id": .int(result.queryId),
                "result_id": .string(result.id),
                "hide_via_bot": true
            ]
            let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
            if replySpec != .null {
                req["reply_to"] = replySpec
            }
            do {
                let sent = try await engine.send(req)
                if let parsed = parseMessage(sent) {
                    upsertMessage(parsed)
                    if targetChatId == selectedChatId {
                        outgoingSendScrollTrigger &+= 1
                    }
                }
                return
            } catch {
                // Fall back to direct animation send if inline query id expired
            }
        }

        if let anim = result.animation {
            await sendAnimation(
                fileId: anim.fileId,
                remoteFileId: anim.remoteFileId,
                width: anim.width,
                height: anim.height,
                duration: anim.durationSeconds,
                chatId: targetChatId
            )
        }
    }

    /// Alias for `sendInlineGif` matching `sendInlineGifResult` callers.
    public func sendInlineGifResult(_ result: InlineGifResult, chatId: Int64? = nil) async {
        await sendInlineGif(result, chatId: chatId)
    }

    /// Sends a saved or downloaded animation (`inputMessageAnimation`) by TDLib `fileId` or `remoteFileId`.
    public func sendAnimation(
        fileId: Int32,
        remoteFileId: String? = nil,
        width: Int = 320,
        height: Int = 240,
        duration: Int = 0,
        chatId: Int64? = nil,
        caption: String = ""
    ) async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        let replyId = (targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil
        if targetChatId == selectedChatId {
            activeReplyTarget = nil
        }

        let inputAnimationFile: TDJSON = if let remoteFileId, remoteFileId.isEmpty == false {
            ["@type": "inputFileRemote", "id": .string(remoteFileId)]
        } else if fileId > 0, let knownRemote = fileStates[fileId]?.remoteId, knownRemote.isEmpty == false {
            ["@type": "inputFileRemote", "id": .string(knownRemote)]
        } else if fileId > 0 {
            ["@type": "inputFileId", "id": .int(Int64(fileId))]
        } else {
            .null
        }
        guard inputAnimationFile != .null else { return }

        let activeTopicId: Int64? = (targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil

        var req: [String: TDJSON] = [
            "@type": "sendMessage",
            "chat_id": .int(targetChatId),
            "input_message_content": [
                "@type": "inputMessageAnimation",
                "animation": [
                    "@type": "inputAnimation",
                    "animation": inputAnimationFile,
                    "added_sticker_file_ids": .array([]),
                    "duration": .int(Int64(max(duration, 0))),
                    "width": .int(Int64(max(width, 1))),
                    "height": .int(Int64(max(height, 1)))
                ],
                "caption": [
                    "@type": "formattedText",
                    "text": .string(caption),
                    "entities": .array([])
                ],
                "show_caption_above_media": false,
                "has_spoiler": false
            ]
        ]
        if let activeTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(activeTopicId)
            ]
        }
        let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
        if replySpec != .null {
            req["reply_to"] = replySpec
        }

        do {
            let sent = try await engine.send(req)
            if let parsed = parseMessage(sent) {
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            lastErrorMessage = error.message
            presentNativeAlert(title: "Cannot Send GIF", message: error.message)
        }
    }

    /// Sends a local GIF / MP4 file as a looping animation (`inputMessageAnimation`).
    public func sendAnimationFile(url: URL, chatId: Int64? = nil, caption: String = "") async {
        guard let targetChatId = chatId ?? selectedChatId else { return }
        guard let stagedURL = try? Self.stageUploadFile(url) else {
            presentNativeAlert(title: "Cannot Send GIF", message: "Unable to read \(url.lastPathComponent).")
            return
        }
        do {
            let sent = try await engine.send([
                "@type": "sendMessage",
                "chat_id": .int(targetChatId),
                "input_message_content": [
                    "@type": "inputMessageAnimation",
                    "animation": [
                        "@type": "inputAnimation",
                        "animation": [
                            "@type": "inputFileLocal",
                            "path": .string(stagedURL.path(percentEncoded: false))
                        ],
                        "added_sticker_file_ids": .array([]),
                        "duration": 0,
                        "width": 0,
                        "height": 0
                    ],
                    "caption": [
                        "@type": "formattedText",
                        "text": .string(caption),
                        "entities": .array([])
                    ],
                    "show_caption_above_media": false,
                    "has_spoiler": false
                ]
            ])
            if let parsed = parseMessage(sent) {
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            lastErrorMessage = error.message
            presentNativeAlert(title: "Cannot Send GIF", message: error.message)
        }
    }

    // MARK: - Stickers

    /// Loads the user's installed sticker sets (`getInstalledStickerSets`) and hydrates the top packs.
    @discardableResult
    public func getInstalledStickerSets() async -> [StickerSetSummary] {
        guard authState.isReady,
              let resp = try? await engine.send([
                  "@type": "getInstalledStickerSets",
                  "sticker_type": ["@type": "stickerTypeRegular"]
              ])
        else {
            return installedStickerSets
        }

        harvestFilesRecursively(from: resp)
        var summaries = (resp["sets"].arrayValue ?? []).compactMap(TDLibMapper.parseStickerSet)

        // Hydrate full sticker lists for the top 6 installed sets so the picker renders immediately
        for idx in summaries.indices.prefix(6) where summaries[idx].stickers.count <= 1 {
            if let full = await getStickerSet(setId: summaries[idx].id) {
                summaries[idx] = full
            }
        }
        installedStickerSets = summaries
        _ = await getRecentStickersList()
        _ = await getFavoriteStickersList()
        return summaries
    }

    /// Loads recently used stickers (`getRecentStickers`, including animated `.tgs` Lottie & `.webm` video stickers) and pre-warms local files (`1:1 tdesktop`).
    @discardableResult
    public func getRecentStickersList() async -> [StickerItem] {
        guard authState.isReady,
              let recentResp = try? await engine.send(["@type": "getRecentStickers", "is_attached": false])
        else {
            return recentStickers
        }
        harvestFilesRecursively(from: recentResp)
        let parsed = (recentResp["stickers"].arrayValue ?? []).compactMap { TDLibMapper.parseSticker($0) }
        recentStickers = parsed
        for item in parsed.prefix(24) {
            if let tid = item.thumbnailFileId, tid != 0 {
                downloadFile(fileId: tid, priority: 22)
            }
            downloadFile(fileId: item.fileId, priority: 20)
        }
        return parsed
    }

    /// Loads favorite stickers (`getFavoriteStickers`) and pre-warms animated `.tgs` / `.webm` / `.webp` files.
    @discardableResult
    public func getFavoriteStickersList() async -> [StickerItem] {
        guard authState.isReady,
              let favResp = try? await engine.send(["@type": "getFavoriteStickers"])
        else {
            return favoriteStickers
        }
        harvestFilesRecursively(from: favResp)
        let parsed = (favResp["stickers"].arrayValue ?? []).compactMap { TDLibMapper.parseSticker($0) }
        favoriteStickers = parsed
        for item in parsed.prefix(20) {
            if let tid = item.thumbnailFileId, tid != 0 {
                downloadFile(fileId: tid, priority: 22)
            }
            downloadFile(fileId: item.fileId, priority: 20)
        }
        return parsed
    }

    public func isFavoriteSticker(_ sticker: StickerItem) -> Bool {
        favoriteStickers.contains { $0.fileId == sticker.fileId }
    }

    /// Adds or removes `sticker` from Telegram Favorite Stickers (`addFavoriteSticker` / `removeFavoriteSticker`).
    public func toggleFavoriteSticker(_ sticker: StickerItem) async {
        guard sticker.fileId > 0 else { return }
        let inputSpec: TDJSON = if let remoteId = fileStates[sticker.fileId]?.remoteId, !remoteId.isEmpty {
            ["@type": "inputFileRemote", "id": .string(remoteId)]
        } else {
            ["@type": "inputFileId", "id": .int(Int64(sticker.fileId))]
        }
        let currentlyFav = isFavoriteSticker(sticker)
        if currentlyFav {
            favoriteStickers.removeAll { $0.fileId == sticker.fileId }
            _ = try? await engine.send([
                "@type": "removeFavoriteSticker",
                "sticker": inputSpec
            ])
            showTransientStatus("Removed from favorite stickers")
        } else {
            favoriteStickers.insert(sticker, at: 0)
            _ = try? await engine.send([
                "@type": "addFavoriteSticker",
                "sticker": inputSpec
            ])
            showTransientStatus("Added to favorite stickers")
        }
    }

    /// Removes a single sticker from Recently Used (`removeRecentSticker`).
    public func removeRecentStickerItem(_ sticker: StickerItem) async {
        recentStickers.removeAll { $0.fileId == sticker.fileId }
        let inputSpec: TDJSON = if let remoteId = fileStates[sticker.fileId]?.remoteId, !remoteId.isEmpty {
            ["@type": "inputFileRemote", "id": .string(remoteId)]
        } else {
            ["@type": "inputFileId", "id": .int(Int64(sticker.fileId))]
        }
        _ = try? await engine.send([
            "@type": "removeRecentSticker",
            "is_attached": false,
            "sticker": inputSpec
        ])
    }

    /// Clears all Recently Used stickers (`clearRecentStickers`).
    public func clearRecentStickersList() async {
        recentStickers.removeAll()
        _ = try? await engine.send([
            "@type": "clearRecentStickers",
            "is_attached": false
        ])
        showTransientStatus("Cleared recent stickers")
    }

    /// Loads trending sticker sets (`getTrendingStickerSets`).
    @discardableResult
    public func getTrendingStickerSets() async -> [StickerSetSummary] {
        guard authState.isReady,
              let resp = try? await engine.send([
                  "@type": "getTrendingStickerSets",
                  "sticker_type": ["@type": "stickerTypeRegular"],
                  "offset": 0,
                  "limit": 20
              ])
        else {
            return trendingStickerSets
        }
        harvestFilesRecursively(from: resp)
        let sets = (resp["sets"].arrayValue ?? []).compactMap(TDLibMapper.parseStickerSet)
        trendingStickerSets = sets
        return sets
    }

    /// Opens the full Telegram Sticker Pack preview sheet for `setId`.
    public func presentStickerSetPreview(setId: Int64) {
        guard setId != 0 else { return }
        previewingStickerSetId = setId
    }

    /// Dismisses the active Telegram Sticker Pack preview sheet.
    public func dismissStickerSetPreview() {
        previewingStickerSetId = nil
    }

    /// Installs or removes a Telegram sticker pack (`changeStickerSet`) and refreshes `installedStickerSets`.
    public func changeStickerSet(setId: Int64, isInstalled: Bool) async {
        guard setId != 0 else { return }
        do {
            _ = try await engine.send([
                "@type": "changeStickerSet",
                "set_id": .int(setId),
                "is_installed": .bool(isInstalled),
                "is_archived": false
            ])
            _ = await getInstalledStickerSets()
            showTransientStatus(isInstalled ? "Added sticker pack" : "Removed sticker pack")
        } catch {
            lastErrorMessage = error.message
        }
    }

    /// Fetches all stickers inside a specific sticker set (`getStickerSet`).
    public func getStickerSet(setId: Int64) async -> StickerSetSummary? {
        guard let resp = try? await engine.send([
            "@type": "getStickerSet",
            "set_id": .int(setId)
        ]) else {
            return nil
        }
        harvestFilesRecursively(from: resp)
        let parsed = TDLibMapper.parseStickerSet(resp)
        if let parsed {
            if let idx = installedStickerSets.firstIndex(where: { $0.id == setId }) {
                installedStickerSets[idx] = parsed
            }
            for item in parsed.stickers.prefix(25) {
                if let thumbId = item.thumbnailFileId {
                    downloadFile(fileId: thumbId, priority: 18)
                }
                downloadFile(fileId: item.fileId, priority: 14)
            }
        }
        return parsed
    }

    /// Searches stickers matching an emoji (`getStickers` + `searchStickers`).
    public func searchStickers(emoji: String, limit: Int = 40) async -> [StickerItem] {
        let clean = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.isEmpty == false else { return recentStickers }

        var combined: [StickerItem] = []
        if let localResp = try? await engine.send([
            "@type": "getStickers",
            "sticker_type": ["@type": "stickerTypeRegular"],
            "query": .string(clean),
            "limit": .int(Int64(limit)),
            "chat_id": .int(selectedChatId ?? 0)
        ]) {
            harvestFilesRecursively(from: localResp)
            combined.append(contentsOf: (localResp["stickers"].arrayValue ?? []).compactMap { TDLibMapper.parseSticker($0) })
        }

        if combined.count < limit,
           let publicResp = try? await engine.send([
               "@type": "searchStickers",
               "sticker_type": ["@type": "stickerTypeRegular"],
               "emojis": .string(clean),
               "limit": .int(Int64(limit))
           ]) {
            harvestFilesRecursively(from: publicResp)
            for s in (publicResp["stickers"].arrayValue ?? []).compactMap({ TDLibMapper.parseSticker($0) }) where combined.contains(where: { $0.fileId == s.fileId }) == false {
                combined.append(s)
            }
        }
        return combined
    }

    /// Sends a sticker item (`inputMessageSticker`) to `chatId` (including End-to-End Encrypted Secret Chats & pending handshake queue).
    public func sendSticker(_ sticker: StickerItem, chatId: Int64? = nil) async {
        guard let targetChatId = chatId ?? selectedChatId, sticker.fileId > 0 else { return }

        // Optimistically bubble this sticker to the front of `recentStickers` immediately (`1:1 tdesktop` StickerPan)
        var updatedRecents = recentStickers.filter { $0.fileId != sticker.fileId }
        updatedRecents.insert(sticker, at: 0)
        if updatedRecents.count > 40 {
            updatedRecents = Array(updatedRecents.prefix(40))
        }
        recentStickers = updatedRecents

        if dialogsById[targetChatId]?.kind == .secretChat {
            if let scId = dialogsById[targetChatId]?.secretChatId, secretChatsById[scId] == nil {
                await refreshSecretChatState(secretChatId: scId, chatId: targetChatId)
            }
            let scState = dialogsById[targetChatId]?.secretChatState ?? .ready
            if scState == .closed {
                showTransientStatus("Secret chat was cancelled")
                return
            }
            if scState == .pending {
                let replySnap = (targetChatId == selectedChatId) ? activeReplyTarget : nil
                if targetChatId == selectedChatId {
                    activeReplyTarget = nil
                }
                let tempId = nextOptimisticMessageId
                nextOptimisticMessageId &-= 1
                let now = Date.now
                let optimistic = ChatMessage(
                    id: tempId,
                    chatId: targetChatId,
                    senderUserId: currentUser?.id,
                    senderName: currentUser?.fullName ?? "You",
                    senderAvatarFileId: currentUser?.avatarFileId,
                    senderColorSlot: currentUser?.colorSlot ?? .blue,
                    isOutgoing: true,
                    content: .sticker(sticker),
                    formattedText: FormattedTextContent(text: sticker.emoji, entities: []),
                    timestamp: now,
                    replyToMessageId: replySnap?.messageId,
                    replyPreview: replySnap,
                    deliveryStatus: .sending,
                    stableClientId: tempId,
                    formattedTimeShort: FastTimeFormatter.shortTime(for: now)
                )
                if targetChatId == selectedChatId {
                    armOutgoingSendQuietWindow()
                    recordOutgoingSendEntrance(renderId: tempId)
                }
                upsertMessage(optimistic)
                if targetChatId == selectedChatId {
                    outgoingSendScrollTrigger &+= 1
                }
                downloadFile(fileId: sticker.fileId, priority: 32)
                if let thumbId = sticker.thumbnailFileId {
                    downloadFile(fileId: thumbId, priority: 24)
                }
                pendingSecretChatOutboxByChatId[targetChatId, default: []].append(
                    .sticker(tempId: tempId, sticker: sticker, replyToMessageId: replySnap?.messageId)
                )
                let peerName = dialogsById[targetChatId]?.title ?? "recipient"
                showTransientStatus("Sticker queued — sends encrypted when \(peerName) comes online")
                return
            }
        }

        await sendSticker(
            stickerFileId: sticker.fileId,
            thumbnailFileId: sticker.thumbnailFileId,
            width: sticker.width,
            height: sticker.height,
            emoji: sticker.emoji,
            chatId: targetChatId
        )
    }

    /// Sends a sticker by TDLib `stickerFileId` (`inputMessageSticker` + TDLib 1.8.71 nested `inputSticker`),
    /// automatically downloading & locally encrypting the sticker file when sending inside a Secret Chat.
    public func sendSticker(
        stickerFileId: Int32,
        thumbnailFileId: Int32? = nil,
        width: Int = 512,
        height: Int = 512,
        emoji: String = "",
        chatId: Int64? = nil,
        explicitReplyToMessageId: Int64? = nil,
        replacingTempId: Int64? = nil
    ) async {
        guard let targetChatId = chatId ?? selectedChatId, stickerFileId > 0 else { return }
        let isSecretChat = (dialogsById[targetChatId]?.kind == .secretChat)

        if isSecretChat {
            if let scId = dialogsById[targetChatId]?.secretChatId, secretChatsById[scId] == nil {
                await refreshSecretChatState(secretChatId: scId, chatId: targetChatId)
            }
            let scState = dialogsById[targetChatId]?.secretChatState ?? .ready
            if scState == .closed {
                showTransientStatus("Secret chat was cancelled")
                return
            }
            if scState == .pending {
                let synthSticker = StickerItem(
                    stickerId: Int64(stickerFileId),
                    setId: 0,
                    fileId: stickerFileId,
                    width: width,
                    height: height,
                    emoji: emoji,
                    format: .webp,
                    thumbnailFileId: thumbnailFileId
                )
                await sendSticker(synthSticker, chatId: targetChatId)
                return
            }
        }

        let replyId = explicitReplyToMessageId ?? ((targetChatId == selectedChatId) ? activeReplyTarget?.messageId : nil)
        if explicitReplyToMessageId == nil && targetChatId == selectedChatId {
            activeReplyTarget = nil
        }
        let activeTopicId: Int64? = (!isSecretChat && targetChatId == selectedChatId && dialogsById[targetChatId]?.isForum == true)
            ? selectedForumTopicId
            : nil

        // Secret Chats MUST encrypt local sticker bytes via `messages.sendEncryptedFile` — ensure the file is on disk first!
        var ensuredLocalPath: String? = localFileURLs[stickerFileId]?.path(percentEncoded: false)
        if isSecretChat {
            if ensuredLocalPath == nil || !FileManager.default.isReadableFile(atPath: ensuredLocalPath ?? "") {
                if let downloaded = await downloadFileAsync(fileId: stickerFileId, priority: 32) {
                    ensuredLocalPath = downloaded.path(percentEncoded: false)
                }
            }
            if let thumbnailFileId, thumbnailFileId > 0, localFileURLs[thumbnailFileId] == nil {
                _ = await downloadFileAsync(fileId: thumbnailFileId, priority: 24)
            }
        }

        let inputStickerFile: TDJSON = if isSecretChat {
            ["@type": "inputFileId", "id": .int(Int64(stickerFileId))]
        } else if let remoteId = fileStates[stickerFileId]?.remoteId, remoteId.isEmpty == false {
            ["@type": "inputFileRemote", "id": .string(remoteId)]
        } else if let localPath = ensuredLocalPath,
                  !localPath.isEmpty,
                  FileManager.default.isReadableFile(atPath: localPath) {
            ["@type": "inputFileLocal", "path": .string(localPath)]
        } else {
            ["@type": "inputFileId", "id": .int(Int64(stickerFileId))]
        }

        func makeStickerRequest(fileSpec: TDJSON) -> [String: TDJSON] {
            var stickerObj: [String: TDJSON] = [
                "@type": "inputSticker",
                "sticker": fileSpec,
                "width": .int(Int64(max(width, 1))),
                "height": .int(Int64(max(height, 1)))
            ]
            if let thumbnailFileId, thumbnailFileId > 0,
               let thumbPath = localFileURLs[thumbnailFileId]?.path(percentEncoded: false),
               FileManager.default.isReadableFile(atPath: thumbPath)
            {
                stickerObj["thumbnail"] = [
                    "@type": "inputThumbnail",
                    "thumbnail": ["@type": "inputFileLocal", "path": .string(thumbPath)],
                    "width": .int(Int64(min(max(width, 1), 100))),
                    "height": .int(Int64(min(max(height, 1), 100)))
                ]
            }
            var r: [String: TDJSON] = [
                "@type": "sendMessage",
                "chat_id": .int(targetChatId),
                "input_message_content": [
                    "@type": "inputMessageSticker",
                    "sticker": .object(stickerObj),
                    "emoji": .string(emoji)
                ]
            ]
            if let activeTopicId {
                r["topic_id"] = [
                    "@type": "messageTopicForum",
                    "forum_topic_id": .int(activeTopicId)
                ]
            }
            if let replyId, replyId > 0 {
                let replySpec = buildReplyToSpec(chatId: targetChatId, replyToMessageId: replyId)
                if replySpec != .null {
                    r["reply_to"] = replySpec
                }
            }
            return r
        }

        do {
            let sent: TDJSON
            do {
                sent = try await engine.send(makeStickerRequest(fileSpec: inputStickerFile))
            } catch {
                // Fallback to staged `inputFileLocal` if `inputFileId` fails in an encrypted Secret Chat
                if isSecretChat,
                   let localPath = ensuredLocalPath,
                   let staged = try? Self.stageUploadFile(URL(fileURLWithPath: localPath))
                {
                    let fallbackSpec: TDJSON = [
                        "@type": "inputFileLocal",
                        "path": .string(staged.path(percentEncoded: false))
                    ]
                    sent = try await engine.send(makeStickerRequest(fileSpec: fallbackSpec))
                } else {
                    throw error
                }
            }

            if let replacingTempId, var list = messagesByChatId[targetChatId] {
                list.removeAll { $0.id == replacingTempId }
                messagesByChatId[targetChatId] = list
            }
            if var parsed = parseMessage(sent) {
                if let replacingTempId {
                    parsed.stableClientId = replacingTempId
                }
                upsertMessage(parsed)
                if targetChatId == selectedChatId {
                    recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                    outgoingSendScrollTrigger &+= 1
                }
            }
        } catch {
            let errMsg = (error as? TDLibError)?.message ?? error.localizedDescription
            lastErrorMessage = errMsg
            presentNativeAlert(title: "Cannot Send Sticker", message: errMsg)
        }
    }
}
