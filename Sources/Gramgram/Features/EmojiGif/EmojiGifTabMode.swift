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


}
