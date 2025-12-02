import AppKit
import SwiftUI

/// Native macOS Tahoe Safari-Reader-grade port of `tdesktop/Telegram/SourceFiles/iv/` (`iv_controller.cpp`,
/// `iv_rich_page.cpp`, `iv_search_bar.cpp`, `iv_zoom_controls.cpp`).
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

}
