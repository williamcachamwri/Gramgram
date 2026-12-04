import AVKit
import SwiftUI

/// Full-page reader for one news post, like a blog post page: headline, channel and date, the text
/// with its formatting, photos and playable videos, and more posts from the same channel.
struct NewsArticleDetailView: View {
    let store: GramgramStore
    let article: NewsArticle
    let related: [NewsArticle]
    let onBack: () -> Void
    let onOpenRelated: (NewsArticle) -> Void
    var onJoin: (() async -> Void)?

    @State private var isJoining = false

    private static let accent = Color(red: 1.0, green: 0.176, blue: 0.333)

    /// First line becomes the headline when it is short and followed by more text.
    private var split: (title: String?, bodyOffset: Int) {
        let full = article.formatted.text
        guard let nl = full.firstIndex(of: "\n") else {
            return (full.isEmpty || full.count > 140 ? nil : full, full.count > 140 ? 0 : (full as NSString).length)
        }
        let first = String(full[..<nl]).trimmingCharacters(in: .whitespaces)
        if first.isEmpty || first.count > 140 { return (nil, 0) }
        return (first, (String(full[...nl]) as NSString).length)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                topBar

                channelHeader

                if let title = split.title {
                    Text(title)
                        .font(.system(size: 32, weight: .bold, design: .serif))
                        .tracking(-0.3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

                ForEach(Array(article.media.enumerated()), id: \.offset) { _, item in
                    mediaView(item)
                }

                let body = NewsRichText.attributed(article.formatted, droppingUTF16Prefix: split.bodyOffset)
                if !body.characters.isEmpty {
                    Text(body)
                        .font(.system(size: 17, design: .serif))
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .tint(Self.accent)
                }

                if let page = article.webPage { webPageCard(page) }

                if !related.isEmpty { relatedSection }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Header

    private var topBar: some View {
        HStack {
            Button(action: onBack) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.backward").font(.system(size: 12, weight: .bold))
                    Text("News").font(.system(size: 13.5, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .keyboardShortcut(.cancelAction)

            Spacer()

            if article.isSuggested, let onJoin {
                Button {
                    isJoining = true
                    Task { await onJoin(); isJoining = false }
                } label: {
                    HStack(spacing: 6) {
                        if isJoining { ProgressView().controlSize(.small) } else { Image(systemName: "plus") }
                        Text("Add Channel").font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(Self.accent)
                .disabled(isJoining)
            }

            Button {
                Task { await store.openNewsArticle(article) }
            } label: {
                Label("Open in Chat", systemImage: "bubble.left")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
        }
        .padding(.top, 16)
    }

    private var channelHeader: some View {
        HStack(spacing: 10) {
            NewsDetailAvatar(store: store, fileId: article.channelAvatarFileId, title: article.channelTitle, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(article.channelTitle).font(.system(size: 14, weight: .semibold))
                HStack(spacing: 6) {
                    Text(article.date.formatted(date: .long, time: .shortened))
                    if let v = article.views, v > 0 {
                        Text("·")
                        Label(v.formatted(.number.notation(.compactName)), systemImage: "eye")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Media

    @ViewBuilder
    private func mediaView(_ item: NewsMedia) -> some View {
        switch item {
        case .photo(let fileId, let w, let h):
            NewsDetailPhoto(store: store, fileId: fileId, aspect: h > 0 ? CGFloat(w) / CGFloat(h) : 1.5)
        case .video(let video):
            NewsDetailVideo(
                store: store, fileId: video.fileId, thumbnailFileId: video.thumbnailFileId,
                aspect: CGFloat(video.aspectRatio), autoplay: false,
                byteSize: video.byteSize, mimeType: video.mimeType, fileName: video.fileName
            )
        case .animation(let animation):
            NewsDetailVideo(
                store: store, fileId: animation.fileId, thumbnailFileId: animation.thumbnailFileId,
                aspect: animation.height > 0 ? CGFloat(animation.width) / CGFloat(animation.height) : 1.5,
                autoplay: true,
                byteSize: animation.byteSize, mimeType: animation.mimeType, fileName: animation.fileName
            )
        }
    }

    private func webPageCard(_ page: WebPagePreview) -> some View {
        Button {
            if let url = URL(string: page.url) { NSWorkspace.shared.open(url) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let photo = page.photo?.bubbleDisplayVariant {
                    NewsDetailPhoto(
                        store: store, fileId: photo.fileId,
                        aspect: photo.height > 0 ? CGFloat(photo.width) / CGFloat(photo.height) : 1.8,
                        rounded: false
                    )
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text((page.siteName.isEmpty ? page.displayUrl : page.siteName).uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Self.accent)
                    if !page.title.isEmpty {
                        Text(page.title).font(.system(size: 16, weight: .bold, design: .serif))
                            .multilineTextAlignment(.leading)
                    }
                    if !page.summary.isEmpty {
                        Text(page.summary).font(.system(size: 13)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading).lineLimit(4)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .subsystemGroupCard(cornerRadius: 14)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("More from \(article.channelTitle)")
                .font(.system(size: 18, weight: .bold))
                .padding(.top, 12)
            ForEach(related.prefix(5)) { item in
                Button { onOpenRelated(item) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.text.isEmpty ? "Media" : item.text)
                                .font(.system(size: 14.5, weight: .semibold, design: .serif))
                                .multilineTextAlignment(.leading)
                                .lineLimit(3)
                            Text(item.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .subsystemGroupCard(cornerRadius: 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Rich text

enum NewsRichText {
    /// Builds an `AttributedString` from TDLib UTF-16 entities, optionally dropping a leading prefix
    /// (the headline) while keeping the remaining spans aligned.
    static func attributed(_ formatted: FormattedTextContent, droppingUTF16Prefix drop: Int = 0) -> AttributedString {
        let ns = formatted.text as NSString
        let start = min(max(drop, 0), ns.length)
        let bodyText = ns.substring(from: start).trimmingCharacters(in: .whitespacesAndNewlines)
        // Leading whitespace trimmed after the cut shifts offsets.
        let raw = ns.substring(from: start) as NSString
        let leadingTrim = raw.length - (raw as String).drop(while: { $0.isWhitespace || $0.isNewline }).utf16.count

        let mutable = NSMutableAttributedString(string: bodyText)
        let bodyLen = (bodyText as NSString).length
        for span in formatted.entities {
            let loc = span.offset - start - leadingTrim
            let end = loc + span.length
            guard end > 0, loc < bodyLen else { continue }
            let range = NSRange(location: max(loc, 0), length: min(end, bodyLen) - max(loc, 0))
            guard range.length > 0 else { continue }
            switch span.kind {
            case .bold: mutable.addAttribute(.inlinePresentationIntent, value: 2, range: range)
            case .italic: mutable.addAttribute(.inlinePresentationIntent, value: 1, range: range)
            case .underline: mutable.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            case .strikethrough: mutable.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            case .code, .pre, .preCode: mutable.addAttribute(.inlinePresentationIntent, value: 4, range: range)
            case .textUrl(let url):
                if let u = URL(string: url) { mutable.addAttribute(.link, value: u, range: range) }
            case .url:
                let s = mutable.attributedSubstring(from: range).string
                if let u = URL(string: s.hasPrefix("http") ? s : "https://\(s)") {
                    mutable.addAttribute(.link, value: u, range: range)
                }
            case .emailAddress:
                let s = mutable.attributedSubstring(from: range).string
                if let u = URL(string: "mailto:\(s)") { mutable.addAttribute(.link, value: u, range: range) }
            default: break
            }
        }
        return (try? AttributedString(mutable, including: \.foundation)) ?? AttributedString(bodyText)
    }
}

// MARK: - Media views

private struct NewsDetailAvatar: View {
    let store: GramgramStore
    let fileId: Int32?
    let title: String
    let size: CGFloat

    var body: some View {
        Circle().fill(.quaternary)
            .overlay {
                Text(String(title.prefix(1)).uppercased())
                    .font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(.secondary)
            }
            .overlay {
                if let url = store.fileURL(for: fileId) {
                    AsyncImage(url: url) { if let i = $0.image { i.resizable().scaledToFill() } }
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .onAppear { if let fileId { store.downloadFile(fileId: fileId, priority: 24) } }
    }
}

private struct NewsDetailPhoto: View {
    let store: GramgramStore
    let fileId: Int32
    let aspect: CGFloat
    var rounded = true

    @State private var isZoomed = false

    var body: some View {
        Rectangle().fill(.quaternary)
            .aspectRatio(max(aspect, 0.3), contentMode: .fit)
            .overlay {
                if let url = store.fileURL(for: fileId) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { ProgressView().controlSize(.small) }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: rounded ? 14 : 0, style: .continuous))
            .frame(maxHeight: 620)
            .contentShape(Rectangle())
            .onTapGesture { isZoomed = true }
            .help("Click to enlarge")
            .onAppear { store.downloadFile(fileId: fileId, priority: 32) }
            .sheet(isPresented: $isZoomed) {
                ZStack {
                    Color.black
                    if let url = store.fileURL(for: fileId) {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image { image.resizable().scaledToFit() }
                            else { ProgressView() }
                        }
                    }
                }
                .frame(minWidth: 900, minHeight: 640)
                .overlay(alignment: .topTrailing) {
                    Button { isZoomed = false } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .keyboardShortcut(.cancelAction)
                    .padding(16)
                }
            }
    }
}

/// Poster with a play button that downloads the file and plays it inline; animations autoplay muted.
private struct NewsDetailVideo: View {
    let store: GramgramStore
    let fileId: Int32
    let thumbnailFileId: Int32?
    let aspect: CGFloat
    let autoplay: Bool
    var byteSize: Int64 = 0
    var mimeType = "video/mp4"
    var fileName = ""

    @State private var player: AVPlayer?
    @State private var isLoading = false
    @State private var loopObserver: NSObjectProtocol?

    var body: some View {
        Rectangle().fill(.black)
            .aspectRatio(max(aspect, 0.3), contentMode: .fit)
            .overlay {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    ZStack {
                        if let url = store.fileURL(for: thumbnailFileId) {
                            AsyncImage(url: url) { if let i = $0.image { i.resizable().scaledToFill() } }
                        }
                        Button(action: load) {
                            ZStack {
                                Circle().fill(.ultraThinMaterial).frame(width: 64, height: 64)
                                if isLoading {
                                    ProgressView().controlSize(.regular)
                                } else {
                                    Image(systemName: "play.fill").font(.system(size: 24)).offset(x: 2)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoading)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .frame(maxHeight: 620)
            .onAppear {
                if let t = thumbnailFileId { store.downloadFile(fileId: t, priority: 28) }
                TDLibMediaStreamLoader.shared.prefetch(fileId: fileId)
                if autoplay { load() }
            }
            .onDisappear {
                player?.pause()
                if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
            }
    }

    /// Starts playback right away from a progressive `tgstream://` item, so the first frames show
    /// while the rest is still downloading.
    private func load() {
        guard player == nil else { return }
        let item: AVPlayerItem
        if let local = store.fileURL(for: fileId) {
            item = AVPlayerItem(url: local)
        } else if let streamed = TDLibMediaStreamLoader.shared.makeStreamingPlayerItem(
            fileId: fileId, expectedSize: byteSize, mimeType: mimeType,
            fileName: fileName.isEmpty ? "video-\(fileId).mp4" : fileName,
            forwardBufferSeconds: 0.45
        ) {
            item = streamed
        } else {
            return
        }
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        if autoplay {
            p.isMuted = true
            loopObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
            ) { _ in
                p.seek(to: .zero)
                p.play()
            }
        }
        player = p
        p.play()
    }
}
