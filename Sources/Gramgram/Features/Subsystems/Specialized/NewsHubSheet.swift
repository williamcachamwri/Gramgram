import SwiftUI

// MARK: - Model

/// One "story" derived from a channel post.
struct NewsArticle: Identifiable, Hashable, Sendable {
    let chatId: Int64
    let messageId: Int64
    let channelTitle: String
    let headline: String
    let excerpt: String
    let imageFileId: Int32?
    let date: Date
    let views: Int?

    var id: String { "\(chatId)-\(messageId)" }
}

// MARK: - Loading

extension GramgramStore {
    /// Channels the user has added (joined), newest activity first.
    var newsChannels: [DialogSummary] {
        dialogs.filter { $0.kind == .channel }
    }

    /// Builds the For You feed from the latest posts of every added channel.
    func loadNewsFeed(postsPerChannel: Int = 6, channelLimit: Int = 40) async -> [NewsArticle] {
        let channels = Array(newsChannels.prefix(channelLimit))
        var articles: [NewsArticle] = []
        await withTaskGroup(of: [NewsArticle].self) { group in
            for channel in channels {
                group.addTask { [self] in
                    let batch = await fetchHistoryBatch(chatId: channel.id, fromMessageId: 0, offset: 0, limit: postsPerChannel)
                    return batch.compactMap { Self.makeArticle(from: $0, channelTitle: channel.title) }
                }
            }
            for await part in group { articles.append(contentsOf: part) }
        }
        return articles.sorted { $0.date > $1.date }
    }

    nonisolated static func makeArticle(from message: ChatMessage, channelTitle: String) -> NewsArticle? {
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

        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        var headline = lines.first ?? "Photo"
        var rest = lines.dropFirst().joined(separator: " ")
        if headline.count > 110 {
            let cut = headline.index(headline.startIndex, offsetBy: 110)
            rest = String(headline[cut...]) + (rest.isEmpty ? "" : " " + rest)
            headline = String(headline[..<cut]) + "…"
        }
        return NewsArticle(
            chatId: message.chatId,
            messageId: message.id,
            channelTitle: channelTitle,
            headline: headline,
            excerpt: rest,
            imageFileId: imageId,
            date: message.timestamp,
            views: message.viewsCount
        )
    }
}

// MARK: - Sheet

public struct NewsHubSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case forYou = "For You"
        case added = "Added"
        var id: String { rawValue }
    }

    @Bindable public var store: GramgramStore
    @Environment(\.dismiss) private var dismiss

    @State private var tab: Tab = .forYou
    @State private var articles: [NewsArticle] = []
    @State private var isLoading = true

    public init(store: GramgramStore) {
        self.store = store
    }

    private static let newsRed = Color(red: 1.0, green: 0.231, blue: 0.282)

    public var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    titleBlock
                    switch tab {
                    case .forYou: forYouContent
                    case .added: addedContent
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 640, idealHeight: 760)
        .task {
            articles = await store.loadNewsFeed()
            isLoading = false
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        ZStack {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(Self.newsRed)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Text(tab == .forYou ? "For You" : "Added")
                    .font(.system(size: 34, weight: .heavy))
                    .tracking(-0.6)
                if isLoading && tab == .forYou { ProgressView().controlSize(.small) }
            }
        }
        .padding(.top, 6)
    }

    // MARK: For You

    @ViewBuilder
    private var forYouContent: some View {
        if articles.isEmpty {
            emptyState(
                icon: "newspaper",
                title: isLoading ? "Loading Your Stories…" : "No Stories Yet",
                subtitle: isLoading ? "Gathering the latest posts from your channels." : "Join channels to see their posts here."
            )
        } else {
            let hero = articles.first(where: { $0.imageFileId != nil }) ?? articles[0]
            let rest = articles.filter { $0.id != hero.id }
            let featured = Array(rest.filter { $0.imageFileId != nil }.prefix(6))
            let featuredIds = Set(featured.map(\.id))
            let list = rest.filter { !featuredIds.contains($0.id) }.prefix(40)

            sectionHeader("Top Stories")
            heroCard(hero)

            if !featured.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 22) {
                    ForEach(featured) { gridCard($0) }
                }
            }

            if !list.isEmpty {
                sectionHeader("More Stories")
                VStack(spacing: 0) {
                    ForEach(Array(list)) { article in
                        listRow(article)
                        if article.id != list.last?.id { Divider().opacity(0.5) }
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Self.newsRed)
        }
    }

    private func open(_ article: NewsArticle) {
        store.selectedChatId = article.chatId
        dismiss()
        Task { await store.jumpToMessage(article.messageId, in: article.chatId) }
    }

    private func sourceLabel(_ article: NewsArticle) -> some View {
        let dialog = store.dialogsById[article.chatId]
        return HStack(spacing: 6) {
            if let dialog {
                PeerAvatarView(dialog: dialog, avatarURL: store.fileURL(for: dialog.avatarFileId), size: 16)
            }
            Text(article.channelTitle.uppercased())
                .font(.system(size: 11, weight: .heavy))
                .tracking(0.3)
                .foregroundStyle(Self.newsRed)
                .lineLimit(1)
        }
    }

    private func meta(_ article: NewsArticle) -> some View {
        var parts = [article.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))]
        if let v = article.views, v > 0 { parts.append("\(v.formatted(.number.notation(.compactName))) views") }
        return Text(parts.joined(separator: " · "))
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
    }

    private func heroCard(_ article: NewsArticle) -> some View {
        Button { open(article) } label: {
            VStack(alignment: .leading, spacing: 0) {
                NewsImage(store: store, fileId: article.imageFileId)
                    .frame(height: 340)
                    .frame(maxWidth: .infinity)
                    .clipped()

                VStack(alignment: .leading, spacing: 8) {
                    sourceLabel(article)
                    Text(article.headline)
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                    if !article.excerpt.isEmpty {
                        Text(article.excerpt)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                    }
                    meta(article)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(.background.secondary)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(NewsPressStyle())
    }

    private func gridCard(_ article: NewsArticle) -> some View {
        Button { open(article) } label: {
            VStack(alignment: .leading, spacing: 8) {
                NewsImage(store: store, fileId: article.imageFileId)
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                sourceLabel(article)
                Text(article.headline)
                    .font(.system(size: 16.5, weight: .bold, design: .serif))
                    .multilineTextAlignment(.leading)
                    .lineLimit(4)
                meta(article)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(NewsPressStyle())
    }

    private func listRow(_ article: NewsArticle) -> some View {
        Button { open(article) } label: {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    sourceLabel(article)
                    Text(article.headline)
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                    meta(article)
                }
                Spacer(minLength: 0)
                if article.imageFileId != nil {
                    NewsImage(store: store, fileId: article.imageFileId)
                        .frame(width: 92, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(NewsPressStyle())
    }

    // MARK: Added

    @ViewBuilder
    private var addedContent: some View {
        let channels = store.newsChannels
        if channels.isEmpty {
            emptyState(icon: "plus.circle", title: "No Channels Added", subtitle: "Channels you join appear here.")
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                ForEach(channels) { channel in
                    addedTile(channel)
                }
            }
        }
    }

    private func addedTile(_ channel: DialogSummary) -> some View {
        Button {
            store.selectedChatId = channel.id
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    PeerAvatarView(dialog: channel, avatarURL: store.fileURL(for: channel.avatarFileId), size: 44)
                    Spacer()
                    if channel.unreadCount > 0 {
                        Text(channel.formattedUnreadCount)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Self.newsRed, in: Capsule())
                    }
                }
                Text(channel.title)
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(1)
                Text(channel.lastMessagePreview.isEmpty ? "No recent posts" : channel.lastMessagePreview)
                    .font(.system(size: 12.5, design: .serif))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            }
            .padding(14)
            .background(.background.secondary)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(NewsPressStyle())
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title).font(.system(size: 17, weight: .bold))
            Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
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
