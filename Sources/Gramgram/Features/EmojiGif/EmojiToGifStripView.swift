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

    public var body: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.xs) {
                Text(emoji)
                    .font(.system(size: 18))

                VStack(alignment: .leading, spacing: 0) {
                    Text("\(emoji) → Live GIFs")
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Text(emojiName)
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }

                Spacer(minLength: GramgramSpacing.xxs)

                Button {
                    onSendOversizedAnimatedEmoji(emoji)
                } label: {
                    Label("Animated \(emoji)", systemImage: "sparkles")
                        .font(GramgramTypography.sectionLabel)
                        .padding(.horizontal, GramgramSpacing.xs)
                        .padding(.vertical, GramgramSpacing.xxs)
                        .background(
                            Capsule().fill(GramgramPalette.accent.opacity(0.14))
                        )
                        .foregroundStyle(GramgramPalette.accent)
                }
                .buttonStyle(TactilePressButtonStyle())
                .help("Send as oversized Animated Telegram Emoji")

                Button {
                    onExpandFullGifTab(emoji)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Open all \(emoji) GIFs in GIF Studio")

                Button("Close Emoji to GIF Drawer", systemImage: "xmark") {
                    onClose()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .frame(width: 24, height: 24)
                .buttonStyle(.plain)
            }

            if isLoading && inlineResults.isEmpty && savedMatches.isEmpty {
                HStack(spacing: GramgramSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Searching @gif for \(emoji)…")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity, minHeight: 88)
            } else if inlineResults.isEmpty && savedMatches.isEmpty {
                HStack(spacing: GramgramSpacing.xs) {
                    Image(systemName: "photo.badge.play")
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                    Text("No live @gif animations returned for \(emoji) yet.")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity, minHeight: 72)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: GramgramSpacing.xs) {
                        ForEach(savedMatches) { anim in
                            savedAnimationCell(anim)
                        }
                        ForEach(inlineResults) { result in
                            inlineResultCell(result)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 96)
            }
        }
        .padding(GramgramSpacing.sm)
        .gramgramContentCard(cornerRadius: 10)
    }


}
