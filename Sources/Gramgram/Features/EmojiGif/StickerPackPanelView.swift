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
        case recent
        case favorites
        case trending
        case pack(Int64)
    }

    @State private var recentStickers: [StickerItem] = []
    @State private var favoriteStickers: [StickerItem] = []
    @State private var installedSets: [StickerSetSummary] = []
    @State private var trendingSets: [StickerSetSummary] = []
    @State private var emojiMatchedStickers: [StickerItem] = []
    @State private var selectedPack: PackSelection? = .recent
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
                        } else if selectedPack == .recent {
                            recentAndFavoritesOverviewSection
                        } else if selectedPack == .favorites {
                            favoriteStickersSection
                        } else if selectedPack == .trending || (installedSets.isEmpty && recentStickers.isEmpty && favoriteStickers.isEmpty) {
                            trendingStickersSection
                        } else if case .pack(let setId) = selectedPack,
                                  let pack = installedSets.first(where: { $0.id == setId })
                        {
                            singleStickerSetSection(pack)
                        } else {
                            if !recentStickers.isEmpty {
                                recentStickersGridBlock
                            }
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
            let loadedRecents = await actions.loadRecentStickers()
            let loadedFavs = await actions.loadFavoriteStickers()
            recentStickers = loadedRecents
            favoriteStickers = loadedFavs
            let loadedInstalled = await actions.loadInstalledStickerSets()
            let loadedTrending = await actions.loadTrendingStickerSets()
            installedSets = loadedInstalled
            trendingSets = loadedTrending

            if !loadedRecents.isEmpty || !loadedFavs.isEmpty {
                selectedPack = .recent
            } else if let first = loadedInstalled.first {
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
                    selectedPack = .recent
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selectedPack == .recent ? iMessageBlue : GramgramPalette.secondaryLabel)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selectedPack == .recent ? iMessageBlue.opacity(0.14) : .clear)
                        )
                }
                .buttonStyle(.plain)
                .help("Recently Used Stickers")
                .accessibilityLabel("Recently Used Stickers")

                if !favoriteStickers.isEmpty {
                    Button {
                        selectedPack = .favorites
                    } label: {
                        Image(systemName: "star.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(selectedPack == .favorites ? Color.orange : GramgramPalette.secondaryLabel)
                            .frame(width: 32, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selectedPack == .favorites ? Color.orange.opacity(0.14) : .clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Favorite Stickers")
                    .accessibilityLabel("Favorite Stickers")
                }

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

    @ViewBuilder
    private var recentAndFavoritesOverviewSection: some View {
        if !favoriteStickers.isEmpty {
            favoriteStickersSection
        }
        if !recentStickers.isEmpty {
            recentStickersGridBlock
        }
        ForEach(installedSets.prefix(4)) { pack in
            singleStickerSetSection(pack)
        }
        if recentStickers.isEmpty && favoriteStickers.isEmpty && installedSets.isEmpty {
            trendingStickersSection
        }
    }

    private var recentStickersGridBlock: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("Recently Used")
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.primaryLabel)
                }

                Spacer()

                Button("Clear") {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        recentStickers.removeAll()
                    }
                    Task { await actions.clearRecentStickers() }
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: stickerGridColumns, spacing: GramgramSpacing.xs) {
                ForEach(recentStickers) { sticker in
                    stickerCell(sticker, isFromRecentSection: true)
                }
            }
        }
    }

    private var favoriteStickersSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            HStack(spacing: 5) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.orange)
                Text("Favorite Stickers")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Spacer()
                Text("\(favoriteStickers.count)")
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }

            LazyVGrid(columns: stickerGridColumns, spacing: GramgramSpacing.xs) {
                ForEach(favoriteStickers) { sticker in
                    stickerCell(sticker)
                }
            }
        }
    }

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

    private func stickerCell(_ sticker: StickerItem, isFromRecentSection: Bool = false) -> some View {
        let isFav = favoriteStickers.contains { $0.fileId == sticker.fileId } || actions.isFavoriteSticker(sticker)
        return AsyncStickerGridCellView(
            sticker: sticker,
            mainSlot: actions.resolveFileSlot(sticker.fileId),
            thumbSlot: sticker.thumbnailFileId.map { actions.resolveFileSlot($0) },
            isFavorite: isFav,
            isFromRecentSection: isFromRecentSection,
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
            },
            onToggleFavorite: {
                if isFav {
                    favoriteStickers.removeAll { $0.fileId == sticker.fileId }
                } else {
                    favoriteStickers.insert(sticker, at: 0)
                }
                Task { await actions.toggleFavoriteSticker(sticker) }
            },
            onRemoveFromRecent: isFromRecentSection ? {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    recentStickers.removeAll { $0.fileId == sticker.fileId }
                }
                Task { await actions.removeRecentSticker(sticker) }
            } : nil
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

private struct AsyncStickerGridCellView: View {
    let sticker: StickerItem
    let mainSlot: FileTransferSlot
    let thumbSlot: FileTransferSlot?
    let isFavorite: Bool
    let isFromRecentSection: Bool
    let onRequestDownload: (Int32, Int32) -> Void
    let onSend: () -> Void
    let onShowLoupe: () -> Void
    let onOpenPack: () -> Void
    let onToggleFavorite: () -> Void
    let onRemoveFromRecent: (() -> Void)?

    @State private var decodedImage: NSImage?
    @State private var decodedMini: NSImage?
    @State private var isHovered = false

    private var staticSourceURL: URL? {
        sticker.format == .webp
            ? (mainSlot.localURL ?? thumbSlot?.localURL)
            : (thumbSlot?.localURL ?? mainSlot.localURL)
    }

    var body: some View {
        Button {
            if NSEvent.modifierFlags.contains(.option) {
                onShowLoupe()
            } else {
                onSend()
            }
        } label: {
            ZStack {
                switch sticker.format {
                case .webp:
                    let warm = decodedImage ?? MinithumbnailImageDecoder.cachedImage(at: staticSourceURL, maxPixelSize: 192)
                    if let warm {
                        Image(nsImage: warm)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .padding(4)
                    } else if let mini = decodedMini ?? MinithumbnailImageDecoder.cachedBlurredDataImage(sticker.minithumbnail?.jpegData, radius: 7) {
                        Image(nsImage: mini)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(4)
                    } else {
                        Text(sticker.emoji.isEmpty ? "✦" : sticker.emoji)
                            .font(.system(size: 28))
                    }

                case .tgs:
                    TgsAnimatedStickerView(
                        tgsFileURL: mainSlot.localURL,
                        fallbackThumbnailURL: thumbSlot?.localURL,
                        minithumbnailData: sticker.minithumbnail?.jpegData,
                        emoji: sticker.emoji
                    )
                    .padding(4)
                    .allowsHitTesting(false)

                case .webm:
                    WebmVideoStickerPlayerView(
                        minithumbnailData: sticker.minithumbnail?.jpegData,
                        emoji: sticker.emoji,
                        primarySlot: mainSlot,
                        secondarySlot: thumbSlot
                    )
                    .padding(4)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: 72, height: 72)
            .scaleEffect(isHovered ? 1.06 : 1.0)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.085) : Color.primary.opacity(0.025))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .onHover { hovering in
            if isHovered != hovering {
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
        }
        .onDisappear {
            isHovered = false
            decodedImage = nil
            decodedMini = nil
        }
        .task(id: staticSourceURL ?? URL(fileURLWithPath: "/sticker-\(sticker.fileId)")) {
            if mainSlot.localURL == nil, sticker.fileId != 0 {
                onRequestDownload(sticker.fileId, 20)
            }
            if thumbSlot?.localURL == nil, let thumbID = sticker.thumbnailFileId, thumbID != 0 {
                onRequestDownload(thumbID, 22)
            }
            guard sticker.format == .webp else { return }
            if let staticSourceURL {
                guard MinithumbnailImageDecoder.cachedImage(at: staticSourceURL, maxPixelSize: 192) == nil else { return }
                let img = await MinithumbnailImageDecoder.decodeAsync(at: staticSourceURL, maxPixelSize: 192)
                guard !Task.isCancelled else { return }
                decodedImage = img
            } else if decodedMini == nil, let data = sticker.minithumbnail?.jpegData,
                      MinithumbnailImageDecoder.cachedDataImage(data) == nil
            {
                let mini = await MinithumbnailImageDecoder.decodeDataAsync(data)
                guard !Task.isCancelled else { return }
                decodedMini = mini
            }
        }
        .contextMenu {
            Button("Send Sticker", systemImage: "paperplane", action: onSend)
            Button(
                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: isFavorite ? "star.slash" : "star",
                action: onToggleFavorite
            )
            if let onRemoveFromRecent {
                Button("Remove from Recent", systemImage: "clock.badge.xmark", role: .destructive, action: onRemoveFromRecent)
            }
            Divider()
            Button("Enlarge Preview", systemImage: "arrow.up.left.and.arrow.down.right", action: onShowLoupe)
            if sticker.setId != 0 {
                Button("View Full Pack…", systemImage: "sparkles.rectangle.stack", action: onOpenPack)
            }
        }
        .accessibilityLabel(sticker.emoji.isEmpty ? "Send sticker" : "Send \(sticker.emoji) sticker")
    }
}
