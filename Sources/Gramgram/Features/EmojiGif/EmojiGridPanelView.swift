import AppKit
import SwiftUI

/// Categorized native Apple Emoji grid with Frequently Used persistence, live TDLib + Unicode CLDR search,
/// `NSApp.orderFrontCharacterPalette(nil)` integration, discrete SF Symbol micro-animations,
/// and one-click / hover / right-click **Emoji → GIF** studio conversion.
public struct EmojiGridPanelView: View {
    public let searchQuery: String
    public let isEmojiToGifModeActive: Bool
    public let actions: EmojiGifStudioActions
    public let onSwitchToGifTabWithQuery: (String) -> Void
    public let onSwitchToStickersForEmoji: (String) -> Void
    public let onAfterSendMedia: () -> Void

    @State private var selectedCategory: AppleEmojiCategory = .smileys
    @State private var recentEmojis: [String] = AppleEmojiCatalog.loadFrequentlyUsed()
    @State private var remoteEmojiMatches: [String] = []
    @State private var hoveredEntry: AppleEmojiEntry?

    // Active Emoji -> GIF Studio state
    @State private var activeGifEmoji: String?
    @State private var activeGifEmojiName: String = ""
    @State private var emojiGifInlineResults: [InlineGifResult] = []
    @State private var emojiGifSavedMatches: [AnimationAttachment] = []
    @State private var isLoadingEmojiGifs = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let gridColumns = Array(repeating: GridItem(.flexible(minimum: 32, maximum: 44), spacing: 4), count: 8)

    public init(
        searchQuery: String,
        isEmojiToGifModeActive: Bool,
        actions: EmojiGifStudioActions,
        onSwitchToGifTabWithQuery: @escaping (String) -> Void,
        onSwitchToStickersForEmoji: @escaping (String) -> Void,
        onAfterSendMedia: @escaping () -> Void
    ) {
        self.searchQuery = searchQuery
        self.isEmojiToGifModeActive = isEmojiToGifModeActive
        self.actions = actions
        self.onSwitchToGifTabWithQuery = onSwitchToGifTabWithQuery
        self.onSwitchToStickersForEmoji = onSwitchToStickersForEmoji
        self.onAfterSendMedia = onAfterSendMedia
    }

    private var iMessageBlue: Color {
        colorScheme == .dark
            ? Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)
            : Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0)
    }

    private var visibleCategories: [AppleEmojiCategory] {
        AppleEmojiCategory.allCases.filter { cat in
            cat != .frequentlyUsed || !recentEmojis.isEmpty
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                categoryJumpBar
                Divider().opacity(0.5)
            }

            if let activeGifEmoji {
                EmojiToGifStripView(
                    emoji: activeGifEmoji,
                    emojiName: activeGifEmojiName,
                    inlineResults: emojiGifInlineResults,
                    savedMatches: emojiGifSavedMatches,
                    isLoading: isLoadingEmojiGifs,
                    resolveTransferState: actions.resolveTransferState,
                    onRequestDownload: { fileId in actions.requestDownloadFile(fileId, 16) },
                    onSendInlineGif: { gif in
                        Task {
                            await actions.sendInlineGif(gif)
                            onAfterSendMedia()
                        }
                    },
                    onSendSavedAnimation: { anim in
                        Task {
                            await actions.sendSavedAnimation(anim)
                            onAfterSendMedia()
                        }
                    },
                    onSendOversizedAnimatedEmoji: { emoji in
                        Task {
                            await actions.sendAnimatedEmoji(emoji)
                            onAfterSendMedia()
                        }
                    },
                    onExpandFullGifTab: { emoji in
                        onSwitchToGifTabWithQuery(emoji)
                    },
                    onClose: {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            self.activeGifEmoji = nil
                        }
                    }
                )
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.top, GramgramSpacing.xs)
                .transition(.opacity)
            }

            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: GramgramSpacing.md) {
                        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmedQuery.isEmpty {
                            searchResultsSection(for: trimmedQuery)
                        } else {
                            ForEach(visibleCategories) { category in
                                categorySection(category)
                                    .id(category.id)
                            }
                        }
                    }
                    .padding(.horizontal, GramgramSpacing.sm)
                    .padding(.vertical, GramgramSpacing.sm)
                }
                .onChange(of: selectedCategory) { _, target in
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        scrollProxy.scrollTo(target.id, anchor: .top)
                    }
                }
            }

            Divider().opacity(0.5)
            bottomInspectorFooter
        }
        .task(id: searchQuery) {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                remoteEmojiMatches = []
                return
            }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            remoteEmojiMatches = await actions.searchEmojisInTDLib(trimmed)
        }
        .task(id: activeGifEmoji) {
            guard let emoji = activeGifEmoji else { return }
            await runEmojiToGifLookup(for: emoji)
        }
    }

    // MARK: - Category Bar

    private var categoryJumpBar: some View {
        HStack(spacing: GramgramSpacing.xxs) {
            ForEach(visibleCategories) { category in
                let isSelected = selectedCategory == category
                Button {
                    selectedCategory = category
                } label: {
                    Image(systemName: category.sfSymbol)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? iMessageBlue : GramgramPalette.secondaryLabel)
                        .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: isSelected)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? iMessageBlue.opacity(0.14) : .clear)
                        )
                }
                .buttonStyle(.plain)
                .help(category.title)
                .accessibilityLabel(category.title)
            }

            Spacer(minLength: 4)

            Button("System Character Viewer", systemImage: "character.textbox") {
                NSApp.orderFrontCharacterPalette(nil)
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(GramgramPalette.secondaryLabel)
            .frame(width: 28, height: 28)
            .buttonStyle(.plain)
            .help("Open macOS Character Viewer (⌃⌘Space)")
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, GramgramSpacing.xxs)
    }

    // MARK: - Sections & Cells

    private func categorySection(_ category: AppleEmojiCategory) -> some View {
        let entries: [AppleEmojiEntry] = if category == .frequentlyUsed {
            recentEmojis.map { char in
                AppleEmojiCatalog.metadata(for: char)
                    ?? AppleEmojiEntry(emoji: char, name: "Recently used", category: .frequentlyUsed, keywords: [])
            }
        } else {
            AppleEmojiCatalog.entries(for: category)
        }

        return VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            Text(category.title)
                .font(GramgramTypography.sectionLabel)
                .foregroundStyle(GramgramPalette.secondaryLabel)

            LazyVGrid(columns: gridColumns, spacing: GramgramSpacing.xxs) {
                ForEach(entries) { entry in
                    emojiButtonCell(entry)
                }
            }
        }
    }

    private func searchResultsSection(for query: String) -> some View {
        let matches = AppleEmojiCatalog.search(query: query, remoteMatches: remoteEmojiMatches)
        return VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            HStack {
                Text(matches.isEmpty ? "No Emoji Matches" : "Matching Emojis (\(matches.count))")
                    .font(GramgramTypography.sectionLabel)
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Spacer()

                Button {
                    onSwitchToGifTabWithQuery(query)
                } label: {
                    Label("Search @gif for “\(query)”", systemImage: "photo.badge.play")
                        .font(GramgramTypography.sectionLabel)
                        .foregroundStyle(iMessageBlue)
                }
                .buttonStyle(.plain)
            }

            if matches.isEmpty {
                ContentUnavailableView(
                    "No Matching Emoji",
                    systemImage: "face.smiling",
                    description: Text("Try another keyword or convert “\(query)” directly into a live @gif animation.")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, GramgramSpacing.lg)
            } else {
                LazyVGrid(columns: gridColumns, spacing: GramgramSpacing.xxs) {
                    ForEach(matches) { entry in
                        emojiButtonCell(entry)
                    }
                }
            }
        }
    }

    private func emojiButtonCell(_ entry: AppleEmojiEntry) -> some View {
        let isHovered = hoveredEntry?.emoji == entry.emoji
        let isSelectedForGif = activeGifEmoji == entry.emoji

        return Button {
            AppleEmojiCatalog.recordEmojiUse(entry.emoji)
            recentEmojis = AppleEmojiCatalog.loadFrequentlyUsed()

            if isEmojiToGifModeActive {
                triggerEmojiToGif(entry)
            } else {
                actions.onInsertEmojiText(entry.emoji)
            }
        } label: {
            Text(entry.emoji)
                .font(.system(size: 24))
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            isSelectedForGif
                                ? iMessageBlue.opacity(0.18)
                                : (isHovered ? Color.primary.opacity(0.08) : .clear)
                        )
                )
        }
        .buttonStyle(TactilePressButtonStyle())
        .onHover { hovering in
            if hovering {
                hoveredEntry = entry
            } else if hoveredEntry?.emoji == entry.emoji {
                hoveredEntry = nil
            }
        }
        .contextMenu {
            Button("Insert \(entry.emoji)") {
                AppleEmojiCatalog.recordEmojiUse(entry.emoji)
                recentEmojis = AppleEmojiCatalog.loadFrequentlyUsed()
                actions.onInsertEmojiText(entry.emoji)
            }

            Button("Convert \(entry.emoji) → Live GIFs (@gif)", systemImage: "photo.badge.play") {
                AppleEmojiCatalog.recordEmojiUse(entry.emoji)
                recentEmojis = AppleEmojiCatalog.loadFrequentlyUsed()
                triggerEmojiToGif(entry)
            }

            Button("Send Oversized Animated \(entry.emoji)", systemImage: "sparkles") {
                AppleEmojiCatalog.recordEmojiUse(entry.emoji)
                recentEmojis = AppleEmojiCatalog.loadFrequentlyUsed()
                Task {
                    await actions.sendAnimatedEmoji(entry.emoji)
                    onAfterSendMedia()
                }
            }

            Divider()

            Button("Find Stickers for \(entry.emoji)", systemImage: "sparkles.rectangle.stack") {
                onSwitchToStickersForEmoji(entry.emoji)
            }
        }
        .accessibilityLabel("\(entry.emoji), \(entry.name)")
    }

    // MARK: - Bottom Hover & Quick Emoji -> GIF Action Bar

    private var bottomInspectorFooter: some View {
        let target = hoveredEntry
            ?? activeGifEmoji.flatMap { AppleEmojiCatalog.metadata(for: $0) }
            ?? AppleEmojiCatalog.metadata(for: "🔥")

        return HStack(spacing: GramgramSpacing.xs) {
            if let target {
                Text(target.emoji)
                    .font(.system(size: 20))

                VStack(alignment: .leading, spacing: 0) {
                    Text(target.name.capitalized)
                        .font(GramgramTypography.controlLabel)
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)
                    Text(isEmojiToGifModeActive
                        ? "Emoji → GIF active: click any emoji for live GIFs"
                        : "Right-click any emoji or tap →GIF")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    triggerEmojiToGif(target)
                } label: {
                    Label("\(target.emoji) → GIF", systemImage: "photo.badge.play")
                        .font(GramgramTypography.sectionLabel)
                        .padding(.horizontal, GramgramSpacing.xs)
                        .padding(.vertical, GramgramSpacing.xxs)
                        .background(
                            Capsule().fill(iMessageBlue.opacity(0.14))
                        )
                        .foregroundStyle(iMessageBlue)
                }
                .buttonStyle(TactilePressButtonStyle())
                .help("Convert \(target.emoji) into matching live @gif animations")
            }
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, GramgramSpacing.xs)
        .background(GramgramPalette.windowBackground)
    }

    // MARK: - Live Emoji -> GIF Lookup

    private func triggerEmojiToGif(_ entry: AppleEmojiEntry) {
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            activeGifEmoji = entry.emoji
            activeGifEmojiName = entry.name.capitalized
        }
    }

    private func runEmojiToGifLookup(for emoji: String) async {
        isLoadingEmojiGifs = true
        emojiGifInlineResults = []
        emojiGifSavedMatches = []

        let allSaved = await actions.loadSavedAnimations()
        let inlineItems = await actions.searchInlineGifs(emoji)
        guard !Task.isCancelled, activeGifEmoji == emoji else { return }

        let metaKeywords = AppleEmojiCatalog.metadata(for: emoji)?.keywords ?? []
        let filteredSaved = allSaved.filter { anim in
            let lowerName = anim.fileName.lowercased()
            if lowerName.contains(emoji) { return true }
            return metaKeywords.contains { kw in !kw.isEmpty && lowerName.contains(kw.lowercased()) }
        }

        emojiGifSavedMatches = filteredSaved
        emojiGifInlineResults = inlineItems
        isLoadingEmojiGifs = false
    }
}
