import AppKit
import SwiftUI

/// Native macOS Tahoe Apple Messages–styled Emoji, Emoji → GIF, GIFs, and Stickers popover (`368 × 444pt`)
/// featuring 3 segmented modes, a one-click **`→GIF`** live conversion toggle (`@gif` inline engine + Saved GIFs),
/// oversized Animated Telegram Emojis, System Character Palette launcher (`NSApp.orderFrontCharacterPalette(nil)`),
/// and real TDLib Sticker Sets.
public struct EmojiGifStickerPopoverView: View {
    public let actions: EmojiGifStudioActions
    public let closesAfterSendingMedia: Bool
    public let onDismiss: (() -> Void)?

    @State private var selectedTab: EmojiGifTabMode
    @State private var searchQuery: String = ""
    @State private var isEmojiToGifModeActive: Bool = false
    @FocusState private var isSearchFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Primary initializer binding directly to `GramgramStore` for live TDLib Emoji, Emoji → GIF, Saved GIFs, and Stickers.
    public init(
        store: GramgramStore,
        initialTab: EmojiGifTabMode = .emoji,
        closesAfterSendingMedia: Bool = true,
        onInsertEmojiOverride: ((String) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.actions = .live(store: store, onInsertEmojiOverride: onInsertEmojiOverride)
        self._selectedTab = State(initialValue: initialTab)
        self.closesAfterSendingMedia = closesAfterSendingMedia
        self.onDismiss = onDismiss
    }

    /// Custom actions initializer for standalone or custom composer integrations.
    public init(
        actions: EmojiGifStudioActions,
        initialTab: EmojiGifTabMode = .emoji,
        closesAfterSendingMedia: Bool = true,
        onDismiss: (() -> Void)? = nil
    ) {
        self.actions = actions
        self._selectedTab = State(initialValue: initialTab)
        self.closesAfterSendingMedia = closesAfterSendingMedia
        self.onDismiss = onDismiss
    }

    private var iMessageBlue: Color {
        colorScheme == .dark
            ? Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)
            : Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0)
    }

    private var searchPillBackground: Color {
        colorScheme == .dark
            ? Color(red: 38.0 / 255.0, green: 38.0 / 255.0, blue: 41.0 / 255.0)
            : Color(red: 233.0 / 255.0, green: 233.0 / 255.0, blue: 235.0 / 255.0)
    }

    private var searchPrompt: String {
        switch selectedTab {
        case .emoji:
            isEmojiToGifModeActive ? "Search emoji to convert → GIF" : "Search"
        case .gifs:
            "Search @gif or emoji"
        case .stickers:
            "Search stickers"
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            popoverHeaderChrome
            Divider().opacity(0.5)

            Group {
                switch selectedTab {
                case .emoji:
                    EmojiGridPanelView(
                        searchQuery: searchQuery,
                        isEmojiToGifModeActive: isEmojiToGifModeActive,
                        actions: actions,
                        onSwitchToGifTabWithQuery: { query in
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                selectedTab = .gifs
                                searchQuery = query
                            }
                        },
                        onSwitchToStickersForEmoji: { emoji in
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                selectedTab = .stickers
                                searchQuery = emoji
                            }
                        },
                        onAfterSendMedia: handleAfterSendMedia
                    )

                case .gifs:
                    GifStudioPanelView(
                        searchQuery: searchQuery,
                        actions: actions,
                        onSelectMoodQuery: { query in
                            searchQuery = query
                        },
                        onAfterSendGif: handleAfterSendMedia
                    )

                case .stickers:
                    StickerPackPanelView(
                        searchQuery: searchQuery,
                        actions: actions,
                        onAfterSendSticker: handleAfterSendMedia
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 368, height: 444)
        .background(GramgramPalette.windowBackground)
        .onKeyPress(.escape) {
            if !searchQuery.isEmpty {
                searchQuery = ""
                return .handled
            }
            onDismiss?()
            return .handled
        }
    }

    // MARK: - Clean Apple Messages Popover Header Chrome

    private var popoverHeaderChrome: some View {
        VStack(spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.xs) {
                Picker("Picker Mode", selection: $selectedTab) {
                    ForEach(EmojiGifTabMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if selectedTab == .emoji {
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            isEmojiToGifModeActive.toggle()
                        }
                    } label: {
                        HStack(spacing: GramgramSpacing.xxs) {
                            Image(systemName: "photo.badge.play")
                                .font(.system(size: 11, weight: .semibold))
                                .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: isEmojiToGifModeActive)
                            Text("→GIF")
                                .font(GramgramTypography.sectionLabel)
                        }
                        .padding(.horizontal, GramgramSpacing.xs)
                        .frame(height: 24)
                        .foregroundStyle(isEmojiToGifModeActive ? .white : GramgramPalette.primaryLabel)
                        .background(
                            Capsule().fill(
                                isEmojiToGifModeActive ? iMessageBlue : searchPillBackground
                            )
                        )
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .help("Toggle Emoji → GIF mode: clicking any emoji immediately expands matching live @gif animations")
                    .accessibilityLabel(isEmojiToGifModeActive ? "Disable Emoji to GIF mode" : "Enable Emoji to GIF mode")
                }
            }

            HStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                TextField(searchPrompt, text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(GramgramTypography.bodyMessage)
                    .focused($isSearchFocused)

                if !searchQuery.isEmpty {
                    Button("Clear Search", systemImage: "xmark.circle.fill") {
                        searchQuery = ""
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(searchPillBackground)
            )
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.top, GramgramSpacing.sm)
        .padding(.bottom, GramgramSpacing.xs)
    }

    private func handleAfterSendMedia() {
        if closesAfterSendingMedia {
            onDismiss?()
        }
    }
}
