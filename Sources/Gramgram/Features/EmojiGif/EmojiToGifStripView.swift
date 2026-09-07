import SwiftUI

/// Inline Native Emoji → GIF Studio drawer that converts any clicked, hovered, or right-clicked Apple emoji
/// (e.g. `😂`, `🔥`, `❤️`, `🎉`, `👍`, `😭`) into live looping TDLib `@gif` inline animations & saved GIFs,
/// plus one-click sending as an oversized Animated Telegram Emoji (`getAnimatedEmoji`).
public struct EmojiToGifStripView: View {
    public let emoji: String
    public let emojiName: String
    public let inlineResults: [InlineGifResult]
    public let savedMatches: [AnimationAttachment]
    public let isLoading: Bool
    public let resolveTransferState: (Int32) -> TDFileTransferState?
    public let onRequestDownload: (Int32) -> Void
    public let onSendInlineGif: (InlineGifResult) -> Void
    public let onSendSavedAnimation: (AnimationAttachment) -> Void
    public let onSendOversizedAnimatedEmoji: (String) -> Void
    public let onExpandFullGifTab: (String) -> Void
    public let onClose: () -> Void

    public init(
        emoji: String,
        emojiName: String,
        inlineResults: [InlineGifResult],
        savedMatches: [AnimationAttachment],
        isLoading: Bool,
        resolveTransferState: @escaping (Int32) -> TDFileTransferState?,
        onRequestDownload: @escaping (Int32) -> Void,
        onSendInlineGif: @escaping (InlineGifResult) -> Void,
        onSendSavedAnimation: @escaping (AnimationAttachment) -> Void,
        onSendOversizedAnimatedEmoji: @escaping (String) -> Void,
        onExpandFullGifTab: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.emoji = emoji
        self.emojiName = emojiName
        self.inlineResults = inlineResults
        self.savedMatches = savedMatches
        self.isLoading = isLoading
        self.resolveTransferState = resolveTransferState
        self.onRequestDownload = onRequestDownload
        self.onSendInlineGif = onSendInlineGif
        self.onSendSavedAnimation = onSendSavedAnimation
        self.onSendOversizedAnimatedEmoji = onSendOversizedAnimatedEmoji
        self.onExpandFullGifTab = onExpandFullGifTab
        self.onClose = onClose
    }


}
