import AppKit
import SwiftUI

/// Native macOS Tahoe Safari-Reader-grade port of `tdesktop/Telegram/SourceFiles/iv/` `iv_rich_page.cpp`,
/// (`iv_controller.cpp`, `iv_search_bar.cpp`, `iv_zoom_controls.cpp`).
public struct InstantViewReaderSheet: View {
    @Bindable public var store: GramgramStore
    public let initialURL: String

    @Environment(\.dismiss) private var dismiss

    @State private var urlInput: String
    @State private var document: InstantViewDocument?
    @State private var isLoading: Bool = false
    @State private var bodyFontSize: CGFloat = 14
    @State private var searchQuery: String = ""
    @State private var errorMessage: String?

    public init(store: GramgramStore, url: String = "") {
        self.store = store
        self.initialURL = url
        self._urlInput = State(initialValue: url)
    }

    private var visibleBlocks: [InstantViewBlock] {
        guard let document else { return [] }
        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.isEmpty == false else { return document.blocks }
        return document.blocks.filter { block in
            blockPlainText(block).localizedStandardContains(needle)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            readerHeaderToolbar

            urlAndSearchBar
                .padding(.horizontal, GramgramSpacing.lg)
                .padding(.bottom, GramgramSpacing.sm)

            Divider().opacity(0.45)

            articleBodyArea
        }
        .frame(minWidth: 640, idealWidth: 720, minHeight: 560, idealHeight: 680)
        .task(id: initialURL) {
            if initialURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                await loadArticle(for: initialURL)
            }
        }
    }

    private var readerHeaderToolbar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Instant View")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    if let document, document.viewCount > 0 {
                        Text("\(document.viewCount.formatted()) views")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }

                Spacer()

                HStack(spacing: GramgramSpacing.xxs) {
                    Button {
                        bodyFontSize = max(12, bodyFontSize - 1)
                    } label: {
                        Image(systemName: "textformat.size.smaller")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Decrease Font Size")

                    Button {
                        bodyFontSize = min(20, bodyFontSize + 1)
                    } label: {
                        Image(systemName: "textformat.size.larger")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Increase Font Size")
                }

                if let parsedURL = URL(string: urlInput.trimmingCharacters(in: .whitespacesAndNewlines)),
                   parsedURL.scheme != nil {
                    Button {
                        NSWorkspace.shared.open(parsedURL)
                    } label: {
                        Image(systemName: "safari")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Open in Browser")
                }

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.top, GramgramSpacing.md)
            .padding(.bottom, GramgramSpacing.sm)
        }
    }

    private var urlAndSearchBar: some View {
        HStack(spacing: GramgramSpacing.sm) {
            SubsystemSearchPill(prompt: "Article URL (https://…)", text: $urlInput)
                .onSubmit {
                    Task { await loadArticle(for: urlInput) }
                }

            Button("Open") {
                Task { await loadArticle(for: urlInput) }
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)

            if document != nil {
                SubsystemSearchPill(prompt: "Find in Page", text: $searchQuery)
                    .frame(width: 176)
            }
        }
    }

    @ViewBuilder
    private var articleBodyArea: some View {
        if isLoading {
            VStack(spacing: GramgramSpacing.sm) {
                ProgressView()
                Text("Loading article…")
                    .font(GramgramTypography.sidebarSecondary)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let document {
            ScrollView {
                VStack(alignment: .leading, spacing: GramgramSpacing.md) {
                    ForEach(visibleBlocks) { block in
                        renderBlock(block)
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(GramgramSpacing.xl)
                .frame(maxWidth: .infinity)
            }
            .environment(\.layoutDirection, document.isRTL ? .rightToLeft : .leftToRight)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        } else {
            ContentUnavailableView {
                Label("No Instant View Loaded", systemImage: "doc.richtext")
            } description: {
                Text(
                    errorMessage
                        ?? "Paste an article link supported by Telegram Instant View or open directly from a link preview."
                )
            } actions: {
                if let parsedURL = URL(string: urlInput.trimmingCharacters(in: .whitespacesAndNewlines)),
                   parsedURL.scheme != nil {
                    Button("Open in Browser") {
                        NSWorkspace.shared.open(parsedURL)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func renderBlock(_ block: InstantViewBlock) -> some View {
        switch block {
        case .kicker(_, let text):
            Text(text.text.uppercased())
                .font(GramgramTypography.sectionLabel)
                .tracking(1.5)
                .foregroundStyle(SubsystemTahoeStyle.messagesBlue)

        case .title(_, let text):
            Text(text.text)
                .font(.system(size: bodyFontSize + 8, weight: .bold))
                .foregroundStyle(GramgramPalette.primaryLabel)

        case .subtitle(_, let text):
            Text(text.text)
                .font(.system(size: bodyFontSize + 2, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)

        case .authorDate(_, let author, let date):
            HStack(spacing: GramgramSpacing.xs) {
                if author.isEmpty == false {
                    Text(author)
                        .font(GramgramTypography.controlLabel)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                if let date {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(GramgramTypography.tabularMeta)
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
            }

        case .header(_, let text, let level):
            Text(text.text)
                .font(.system(size: bodyFontSize + CGFloat(max(1, 5 - level)), weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .padding(.top, GramgramSpacing.xs)

        case .paragraph(_, let content):
            FormattedTextView(
                content: content,
                baseFont: .system(size: bodyFontSize, weight: .regular),
                baseFontSize: bodyFontSize,
                lineSpacing: 4
            )

        case .blockquote(_, let text, let credit):
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                FormattedTextView(
                    content: text,
                    baseFont: .system(size: bodyFontSize, weight: .regular),
                    baseFontSize: bodyFontSize
                )
                if credit.text.isEmpty == false {
                    Text("— \(credit.text)")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }
            .padding(GramgramSpacing.md)
            .subsystemGroupCard(cornerRadius: 14)

        case .preformatted(_, let code, let language):
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                if language.isEmpty == false {
                    Text(language.uppercased())
                        .font(GramgramTypography.sectionLabel)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                Text(code)
                    .font(GramgramTypography.codeBlock)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .textSelection(.enabled)
            }
            .padding(GramgramSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .subsystemGroupCard(cornerRadius: 14)

        case .photo(_, let photo, let caption):
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                if let best = photo.bestDisplayVariant,
                   let localURL = store.fileURL(for: best.fileId),
                   let nsImage = NSImage(contentsOf: localURL) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    HStack(spacing: GramgramSpacing.xs) {
                        ProgressView().controlSize(.small)
                        Text("Downloading image…")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    .padding(GramgramSpacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .subsystemGroupCard(cornerRadius: 14)
                    .task {
                        if let fileId = photo.bestDisplayVariant?.fileId {
                            store.downloadFile(fileId: fileId)
                        }
                    }
                }
                if caption.text.isEmpty == false {
                    Text(caption.text)
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }

        case .list(_, let items, let isOrdered):
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .top, spacing: GramgramSpacing.xs) {
                        Text(isOrdered ? "\(idx + 1)." : "•")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .frame(width: 20, alignment: .trailing)
                        FormattedTextView(
                            content: item,
                            baseFont: .system(size: bodyFontSize, weight: .regular),
                            baseFontSize: bodyFontSize
                        )
                    }
                }
            }

        case .table(_, let headers, let rows):
            VStack(alignment: .leading, spacing: 0) {
                if !headers.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                            Text(h)
                                .font(.system(size: bodyFontSize - 1, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    Divider().opacity(0.45)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            FormattedTextView(
                                content: cell,
                                baseFont: .system(size: bodyFontSize - 1, weight: .regular),
                                baseFontSize: bodyFontSize - 1
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    if rIdx + 1 < rows.count {
                        Divider().opacity(0.3)
                    }
                }
            }
            .subsystemGroupCard(cornerRadius: 12)

        case .button(_, let text, let url):
            if let parsed = URL(string: url) {
                Button {
                    Task { await store.openTelegramOrExternalURL(parsed) }
                } label: {
                    Text(text)
                        .font(.system(size: bodyFontSize, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
            }

        case .divider:
            Divider()
                .opacity(0.45)
                .padding(.vertical, GramgramSpacing.xs)
        }
    }

    private func blockPlainText(_ block: InstantViewBlock) -> String {
        switch block {
        case .title(_, let t), .subtitle(_, let t), .kicker(_, let t), .header(_, let t, _), .paragraph(_, let t):
            t.text
        case .authorDate(_, let author, _):
            author
        case .blockquote(_, let t, let c):
            "\(t.text) \(c.text)"
        case .preformatted(_, let code, _):
            code
        case .photo(_, _, let caption):
            caption.text
        case .list(_, let items, _):
            items.map(\.text).joined(separator: " ")
        case .table(_, let headers, let rows):
            (headers + rows.flatMap { $0.map(\.text) }).joined(separator: " ")
        case .button(_, let text, _):
            text
        case .divider:
            ""
        }
    }

    private func loadArticle(for rawURL: String) async {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }
        isLoading = true
        errorMessage = nil
        do {
            if let fetched = try await store.fetchInstantView(url: trimmed) {
                document = fetched
            } else {
                document = nil
                errorMessage = "Telegram does not have an Instant View template cached for this URL."
            }
        } catch {
            document = nil
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
