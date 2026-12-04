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

// MARK: - Sheet

/// News tab modeled on Telegram iOS: a header with For You / Added, and a feed of channel posts
/// that can be shown Compact (channel line, three lines, thumbnail) or Expanded (full post).
public struct NewsHubSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case forYou = "For You"
        case added = "Added"
        var id: String { rawValue }
    }

    @Bindable public var store: GramgramStore
    @Environment(\.dismiss) private var dismiss

    @State private var tab: Tab = .forYou
    @State private var added: [NewsArticle] = []
    @State private var suggested: [NewsArticle] = []
    @State private var isLoading = true
    @State private var expandedPosts: Set<String> = []
    @AppStorage("news.displayMode.expanded") private var isExpandedMode = false

    public init(store: GramgramStore) {
        self.store = store
    }

    private static let accent = Color(red: 0.039, green: 0.518, blue: 1.0)

    /// For You: the user's channels plus suggestions, newest first, suggestions interleaved every third post.
    private var forYou: [NewsArticle] {
        var result: [NewsArticle] = []
        var s = suggested.sorted { $0.date > $1.date }[...]
        for (i, a) in added.enumerated() {
            result.append(a)
            if i % 3 == 2, let next = s.popFirst() { result.append(next) }
        }
        result.append(contentsOf: s)
        return result
    }

    private var current: [NewsArticle] { tab == .forYou ? forYou : added }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if tab == .added && !store.newsChannels.isEmpty { channelStrip }
                    if current.isEmpty {
                        emptyState
                    } else {
                        ForEach(current) { article in
                            row(article)
                            Divider().padding(.leading, isExpandedMode ? 66 : 16).opacity(0.5)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 560, idealWidth: 620, minHeight: 640, idealHeight: 760)
        .task {
            async let a = store.loadAddedNews()
            async let s = store.loadSuggestedNews()
            added = await a
            isLoading = false
            suggested = await s
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Text("News")
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.4)
                if isLoading { ProgressView().controlSize(.small) }
                Spacer()
                Button {
                    withAnimation(.snappy(duration: 0.3)) { isExpandedMode.toggle() }
                } label: {
                    Image(systemName: isExpandedMode
                          ? "arrow.down.right.and.arrow.up.left"
                          : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .help(isExpandedMode ? "Collapse Posts" : "Expand Posts")

                Button {
                    Task {
                        isLoading = true
                        async let a = store.loadAddedNews()
                        async let s = store.loadSuggestedNews()
                        added = await a
                        suggested = await s
                        isLoading = false
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .help("Reload Feed")

                Button("Done") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(Self.accent)
                    .keyboardShortcut(.cancelAction)
            }

            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Added tab: the channels in the feed, in one scrolling strip.
    private var channelStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(store.newsChannels) { channel in
                    Button {
                        store.selectedChatId = channel.id
                        dismiss()
                    } label: {
                        VStack(spacing: 5) {
                            PeerAvatarView(dialog: channel, avatarURL: store.fileURL(for: channel.avatarFileId), size: 46)
                                .overlay(alignment: .topTrailing) {
                                    if channel.unreadCount > 0 {
                                        Circle().fill(Self.accent).frame(width: 11, height: 11)
                                            .overlay(Circle().stroke(.background, lineWidth: 2))
                                    }
                                }
                            Text(channel.title)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .frame(width: 62)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: Rows

    private func open(_ article: NewsArticle) {
        dismiss()
        Task { await store.openNewsArticle(article) }
    }

    @ViewBuilder
    private func row(_ article: NewsArticle) -> some View {
        if isExpandedMode { expandedRow(article) } else { compactRow(article) }
    }

    private func channelLine(_ article: NewsArticle) -> some View {
        HStack(spacing: 6) {
            Text(article.channelTitle)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
            if article.isSuggested {
                Text("Suggested")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Self.accent)
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background(Self.accent.opacity(0.14), in: Capsule())
            }
            Spacer(minLength: 4)
            Text(article.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private func compactRow(_ article: NewsArticle) -> some View {
        Button { open(article) } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        NewsAvatar(store: store, fileId: article.channelAvatarFileId, title: article.channelTitle, size: 20)
                        channelLine(article)
                    }
                    if !article.text.isEmpty {
                        Text(article.text)
                            .font(.system(size: 14))
                            .foregroundStyle(.primary.opacity(0.88))
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                    }
                }
                if article.imageFileId != nil {
                    NewsImage(store: store, fileId: article.imageFileId)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(NewsPressStyle())
    }

    private func expandedRow(_ article: NewsArticle) -> some View {
        let isOpen = expandedPosts.contains(article.id)
        let isLong = article.text.split(separator: "\n", omittingEmptySubsequences: false).count > 10 || article.text.count > 600
        return HStack(alignment: .top, spacing: 10) {
            NewsAvatar(store: store, fileId: article.channelAvatarFileId, title: article.channelTitle, size: 40)
            VStack(alignment: .leading, spacing: 6) {
                channelLine(article)
                if !article.text.isEmpty {
                    Text(article.text)
                        .font(.system(size: 14.5))
                        .multilineTextAlignment(.leading)
                        .lineLimit(isOpen ? nil : 10)
                    if isLong && !isOpen {
                        Button("Show more") {
                            withAnimation(.snappy(duration: 0.3)) { _ = expandedPosts.insert(article.id) }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Self.accent)
                    }
                }
                if article.imageFileId != nil {
                    NewsImage(store: store, fileId: article.imageFileId)
                        .frame(maxWidth: .infinity)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                HStack(spacing: 14) {
                    if let v = article.views, v > 0 {
                        Label(v.formatted(.number.notation(.compactName)), systemImage: "eye")
                    }
                    Spacer()
                    Button("Open in Chat") { open(article) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Self.accent)
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "newspaper")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.tertiary)
            Text(isLoading ? "Loading Your Feed…" : "No Posts Yet").font(.system(size: 17, weight: .bold))
            Text(isLoading ? "Gathering the latest channel posts." : "Add channels to see their posts here.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 100)
    }
}

/// Round channel avatar from a downloaded TDLib file, with a monogram fallback.
private struct NewsAvatar: View {
    let store: GramgramStore
    let fileId: Int32?
    let title: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(.quaternary)
            Text(String(title.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.secondary)
            if let url = store.fileURL(for: fileId) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .onAppear {
            if let fileId { store.downloadFile(fileId: fileId, priority: 20) }
        }
    }
}

// MARK: - Helpers

private struct NewsPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Downloads and displays a TDLib photo file, filling its frame.
private struct NewsImage: View {
    let store: GramgramStore
    let fileId: Int32?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let url = store.fileURL(for: fileId) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
            }
        }
        .onAppear {
            if let fileId { store.downloadFile(fileId: fileId, priority: 24) }
        }
    }
}
