import AppKit
import SwiftUI

/// Pure parsing helpers behind `:shortcode:` and single-emoji sticker suggestions
/// (`tdesktop` `EmojiSuggestions` / `StickersListWidget` emoji hints).
enum ComposerSuggestionParsing {
    /// Query typed after a trailing `:` (e.g. `:hear` → `hear`). The colon must start a word.
    static func shortcodeQuery(in text: String) -> String? {
        guard let colon = text.lastIndex(of: ":") else { return nil }
        let before = text[text.startIndex..<colon]
        if let last = before.last, !last.isWhitespace { return nil }
        let query = String(text[text.index(after: colon)...])
        guard query.count >= 2, query.count <= 24 else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_+-"))
        guard query.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return query.lowercased()
    }

    /// The draft is exactly one emoji (so matching stickers can be offered).
    static func singleEmoji(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 1, let scalar = trimmed.unicodeScalars.first else { return nil }
        let isEmoji = scalar.properties.isEmoji && (scalar.value > 0x238C || trimmed.unicodeScalars.count > 1)
        return isEmoji ? trimmed : nil
    }

    /// Replaces the trailing `:query` with `emoji`.
    static func replacingShortcode(in text: String, with emoji: String) -> String {
        guard let colon = text.lastIndex(of: ":") else { return text + emoji }
        return String(text[text.startIndex..<colon]) + emoji
    }
}

/// Horizontal emoji choices for `:shortcode`; `Tab` picks the first.
struct EmojiShortcodeStrip: View {
    let entries: [AppleEmojiEntry]
    let onPick: (AppleEmojiEntry) -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Button {
                        onPick(entry)
                    } label: {
                        HStack(spacing: 5) {
                            Text(entry.emoji)
                                .font(.system(size: 19))
                            Text(entry.name.lowercased())
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .lineLimit(1)
                            if index == 0 {
                                Text("⇥")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                            }
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .background(
                            Capsule().fill(index == 0 ? GramgramPalette.iMessageBlue.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .focusEffectDisabled()
                }
            }
            .padding(4)
        }
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}

/// Stickers matching the single emoji currently typed.
struct StickerSuggestionStrip: View {
    @Bindable var store: GramgramStore
    let stickers: [StickerItem]
    let onPick: (StickerItem) -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(stickers) { sticker in
                    SuggestionStickerCell(store: store, sticker: sticker) { onPick(sticker) }
                }
            }
            .padding(6)
        }
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 16),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}

private struct SuggestionStickerCell: View {
    @Bindable var store: GramgramStore
    let sticker: StickerItem
    let onPick: () -> Void

    @State private var isHovered = false

    var body: some View {
        let mainSlot = store.fileSlot(for: sticker.fileId)
        let thumbSlot = sticker.thumbnailFileId.map { store.fileSlot(for: $0) }
        let staticURL = sticker.format == .webp
            ? (mainSlot.localURL ?? thumbSlot?.localURL)
            : (thumbSlot?.localURL ?? mainSlot.localURL)

        Button(action: onPick) {
            ZStack {
                switch sticker.format {
                case .webp:
                    if let image = MinithumbnailImageDecoder.cachedImage(at: staticURL, maxPixelSize: 160)
                        ?? MinithumbnailImageDecoder.loadStaticImage(at: staticURL, maxPixelSize: 160) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .padding(3)
                    } else {
                        Text(sticker.emoji).font(.system(size: 26))
                    }
                case .tgs:
                    TgsAnimatedStickerView(
                        tgsFileURL: mainSlot.localURL,
                        fallbackThumbnailURL: thumbSlot?.localURL,
                        minithumbnailData: sticker.minithumbnail?.jpegData,
                        emoji: sticker.emoji
                    )
                    .padding(3)
                    .allowsHitTesting(false)
                case .webm:
                    WebmVideoStickerPlayerView(
                        minithumbnailData: sticker.minithumbnail?.jpegData,
                        emoji: sticker.emoji,
                        primarySlot: mainSlot,
                        secondarySlot: thumbSlot
                    )
                    .padding(3)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: 58, height: 58)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.09) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .onHover { hovering in
            if isHovered != hovering {
                withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
            }
        }
        .task(id: sticker.fileId) {
            if mainSlot.localURL == nil { store.downloadFile(fileId: sticker.fileId, priority: 22) }
            if let thumbId = sticker.thumbnailFileId, thumbSlot?.localURL == nil {
                store.downloadFile(fileId: thumbId, priority: 22)
            }
        }
    }
}
