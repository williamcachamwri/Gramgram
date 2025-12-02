import SwiftUI

/// Real Telegram GIF Studio tab displaying quick mood/emoji filter chips (`🔥`, `😂`, `❤️`, `👏`, `🤔`, `🎉`),
/// the user's real **Saved GIFs** (`getSavedAnimations`), and live **`@gif` inline search** (`searchInlineGifs`)
/// in a balanced 2-column masonry grid where every cell previews via `NativeLoopingGifView` and sends in one click.
public struct GifStudioPanelView: View {
    public let searchQuery: String
    public let actions: EmojiGifStudioActions
    public let onSelectMoodQuery: (String) -> Void
    public let onAfterSendGif: () -> Void

    @State private var savedAnimations: [AnimationAttachment] = []
    @State private var inlineResults: [InlineGifResult] = []
    @State private var selectedMoodChip: String?
    @State private var isLoading = false

    private let moodChips = ["🔥", "😂", "❤️", "👏", "🤔", "🎉", "😭", "👍"]

    public init(
        searchQuery: String,
        actions: EmojiGifStudioActions,
        onSelectMoodQuery: @escaping (String) -> Void,
        onAfterSendGif: @escaping () -> Void
    ) {
        self.searchQuery = searchQuery
        self.actions = actions
        self.onSelectMoodQuery = onSelectMoodQuery
        self.onAfterSendGif = onAfterSendGif
    }

    private var effectiveQuery: String {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return selectedMoodChip ?? ""
    }

    public var body: some View {
        VStack(spacing: 0) {
            moodFilterBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
                    if effectiveQuery.isEmpty {
                        savedGifsSection
                    } else {
                        liveInlineSearchSection(query: effectiveQuery)
                    }
                }
                .padding(GramgramSpacing.sm)
            }
        }
        .task {
            isLoading = true
            savedAnimations = await actions.loadSavedAnimations()
            isLoading = false
        }
        .task(id: effectiveQuery) {
            let query = effectiveQuery
            guard !query.isEmpty else {
                inlineResults = []
                return
            }
            isLoading = true
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            inlineResults = await actions.searchInlineGifs(query)
            isLoading = false
        }
        .onChange(of: searchQuery) { _, newValue in
            if !newValue.isEmpty && selectedMoodChip != newValue {
                selectedMoodChip = nil
            }
        }
    }


}
