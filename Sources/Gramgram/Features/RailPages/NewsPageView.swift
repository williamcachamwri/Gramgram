import SwiftUI

/// News as an in-window page, modeled on Apple News: a tinted source sidebar and a card grid of stories.
struct NewsPageView: View {
    private enum Selection: Hashable {
        case forYou, added
        case channel(Int64)
    }

    @Bindable var store: GramgramStore

    @State private var selection: Selection = .forYou
    @State private var added: [NewsArticle] = []
    @State private var suggested: [NewsArticle] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var channelsExpanded = true
    @State private var suggestedExpanded = true
    @State private var joinedIds: Set<Int64> = []
    @State private var openedArticle: NewsArticle?

    private static let red = Color(red: 1.0, green: 0.176, blue: 0.333)

    // MARK: Data

    private var visible: [NewsArticle] {
        var base: [NewsArticle]
        switch selection {
        case .forYou:
            base = (added + suggested.filter { !joinedIds.contains($0.chatId) }).sorted { $0.date > $1.date }
        case .added:
            base = added
        case .channel(let id):
            base = (added + suggested).filter { $0.chatId == id }
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            base = base.filter { $0.text.localizedStandardContains(q) || $0.channelTitle.localizedStandardContains(q) }
        }
        return base
    }

    private var suggestedChannels: [(id: Int64, title: String, avatar: Int32?)] {
        var seen = Set<Int64>()
        return suggested.compactMap { a in
            guard !joinedIds.contains(a.chatId), seen.insert(a.chatId).inserted else { return nil }
            return (a.chatId, a.channelTitle, a.channelAvatarFileId)
        }
    }

    private var title: String {
        switch selection {
        case .forYou: "For You"
        case .added: "Added"
        case .channel(let id):
            store.dialogsById[id]?.title ?? (added + suggested).first { $0.chatId == id }?.channelTitle ?? "Channel"
        }
    }

    private func reload() async {
        isLoading = true
        async let a = store.loadAddedNews()
        async let s = store.loadSuggestedNews()
        added = await a
        isLoading = false
        suggested = await s
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 230).railPageSidePanel()
            Group {
                if let opened = openedArticle {
                    NewsArticleDetailView(
                        store: store,
                        article: opened,
                        related: (added + suggested).filter { $0.chatId == opened.chatId && $0.id != opened.id },
                        onBack: { withAnimation(.smooth(duration: 0.3)) { openedArticle = nil } },
                        onOpenRelated: { next in withAnimation(.smooth(duration: 0.3)) { openedArticle = next } },
                        onJoin: {
                            _ = try? await store.engine.send(["@type": "joinChat", "chat_id": .int(opened.chatId)])
                            joinedIds.insert(opened.chatId)
                            await reload()
                            openedArticle = nil
                        }
                    )
                    .id(opened.id)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    content
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .task { await reload() }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Self.red)
                    TextField("Search", text: $searchText).textFieldStyle(.plain)
                }
                .font(.system(size: 12.5))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .padding(.top, 12)
                .padding(.bottom, 6)

                navRow("For You", symbol: "newspaper.fill", target: .forYou)
                navRow("Added", symbol: "plus.rectangle.on.rectangle", target: .added)

                sectionHeader("Channels", expanded: $channelsExpanded).padding(.top, 14)
                if channelsExpanded {
                    ForEach(store.newsChannels) { channel in
                        let target = Selection.channel(channel.id)
                        sourceRow(title: channel.title, fileId: channel.avatarFileId, target: target)
                    }
                }

                if !suggestedChannels.isEmpty {
                    sectionHeader("Suggested", expanded: $suggestedExpanded).padding(.top, 14)
                    if suggestedExpanded {
                        ForEach(suggestedChannels, id: \.id) { ch in
                            sourceRow(title: ch.title, fileId: ch.avatar, target: .channel(ch.id), joinId: ch.id)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func navRow(_ title: String, symbol: String, target: Selection) -> some View {
        let on = selection == target
        return Button {
            withAnimation(.smooth(duration: 0.25)) { selection = target }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? .white : Self.red)
                    .frame(width: 18)
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            .foregroundStyle(on ? .white : .primary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Self.red : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ title: String, expanded: Binding<Bool>) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.25)) { expanded.wrappedValue.toggle() }
        } label: {
            HStack {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expanded.wrappedValue ? 0 : -90))
            }
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sourceRow(title: String, fileId: Int32?, target: Selection, joinId: Int64? = nil) -> some View {
        let on = selection == target
        return HStack(spacing: 8) {
            Button {
                withAnimation(.smooth(duration: 0.25)) { selection = target }
            } label: {
                HStack(spacing: 8) {
                    NewsRoundImage(store: store, fileId: fileId, title: title, size: 18)
                    Text(title).font(.system(size: 12.5)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let joinId {
                Button {
                    Task {
                        _ = try? await store.engine.send(["@type": "joinChat", "chat_id": .int(joinId)])
                        joinedIds.insert(joinId)
                        await reload()
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Add Channel")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.primary.opacity(0.14) : .clear))
    }

    // MARK: Content

    private var content: some View {
        let articles = visible
        let tops = Array(articles.filter { $0.imageFileId != nil }.prefix(4))
        let topIds = Set(tops.map(\.id))
        let favorites = Array(
            articles.filter { !topIds.contains($0.id) && $0.imageFileId != nil }
                .sorted { ($0.views ?? 0) > ($1.views ?? 0) }.prefix(3)
        )
        let favIds = Set(favorites.map(\.id))
        let rest = articles.filter { !topIds.contains($0.id) && !favIds.contains($0.id) }

        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if articles.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "newspaper").font(.system(size: 38, weight: .light)).foregroundStyle(.tertiary)
                        Text(isLoading ? "Loading Stories…" : "No Stories").font(.system(size: 17, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                } else {
                    if tops.isEmpty {
                        header(title)
                        grid(Array(rest.prefix(8)), columns: 4, imageHeight: 0)
                    } else {
                        header(selection == .forYou ? "Top Stories" : title)
                        grid(tops, columns: 4, imageHeight: 130)
                        Text("Selected from your channels · \(tops[0].date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .padding(.top, -14)
                    }
                    if !favorites.isEmpty {
                        header("Reader Favorites", dim: true)
                        grid(favorites, columns: 3, imageHeight: 190)
                    }
                    let more = tops.isEmpty ? Array(rest.dropFirst(8)) : rest
                    if !more.isEmpty {
                        header("More Stories", dim: true)
                        grid(Array(more.prefix(40)), columns: 4, imageHeight: 0)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .id(selection)
        .transition(.opacity)
    }

    private func header(_ text: String, dim: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(dim ? Color.primary.opacity(0.65) : Self.red)
    }

    private func grid(_ items: [NewsArticle], columns: Int, imageHeight: CGFloat) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: columns),
            spacing: 14
        ) {
            ForEach(items) { card($0, imageHeight: imageHeight) }
        }
    }

    private func card(_ article: NewsArticle, imageHeight: CGFloat) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.3)) { openedArticle = article }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                if imageHeight > 0 {
                    NewsImageFill(store: store, fileId: article.imageFileId)
                        .frame(height: imageHeight)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .overlay(alignment: .bottomTrailing) {
                            if article.hasVideo {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .padding(8)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .padding(8)
                            }
                        }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        NewsRoundImage(store: store, fileId: article.channelAvatarFileId, title: article.channelTitle, size: 16)
                        Text(article.channelTitle).font(.system(size: 11, weight: .bold)).lineLimit(1)
                        if article.isSuggested {
                            Text("Suggested").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Self.red)
                        }
                    }
                    Text(article.text.isEmpty ? "Photo" : article.text)
                        .font(.system(size: 13.5, weight: .semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(imageHeight > 0 ? 3 : 6)
                    Spacer(minLength: 0)
                    HStack {
                        Text(article.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "ellipsis").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: imageHeight > 0 ? 112 : 130, alignment: .topLeading)
            }
            .subsystemGroupCard(cornerRadius: 14)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(NewsCardPressStyle())
        .onAppear {
            for case .video(let v) in article.media {
                TDLibMediaStreamLoader.shared.prefetch(fileId: v.fileId, headBytes: 786_432)
            }
        }
    }
}

// MARK: - Pieces

private struct NewsCardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(.smooth(duration: 0.18), value: configuration.isPressed)
    }
}

private struct NewsImageFill: View {
    let store: GramgramStore
    let fileId: Int32?

    var body: some View {
        // Overlay keeps the image out of layout so it can never widen its card.
        Rectangle().fill(.quaternary)
            .overlay {
                if let url = store.fileURL(for: fileId) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                    }
                }
            }
            .clipped()
            .onAppear { if let fileId { store.downloadFile(fileId: fileId, priority: 24) } }
    }
}

private struct NewsRoundImage: View {
    let store: GramgramStore
    let fileId: Int32?
    let title: String
    let size: CGFloat

    var body: some View {
        Circle().fill(.quaternary)
            .overlay {
                Text(String(title.prefix(1)).uppercased())
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .overlay {
                if let url = store.fileURL(for: fileId) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .onAppear { if let fileId { store.downloadFile(fileId: fileId, priority: 20) } }
    }
}
