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

    // MARK: - Quick Emoji / Mood Filter Chips

    private var moodFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: GramgramSpacing.xs) {
                Button {
                    selectedMoodChip = nil
                    if !searchQuery.isEmpty {
                        onSelectMoodQuery("")
                    }
                } label: {
                    Label("Saved", systemImage: "bookmark.fill")
                        .font(GramgramTypography.sectionLabel)
                        .padding(.horizontal, GramgramSpacing.sm)
                        .padding(.vertical, GramgramSpacing.xxs)
                        .background(
                            Capsule().fill(
                                effectiveQuery.isEmpty
                                    ? GramgramPalette.accent.opacity(0.16)
                                    : Color.primary.opacity(0.06)
                            )
                        )
                        .foregroundStyle(effectiveQuery.isEmpty ? GramgramPalette.accent : GramgramPalette.secondaryLabel)
                }
                .buttonStyle(TactilePressButtonStyle())

                ForEach(moodChips, id: \.self) { emoji in
                    let isActive = effectiveQuery == emoji
                    Button {
                        if isActive {
                            selectedMoodChip = nil
                            onSelectMoodQuery("")
                        } else {
                            selectedMoodChip = emoji
                        }
                    } label: {
                        Text(emoji)
                            .font(.system(size: 15))
                            .padding(.horizontal, GramgramSpacing.sm)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(
                                    isActive ? GramgramPalette.accent.opacity(0.18) : Color.primary.opacity(0.06)
                                )
                            )
                            .overlay {
                                if isActive {
                                    Capsule().strokeBorder(GramgramPalette.accent.opacity(0.45), lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .accessibilityLabel("Search \(emoji) GIFs")
                }
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, GramgramSpacing.xs)
        }
    }

    // MARK: - Saved GIFs Masonry Section

    @ViewBuilder
    private var savedGifsSection: some View {
        HStack {
            Text("Saved GIFs")
                .font(GramgramTypography.sectionLabel)
                .foregroundStyle(GramgramPalette.secondaryLabel)
            Spacer()
            if !savedAnimations.isEmpty {
                Text("\(savedAnimations.count)")
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
        }

        if isLoading && savedAnimations.isEmpty {
            HStack(spacing: GramgramSpacing.xs) {
                ProgressView().controlSize(.small)
                Text("Loading Saved GIFs…")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else if savedAnimations.isEmpty {
            VStack(spacing: GramgramSpacing.sm) {
                ContentUnavailableView(
                    "No Saved GIFs Yet",
                    systemImage: "photo.badge.play",
                    description: Text("Tap an emoji mood chip above (🔥 😂 ❤️ 🎉) or type any keyword to search Telegram's live @gif library.")
                )
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        } else {
            let columns = splitSavedAnimationsMasonry(savedAnimations)
            HStack(alignment: .top, spacing: GramgramSpacing.xs) {
                LazyVStack(spacing: GramgramSpacing.xs) {
                    ForEach(columns.left) { anim in
                        savedGifCell(anim)
                    }
                }
                LazyVStack(spacing: GramgramSpacing.xs) {
                    ForEach(columns.right) { anim in
                        savedGifCell(anim)
                    }
                }
            }
        }
    }

    // MARK: - Live `@gif` Search Masonry Section

    @ViewBuilder
    private func liveInlineSearchSection(query: String) -> some View {
        HStack {
            Text("Live @gif Results for “\(query)”")
                .font(GramgramTypography.sectionLabel)
                .foregroundStyle(GramgramPalette.secondaryLabel)
            Spacer()
            if isLoading {
                ProgressView().controlSize(.mini)
            }
        }

        if isLoading && inlineResults.isEmpty {
            HStack(spacing: GramgramSpacing.xs) {
                ProgressView().controlSize(.small)
                Text("Querying @gif inline engine…")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else if inlineResults.isEmpty {
            ContentUnavailableView(
                "No GIFs Found",
                systemImage: "magnifyingglass",
                description: Text("Try searching another emoji or keyword in @gif.")
            )
            .frame(maxWidth: .infinity, minHeight: 200)
        } else {
            let columns = splitInlineResultsMasonry(inlineResults)
            HStack(alignment: .top, spacing: GramgramSpacing.xs) {
                LazyVStack(spacing: GramgramSpacing.xs) {
                    ForEach(columns.left) { item in
                        inlineGifCell(item)
                    }
                }
                LazyVStack(spacing: GramgramSpacing.xs) {
                    ForEach(columns.right) { item in
                        inlineGifCell(item)
                    }
                }
            }
        }
    }

    // MARK: - Masonry Cells

    private func savedGifCell(_ anim: AnimationAttachment) -> some View {
        let columnWidth: CGFloat = 166
        let cellHeight = min(max(round(columnWidth / CGFloat(anim.aspectRatio)), 92), 188)
        let transfer = actions.resolveTransferState(anim.fileId)
        let thumbURL = anim.thumbnailFileId.flatMap { actions.resolveTransferState($0)?.localURL }

        return Button {
            onAfterSendGif()
            Task {
                await actions.sendSavedAnimation(anim)
            }
        } label: {
            NativeLoopingGifView(
                animation: anim,
                transferState: transfer,
                thumbnailURL: thumbURL,
                contentMode: .fill,
                showsGifBadge: false,
                onRequestDownload: {
                    actions.requestDownloadFile(anim.fileId, 16)
                    if let thumbId = anim.thumbnailFileId {
                        actions.requestDownloadFile(thumbId, 16)
                    }
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: cellHeight)
            .clipShape(.rect(cornerRadius: 8))
            .allowsHitTesting(false)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .contextMenu {
            Button("Send GIF", systemImage: "paperplane") {
                Task {
                    await actions.sendSavedAnimation(anim)
                    onAfterSendGif()
                }
            }
            Button("Remove from Saved GIFs", systemImage: "trash", role: .destructive) {
                Task {
                    await actions.removeSavedAnimation(anim.fileId)
                    savedAnimations.removeAll { $0.fileId == anim.fileId }
                }
            }
        }
        .accessibilityLabel(anim.fileName.isEmpty ? "Send Saved GIF" : "Send GIF \(anim.fileName)")
    }

    private func inlineGifCell(_ result: InlineGifResult) -> some View {
        let columnWidth: CGFloat = 166
        let ratio = result.height > 0 ? min(max(Double(result.width) / Double(result.height), 0.55), 2.2) : 1.33
        let cellHeight = min(max(round(columnWidth / CGFloat(ratio)), 92), 188)
        let localURL = result.animation.flatMap { actions.resolveTransferState($0.fileId)?.localURL }
        let thumbURL = result.animation?.thumbnailFileId.flatMap { actions.resolveTransferState($0)?.localURL }

        return Button {
            onAfterSendGif()
            Task {
                await actions.sendInlineGif(result)
            }
        } label: {
            NativeLoopingGifView(
                inlineGif: result,
                localFileURL: localURL,
                thumbnailURL: thumbURL,
                contentMode: .fill,
                onRequestDownload: {
                    if let fileId = result.animation?.fileId, fileId != 0 {
                        actions.requestDownloadFile(fileId, 16)
                    }
                    if let thumbId = result.animation?.thumbnailFileId, thumbId != 0 {
                        actions.requestDownloadFile(thumbId, 16)
                    }
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: cellHeight)
            .clipShape(.rect(cornerRadius: 8))
            .allowsHitTesting(false)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .contextMenu {
            Button("Send GIF", systemImage: "paperplane") {
                Task {
                    await actions.sendInlineGif(result)
                    onAfterSendGif()
                }
            }
            if let fileId = result.animation?.fileId, fileId > 0 {
                Button("Save to GIFs", systemImage: "bookmark") {
                    Task {
                        await actions.addSavedAnimation(fileId)
                        savedAnimations = await actions.loadSavedAnimations()
                    }
                }
            }
        }
        .accessibilityLabel(result.title.isEmpty ? "Send GIF" : "Send GIF: \(result.title)")
    }

    // MARK: - Balanced 2-Column Masonry Partitioning

    private func splitSavedAnimationsMasonry(
        _ list: [AnimationAttachment]
    ) -> (left: [AnimationAttachment], right: [AnimationAttachment]) {
        var left: [AnimationAttachment] = []
        var right: [AnimationAttachment] = []
        var leftHeight: Double = 0
        var rightHeight: Double = 0

        for item in list {
            let relativeH = 1.0 / max(item.aspectRatio, 0.4)
            if leftHeight <= rightHeight {
                left.append(item)
                leftHeight += relativeH
            } else {
                right.append(item)
                rightHeight += relativeH
            }
        }
        return (left, right)
    }

    private func splitInlineResultsMasonry(
        _ list: [InlineGifResult]
    ) -> (left: [InlineGifResult], right: [InlineGifResult]) {
        var left: [InlineGifResult] = []
        var right: [InlineGifResult] = []
        var leftHeight: Double = 0
        var rightHeight: Double = 0

        for item in list {
            let ratio = item.height > 0 ? max(Double(item.width) / Double(item.height), 0.5) : 1.33
            let relativeH = 1.0 / ratio
            if leftHeight <= rightHeight {
                left.append(item)
                leftHeight += relativeH
            } else {
                right.append(item)
                rightHeight += relativeH
            }
        }
        return (left, right)
    }
}
