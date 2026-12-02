import Foundation

/// Top-level segmented mode inside `EmojiGifStickerPopoverView`.
public enum EmojiGifTabMode: String, CaseIterable, Identifiable, Sendable {
    case emoji
    case gifs
    case stickers

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .emoji: "Emoji"
        case .gifs: "GIFs"
        case .stickers: "Stickers"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .emoji: "face.smiling"
        case .gifs: "photo.badge.play"
        case .stickers: "sparkles.rectangle.stack"
        }
    }
}

/// Bridge callbacks connecting `EmojiGifStickerPopoverView` (and its sub-panels) to `GramgramStore`
/// and real TDLib media/inline engines without coupling subviews to mock state.
@MainActor
public struct EmojiGifStudioActions {
    public var searchEmojisInTDLib: (String) async -> [String]
    public var sendAnimatedEmoji: (String) async -> Void
    public var onInsertEmojiText: (String) -> Void

    public var loadSavedAnimations: () async -> [AnimationAttachment]
    public var searchInlineGifs: (String) async -> [InlineGifResult]
    public var sendSavedAnimation: (AnimationAttachment) async -> Void
    public var sendInlineGif: (InlineGifResult) async -> Void
    public var addSavedAnimation: (Int32) async -> Void
    public var removeSavedAnimation: (Int32) async -> Void

    public var loadInstalledStickerSets: () async -> [StickerSetSummary]
    public var loadTrendingStickerSets: () async -> [StickerSetSummary]
    public var loadRecentStickers: () async -> [StickerItem]
    public var loadFavoriteStickers: () async -> [StickerItem]
    public var isFavoriteSticker: (StickerItem) -> Bool
    public var toggleFavoriteSticker: (StickerItem) async -> Void
    public var removeRecentSticker: (StickerItem) async -> Void
    public var clearRecentStickers: () async -> Void
    public var hydrateStickerSet: (Int64) async -> StickerSetSummary?
    public var searchStickersByEmoji: (String) async -> [StickerItem]
    public var sendSticker: (StickerItem) async -> Void
    public var openStickerSetPreview: (Int64) -> Void

    public var resolveFileSlot: (Int32) -> FileTransferSlot
    public var resolveTransferState: (Int32) -> TDFileTransferState?
    public var requestDownloadFile: (Int32, Int32) -> Void

    public init(
        searchEmojisInTDLib: @escaping (String) async -> [String],
        sendAnimatedEmoji: @escaping (String) async -> Void,
        onInsertEmojiText: @escaping (String) -> Void,
        loadSavedAnimations: @escaping () async -> [AnimationAttachment],
        searchInlineGifs: @escaping (String) async -> [InlineGifResult],
        sendSavedAnimation: @escaping (AnimationAttachment) async -> Void,
        sendInlineGif: @escaping (InlineGifResult) async -> Void,
        addSavedAnimation: @escaping (Int32) async -> Void = { _ in },
        removeSavedAnimation: @escaping (Int32) async -> Void = { _ in },
        loadInstalledStickerSets: @escaping () async -> [StickerSetSummary],
        loadTrendingStickerSets: @escaping () async -> [StickerSetSummary],
        loadRecentStickers: @escaping () async -> [StickerItem] = { [] },
        loadFavoriteStickers: @escaping () async -> [StickerItem] = { [] },
        isFavoriteSticker: @escaping (StickerItem) -> Bool = { _ in false },
        toggleFavoriteSticker: @escaping (StickerItem) async -> Void = { _ in },
        removeRecentSticker: @escaping (StickerItem) async -> Void = { _ in },
        clearRecentStickers: @escaping () async -> Void = {},
        hydrateStickerSet: @escaping (Int64) async -> StickerSetSummary?,
        searchStickersByEmoji: @escaping (String) async -> [StickerItem],
        sendSticker: @escaping (StickerItem) async -> Void,
        openStickerSetPreview: @escaping (Int64) -> Void = { _ in },
        resolveFileSlot: @escaping (Int32) -> FileTransferSlot = { FileTransferSlot(fileId: $0) },
        resolveTransferState: @escaping (Int32) -> TDFileTransferState?,
        requestDownloadFile: @escaping (Int32, Int32) -> Void
    ) {
        self.searchEmojisInTDLib = searchEmojisInTDLib
        self.sendAnimatedEmoji = sendAnimatedEmoji
        self.onInsertEmojiText = onInsertEmojiText
        self.loadSavedAnimations = loadSavedAnimations
        self.searchInlineGifs = searchInlineGifs
        self.sendSavedAnimation = sendSavedAnimation
        self.sendInlineGif = sendInlineGif
        self.addSavedAnimation = addSavedAnimation
        self.removeSavedAnimation = removeSavedAnimation
        self.loadInstalledStickerSets = loadInstalledStickerSets
        self.loadTrendingStickerSets = loadTrendingStickerSets
        self.loadRecentStickers = loadRecentStickers
        self.loadFavoriteStickers = loadFavoriteStickers
        self.isFavoriteSticker = isFavoriteSticker
        self.toggleFavoriteSticker = toggleFavoriteSticker
        self.removeRecentSticker = removeRecentSticker
        self.clearRecentStickers = clearRecentStickers
        self.hydrateStickerSet = hydrateStickerSet
        self.searchStickersByEmoji = searchStickersByEmoji
        self.sendSticker = sendSticker
        self.openStickerSetPreview = openStickerSetPreview
        self.resolveFileSlot = resolveFileSlot
        self.resolveTransferState = resolveTransferState
        self.requestDownloadFile = requestDownloadFile
    }

    /// Creates a real TDLib-backed `EmojiGifStudioActions` adapter directly bound to `GramgramStore`.
    public static func live(
        store: GramgramStore,
        onInsertEmojiOverride: ((String) -> Void)? = nil
    ) -> EmojiGifStudioActions {
        EmojiGifStudioActions(
            searchEmojisInTDLib: { text in
                await store.searchEmojis(text: text)
            },
            sendAnimatedEmoji: { emoji in
                _ = await store.getAnimatedEmoji(emoji: emoji)
                await store.sendAnimatedEmoji(emoji)
            },
            onInsertEmojiText: { emoji in
                store.recordEmojiUsage(emoji)
                if let onInsertEmojiOverride {
                    onInsertEmojiOverride(emoji)
                } else {
                    store.composerText += emoji
                }
            },
            loadSavedAnimations: {
                await store.getSavedAnimations()
            },
            searchInlineGifs: { query in
                await store.searchInlineGifs(queryOrEmoji: query)
            },
            sendSavedAnimation: { anim in
                await store.sendAnimation(
                    fileId: anim.fileId,
                    remoteFileId: anim.remoteFileId,
                    width: anim.width,
                    height: anim.height,
                    duration: anim.durationSeconds
                )
            },
            sendInlineGif: { gif in
                await store.sendInlineGif(gif)
            },
            addSavedAnimation: { fileId in
                await store.addSavedAnimation(fileId: fileId)
            },
            removeSavedAnimation: { fileId in
                await store.removeSavedAnimation(fileId: fileId)
            },
            loadInstalledStickerSets: {
                await store.getInstalledStickerSets()
            },
            loadTrendingStickerSets: {
                await store.getTrendingStickerSets()
            },
            loadRecentStickers: {
                await store.getRecentStickersList()
            },
            loadFavoriteStickers: {
                await store.getFavoriteStickersList()
            },
            isFavoriteSticker: { sticker in
                store.isFavoriteSticker(sticker)
            },
            toggleFavoriteSticker: { sticker in
                await store.toggleFavoriteSticker(sticker)
            },
            removeRecentSticker: { sticker in
                await store.removeRecentStickerItem(sticker)
            },
            clearRecentStickers: {
                await store.clearRecentStickersList()
            },
            hydrateStickerSet: { setId in
                await store.getStickerSet(setId: setId)
            },
            searchStickersByEmoji: { emoji in
                await store.searchStickers(emoji: emoji)
            },
            sendSticker: { sticker in
                await store.sendSticker(sticker)
            },
            openStickerSetPreview: { setId in
                if setId != 0 {
                    store.presentStickerSetPreview(setId: setId)
                }
            },
            resolveFileSlot: { fileId in
                store.fileSlot(for: fileId)
            },
            resolveTransferState: { fileId in
                let slot = store.fileSlot(for: fileId)
                return slot.state
            },
            requestDownloadFile: { fileId, priority in
                store.downloadFile(fileId: fileId, priority: priority)
            }
        )
    }
}
