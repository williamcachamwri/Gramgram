import SwiftUI

// MARK: - Model

/// One post in the News feed (a channel post).
struct NewsArticle: Identifiable, Hashable, Sendable {
    let chatId: Int64
    let messageId: Int64
    let channelTitle: String
    let channelAvatarFileId: Int32?
    let text: String
    let imageFileId: Int32?
    let date: Date
    let views: Int?
    /// Post from a channel the user has not added (For You suggestion).
    let isSuggested: Bool

    var id: String { "\(chatId)-\(messageId)" }
}

// MARK: - Loading

extension GramgramStore {
    /// Channels the user has added (joined).
    var newsChannels: [DialogSummary] {
        dialogs.filter { $0.kind == .channel }
    }

    /// Chronological posts of the added channels.
    func loadAddedNews(postsPerChannel: Int = 6, channelLimit: Int = 40) async -> [NewsArticle] {
        let channels = Array(newsChannels.prefix(channelLimit))
        var articles: [NewsArticle] = []
        await withTaskGroup(of: [NewsArticle].self) { group in
            for channel in channels {
                group.addTask { [self] in
                    let batch = await fetchHistoryBatch(chatId: channel.id, fromMessageId: 0, offset: 0, limit: postsPerChannel)
                    return batch.compactMap {
                        Self.makeArticle(from: $0, channelTitle: channel.title, avatarFileId: channel.avatarFileId, isSuggested: false)
                    }
                }
            }
            for await part in group { articles.append(contentsOf: part) }
        }
        return articles.sorted { $0.date > $1.date }
    }

    /// Posts from channels Telegram recommends (`getRecommendedChats`) that the user has not added.
    func loadSuggestedNews(channelLimit: Int = 12, postsPerChannel: Int = 3) async -> [NewsArticle] {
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
                    return batch.compactMap {
                        Self.makeArticle(from: $0, channelTitle: title, avatarFileId: avatar, isSuggested: true)
                    }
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

    nonisolated static func makeArticle(
        from message: ChatMessage, channelTitle: String, avatarFileId: Int32?, isSuggested: Bool
    ) -> NewsArticle? {
        var text = ""
        var imageId: Int32?
        switch message.content {
        case .text(let formatted, let page):
            text = formatted.text
            if let page {
                imageId = page.photo?.bubbleDisplayVariant?.fileId
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = page.title }
            }
        case .photo(let photo, let caption):
            text = caption.text
            imageId = photo.bubbleDisplayVariant?.fileId
        default:
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || imageId != nil else { return nil }
        return NewsArticle(
            chatId: message.chatId,
            messageId: message.id,
            channelTitle: channelTitle,
            channelAvatarFileId: avatarFileId,
            text: String(trimmed.prefix(1500)),
            imageFileId: imageId,
            date: message.timestamp,
            views: message.viewsCount,
            isSuggested: isSuggested
        )
    }
}
