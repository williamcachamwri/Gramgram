import AppKit
import SwiftUI

/// Rich-text formatting action supported by the visual composer toolbar & macOS shortcuts (`1:1 tdesktop` `EditMenu`).
enum ComposerRichFormatKind: String, CaseIterable, Identifiable {
    case bold
    case italic
    case underline
    case strikethrough
    case monospace
    case spoiler
    case quote
    case expandableQuote
    case link

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .bold: return "bold"
        case .italic: return "italic"
        case .underline: return "underline"
        case .strikethrough: return "strikethrough"
        case .monospace: return "chevron.left.forwardslash.chevron.right"
        case .spoiler: return "eye.slash"
        case .quote: return "text.quote"
        case .expandableQuote: return "rectangle.compress.vertical"
        case .link: return "link"
        }
    }

    var tooltip: String {
        switch self {
        case .bold: return "Bold (⌘B)"
        case .italic: return "Italic (⌘I)"
        case .underline: return "Underline (⌘U)"
        case .strikethrough: return "Strikethrough (⌘⇧X)"
        case .monospace: return "Monospace (⌘⇧M)"
        case .spoiler: return "Spoiler (⌘⇧P)"
        case .quote: return "Blockquote (⌘⇧.)"
        case .expandableQuote: return "Expandable Quote"
        case .link: return "Insert Link (⌘K)"
        }
    }
}

/// Compact Apple Messages + `tdesktop` Liquid Glass formatting pill strip & `⌘K` link sheet shown above the composer.
struct ComposerFormatToolbarStrip: View {
    let onApplyFormat: (ComposerRichFormatKind) -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 3) {
            ForEach(ComposerRichFormatKind.allCases) { kind in
                Button {
                    onApplyFormat(kind)
                } label: {
                    Image(systemName: kind.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                        .frame(width: 28, height: 26)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help(kind.tooltip)

                if kind == .spoiler || kind == .expandableQuote {
                    Divider()
                        .frame(height: 14)
                        .padding(.horizontal, 2)
                }
            }

            Spacer(minLength: 4)

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Hide Formatting Bar")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}

/// Compact inline `⌘K` Link insertion card above the composer (`[Label](https://...)` -> `textEntityTypeTextUrl`).
struct ComposerInsertLinkCard: View {
    @Binding var linkLabel: String
    @Binding var linkURL: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link.badge.plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(GramgramPalette.iMessageBlue)

            TextField("Text", text: $linkLabel)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
                .frame(maxWidth: 160)

            TextField("https://example.com", text: $linkURL)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
                .onSubmit {
                    onConfirm()
                }

            Button("Insert") {
                onConfirm()
            }
            .buttonStyle(.glassProminent)
            .tint(GramgramPalette.iMessageBlue)
            .controlSize(.small)
            .disabled(linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button(action: onCancel) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 13),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}

/// `1:1 tdesktop` `LinkPreviewOptions` interactive composer banner (`Move Above / Below`, `Shrink / Enlarge Media`, URL selector, `✕` remove).
struct ComposerLinkPreviewBannerView: View {
    @Bindable var store: GramgramStore
    let state: ComposerLinkPreviewState

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let thumbId = (state.webPage?.photo?.bubbleDisplayVariant ?? state.webPage?.photo?.previewVariant)?.fileId
        let thumbSlot = thumbId.map { store.fileSlot(for: $0) }
        let thumbURL = thumbSlot?.localURL ?? store.fileURL(for: thumbId)
        let hasMedia = (state.webPage?.photo != nil)
        let effectiveLarge: Bool = switch state.mediaSizeMode {
        case .large: true
        case .small: false
        case .automatic: state.webPage?.hasLargeMedia ?? false
        }

        HStack(spacing: 8) {
            Capsule()
                .fill(GramgramPalette.iMessageBlue)
                .frame(width: 2.5, height: 30)

            if let thumbURL,
               let nsImg = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 80) ?? NSImage(contentsOf: thumbURL)
            {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: "globe")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .frame(width: 24, height: 24)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(
                        (state.webPage?.siteName.isEmpty == false)
                            ? state.webPage!.siteName
                            : (URL(string: state.selectedURL)?.host() ?? "Link Preview")
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .lineLimit(1)

                    if state.showAboveText {
                        Text("Above Text")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
                    }

                    if state.isLoading {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }

                Text(
                    (state.webPage?.title.isEmpty == false)
                        ? state.webPage!.title
                        : state.selectedURL
                )
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            // URL picker when composer text contains multiple links (`1:1 tdesktop`)
            if state.detectedURLs.count > 1 {
                Menu {
                    ForEach(state.detectedURLs, id: \.self) { urlStr in
                        Button {
                            guard var next = store.composerLinkPreview else { return }
                            next.selectedURL = urlStr
                            next.webPage = nil
                            next.isDisabled = false
                            store.composerLinkPreview = next
                            Task { await store.refreshComposerLinkPreview(for: store.composerText.isEmpty ? urlStr : store.composerText) }
                        } label: {
                            HStack {
                                Text(urlStr)
                                if urlStr == state.selectedURL {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "link")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("\(state.detectedURLs.count)")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 24)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Choose which link to preview")
            }

            // Move Preview Above / Below Message Text (`show_above_text`)
            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    store.composerLinkPreview?.showAboveText.toggle()
                }
            } label: {
                Image(systemName: state.showAboveText ? "arrow.down.square" : "arrow.up.square")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(state.showAboveText ? GramgramPalette.iMessageBlue : GramgramPalette.floatingChromeIcon(for: colorScheme))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .help(state.showAboveText ? "Move Preview Below Text" : "Move Preview Above Text")

            // Shrink / Enlarge Media (`force_small_media` / `force_large_media`)
            if hasMedia {
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        store.composerLinkPreview?.mediaSizeMode = effectiveLarge ? .small : .large
                    }
                } label: {
                    Image(systemName: effectiveLarge ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(state.mediaSizeMode != .automatic ? GramgramPalette.iMessageBlue : GramgramPalette.floatingChromeIcon(for: colorScheme))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .help(effectiveLarge ? "Shrink Preview Photo" : "Enlarge Preview Photo")
            }

            // Dismiss Link Preview (`is_disabled: true`)
            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.composerLinkPreview?.isDisabled = true
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13.5))
                    .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .help("Remove Link Preview")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 14),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}
