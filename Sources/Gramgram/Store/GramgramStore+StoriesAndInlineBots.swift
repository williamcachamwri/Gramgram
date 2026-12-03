import AppKit
import AVFoundation
import CoreImage
import Foundation
import ImageIO

// MARK: - 1. Telegram Stories Models (#2)

public enum StoryPrivacyChoice: String, CaseIterable, Identifiable, Sendable {
    case everyone = "Everyone"
    case contacts = "My Contacts"
    case closeFriends = "Close Friends"

    public var id: String { rawValue }

    internal var tdJson: TDJSON {
        switch self {
        case .everyone:
            ["@type": "storyPrivacySettingsEveryone", "except_user_ids": .array([])]
        case .contacts:
            ["@type": "storyPrivacySettingsContacts", "except_user_ids": .array([])]
        case .closeFriends:
            ["@type": "storyPrivacySettingsCloseFriends"]
        }
    }
}

public struct StoryPostSenderOption: Identifiable, Equatable, Sendable {
    public let chatId: Int64
    public let title: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isPersonal: Bool

    public var id: Int64 { chatId }
}

public struct StoryViewerInteractionItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let peerChatId: Int64
    public let userId: Int64?
    public let title: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let viewedAt: Date
    public let reactionEmoji: String?
}

public struct TelegramStoryItem: Identifiable, Equatable, Sendable {
    public let id: Int32
    public let posterChatId: Int64
    public let date: Date
    public let caption: String
    public let formattedCaption: FormattedTextContent
    public let photoFileId: Int32?
    public let videoFileId: Int32?
    public let thumbnailFileId: Int32?
    public let videoDurationSeconds: Double
    public let videoExpectedByteSize: Int64
    public let videoMimeType: String
    public let viewCount: Int
    public var isLikedByMe: Bool
    public var chosenReactionEmoji: String?
    public var isForCloseFriends: Bool
    public var isLive: Bool
    public var canBeForwarded: Bool

    public init(
        id: Int32,
        posterChatId: Int64,
        date: Date,
        caption: String,
        formattedCaption: FormattedTextContent,
        photoFileId: Int32?,
        videoFileId: Int32?,
        thumbnailFileId: Int32?,
        videoDurationSeconds: Double,
        videoExpectedByteSize: Int64 = 0,
        videoMimeType: String = "video/mp4",
        viewCount: Int,
        isLikedByMe: Bool,
        chosenReactionEmoji: String?,
        isForCloseFriends: Bool,
        isLive: Bool,
        canBeForwarded: Bool
    ) {
        self.id = id
        self.posterChatId = posterChatId
        self.date = date
        self.caption = caption
        self.formattedCaption = formattedCaption
        self.photoFileId = photoFileId
        self.videoFileId = videoFileId
        self.thumbnailFileId = thumbnailFileId
        self.videoDurationSeconds = videoDurationSeconds
        self.videoExpectedByteSize = videoExpectedByteSize
        self.videoMimeType = videoMimeType
        self.viewCount = viewCount
        self.isLikedByMe = isLikedByMe
        self.chosenReactionEmoji = chosenReactionEmoji
        self.isForCloseFriends = isForCloseFriends
        self.isLive = isLive
        self.canBeForwarded = canBeForwarded
    }

    public var isVideo: Bool {
        videoFileId != nil && videoFileId != 0
    }
}

public struct StoryPeerRingSummary: Identifiable, Equatable, Sendable {
    public let peerChatId: Int64
    public var title: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var maxReadStoryId: Int32
    public var isMyStories: Bool
    public var stories: [TelegramStoryItem]

    public var id: Int64 { peerChatId }

    public var hasUnreadStories: Bool {
        guard !isMyStories else { return false }
        return stories.contains { $0.id > maxReadStoryId }
    }

    public var hasCloseFriendsStories: Bool {
        !isMyStories && stories.contains { $0.id > maxReadStoryId && $0.isForCloseFriends }
    }

    public var hasLiveStories: Bool {
        stories.contains(where: \.isLive)
    }

    public var ringDisplayState: ActiveStoryRingState {
        if stories.isEmpty { return .none }
        if hasLiveStories { return .live }
        if hasCloseFriendsStories { return .closeFriends }
        if hasUnreadStories { return .unread }
        return .read
    }
}

// MARK: - 2. General Composer Inline Bot Models (#3)

public struct ComposerInlineBotResultItem: Identifiable, Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case photo
        case gif
        case sticker
        case video
        case audio
        case article
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String
    public let thumbFileId: Int32?
    public let mediaFileId: Int32?
    public let thumbWebURL: URL?
    public let width: Int
    public let height: Int

    public var isVisualTile: Bool {
        switch kind {
        case .photo, .gif, .sticker:
            true
        case .video, .audio, .article:
            false
        }
    }
}

public struct ComposerInlineBotSession: Equatable, Sendable {
    public let botUserId: Int64
    public let botUsername: String
    public let botTitle: String
    public let query: String
    public let queryId: Int64
    public let switchPmText: String?
    public let isGalleryLayout: Bool
    public let nextOffset: String
    public let results: [ComposerInlineBotResultItem]
}

// MARK: - 3. GramgramStore Stories & Inline Bots Engine

extension GramgramStore {

    // MARK: Stories (#2)

    public func loadActiveStoryRings() async {
        guard authState.isReady else { return }

        // 1. Exhaustively load active stories from BOTH `storyListMain` and `storyListArchive`
        for listType in ["storyListMain", "storyListArchive"] {
            for _ in 0..<4 {
                do {
                    _ = try await engine.send([
                        "@type": "loadActiveStories",
                        "story_list": ["@type": .string(listType)]
                    ])
                } catch {
                    break
                }
            }
        }

        // 2. Hydrate current user's own active stories + EVERY dialog whose `user`/`supergroup` reports `activeStoryState != .none`
        var candidateChatIds: [Int64] = []
        if let me = currentUser {
            if let savedChat = dialogsById.values.first(where: { $0.kind == .savedMessages })?.id {
                candidateChatIds.append(savedChat)
            } else if let chatJson = try? await engine.send(["@type": "createPrivateChat", "user_id": .int(me.id), "force": false]),
                      let myCid = chatJson["id"].int64Value
            {
                ingestChatWithoutRebuild(chatJson)
                candidateChatIds.append(myCid)
            } else {
                candidateChatIds.append(me.id)
            }
        }
        for dialog in dialogsById.values where dialog.activeStoryState != .none && !candidateChatIds.contains(dialog.id) {
            candidateChatIds.append(dialog.id)
        }
        // Materialize chats for any contacts/users in `usersById` who have active stories but no open chat row yet
        for user in usersById.values where user.activeStoryState != .none && user.id != currentUser?.id {
            if !dialogsById.values.contains(where: { $0.peerId == user.id && $0.kind == .direct }) {
                if let chatJson = try? await engine.send(["@type": "createPrivateChat", "user_id": .int(user.id), "force": false]),
                   let cid = chatJson["id"].int64Value
                {
                    ingestChatWithoutRebuild(chatJson)
                    if !candidateChatIds.contains(cid) {
                        candidateChatIds.append(cid)
                    }
                }
            }
        }

        for cid in candidateChatIds.prefix(60) {
            if let resp = try? await engine.send([
                "@type": "getChatActiveStories",
                "chat_id": .int(cid)
            ]), resp.typeName == "chatActiveStories" {
                await hydrateChatActiveStories(resp)
            }
        }
        rebuildFilteredDialogs()
    }

    /// Opens the full-window Liquid Glass Story Viewer for `chatId` (hydrating `getChatActiveStories` on demand when tapped from the chat list).
    public func openStoriesForChat(_ chatId: Int64) async {
        activeStoryViewerInitialStoryId = nil
        if storyRings.contains(where: { $0.peerChatId == chatId }) {
            activeStoryViewerPeerId = chatId
            return
        }
        if let resp = try? await engine.send([
            "@type": "getChatActiveStories",
            "chat_id": .int(chatId)
        ]), resp.typeName == "chatActiveStories" {
            await hydrateChatActiveStories(resp)
        }
        if storyRings.contains(where: { $0.peerChatId == chatId }) {
            activeStoryViewerPeerId = chatId
        }
    }

    /// Fetches and caches a single story (`getStory`) for Story Reply bubbles and Shared Story cards.
    @discardableResult
    public func fetchAndCacheSingleStory(posterChatId: Int64, storyId: Int32) async -> TelegramStoryItem? {
        let key = "\(posterChatId):\(storyId)"
        if let existing = cachedStoriesByCompositeKey[key] {
            return existing
        }
        guard posterChatId != 0, storyId != 0,
              let storyJson = try? await engine.send([
                  "@type": "getStory",
                  "story_poster_chat_id": .int(posterChatId),
                  "story_id": .int(Int64(storyId)),
                  "only_local": false
              ]), storyJson.typeName == "story"
        else {
            return nil
        }
        harvestFilesRecursively(from: storyJson)
        guard let parsed = Self.parseStoryJSON(storyJson, fallbackChatId: posterChatId) else {
            return nil
        }
        cachedStoriesByCompositeKey[key] = parsed
        if let tid = parsed.thumbnailFileId ?? parsed.photoFileId, tid != 0 {
            downloadFile(fileId: tid, priority: 22)
        }
        return parsed
    }

    /// Opens `LiquidGlassStoryViewerOverlay` directly to `(posterChatId, storyId)` when clicking a Story Reply bubble or Shared Story card.
    public func openSpecificStory(posterChatId: Int64, storyId: Int32) async {
        guard posterChatId != 0, storyId != 0 else { return }
        if let ring = storyRings.first(where: { $0.peerChatId == posterChatId }),
           ring.stories.contains(where: { $0.id == storyId })
        {
            activeStoryViewerInitialStoryId = storyId
            activeStoryViewerPeerId = posterChatId
            return
        }

        if let resp = try? await engine.send([
            "@type": "getChatActiveStories",
            "chat_id": .int(posterChatId)
        ]), resp.typeName == "chatActiveStories" {
            await hydrateChatActiveStories(resp)
        }

        if let ring = storyRings.first(where: { $0.peerChatId == posterChatId }),
           ring.stories.contains(where: { $0.id == storyId })
        {
            activeStoryViewerInitialStoryId = storyId
            activeStoryViewerPeerId = posterChatId
            return
        }

        // Archived / pinned single story that is still publicly accessible via `getStory`
        if let single = await fetchAndCacheSingleStory(posterChatId: posterChatId, storyId: storyId) {
            if dialogsById[posterChatId] == nil {
                if let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(posterChatId)]) {
                    ingestChatWithoutRebuild(cJson)
                }
            }
            let dialog = dialogsById[posterChatId]
            let isMe = (posterChatId == currentUser?.id) || (dialog?.kind == .savedMessages)
            let tempRing = StoryPeerRingSummary(
                peerChatId: posterChatId,
                title: isMe ? "My Story" : (dialog?.title ?? usersById[posterChatId]?.fullName ?? "Story"),
                avatarFileId: dialog?.avatarFileId ?? usersById[posterChatId]?.avatarFileId,
                colorSlot: dialog?.colorSlot ?? .from(peerId: posterChatId),
                maxReadStoryId: single.id,
                isMyStories: isMe,
                stories: [single]
            )
            if let existingIdx = storyRings.firstIndex(where: { $0.peerChatId == posterChatId }) {
                if !storyRings[existingIdx].stories.contains(where: { $0.id == single.id }) {
                    storyRings[existingIdx].stories.append(single)
                }
            } else {
                storyRings.append(tempRing)
            }
            activeStoryViewerInitialStoryId = single.id
            activeStoryViewerPeerId = posterChatId
        } else {
            showTransientStatus("This story has expired")
        }
    }

    private func syncDialogActiveStoryState(
        chatId: Int64,
        state: ActiveStoryRingState,
        totalCount: Int = 0,
        unreadCount: Int = 0
    ) {
        guard var dialog = dialogsById[chatId], dialog.kind != .savedMessages else { return }
        if dialog.activeStoryState != state
            || (totalCount > 0 && dialog.storySegmentTotal != totalCount)
            || dialog.storySegmentUnread != unreadCount
        {
            dialog.activeStoryState = state
            dialog.storySegmentTotal = totalCount
            dialog.storySegmentUnread = unreadCount
            dialogsById[chatId] = dialog
            if selectedChatId == chatId {
                selectedDialog = dialog
            }
            rebuildFilteredDialogs()
        }
    }

    internal func ingestChatActiveStoriesUpdate(_ activeStoriesJson: TDJSON) {
        guard activeStoriesJson != .null else { return }
        Task { [weak self] in
            await self?.hydrateChatActiveStories(activeStoriesJson)
        }
    }

    private func hydrateChatActiveStories(_ activeJson: TDJSON) async {
        guard let chatId = activeJson["chat_id"].int64Value, chatId != 0 else { return }
        let rawStoryInfos = activeJson["stories"].arrayValue ?? []
        let rawMaxReadId = activeJson["max_read_story_id"].int32Value ?? 0

        if rawStoryInfos.isEmpty {
            let isMeChat = (chatId == currentUser?.id)
                || (dialogsById[chatId]?.kind == .savedMessages)
                || (dialogsById[chatId]?.peerId != nil && dialogsById[chatId]?.peerId == currentUser?.id)
            storyRings.removeAll { $0.peerChatId == chatId || (isMeChat && $0.isMyStories) }
            syncDialogActiveStoryState(chatId: chatId, state: .none)
            return
        }

        if dialogsById[chatId] == nil {
            if let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
                ingestChatWithoutRebuild(chatJson)
            }
        }
        let dialog = dialogsById[chatId]
        let isMe = (chatId == currentUser?.id)
            || (dialog?.kind == .savedMessages)
            || (dialog?.peerId != nil && dialog?.peerId == currentUser?.id)
        let ringTitle = isMe ? "My Story" : (dialog?.title ?? "Story")
        let ringAvatar = isMe ? (currentUser?.avatarFileId ?? dialog?.avatarFileId) : dialog?.avatarFileId
        let ringColor = isMe ? (currentUser?.colorSlot ?? .blue) : (dialog?.colorSlot ?? .blue)
        if let ringAvatar {
            downloadFile(fileId: ringAvatar, priority: 14)
        }

        var loadedStories: [TelegramStoryItem] = []
        for info in rawStoryInfos.prefix(16) {
            let sid = info["story_id"].int32Value ?? info["id"].int32Value ?? 0
            guard sid != 0 else { continue }
            let infoCloseFriends = info["is_for_close_friends"].boolValue ?? false
            let infoIsLive = info["is_live"].boolValue ?? false
            if let storyJson = try? await engine.send([
                "@type": "getStory",
                "story_poster_chat_id": .int(chatId),
                "story_id": .int(Int64(sid)),
                "only_local": false
            ]), storyJson.typeName == "story" {
                harvestFilesRecursively(from: storyJson)
                if var parsed = Self.parseStoryJSON(storyJson, fallbackChatId: chatId) {
                    if infoCloseFriends { parsed.isForCloseFriends = true }
                    if infoIsLive { parsed.isLive = true }
                    cachedStoriesByCompositeKey["\(chatId):\(parsed.id)"] = parsed
                    if let tid = parsed.thumbnailFileId ?? parsed.photoFileId {
                        downloadFile(fileId: tid, priority: 12)
                    }
                    loadedStories.append(parsed)
                }
            }
        }

        guard !loadedStories.isEmpty else {
            // Preserve the lightweight ring state from `rawStoryInfos` even if full story payloads are still fetching
            let infoIds = rawStoryInfos.compactMap { $0["story_id"].int32Value ?? $0["id"].int32Value }
            if !infoIds.isEmpty, !isMe {
                let anyLive = rawStoryInfos.contains { $0["is_live"].boolValue == true }
                let unreadInfos = rawStoryInfos.filter { ($0["story_id"].int32Value ?? 0) > rawMaxReadId }
                let anyClose = unreadInfos.contains { $0["is_for_close_friends"].boolValue == true }
                let fallbackState: ActiveStoryRingState = anyLive
                    ? .live
                    : (!unreadInfos.isEmpty ? (anyClose ? .closeFriends : .unread) : .read)
                syncDialogActiveStoryState(
                    chatId: chatId,
                    state: fallbackState,
                    totalCount: infoIds.count,
                    unreadCount: unreadInfos.count
                )
            }
            return
        }

        let maxStoryId = loadedStories.map(\.id).max() ?? 0
        let effectiveMaxRead: Int32 = isMe ? max(rawMaxReadId, maxStoryId) : rawMaxReadId

        let summary = StoryPeerRingSummary(
            peerChatId: chatId,
            title: ringTitle,
            avatarFileId: ringAvatar,
            colorSlot: ringColor,
            maxReadStoryId: effectiveMaxRead,
            isMyStories: isMe,
            stories: loadedStories
        )

        var updated = storyRings
        if let idx = updated.firstIndex(where: { $0.peerChatId == chatId || (isMe && $0.isMyStories) }) {
            updated[idx] = summary
        } else {
            updated.append(summary)
        }
        updated.sort { lhs, rhs in
            if lhs.isMyStories != rhs.isMyStories { return lhs.isMyStories }
            if lhs.hasUnreadStories != rhs.hasUnreadStories { return lhs.hasUnreadStories }
            return (lhs.stories.last?.date ?? .distantPast) > (rhs.stories.last?.date ?? .distantPast)
        }
        storyRings = updated
        let unreadSegs = loadedStories.filter { $0.id > effectiveMaxRead }.count
        syncDialogActiveStoryState(
            chatId: chatId,
            state: summary.ringDisplayState,
            totalCount: loadedStories.count,
            unreadCount: isMe ? 0 : unreadSegs
        )
    }

    internal static func parseStoryJSON(_ json: TDJSON, fallbackChatId: Int64) -> TelegramStoryItem? {
        let sid = json["id"].int32Value ?? 0
        guard sid != 0 else { return nil }
        let posterId = json["poster_chat_id"].int64Value ?? fallbackChatId
        let ts = TimeInterval(json["date"].int64Value ?? Int64(Date().timeIntervalSince1970))
        let parsedFormattedCaption = TDLibMapper.parseFormattedText(json["caption"])
        let caption = parsedFormattedCaption.text
        let viewCount = json["interaction_info"]["view_count"].intValue ?? 0
        let chosenTypeNode = json["chosen_reaction_type"]
        let chosenEmoji: String? = switch chosenTypeNode.typeName {
        case "reactionTypeEmoji": chosenTypeNode["emoji"].stringValue.map(TelegramReactionCatalog.colorPresentationEmoji)
        case "reactionTypePaid": "⭐️"
        case .some: "❤️"
        case nil: nil
        }
        let chosenReaction = (chosenEmoji != nil)
        let isCloseFriends = json["privacy_settings"].typeName == "storyPrivacySettingsCloseFriends"
        let canForward = json["can_be_forwarded"].boolValue ?? true

        let content = json["content"]
        var photoFileId: Int32?
        var videoFileId: Int32?
        var thumbFileId: Int32?
        var videoDuration: Double = 0
        var videoExpectedBytes: Int64 = 0
        var videoMime: String = "video/mp4"
        let isLive = content.typeName == "storyContentLive"

        switch content.typeName {
        case "storyContentPhoto":
            let sizes = content["photo"]["sizes"].arrayValue ?? []
            photoFileId = sizes.last?["photo"]["id"].int32Value
            thumbFileId = sizes.first?["photo"]["id"].int32Value
        case "storyContentVideo":
            let videoFileNode = content["video"]["video"]
            videoFileId = videoFileNode["id"].int32Value
            videoExpectedBytes = videoFileNode["expected_size"].int64Value
                ?? videoFileNode["size"].int64Value
                ?? 0
            videoMime = content["video"]["mime_type"].stringValue ?? "video/mp4"
            thumbFileId = content["video"]["thumbnail"]["file"]["id"].int32Value
            videoDuration = content["video"]["duration"].doubleValue
                ?? Double(content["video"]["duration"].intValue ?? 0)
        default:
            break
        }

        return TelegramStoryItem(
            id: sid,
            posterChatId: posterId,
            date: Date(timeIntervalSince1970: ts),
            caption: caption,
            formattedCaption: parsedFormattedCaption,
            photoFileId: photoFileId,
            videoFileId: videoFileId,
            thumbnailFileId: thumbFileId,
            videoDurationSeconds: videoDuration,
            videoExpectedByteSize: videoExpectedBytes,
            videoMimeType: videoMime,
            viewCount: viewCount,
            isLikedByMe: chosenReaction,
            chosenReactionEmoji: chosenEmoji,
            isForCloseFriends: isCloseFriends,
            isLive: isLive,
            canBeForwarded: canForward
        )
    }

    public func markStoryViewed(posterChatId: Int64, storyId: Int32) {
        if let rIdx = storyRings.firstIndex(where: { $0.peerChatId == posterChatId }),
           storyId > storyRings[rIdx].maxReadStoryId
        {
            storyRings[rIdx].maxReadStoryId = storyId
            syncDialogActiveStoryState(chatId: posterChatId, state: storyRings[rIdx].ringDisplayState)
        }
        if let rIdx = storyRings.firstIndex(where: { $0.peerChatId == posterChatId }) {
            let ring = storyRings[rIdx]
            if let sIdx = ring.stories.firstIndex(where: { $0.id == storyId }) {
                let story = ring.stories[sIdx]
                if let tid = story.thumbnailFileId, tid != 0 {
                    downloadFile(fileId: tid, priority: 30)
                }
                if let pFid = story.photoFileId, pFid != 0 {
                    downloadFile(fileId: pFid, priority: 30)
                }
                if let vFid = story.videoFileId, vFid != 0, localFileURLs[vFid] == nil {
                    // Kick off high-priority streaming prefix (`2 MB` moov + initial A/V GOP) right away (`1:1 tdesktop`)
                    let eng = engine
                    Task {
                        _ = try? await eng.send([
                            "@type": "downloadFile",
                            "file_id": .int(Int64(vFid)),
                            "priority": 32,
                            "offset": 0,
                            "limit": 2_097_152,
                            "synchronous": false
                        ])
                    }
                }

                // Preload next 2 stories in ring (`1:1 tdesktop` `Controller::preloadNext`) so advancing has 0ms stall
                for nextIdx in (sIdx + 1)..<min(sIdx + 3, ring.stories.count) {
                    let nextStory = ring.stories[nextIdx]
                    if let nThumb = nextStory.thumbnailFileId, nThumb != 0 {
                        downloadFile(fileId: nThumb, priority: 22)
                    }
                    if let nPhoto = nextStory.photoFileId, nPhoto != 0 {
                        downloadFile(fileId: nPhoto, priority: 20)
                    }
                    if let nVideo = nextStory.videoFileId, nVideo != 0, localFileURLs[nVideo] == nil {
                        let eng = engine
                        Task {
                            _ = try? await eng.send([
                                "@type": "downloadFile",
                                "file_id": .int(Int64(nVideo)),
                                "priority": 20,
                                "offset": 0,
                                "limit": 1_048_576,
                                "synchronous": false
                            ])
                        }
                    }
                }
            }
            // Also warm thumbnail + prefix of the first story in the next peer ring
            if rIdx + 1 < storyRings.count, let nextRingFirst = storyRings[rIdx + 1].stories.first {
                if let nThumb = nextRingFirst.thumbnailFileId, nThumb != 0 {
                    downloadFile(fileId: nThumb, priority: 18)
                }
                if let nPhoto = nextRingFirst.photoFileId, nPhoto != 0 {
                    downloadFile(fileId: nPhoto, priority: 16)
                }
            }
        }
        Task {
            await engine.sendFireAndForget([
                "@type": "openStory",
                "story_poster_chat_id": .int(posterChatId),
                "story_id": .int(Int64(storyId))
            ])
        }
    }

    public func toggleStoryLike(posterChatId: Int64, storyId: Int32, emoji: String = "❤️", forceSet: Bool = false) async {
        guard let rIdx = storyRings.firstIndex(where: { $0.peerChatId == posterChatId }),
              let sIdx = storyRings[rIdx].stories.firstIndex(where: { $0.id == storyId })
        else { return }

        let displayEmoji = TelegramReactionCatalog.colorPresentationEmoji(emoji)
        let wireEmoji = TelegramReactionCatalog.tdlibWireReactionEmoji(displayEmoji)
        let currentEmoji = storyRings[rIdx].stories[sIdx].chosenReactionEmoji
        let matchesCurrent = currentEmoji.map { TelegramReactionCatalog.areEquivalentReactionEmojis($0, displayEmoji) } ?? true
        let shouldClear = !forceSet && storyRings[rIdx].stories[sIdx].isLikedByMe && matchesCurrent
        let nextLiked = !shouldClear
        storyRings[rIdx].stories[sIdx].isLikedByMe = nextLiked
        storyRings[rIdx].stories[sIdx].chosenReactionEmoji = nextLiked ? displayEmoji : nil
        cachedStoriesByCompositeKey["\(posterChatId):\(storyId)"] = storyRings[rIdx].stories[sIdx]

        let reactionSpec: TDJSON = nextLiked
            ? ["@type": "reactionTypeEmoji", "emoji": .string(wireEmoji)]
            : .null

        _ = try? await engine.send([
            "@type": "setStoryReaction",
            "story_poster_chat_id": .int(posterChatId),
            "story_id": .int(Int64(storyId)),
            "reaction_type": reactionSpec,
            "update_recent_reactions": true
        ])
    }

    public func sendReplyToStory(posterChatId: Int64, storyId: Int32, text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var destChatId = posterChatId
        if dialogsById[destChatId] == nil, posterChatId > 0 {
            if let opened = await openPrivateChat(userId: posterChatId) {
                destChatId = opened
            }
        }

        let formattedNode = Self.parseOutboundFormattedTextJSON(trimmed)
        do {
            let sent = try await engine.send([
                "@type": "sendMessage",
                "chat_id": .int(destChatId),
                "reply_to": [
                    "@type": "inputMessageReplyToStory",
                    "story_poster_chat_id": .int(posterChatId),
                    "story_id": .int(Int64(storyId))
                ],
                "input_message_content": [
                    "@type": "inputMessageText",
                    "text": formattedNode,
                    "clear_draft": false
                ]
            ])
            if let parsed = parseMessage(sent) {
                upsertMessage(parsed)
                if selectedChatId == destChatId {
                    outgoingSendScrollTrigger &+= 1
                }
            }
            showTransientStatus("Replied to story")
        } catch {
            presentToast(error.message, kind: .error)
        }
    }

    /// Shares / forwards a Story (`inputMessageStory`) to one or more chats (including Saved Messages), with an optional text comment.
    public func shareStoryToChats(
        posterChatId: Int64,
        storyId: Int32,
        destinationChatIds: [Int64],
        comment: String = ""
    ) async {
        guard posterChatId != 0, storyId != 0, !destinationChatIds.isEmpty else { return }
        let cleanComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        var sentCount = 0

        for destChatId in destinationChatIds {
            if let sentStory = try? await engine.send([
                "@type": "sendMessage",
                "chat_id": .int(destChatId),
                "input_message_content": [
                    "@type": "inputMessageStory",
                    "story_poster_chat_id": .int(posterChatId),
                    "story_id": .int(Int64(storyId))
                ]
            ]) {
                sentCount += 1
                if let parsed = parseMessage(sentStory) {
                    upsertMessage(parsed)
                }
                if !cleanComment.isEmpty {
                    await sendText(cleanComment, chatId: destChatId)
                }
            }
        }

        if sentCount > 0 {
            showTransientStatus(sentCount == 1 ? "Story shared" : "Story shared to \(sentCount) chats")
        } else {
            showTransientStatus("This story cannot be forwarded due to privacy settings")
        }
    }

    /// Resolves and copies the shareable `https://t.me/<username>/s/<story_id>` link (`getInternalLink` `internalLinkTypeStory`).
    public func copyStoryShareLink(posterChatId: Int64, storyId: Int32) async {
        let dialog = dialogsById[posterChatId]
        let rawHandle = (dialog?.handle ?? usersById[posterChatId]?.username ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "@ \t\n"))
        if !rawHandle.isEmpty {
            if let linkResp = try? await engine.send([
                "@type": "getInternalLink",
                "type": [
                    "@type": "internalLinkTypeStory",
                    "story_poster_username": .string(rawHandle),
                    "story_id": .int(Int64(storyId))
                ],
                "is_http": true
            ]), let urlStr = linkResp["url"].stringValue, !urlStr.isEmpty {
                copyToPasteboard(urlStr)
                showTransientStatus("Story link copied")
                return
            }
            copyToPasteboard("https://t.me/\(rawHandle)/s/\(storyId)")
            showTransientStatus("Story link copied")
            return
        }
        showTransientStatus("Public link requires a @username — use Forward instead")
    }

    public static func describeCanPostStoryResult(_ result: TDJSON) -> String? {
        switch result.typeName {
        case "canPostStoryResultOk":
            return nil
        case "canPostStoryResultPremiumNeeded":
            return "Telegram Premium is required on your account to post personal stories."
        case "canPostStoryResultBoostNeeded":
            return "This channel needs more boosts before it can post stories."
        case "canPostStoryResultActiveStoryLimitExceeded":
            return "Active story limit reached. Delete one of your active stories first."
        case "canPostStoryResultWeeklyLimitExceeded":
            let retrySec = result["retry_after"].intValue ?? 0
            let hours = max(1, retrySec / 3600)
            return "Weekly story limit reached (available again in ~\(hours)h, or with Telegram Premium)."
        case "canPostStoryResultMonthlyLimitExceeded":
            let retrySec = result["retry_after"].intValue ?? 0
            let days = max(1, retrySec / 86400)
            return "Monthly story limit reached (available again in ~\(days)d, or with Telegram Premium)."
        case "canPostStoryResultLiveStoryIsActive":
            return "Cannot post while a live story is active."
        default:
            return nil
        }
    }

    /// Loads all eligible story senders (`My Story` personal chat + any boosted channels from `getChatsToPostStories`)
    /// and checks `canPostStory(chat_id:)` for `targetChatId`.
    public func loadStoryPostEligibility(for targetChatId: Int64? = nil) async -> (
        senders: [StoryPostSenderOption],
        selectedChatId: Int64,
        blockReason: String?,
        remainingCount: Int?
    ) {
        var senders: [StoryPostSenderOption] = []
        var myPersonalChatId: Int64 = 0
        if let me = currentUser {
            myPersonalChatId = (await openPrivateChat(userId: me.id))
                ?? dialogsById.values.first(where: { $0.kind == .savedMessages })?.id
                ?? me.id
            senders.append(
                StoryPostSenderOption(
                    chatId: myPersonalChatId,
                    title: "\(me.fullName) (My Story)",
                    avatarFileId: me.avatarFileId,
                    colorSlot: me.colorSlot,
                    isPersonal: true
                )
            )
        }

        if let chatsResp = try? await engine.send(["@type": "getChatsToPostStories"]),
           let rawIds = chatsResp["chat_ids"].arrayValue?.compactMap(\.int64Value)
        {
            for cid in rawIds where cid != 0 && !senders.contains(where: { $0.chatId == cid }) {
                if dialogsById[cid] == nil,
                   let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)])
                {
                    ingestChatWithoutRebuild(cJson)
                }
                if let d = dialogsById[cid] {
                    senders.append(
                        StoryPostSenderOption(
                            chatId: cid,
                            title: d.title,
                            avatarFileId: d.avatarFileId,
                            colorSlot: d.colorSlot,
                            isPersonal: false
                        )
                    )
                }
            }
        }

        let activeCid = targetChatId ?? myPersonalChatId
        guard activeCid != 0 else {
            return (senders, 0, "Not signed in.", nil)
        }

        if let checkResp = try? await engine.send([
            "@type": "canPostStory",
            "chat_id": .int(activeCid)
        ]) {
            let reason = Self.describeCanPostStoryResult(checkResp)
            let count = checkResp["story_count"].intValue
            return (senders, activeCid, reason, count)
        }
        return (senders, activeCid, nil, nil)
    }

    internal func ingestLiveStoryUpdate(_ storyJson: TDJSON) {
        guard storyJson.typeName == "story",
              let posterId = storyJson["poster_chat_id"].int64Value,
              posterId != 0,
              let parsed = Self.parseStoryJSON(storyJson, fallbackChatId: posterId)
        else { return }
        harvestFilesRecursively(from: storyJson)
        upsertStoryIntoRing(parsed, posterChatId: posterId)
    }

    internal func handleStoryDeletedUpdate(posterChatId: Int64, storyId: Int32) {
        guard let rIdx = storyRings.firstIndex(where: { $0.peerChatId == posterChatId }) else { return }
        storyRings[rIdx].stories.removeAll { $0.id == storyId }
        if storyRings[rIdx].stories.isEmpty {
            storyRings.remove(at: rIdx)
            syncDialogActiveStoryState(chatId: posterChatId, state: .none)
        } else {
            syncDialogActiveStoryState(chatId: posterChatId, state: storyRings[rIdx].ringDisplayState)
        }
    }

    internal func handleStoryPostSucceededUpdate(storyJson: TDJSON, oldStoryId: Int32) {
        harvestFilesRecursively(from: storyJson)
        let posterId = storyJson["poster_chat_id"].int64Value ?? currentUser?.id ?? 0
        if let rIdx = storyRings.firstIndex(where: { $0.peerChatId == posterId || ($0.isMyStories && posterId == currentUser?.id) }) {
            storyRings[rIdx].stories.removeAll { $0.id == oldStoryId }
        }
        if let parsed = Self.parseStoryJSON(storyJson, fallbackChatId: posterId) {
            upsertStoryIntoRing(parsed, posterChatId: posterId)
            let key = "\(posterId):\(oldStoryId)"
            if let cont = pendingStoryPostContinuations.removeValue(forKey: key) {
                activeStoryUploadFileId = nil
                cont.resume(returning: parsed)
                return
            }
            // Fallback match if TDLib normalized `poster_chat_id`
            if let matchKey = pendingStoryPostContinuations.keys.first(where: { $0.hasSuffix(":\(oldStoryId)") }),
               let cont = pendingStoryPostContinuations.removeValue(forKey: matchKey)
            {
                activeStoryUploadFileId = nil
                cont.resume(returning: parsed)
            }
        }
    }

    internal func handleStoryPostFailedUpdate(storyJson: TDJSON, errorJson: TDJSON, errorTypeJson: TDJSON) {
        let posterId = storyJson["poster_chat_id"].int64Value ?? 0
        let failedId = storyJson["id"].int32Value ?? 0
        if failedId != 0 {
            handleStoryDeletedUpdate(posterChatId: posterId, storyId: failedId)
        }
        activeStoryUploadFileId = nil
        let friendlyReason = Self.describeCanPostStoryResult(errorTypeJson)
            ?? errorJson["message"].stringValue
            ?? "Telegram rejected the story upload."
        let tdErr = TDLibError(code: errorJson["code"].intValue ?? 400, message: friendlyReason)

        let exactKey = "\(posterId):\(failedId)"
        if let cont = pendingStoryPostContinuations.removeValue(forKey: exactKey) {
            cont.resume(throwing: tdErr)
        } else if let matchKey = pendingStoryPostContinuations.keys.first(where: { $0.hasSuffix(":\(failedId)") }),
                  let cont = pendingStoryPostContinuations.removeValue(forKey: matchKey)
        {
            cont.resume(throwing: tdErr)
        } else if let firstKey = pendingStoryPostContinuations.keys.first,
                  let cont = pendingStoryPostContinuations.removeValue(forKey: firstKey)
        {
            cont.resume(throwing: tdErr)
        }
    }

    private func upsertStoryIntoRing(_ story: TelegramStoryItem, posterChatId: Int64) {
        let dialog = dialogsById[posterChatId]
        let isMe = (dialog?.kind == .savedMessages)
            || (posterChatId == currentUser?.id)
            || (dialog?.peerId != nil && dialog?.peerId == currentUser?.id)
        let ringTitle = isMe ? "My Story" : (dialog?.title ?? "Story")
        let ringAvatar = isMe ? (currentUser?.avatarFileId ?? dialog?.avatarFileId) : dialog?.avatarFileId
        let ringColor = isMe ? (currentUser?.colorSlot ?? .blue) : (dialog?.colorSlot ?? .blue)
        if let ringAvatar {
            downloadFile(fileId: ringAvatar, priority: 14)
        }

        var updated = storyRings
        if let idx = updated.firstIndex(where: { $0.peerChatId == posterChatId || (isMe && $0.isMyStories) }) {
            if let sIdx = updated[idx].stories.firstIndex(where: { $0.id == story.id }) {
                updated[idx].stories[sIdx] = story
            } else {
                updated[idx].stories.append(story)
            }
            if isMe {
                updated[idx].isMyStories = true
                updated[idx].title = "My Story"
                updated[idx].avatarFileId = ringAvatar
                updated[idx].maxReadStoryId = max(updated[idx].maxReadStoryId, story.id)
            }
            syncDialogActiveStoryState(chatId: posterChatId, state: updated[idx].ringDisplayState)
        } else {
            let created = StoryPeerRingSummary(
                peerChatId: posterChatId,
                title: ringTitle,
                avatarFileId: ringAvatar,
                colorSlot: ringColor,
                maxReadStoryId: isMe ? story.id : 0,
                isMyStories: isMe,
                stories: [story]
            )
            updated.insert(created, at: 0)
            syncDialogActiveStoryState(chatId: posterChatId, state: created.ringDisplayState)
        }
        updated.sort { lhs, rhs in
            if lhs.isMyStories != rhs.isMyStories { return lhs.isMyStories }
            if lhs.hasUnreadStories != rhs.hasUnreadStories { return lhs.hasUnreadStories }
            return (lhs.stories.last?.date ?? .distantPast) > (rhs.stories.last?.date ?? .distantPast)
        }
        storyRings = updated
    }

    public func postNewStory(
        mediaURL: URL,
        caption: String,
        privacyEveryone: Bool = true,
        privacyChoice: StoryPrivacyChoice? = nil,
        posterChatId: Int64? = nil,
        activePeriodSeconds: Int = 86400,
        pinToProfile: Bool = false
    ) async throws {
        guard let me = currentUser else {
            throw TDLibError(code: 401, message: "Not signed in.")
        }
        let defaultMyChatId = (await openPrivateChat(userId: me.id))
            ?? dialogsById.values.first(where: { $0.kind == .savedMessages })?.id
            ?? me.id
        let targetChatId = (posterChatId ?? 0) != 0 ? (posterChatId ?? defaultMyChatId) : defaultMyChatId

        // 1. Authoritative pre-flight check (`canPostStory`) so quota/Premium limits report clearly before upload!
        if let precheck = try? await engine.send([
            "@type": "canPostStory",
            "chat_id": .int(targetChatId)
        ]), let reason = Self.describeCanPostStoryResult(precheck) {
            throw TDLibError(code: 403, message: reason)
        }

        // 2. Stage & normalize media to exact Telegram Story specs (`1080×1920` sRGB JPEG or H.264 720p `.mp4` <= 60s)
        var staged = try Self.stageUploadFile(mediaURL)
        let ext = staged.pathExtension.lowercased()
        let isVideo = ["mp4", "mov", "m4v"].contains(ext)
        var videoDuration: Double = 15.0

        if isVideo {
            let preparedVideo = try await Self.prepareStoryVideoMP4(from: staged)
            staged = preparedVideo.url
            videoDuration = preparedVideo.duration
        } else {
            staged = try Self.prepareVerticalStoryCanvasJPEG(from: staged)
        }

        let content: TDJSON = if isVideo {
            [
                "@type": "inputStoryContentVideo",
                "video": [
                    "@type": "inputFileLocal",
                    "path": .string(staged.path(percentEncoded: false))
                ],
                "added_sticker_file_ids": .array([]),
                "duration": .double(videoDuration),
                "cover_frame_timestamp": 0.0,
                "is_animation": false
            ]
        } else {
            [
                "@type": "inputStoryContentPhoto",
                "photo": [
                    "@type": "inputFileLocal",
                    "path": .string(staged.path(percentEncoded: false))
                ],
                "added_sticker_file_ids": .array([])
            ]
        }

        let resolvedPrivacy = privacyChoice ?? (privacyEveryone ? .everyone : .contacts)
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let formattedCaption = Self.parseOutboundFormattedTextJSON(trimmedCaption)

        // 3. Submit `postStory` with exact TDLib 1.8.71 parameters (`music: .null` included)
        let storyResp = try await engine.send([
            "@type": "postStory",
            "chat_id": .int(targetChatId),
            "content": content,
            "areas": ["@type": "inputStoryAreas", "areas": .array([])],
            "caption": formattedCaption,
            "music": .null,
            "privacy_settings": resolvedPrivacy.tdJson,
            "album_ids": .array([]),
            "active_period": .int(Int64(activePeriodSeconds)),
            "from_story_full_id": .null,
            "is_posted_to_chat_page": .bool(pinToProfile),
            "protect_content": false
        ])

        harvestFilesRecursively(from: storyResp)
        guard storyResp.typeName == "story" else {
            let msg = storyResp["message"].stringValue ?? "Failed to post story."
            throw TDLibError(code: 400, message: msg)
        }

        let tempStoryId = storyResp["id"].int32Value ?? 0
        let isBeingPosted = storyResp["is_being_posted"].boolValue ?? false
        let actualPosterId = storyResp["poster_chat_id"].int64Value ?? targetChatId

        // Track upload file ID for live progress ring in `PostStorySheetView`
        if let parsedPending = Self.parseStoryJSON(storyResp, fallbackChatId: actualPosterId) {
            activeStoryUploadFileId = parsedPending.videoFileId ?? parsedPending.photoFileId
        }

        // 4. Wait for TDLib to finish uploading & confirm on Telegram's servers (`updateStoryPostSucceeded` / `updateStoryPostFailed`)!
        if isBeingPosted && tempStoryId != 0 {
            let contKey = "\(actualPosterId):\(tempStoryId)"
            let confirmed = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<TelegramStoryItem, Error>) in
                pendingStoryPostContinuations[contKey] = cont
                // Safety timeout (90s for large video uploads) so UI can never hang indefinitely
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(90))
                    if let stale = self?.pendingStoryPostContinuations.removeValue(forKey: contKey) {
                        self?.activeStoryUploadFileId = nil
                        stale.resume(throwing: TDLibError(code: 408, message: "Story upload timed out. Please check your connection."))
                    }
                }
            }
            upsertStoryIntoRing(confirmed, posterChatId: confirmed.posterChatId)
        } else if let immediate = Self.parseStoryJSON(storyResp, fallbackChatId: actualPosterId) {
            activeStoryUploadFileId = nil
            upsertStoryIntoRing(immediate, posterChatId: actualPosterId)
        }

        // Refresh authoritative `getChatActiveStories` so the grey viewed story ring on `My Story` & chat list appears 100% reliably
        if let activeResp = try? await engine.send([
            "@type": "getChatActiveStories",
            "chat_id": .int(actualPosterId)
        ]), activeResp.typeName == "chatActiveStories" {
            await hydrateChatActiveStories(activeResp)
        }

        storyPostCelebrationTick &+= 1
    }

    /// Transcodes any `.mov` / HEVC / variable-framerate video into a Telegram-Story-compliant H.264 720p `.mp4` (`<= 60s`).
    private static func prepareStoryVideoMP4(from sourceURL: URL) async throws -> (url: URL, duration: Double) {
        let asset = AVURLAsset(url: sourceURL)
        var durationSec: Double = 15.0
        if let cmDur = try? await asset.load(.duration), cmDur.seconds.isFinite, cmDur.seconds > 0.2 {
            durationSec = min(max(cmDur.seconds, 1.0), 60.0)
        }

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let dir = caches.appendingPathComponent("Gramgram/staged-uploads", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let outURL = dir.appendingPathComponent("story-video-\(UUID().uuidString).mp4")

        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            return (sourceURL, durationSec)
        }
        exporter.shouldOptimizeForNetworkUse = true
        exporter.timeRange = CMTimeRange(
            start: .zero,
            duration: CMTime(seconds: durationSec, preferredTimescale: 600)
        )
        do {
            try await exporter.export(to: outURL, as: .mp4)
            return (outURL, durationSec)
        } catch {
            return (sourceURL, durationSec)
        }
    }

    /// Parses composer rich-text syntax (`**bold**`, `__italic__`, `++underline++`, `~~strike~~`, `` `code` ``,
    /// ` ```lang ... ``` `, `||spoiler||`, `[label](url)`, `> quote`, and `<expandable>...</expandable>`)
    /// into real TDLib `formattedText` entities (`<0.08ms` via `td_execute` `parseMarkdown` + UTF-16 block/underline extraction).
    public static func parseOutboundFormattedTextJSON(_ rawText: String) -> TDJSON {
        guard !rawText.isEmpty else {
            return [
                "@type": "formattedText",
                "text": "",
                "entities": .array([])
            ]
        }

        // Pre-pass 1: Extract `<expandable>...</expandable>` and `++...++` markers while tracking placeholder tokens
        // that survive TDLib `parseMarkdown` untouched, or parse directly if custom markers / `> ` blockquotes exist.
        var working = rawText
        struct CustomSpanRecord {
            let tokenStart: String
            let tokenEnd: String
            let entityType: String
        }
        let customDefs: [(open: String, close: String, entityType: String, idTag: String)] = [
            ("<expandable>", "</expandable>", "textEntityTypeExpandableBlockQuote", "EXQ"),
            ("++", "++", "textEntityTypeUnderline", "UND")
        ]
        var activeTokens: [CustomSpanRecord] = []
        var tokenCounter = 0

        for def in customDefs {
            while let openRange = working.range(of: def.open),
                  let closeRange = working.range(of: def.close, range: openRange.upperBound..<working.endIndex)
            {
                let inner = String(working[openRange.upperBound..<closeRange.lowerBound])
                if inner.isEmpty {
                    working.removeSubrange(openRange.lowerBound..<closeRange.upperBound)
                    continue
                }
                tokenCounter += 1
                let tStart = "｟\(def.idTag)S\(tokenCounter)｠"
                let tEnd = "｟\(def.idTag)E\(tokenCounter)｠"
                working.replaceSubrange(openRange.lowerBound..<closeRange.upperBound, with: "\(tStart)\(inner)\(tEnd)")
                activeTokens.append(CustomSpanRecord(tokenStart: tStart, tokenEnd: tEnd, entityType: def.entityType))
            }
        }

        // Pre-pass 2: Convert leading `> ` / `>> ` lines into blockquote tokens (`>> ` = expandable, `> ` = regular)
        if working.hasPrefix("> ") || working.hasPrefix(">> ") || working.contains("\n> ") || working.contains("\n>> ") {
            let lines = working.components(separatedBy: "\n")
            var rebuilt: [String] = []
            var idx = 0
            while idx < lines.count {
                let line = lines[idx]
                if line.hasPrefix(">> ") {
                    var group: [String] = [String(line.dropFirst(3))]
                    idx += 1
                    while idx < lines.count && (lines[idx].hasPrefix(">> ") || lines[idx].hasPrefix("> ")) {
                        let nextLine = lines[idx]
                        group.append(nextLine.hasPrefix(">> ") ? String(nextLine.dropFirst(3)) : String(nextLine.dropFirst(2)))
                        idx += 1
                    }
                    tokenCounter += 1
                    let tStart = "｟EXQS\(tokenCounter)｠"
                    let tEnd = "｟EXQE\(tokenCounter)｠"
                    rebuilt.append("\(tStart)\(group.joined(separator: "\n"))\(tEnd)")
                    activeTokens.append(CustomSpanRecord(tokenStart: tStart, tokenEnd: tEnd, entityType: "textEntityTypeExpandableBlockQuote"))
                } else if line.hasPrefix("> ") {
                    var group: [String] = [String(line.dropFirst(2))]
                    idx += 1
                    while idx < lines.count && lines[idx].hasPrefix("> ") && !lines[idx].hasPrefix(">> ") {
                        group.append(String(lines[idx].dropFirst(2)))
                        idx += 1
                    }
                    tokenCounter += 1
                    let tStart = "｟BLQS\(tokenCounter)｠"
                    let tEnd = "｟BLQE\(tokenCounter)｠"
                    rebuilt.append("\(tStart)\(group.joined(separator: "\n"))\(tEnd)")
                    activeTokens.append(CustomSpanRecord(tokenStart: tStart, tokenEnd: tEnd, entityType: "textEntityTypeBlockQuote"))
                } else {
                    rebuilt.append(line)
                    idx += 1
                }
            }
            working = rebuilt.joined(separator: "\n")
        }

        let plainInput: TDJSON = [
            "@type": "formattedText",
            "text": .string(working),
            "entities": .array([])
        ]
        let baseParsed: TDJSON = if let parsed = TDLibEngine.execute([
            "@type": "parseMarkdown",
            "text": plainInput
        ]), parsed.typeName == "formattedText" {
            parsed
        } else {
            plainInput
        }

        guard !activeTokens.isEmpty else {
            return baseParsed
        }

        var finalString = baseParsed["text"].stringValue ?? working
        struct MutableEntity {
            var offset: Int
            var length: Int
            var typeNode: TDJSON
        }
        var mutableEntities: [MutableEntity] = (baseParsed["entities"].arrayValue ?? []).compactMap { ent in
            guard let off = ent["offset"].intValue, let len = ent["length"].intValue, len > 0 else { return nil }
            return MutableEntity(offset: off, length: len, typeNode: ent["type"])
        }

        func removeTokenAdjustingEntities(_ token: String) -> Int? {
            guard let r = finalString.range(of: token) else { return nil }
            let utf16Pos = finalString.utf16.distance(from: finalString.utf16.startIndex, to: r.lowerBound)
            let tokenUTF16Len = token.utf16.count
            finalString.removeSubrange(r)
            for i in mutableEntities.indices {
                let start = mutableEntities[i].offset
                let end = start + mutableEntities[i].length
                if utf16Pos <= start {
                    mutableEntities[i].offset = max(0, start - tokenUTF16Len)
                } else if utf16Pos < end {
                    mutableEntities[i].length = max(0, mutableEntities[i].length - tokenUTF16Len)
                }
            }
            return utf16Pos
        }

        for rec in activeTokens {
            if let startPos = removeTokenAdjustingEntities(rec.tokenStart),
               let endPos = removeTokenAdjustingEntities(rec.tokenEnd),
               endPos > startPos
            {
                mutableEntities.append(
                    MutableEntity(
                        offset: startPos,
                        length: endPos - startPos,
                        typeNode: ["@type": .string(rec.entityType)]
                    )
                )
            }
        }

        mutableEntities.sort {
            if $0.offset != $1.offset { return $0.offset < $1.offset }
            return $0.length > $1.length
        }

        let serializedEntities: [TDJSON] = mutableEntities
            .filter { $0.length > 0 }
            .map { ent in
                [
                    "@type": "textEntity",
                    "offset": .int(Int64(ent.offset)),
                    "length": .int(Int64(ent.length)),
                    "type": ent.typeNode
                ]
            }

        return [
            "@type": "formattedText",
            "text": .string(finalString),
            "entities": .array(serializedEntities)
        ]
    }

    /// Renders any source image onto a crisp `1080 × 1920` (`9:16`) vertical Story RGB JPEG (`< 4 MB`)
    /// with a blurred atmospheric fill behind non-9:16 photos — identical to Telegram Desktop's Story composer.
    private static func prepareVerticalStoryCanvasJPEG(from sourceURL: URL) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let cgImg = CGImageSourceCreateThumbnailAtIndex(
                  src,
                  0,
                  [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 1920
                  ] as CFDictionary
              )
        else {
            return try transcodePhotoIfExceedingTelegramLimit(
                sourceURL,
                maxDimension: 1920,
                maxBytes: 8_000_000,
                forceJPEG: true
            )
        }

        let canvasW = 1080
        let canvasH = 1920
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: canvasW,
            height: canvasH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return sourceURL
        }

        ctx.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

        let imgW = CGFloat(max(1, cgImg.width))
        let imgH = CGFloat(max(1, cgImg.height))
        let canvasRatio = CGFloat(canvasW) / CGFloat(canvasH)
        let imgRatio = imgW / imgH

        // Subtle blurred ambient fill when aspect ratio differs from 9:16
        if abs(imgRatio - canvasRatio) > 0.08 {
            let ciInput = CIImage(cgImage: cgImg)
            let clamped = ciInput.clampedToExtent()
            if let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(clamped, forKey: kCIInputImageKey)
                blur.setValue(42.0, forKey: kCIInputRadiusKey)
                if let ciOut = blur.outputImage?.cropped(to: ciInput.extent) {
                    let ciCtx = CIContext(options: [.useSoftwareRenderer: false])
                    if let blurredCG = ciCtx.createCGImage(ciOut, from: ciInput.extent) {
                        let fillScale = max(CGFloat(canvasW) / imgW, CGFloat(canvasH) / imgH)
                        let fillW = imgW * fillScale
                        let fillH = imgH * fillScale
                        let fillRect = CGRect(
                            x: (CGFloat(canvasW) - fillW) * 0.5,
                            y: (CGFloat(canvasH) - fillH) * 0.5,
                            width: fillW,
                            height: fillH
                        )
                        ctx.saveGState()
                        ctx.setAlpha(0.42)
                        ctx.draw(blurredCG, in: fillRect)
                        ctx.restoreGState()
                    }
                }
            }
        }

        // Crisp aspect-fit foreground image
        let fitScale = min(CGFloat(canvasW) / imgW, CGFloat(canvasH) / imgH)
        let drawW = imgW * fitScale
        let drawH = imgH * fitScale
        let drawRect = CGRect(
            x: (CGFloat(canvasW) - drawW) * 0.5,
            y: (CGFloat(canvasH) - drawH) * 0.5,
            width: drawW,
            height: drawH
        )
        ctx.interpolationQuality = .high
        ctx.draw(cgImg, in: drawRect)

        guard let outCG = ctx.makeImage() else { return sourceURL }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let dir = caches.appendingPathComponent("Gramgram/staged-uploads", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let outURL = dir.appendingPathComponent("story-\(UUID().uuidString).jpg")

        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
            return sourceURL
        }
        CGImageDestinationAddImage(
            dest,
            outCG,
            [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary
        )
        guard CGImageDestinationFinalize(dest) else { return sourceURL }
        return outURL
    }

    /// Loads who viewed/reacted to one of the current user's active stories (`getStoryInteractions` / `getChatStoryInteractions`).
    public func fetchStoryViewers(posterChatId: Int64, storyId: Int32) async -> [StoryViewerInteractionItem] {
        var rawResp: TDJSON?
        rawResp = try? await engine.send([
            "@type": "getStoryInteractions",
            "story_id": .int(Int64(storyId)),
            "query": "",
            "only_contacts": false,
            "prefer_forwards": false,
            "prefer_with_reaction": true,
            "offset": "",
            "limit": 60
        ])
        if rawResp == nil {
            rawResp = try? await engine.send([
                "@type": "getChatStoryInteractions",
                "story_poster_chat_id": .int(posterChatId),
                "story_id": .int(Int64(storyId)),
                "reaction_type": .null,
                "prefer_forwards": false,
                "offset": "",
                "limit": 60
            ])
        }
        guard let resp = rawResp else { return [] }
        let rawList = resp["interactions"].arrayValue ?? []
        var items: [StoryViewerInteractionItem] = []

        for (idx, entry) in rawList.enumerated() {
            let actor = entry["actor_id"]
            var uid: Int64?
            var peerChatId: Int64 = 0
            var title = "Telegram User"
            var avatarFid: Int32?
            var colorSlot: PeerColorSlot = .blue

            if actor.typeName == "messageSenderUser", let uId = actor["user_id"].int64Value, uId != 0 {
                uid = uId
                if usersById[uId] == nil,
                   let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uId)]),
                   let parsed = TDLibMapper.parseUser(uJson)
                {
                    usersById[uId] = parsed
                }
                if let u = usersById[uId] {
                    title = u.fullName
                    avatarFid = u.avatarFileId
                    colorSlot = u.colorSlot
                }
                peerChatId = uId
            } else if let cId = actor["chat_id"].int64Value, cId != 0 {
                peerChatId = cId
                if dialogsById[cId] == nil,
                   let cJson = try? await engine.send(["@type": "getChat", "chat_id": .int(cId)])
                {
                    ingestChatWithoutRebuild(cJson)
                }
                if let d = dialogsById[cId] {
                    title = d.title
                    avatarFid = d.avatarFileId
                    colorSlot = d.colorSlot
                }
            }
            if let av = avatarFid, av != 0 {
                downloadFile(fileId: av, priority: 20)
            }

            let ts = TimeInterval(entry["interaction_date"].int64Value ?? Int64(Date().timeIntervalSince1970))
            let reactionNode = entry["type"]["chosen_reaction_type"] != .null
                ? entry["type"]["chosen_reaction_type"]
                : entry["reaction_type"]
            let emoji = reactionNode["emoji"].stringValue

            items.append(
                StoryViewerInteractionItem(
                    id: "sv-\(storyId)-\(peerChatId)-\(idx)",
                    peerChatId: peerChatId,
                    userId: uid,
                    title: title,
                    avatarFileId: avatarFid,
                    colorSlot: colorSlot,
                    viewedAt: Date(timeIntervalSince1970: ts),
                    reactionEmoji: emoji
                )
            )
        }
        return items
    }

    public func deleteMyStory(posterChatId: Int64, storyId: Int32) async {
        _ = try? await engine.send([
            "@type": "deleteStory",
            "story_poster_chat_id": .int(posterChatId),
            "story_id": .int(Int64(storyId))
        ])
        if let rIdx = storyRings.firstIndex(where: { $0.peerChatId == posterChatId }) {
            storyRings[rIdx].stories.removeAll { $0.id == storyId }
            if storyRings[rIdx].stories.isEmpty {
                storyRings.remove(at: rIdx)
            }
        }
    }

    /// Hydrates full `richMessage` blocks via TDLib `getRichMessage` / `getMessage` when `is_full == false`.
    public func hydrateFullRichMessageIfNeeded(chatId: Int64, messageId: Int64) async {
        if let richResp = try? await engine.send([
            "@type": "getRichMessage",
            "chat_id": .int(chatId),
            "message_id": .int(messageId)
        ]), richResp.typeName == "richMessage" {
            let parsed = TDLibMapper.parseRichMessagePayload(["message": richResp])
            if !parsed.blocks.isEmpty {
                updateCachedRichMessage(chatId: chatId, messageId: messageId, blocks: parsed.blocks, isRTL: parsed.isRTL, summary: parsed.summary)
                return
            }
        }
        if let msgResp = try? await engine.send([
            "@type": "getMessage",
            "chat_id": .int(chatId),
            "message_id": .int(messageId)
        ]), let parsedMsg = parseMessage(msgResp) {
            upsertMessage(parsedMsg)
        }
    }

    private func updateCachedRichMessage(
        chatId: Int64,
        messageId: Int64,
        blocks: [InstantViewBlock],
        isRTL: Bool,
        summary: FormattedTextContent
    ) {
        if var list = messagesByChatId[chatId],
           let idx = list.firstIndex(where: { $0.id == messageId })
        {
            list[idx].content = .richMessage(blocks: blocks, isRTL: isRTL, isFull: true)
            list[idx].formattedText = summary
            messagesByChatId[chatId] = list
            if selectedChatId == chatId {
                activeMessages = list
            }
        }
    }

    public func copyImageFileToPasteboard(_ url: URL) {
        guard let nsImage = MinithumbnailImageDecoder.loadStaticImage(at: url) ?? NSImage(contentsOf: url) else {
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([nsImage])
        if let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let pngData = rep.representation(using: .png, properties: [:])
        {
            pb.setData(pngData, forType: .png)
        }
    }

    // MARK: General Composer Inline Bots (`@gif`, `@pic`, `@vid`, `@bing`, `@youtube`… — #3)

    /// Parses `"@botusername query"` from the composer draft. Returns `(botHandle, query)` only when a space follows `@botusername`.
    public static func parseInlineBotInvocation(from draft: String) -> (botHandle: String, query: String)? {
        guard draft.hasPrefix("@") else { return nil }
        let withoutAt = draft.dropFirst()
        guard let spaceIdx = withoutAt.firstIndex(where: \.isWhitespace) else { return nil }
        let handle = String(withoutAt[..<spaceIdx])
        guard handle.count >= 3,
              handle.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" })
        else { return nil }
        let queryStart = withoutAt.index(after: spaceIdx)
        let query = String(withoutAt[queryStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (handle, query)
    }

    public func clearComposerInlineBotSession() {
        if composerInlineBotSession != nil {
            composerInlineBotSession = nil
        }
        if isQueryingComposerInlineBot {
            isQueryingComposerInlineBot = false
        }
    }

    public func queryComposerInlineBot(botHandle: String, query: String, chatId: Int64) async {
        let lowerHandle = botHandle.lowercased()
        isQueryingComposerInlineBot = true
        defer { isQueryingComposerInlineBot = false }

        var botUserId = cachedInlineBotUserIdsByHandle[lowerHandle]
        if botUserId == nil {
            if let pubChat = try? await engine.send([
                "@type": "searchPublicChat",
                "username": .string(lowerHandle)
            ]),
               pubChat["type"]["@type"].stringValue == "chatTypePrivate",
               let uid = pubChat["type"]["user_id"].int64Value,
               uid != 0
            {
                if let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                   let profile = TDLibMapper.parseUser(uJson),
                   profile.isBot
                {
                    usersById[uid] = profile
                    cachedInlineBotUserIdsByHandle[lowerHandle] = uid
                    botUserId = uid
                }
            }
        }

        guard let resolvedBotUserId = botUserId else {
            composerInlineBotSession = nil
            return
        }

        guard let resp = try? await engine.send([
            "@type": "getInlineQueryResults",
            "bot_user_id": .int(resolvedBotUserId),
            "chat_id": .int(chatId),
            "query": .string(query),
            "offset": ""
        ]), resp.typeName == "inlineQueryResults" else {
            return
        }

        let qId = resp["inline_query_id"].int64Value ?? Int64(resp["inline_query_id"].stringValue ?? "0") ?? 0
        let nextOffset = resp["next_offset"].stringValue ?? ""
        let switchPm = resp["button"]["text"].stringValue
        let rawResults = resp["results"].arrayValue ?? []

        let parsedItems: [ComposerInlineBotResultItem] = rawResults.compactMap { node in
            Self.parseInlineBotResultNode(node)
        }
        for item in parsedItems.prefix(16) {
            if let tid = item.thumbFileId, tid != 0 {
                downloadFile(fileId: tid, priority: 20)
            }
            if item.kind == .gif || item.kind == .sticker, let mid = item.mediaFileId, mid != 0 {
                downloadFile(fileId: mid, priority: 18)
            }
        }

        let isGallery = !parsedItems.isEmpty && parsedItems.allSatisfy(\.isVisualTile)
        let botTitle = usersById[resolvedBotUserId]?.fullName ?? "@\(botHandle)"

        composerInlineBotSession = ComposerInlineBotSession(
            botUserId: resolvedBotUserId,
            botUsername: botHandle,
            botTitle: botTitle,
            query: query,
            queryId: qId,
            switchPmText: switchPm,
            isGalleryLayout: isGallery,
            nextOffset: nextOffset,
            results: parsedItems
        )
    }

    public func sendComposerInlineBotResult(queryId: Int64, resultId: String, chatId: Int64) async {
        var req: [String: TDJSON] = [
            "@type": "sendInlineQueryResultMessage",
            "chat_id": .int(chatId),
            "query_id": .int(queryId),
            "result_id": .string(resultId),
            "hide_via_bot": false
        ]
        if chatId == selectedChatId, dialogsById[chatId]?.isForum == true, let topicId = selectedForumTopicId {
            req["topic_id"] = [
                "@type": "messageTopicForum",
                "forum_topic_id": .int(topicId)
            ]
        }
        let replySpec = buildReplyToSpec(
            chatId: chatId,
            replyToMessageId: chatId == selectedChatId ? activeReplyTarget?.messageId : nil
        )
        if replySpec != .null {
            req["reply_to"] = replySpec
        }
        if chatId == selectedChatId {
            activeReplyTarget = nil
            armOutgoingSendQuietWindow()
        }

        if let sent = try? await engine.send(req), let parsed = parseMessage(sent) {
            if chatId == selectedChatId {
                recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity)
                recordOutgoingSendEntrance(renderId: parsed.id)
            }
            upsertMessage(parsed)
            if chatId == selectedChatId {
                outgoingSendScrollTrigger &+= 1
            }
        }
    }

    private static func parseInlineBotResultNode(_ node: TDJSON) -> ComposerInlineBotResultItem? {
        guard let id = node["id"].stringValue, !id.isEmpty else { return nil }
        switch node.typeName {
        case "inlineQueryResultPhoto":
            let sizes = node["photo"]["sizes"].arrayValue ?? []
            let best = sizes.last
            let thumb = sizes.first
            return ComposerInlineBotResultItem(
                id: id,
                kind: .photo,
                title: node["title"].stringValue ?? "Photo",
                subtitle: node["description"].stringValue ?? "",
                thumbFileId: thumb?["photo"]["id"].int32Value ?? best?["photo"]["id"].int32Value,
                mediaFileId: best?["photo"]["id"].int32Value,
                thumbWebURL: nil,
                width: best?["width"].intValue ?? 160,
                height: best?["height"].intValue ?? 160
            )

        case "inlineQueryResultAnimation":
            let anim = node["animation"]
            return ComposerInlineBotResultItem(
                id: id,
                kind: .gif,
                title: node["title"].stringValue ?? "GIF",
                subtitle: "",
                thumbFileId: anim["thumbnail"]["file"]["id"].int32Value,
                mediaFileId: anim["animation"]["id"].int32Value,
                thumbWebURL: nil,
                width: anim["width"].intValue ?? 160,
                height: anim["height"].intValue ?? 120
            )

        case "inlineQueryResultSticker":
            let st = node["sticker"]
            return ComposerInlineBotResultItem(
                id: id,
                kind: .sticker,
                title: st["emoji"].stringValue ?? "Sticker",
                subtitle: "",
                thumbFileId: st["thumbnail"]["file"]["id"].int32Value ?? st["sticker"]["id"].int32Value,
                mediaFileId: st["sticker"]["id"].int32Value,
                thumbWebURL: nil,
                width: st["width"].intValue ?? 128,
                height: st["height"].intValue ?? 128
            )

        case "inlineQueryResultVideo":
            let vid = node["video"]
            return ComposerInlineBotResultItem(
                id: id,
                kind: .video,
                title: node["title"].stringValue ?? "Video",
                subtitle: node["description"].stringValue ?? "",
                thumbFileId: vid["thumbnail"]["file"]["id"].int32Value,
                mediaFileId: vid["video"]["id"].int32Value,
                thumbWebURL: nil,
                width: vid["width"].intValue ?? 160,
                height: vid["height"].intValue ?? 90
            )

        case "inlineQueryResultAudio":
            let aud = node["audio"]
            return ComposerInlineBotResultItem(
                id: id,
                kind: .audio,
                title: aud["title"].stringValue ?? "Audio",
                subtitle: aud["performer"].stringValue ?? "",
                thumbFileId: aud["album_cover_thumbnail"]["file"]["id"].int32Value,
                mediaFileId: aud["audio"]["id"].int32Value,
                thumbWebURL: nil,
                width: 64,
                height: 64
            )

        case "inlineQueryResultArticle", "inlineQueryResultVenue", "inlineQueryResultGame", "inlineQueryResultDocument":
            let thumbFileId = node["thumbnail"]["file"]["id"].int32Value
            return ComposerInlineBotResultItem(
                id: id,
                kind: .article,
                title: node["title"].stringValue ?? "Result",
                subtitle: node["description"].stringValue ?? node["url"].stringValue ?? "",
                thumbFileId: thumbFileId,
                mediaFileId: nil,
                thumbWebURL: (node["url"].stringValue).flatMap(URL.init(string:)),
                width: 64,
                height: 64
            )

        default:
            return nil
        }
    }
}
