import SwiftUI

// MARK: - Model

/// Media attached to a news post.
enum NewsMedia: Hashable, Sendable {
    case photo(fileId: Int32, width: Int, height: Int)
    case video(VideoAttachment)
    case animation(AnimationAttachment)
}

/// One post in the News feed (a channel post, or an album of posts merged into one).
struct NewsArticle: Identifiable, Hashable, Sendable {
    let chatId: Int64
    let messageId: Int64
    let channelTitle: String
    let channelAvatarFileId: Int32?
    var text: String
    var formatted: FormattedTextContent
    /// Card thumbnail: first photo, or a video / animation thumbnail.
    var imageFileId: Int32?
    var media: [NewsMedia]
    var webPage: WebPagePreview?
    let date: Date
    let views: Int?
    /// Post from a channel the user has not added (For You suggestion).
    let isSuggested: Bool

    var id: String { "\(chatId)-\(messageId)" }

    var hasVideo: Bool {
        media.contains { if case .video = $0 { true } else { false } }
    }
}

// MARK: - Loading

extension GramgramStore {
    /// Channels the user has added (joined).
    var newsChannels: [DialogSummary] {
        dialogs.filter { $0.kind == .channel }
    }

    /// Chronological posts of the added channels.
    func loadAddedNews(postsPerChannel: Int = 8, channelLimit: Int = 40) async -> [NewsArticle] {
        let channels = Array(newsChannels.prefix(channelLimit))
        var articles: [NewsArticle] = []
        await withTaskGroup(of: [NewsArticle].self) { group in
            for channel in channels {
                group.addTask { [self] in
                    let batch = await fetchHistoryBatch(chatId: channel.id, fromMessageId: 0, offset: 0, limit: postsPerChannel)
                    return Self.articles(from: batch, channelTitle: channel.title, avatarFileId: channel.avatarFileId, isSuggested: false)
                }
            }
            for await part in group { articles.append(contentsOf: part) }
        }
        return articles.sorted { $0.date > $1.date }
    }

    /// Posts from channels Telegram recommends (`getRecommendedChats`) that the user has not added.
    func loadSuggestedNews(channelLimit: Int = 12, postsPerChannel: Int = 4) async -> [NewsArticle] {
        guard let resp = try? await engine.send(["@type": "getRecommendedChats"]) else { return [] }
        let ids = (resp["chat_ids"].arrayValue ?? []).compactMap(\.int64Value)
            .filter { dialogsById[$0] == nil }
            .prefix(channelLimit)
        var articles: [NewsArticle] = []
        await withTaskGroup(of: [NewsArticle].self) { group in
            for chatId in ids {
                group.addTask { [self] in
                    guard let chat = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) else { return [] }
                    let title = chat["title"].stringValue ?? "Channel"
                    let avatar = chat["photo"]["small"]["id"].int32Value
                    let batch = await fetchHistoryBatch(chatId: chatId, fromMessageId: 0, offset: 0, limit: postsPerChannel)
                    return Self.articles(from: batch, channelTitle: title, avatarFileId: avatar, isSuggested: true)
                }
            }
            for await part in group { articles.append(contentsOf: part) }
        }
        return articles
    }

    /// Opens (and if needed registers) the channel of a news post, then jumps to the post.
    func openNewsArticle(_ article: NewsArticle) async {
        if dialogsById[article.chatId] == nil,
           let chat = try? await engine.send(["@type": "getChat", "chat_id": .int(article.chatId)]) {
            ingestChat(chat)
        }
        selectedChatId = article.chatId
        await jumpToMessage(article.messageId, in: article.chatId)
    }

    /// Turns a history batch into articles, merging album members into one.
    nonisolated static func articles(
        from batch: [ChatMessage], channelTitle: String, avatarFileId: Int32?, isSuggested: Bool
    ) -> [NewsArticle] {
        var result: [NewsArticle] = []
        var albumIndex: [Int64: Int] = [:]
        for message in batch {
            guard let article = makeArticle(from: message, channelTitle: channelTitle, avatarFileId: avatarFileId, isSuggested: isSuggested) else { continue }
            if message.mediaAlbumId != 0, let idx = albumIndex[message.mediaAlbumId] {
                var merged = result[idx]
                merged.media.append(contentsOf: article.media)
                if merged.text.isEmpty {
                    merged.text = article.text
                    merged.formatted = article.formatted
                }
                if merged.imageFileId == nil { merged.imageFileId = article.imageFileId }
                result[idx] = merged
            } else {
                if message.mediaAlbumId != 0 { albumIndex[message.mediaAlbumId] = result.count }
                result.append(article)
            }
        }
        return result
    }

    nonisolated static func makeArticle(
        from message: ChatMessage, channelTitle: String, avatarFileId: Int32?, isSuggested: Bool
    ) -> NewsArticle? {
        var formatted = FormattedTextContent.empty
        var thumb: Int32?
        var media: [NewsMedia] = []
        var page: WebPagePreview?

        switch message.content {
        case .text(let f, let webPage):
            formatted = f
            page = webPage
            if let photo = webPage?.photo?.bubbleDisplayVariant {
                thumb = photo.fileId
            }
        case .photo(let photo, let caption):
            formatted = caption
            if let v = photo.bestDisplayVariant {
                media.append(.photo(fileId: v.fileId, width: v.width, height: v.height))
                thumb = photo.bubbleDisplayVariant?.fileId ?? v.fileId
            }
        case .video(let video, let caption):
            formatted = caption
            media.append(.video(video))
            thumb = video.thumbnailFileId
        case .animation(let animation, let caption):
            formatted = caption
            media.append(.animation(animation))
            thumb = animation.thumbnailFileId
        default:
            return nil
        }

        let trimmed = formatted.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !media.isEmpty || page != nil else { return nil }
        return NewsArticle(
            chatId: message.chatId,
            messageId: message.id,
            channelTitle: channelTitle,
            channelAvatarFileId: avatarFileId,
            text: String(trimmed.prefix(1500)),
            formatted: formatted,
            imageFileId: thumb,
            media: media,
            webPage: page,
            date: message.timestamp,
            views: message.viewsCount,
            isSuggested: isSuggested
        )
    }
}
