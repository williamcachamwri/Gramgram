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


}
