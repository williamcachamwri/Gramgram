import AppKit
import SwiftUI

/// Real Telegram Stickers tab displaying Installed Sticker Sets (`getInstalledStickerSets`),
/// Trending Sticker Sets (`getTrendingStickerSets`), and live Emoji-Matched Stickers (`searchStickers`),
/// featuring an enlarged **`220 × 220pt` Floating Glass Sticker Preview Loupe** on hover-hold / right-click
/// and one-click `"View Pack…"` (`store.presentStickerSetPreview`).
public struct StickerPackPanelView: View {
    public let searchQuery: String
    public let actions: EmojiGifStudioActions
    public let onAfterSendSticker: () -> Void

    private enum PackSelection: Hashable {
        case trending
        case pack(Int64)
    }

    @State private var installedSets: [StickerSetSummary] = []
    @State private var trendingSets: [StickerSetSummary] = []
    @State private var emojiMatchedStickers: [StickerItem] = []
    @State private var selectedPack: PackSelection?
    @State private var loupeSticker: StickerItem?
    @State private var isLoading = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let stickerGridColumns = Array(repeating: GridItem(.flexible(minimum: 68, maximum: 88), spacing: 8), count: 4)

    public init(
        searchQuery: String,
        actions: EmojiGifStudioActions,
        onAfterSendSticker: @escaping () -> Void
    ) {
        self.searchQuery = searchQuery
        self.actions = actions
        self.onAfterSendSticker = onAfterSendSticker
    }

    private var iMessageBlue: Color {
        colorScheme == .dark
            ? Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)
            : Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0)
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                packSelectorRail
                Divider().opacity(0.5)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: GramgramSpacing.md) {
                        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            emojiOrKeywordSearchSection(query: trimmed)
                        } else if selectedPack == .trending || installedSets.isEmpty {
                            trendingStickersSection
                        } else if case .pack(let setId) = selectedPack,
                                  let pack = installedSets.first(where: { $0.id == setId })
                        {
                            singleStickerSetSection(pack)
                        } else {
                            ForEach(installedSets) { pack in
                                singleStickerSetSection(pack)
                            }
                        }
                    }
                    .padding(GramgramSpacing.sm)
                }
            }
            .blur(radius: loupeSticker != nil ? 3 : 0)

            if let activeLoupe = loupeSticker {
                Color.black.opacity(0.24)
                    .ignoresSafeArea()
                    .onTapGesture {
                        loupeSticker = nil
                    }

                StickerLoupePreviewView(
                    sticker: activeLoupe,
                    primarySlot: actions.resolveFileSlot(activeLoupe.fileId),
                    secondarySlot: activeLoupe.thumbnailFileId.map { actions.resolveFileSlot($0) },
                    onSendSticker: {
                        Task {
                            await actions.sendSticker(activeLoupe)
                            onAfterSendSticker()
                        }
                    },
                    onOpenStickerPack: activeLoupe.setId != 0 ? {
                        let targetSet = activeLoupe.setId
                        loupeSticker = nil
                        actions.openStickerSetPreview(targetSet)
                    } : nil,
                    onDismiss: {
                        loupeSticker = nil
                    }
                )
            }
        }
        .task {
            isLoading = true
            let loadedInstalled = await actions.loadInstalledStickerSets()
            let loadedTrending = await actions.loadTrendingStickerSets()
            installedSets = loadedInstalled
            trendingSets = loadedTrending
            if let first = loadedInstalled.first {
                selectedPack = .pack(first.id)
                await hydrateSetIfNeeded(setId: first.id)
            } else {
                selectedPack = .trending
            }
            isLoading = false
        }
        .task(id: searchQuery) {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                emojiMatchedStickers = []
                return
            }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            emojiMatchedStickers = await actions.searchStickersByEmoji(trimmed)
        }
    }

    // MARK: - Pack Strip

    private var packSelectorRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: GramgramSpacing.xs) {
                Button {
                    selectedPack = .trending
                } label: {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selectedPack == .trending ? iMessageBlue : GramgramPalette.secondaryLabel)
                        .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: selectedPack == .trending)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selectedPack == .trending ? iMessageBlue.opacity(0.14) : .clear)
                        )
                }
                .buttonStyle(.plain)
                .help("Trending Stickers")
                .accessibilityLabel("Trending Stickers")

                ForEach(installedSets) { pack in
                    let isSelected = selectedPack == .pack(pack.id)
                    let iconFileId = pack.thumbnailFileId ?? pack.stickers.first?.thumbnailFileId ?? pack.stickers.first?.fileId
                    let slot = iconFileId.map { actions.resolveFileSlot($0) }
                    Button {
                        selectedPack = .pack(pack.id)
                        Task {
                            await hydrateSetIfNeeded(setId: pack.id)
                        }
                    } label: {
                        AsyncPackThumbnailView(
                            fileID: iconFileId,
                            slot: slot,
                            fallbackGlyph: pack.stickers.first?.emoji ?? String(pack.title.prefix(1)).uppercased(),
                            onRequestDownload: { id in actions.requestDownloadFile(id, 8) }
                        )
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? iMessageBlue.opacity(0.16) : .clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(pack.title)
                    .accessibilityLabel(pack.title)
                }
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, GramgramSpacing.xxs)
        }
    }

    // MARK: - Sections

    private func singleStickerSetSection(_ pack: StickerSetSummary) -> some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            HStack {
                Button {
                    actions.openStickerSetPreview(pack.id)
                } label: {
                    HStack(spacing: GramgramSpacing.xxs) {
                        Text(pack.title)
                            .font(GramgramTypography.rowTitle)
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                }
                .buttonStyle(.plain)

                Spacer()
                Text("\(max(pack.count, pack.stickers.count))")
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }

            if pack.stickers.isEmpty {
                HStack(spacing: GramgramSpacing.xs) {
                    ProgressView().controlSize(.small)
                    Text("Loading stickers…")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity, minHeight: 96)
                .task(id: pack.id) {
                    await hydrateSetIfNeeded(setId: pack.id)
                }
            } else {
                LazyVGrid(columns: stickerGridColumns, spacing: GramgramSpacing.xs) {
                    ForEach(pack.stickers) { sticker in
                        stickerCell(sticker)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var trendingStickersSection: some View {
        if isLoading && trendingSets.isEmpty {
            HStack(spacing: GramgramSpacing.xs) {
                ProgressView().controlSize(.small)
                Text("Loading Trending Stickers…")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, minHeight: 200)
        } else if trendingSets.isEmpty {
            ContentUnavailableView(
                "No Sticker Packs Loaded",
                systemImage: "sparkles.rectangle.stack",
                description: Text("Installed and trending Telegram sticker packs appear here once connected.")
            )
            .frame(maxWidth: .infinity, minHeight: 220)
        } else {
            ForEach(trendingSets) { set in
                VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                    HStack {
                        Text(set.title)
                            .font(GramgramTypography.rowTitle)
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Spacer()
                        Button("View Pack") {
                            actions.openStickerSetPreview(set.id)
                        }
                        .font(GramgramTypography.sectionLabel)
                        .foregroundStyle(iMessageBlue)
                        .buttonStyle(.plain)
                    }

                    LazyVGrid(columns: stickerGridColumns, spacing: GramgramSpacing.xs) {
                        ForEach(set.stickers.prefix(8)) { sticker in
                            stickerCell(sticker)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func emojiOrKeywordSearchSection(query: String) -> some View {
        let matchingPacks = (installedSets + trendingSets).filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.name.localizedCaseInsensitiveContains(query)
        }

        if !emojiMatchedStickers.isEmpty {
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                Text("Stickers for “\(query)”")
                    .font(GramgramTypography.sectionLabel)
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                LazyVGrid(columns: stickerGridColumns, spacing: GramgramSpacing.xs) {
                    ForEach(emojiMatchedStickers) { sticker in
                        stickerCell(sticker)
                    }
                }
            }
        }

        ForEach(matchingPacks) { pack in
            singleStickerSetSection(pack)
        }

        if emojiMatchedStickers.isEmpty && matchingPacks.isEmpty {
            ContentUnavailableView(
                "No Stickers Found",
                systemImage: "sparkles.rectangle.stack",
                description: Text("Try searching an emoji like 🔥, 😂, or ❤️ to find matching stickers.")
            )
            .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    private func stickerCell(_ sticker: StickerItem) -> some View {
        AsyncStickerGridCellView(
            sticker: sticker,
            mainSlot: actions.resolveFileSlot(sticker.fileId),
            thumbSlot: sticker.thumbnailFileId.map { actions.resolveFileSlot($0) },
            onRequestDownload: { fileId, priority in
                actions.requestDownloadFile(fileId, priority)
            },
            onSend: {
                onAfterSendSticker()
                Task {
                    await actions.sendSticker(sticker)
                }
            },
            onShowLoupe: {
                loupeSticker = sticker
            },
            onOpenPack: {
                if sticker.setId != 0 {
                    actions.openStickerSetPreview(sticker.setId)
                }
            }
        )
    }

    private func hydrateSetIfNeeded(setId: Int64) async {
        guard let idx = installedSets.firstIndex(where: { $0.id == setId }),
              installedSets[idx].stickers.isEmpty
        else {
            return
        }
        if let full = await actions.hydrateStickerSet(setId) {
            installedSets[idx] = full
        }
    }
}

// MARK: - Off-MainActor Decoded Sticker Grid Cell & Pack Icon

private struct AsyncPackThumbnailView: View {
    let fileID: Int32?
    let slot: FileTransferSlot?
    let fallbackGlyph: String
    let onRequestDownload: (Int32) -> Void

    @State private var decodedIcon: NSImage?

    var body: some View {
        let activeURL = slot?.localURL
        let warm = decodedIcon ?? MinithumbnailImageDecoder.cachedImage(at: activeURL, maxPixelSize: 64)
        Group {
            if let warm {
                Image(nsImage: warm)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(4)
            } else {
                Text(fallbackGlyph)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
            }
        }
        .task(id: activeURL ?? URL(fileURLWithPath: "/pack-\(fileID ?? 0)")) {
            if let activeURL {
                decodedIcon = await MinithumbnailImageDecoder.decodeAsync(at: activeURL, maxPixelSize: 64)
            } else if let fileID, fileID > 0 {
                onRequestDownload(fileID)
            }
        }
    }
}

