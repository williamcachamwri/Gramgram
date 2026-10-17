import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Native macOS Tahoe Apple Messages + Liquid Glass port of `tdesktop/Telegram/SourceFiles/boxes/send_files_box.cpp`
/// and `editor/` (`editor_crop.cpp`, `photo_editor_controls.cpp`, `editor_caption_bar.cpp`).
///
/// Supports:
/// - Compact Send Card mode (`Send Photo` / `Send N Photos` / `Send File`) with `16pt` rounded media previews,
///   floating `[⋯ | ✕]` Liquid Glass per-item pill (`Replace attachment`, `Edit Image`, `Hide with Spoiler`,
///   `Self-Destruct Timer`: `Off`, `View Once`, `3s`, `10s`, `30s`), and click-on-photo inline Crop & Rotate editor.
/// - Top-right `⋯` Liquid Glass options popover with `Add an animated effect` (`👍 👎 ❤️ 🔥 🎉 💩 🥰`),
///   `Pack into ZIP archive` (real `/usr/bin/ditto -c -k --sequesterRsrc` off `@MainActor`),
///   `Send without sound`, `Schedule message`, and `Hide with Spoiler`.
/// - Immediate staging into `~/Library/Caches/Gramgram/staged-uploads/` + Display P3 `CIContext` PNG export
///   wired to `store.sendPreparedMediaBatch(...)`.
public struct PreSendMediaEditorSheet: View {
    private enum CropCorner: CaseIterable {
        case topLeading
        case topTrailing
        case bottomLeading
        case bottomTrailing
    }

    private struct EditableAttachmentItem: Identifiable {
        let id: UUID
        var originalURL: URL
        var stagedURL: URL
        var adjustments: MediaItemAdjustments
        var hasSpoiler: Bool
        /// `nil` = Off, `0` = View Once, `> 0` = timer seconds (`3`, `10`, `30`).
        var selfDestructSeconds: Int?
        var baseImage: NSImage?
        var renderedPreviewImage: NSImage?
        var rawPixelSize: CGSize
        var byteSize: Int64

        var isRasterImage: Bool {
            MediaEditorGeometry.isRasterImageFile(stagedURL) && baseImage != nil
        }
    }

    private static let effectEmojis: [String] = ["👍", "👎", "❤️", "🔥", "🎉", "💩", "🥰"]

    private static let quickCaptionEmojis: [String] = [
        "😀", "😂", "🥰", "😎", "🤔", "😭", "🔥", "❤️",
        "👍", "👎", "🎉", "✨", "🙏", "💯", "👀", "🤝",
        "🚀", "💡", "📸", "✅", "⭐", "🥳", "🫶", "🫡"
    ]

    @Bindable public var store: GramgramStore
    public let payload: MediaEditPayload

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var items: [EditableAttachmentItem] = []
    @State private var didInitializeItems: Bool = false
    @State private var editingItemIndex: Int?
    @State private var dragStartCropRect: CGRect?

    @State private var sendAsDocument: Bool = false
    @State private var sendWithoutSound: Bool = false
    @State private var isScheduling: Bool = false
    @State private var scheduledDate: Date = Date().addingTimeInterval(3_600)
    @State private var selectedEffectEmoji: String?

    @State private var captionText: String
    @FocusState private var isCaptionFocused: Bool

    @State private var isHeaderOptionsPresented: Bool = false
    @State private var isEmojiPopoverPresented: Bool = false
    @State private var isPackingZip: Bool = false
    @State private var isUploading: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, payload: MediaEditPayload) {
        self.store = store
        self.payload = payload
        self._captionText = State(initialValue: payload.initialCaption)
    }

    public init(
        store: GramgramStore,
        chatId: Int64,
        fileURLs: [URL],
        initialCaption: String = "",
        replyToMessageId: Int64? = nil
    ) {
        self.init(
            store: store,
            payload: MediaEditPayload(
                chatId: chatId,
                fileURLs: fileURLs,
                initialCaption: initialCaption,
                replyToMessageId: replyToMessageId
            )
        )
    }

    private var hasAnyRasterImage: Bool {
        items.contains(where: \.isRasterImage)
    }

    private var allItemsAreRasterImages: Bool {
        items.isEmpty == false && items.allSatisfy(\.isRasterImage)
    }

    private var allRasterItemsHaveSpoiler: Bool {
        let rasters = items.filter(\.isRasterImage)
        return rasters.isEmpty == false && rasters.allSatisfy(\.hasSpoiler)
    }

    private var headerTitle: String {
        let count = items.count
        if sendAsDocument || !allItemsAreRasterImages {
            return count <= 1 ? "Send File" : "Send \(count) Files"
        }
        return count <= 1 ? "Send Photo" : "Send \(count) Photos"
    }

    public var body: some View {
        Group {
            if let editIndex = editingItemIndex, items.indices.contains(editIndex) {
                cropAndRotateEditorView(for: editIndex)
                    .frame(minWidth: 580, idealWidth: 640, minHeight: 540, idealHeight: 600)
            } else {
                compactSendCardView
                    .frame(minWidth: 420, idealWidth: 452, minHeight: 440)
            }
        }
        .onAppear {
            stageInitialItemsIfNeeded()
        }
    }

    // MARK: - 1. Default Compact Send Card Mode (Images 3, 4, 5)

    private var compactSendCardView: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.md) {
            compactHeaderBar

            mediaPreviewSection

            if hasAnyRasterImage {
                Toggle("Send as a document", isOn: $sendAsDocument)
                    .toggleStyle(.checkbox)
                    .font(GramgramTypography.bodyMessage)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                    .padding(.horizontal, GramgramSpacing.lg)
            }

            if isScheduling {
                scheduleRow
                    .padding(.horizontal, GramgramSpacing.lg)
            }

            captionSection
                .padding(.horizontal, GramgramSpacing.lg)

            if let errorMessage {
                Text(errorMessage)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.destructive)
                    .padding(.horizontal, GramgramSpacing.lg)
            }

            bottomActionBar
        }
        .padding(.vertical, GramgramSpacing.md)
    }

    private var compactHeaderBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: GramgramSpacing.xs) {
                        Text(headerTitle)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(GramgramPalette.primaryLabel)

                        if let effect = selectedEffectEmoji {
                            Button {
                                selectedEffectEmoji = nil
                            } label: {
                                HStack(spacing: 3) {
                                    Text(effect)
                                        .font(.system(size: 13))
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(SubsystemTahoeStyle.messagesBlue.opacity(0.15), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Remove Animated Effect")
                        }

                        if sendWithoutSound {
                            Label("Silent", systemImage: "bell.slash.fill")
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                    }
                }

                Spacer()

                if isPackingZip {
                    ProgressView()
                        .controlSize(.small)
                }

                Button {
                    isHeaderOptionsPresented.toggle()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .focusEffectDisabled()
                .help("Send Options")
                .accessibilityLabel("Send Options")
                .popover(isPresented: $isHeaderOptionsPresented, arrowEdge: .bottom) {
                    headerOptionsPopoverContent
                }
            }
            .padding(.horizontal, GramgramSpacing.lg)
        }
    }

    // MARK: - Top-Right `⋯` Options Popover + Animated Effect Pill (Image 4)

    private var headerOptionsPopoverContent: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            if isPrivateDirectHumanChat {
                VStack(spacing: GramgramSpacing.xs) {
                    Text("Add an animated effect")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                    HStack(spacing: 6) {
                        ForEach(Self.effectEmojis, id: \.self) { emoji in
                            let isSelected = selectedEffectEmoji == emoji
                            Button {
                                selectedEffectEmoji = isSelected ? nil : emoji
                                isHeaderOptionsPresented = false
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 21))
                                    .frame(width: 32, height: 32)
                                    .background(
                                        Circle()
                                            .fill(isSelected ? SubsystemTahoeStyle.messagesBlue.opacity(0.22) : Color.clear)
                                    )
                                    .overlay {
                                        if isSelected {
                                            Circle()
                                                .strokeBorder(SubsystemTahoeStyle.messagesBlue, lineWidth: 1.5)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.vertical, GramgramSpacing.xs)
                .frame(maxWidth: .infinity)
                .subsystemGroupCard(cornerRadius: 14)
            }

            VStack(alignment: .leading, spacing: 2) {
                popoverMenuRow(
                    title: "Pack into ZIP archive",
                    systemImage: "archivebox",
                    isDisabled: items.isEmpty || isPackingZip
                ) {
                    isHeaderOptionsPresented = false
                    packAttachmentsIntoZip()
                }

                popoverMenuRow(
                    title: "Send without sound",
                    systemImage: sendWithoutSound ? "bell.slash.fill" : "bell.slash",
                    isChecked: sendWithoutSound
                ) {
                    sendWithoutSound.toggle()
                    isHeaderOptionsPresented = false
                }

                popoverMenuRow(
                    title: "Schedule message",
                    systemImage: "calendar",
                    isChecked: isScheduling
                ) {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isScheduling.toggle()
                        if isScheduling && scheduledDate <= Date().addingTimeInterval(60) {
                            scheduledDate = Date().addingTimeInterval(3_600)
                        }
                    }
                    isHeaderOptionsPresented = false
                }

                if hasAnyRasterImage && !sendAsDocument {
                    Divider()
                        .padding(.vertical, 4)

                    popoverMenuRow(
                        title: allRasterItemsHaveSpoiler ? "Remove Spoiler" : "Hide with Spoiler",
                        systemImage: "eye.slash",
                        isChecked: allRasterItemsHaveSpoiler
                    ) {
                        let nextValue = !allRasterItemsHaveSpoiler
                        for idx in items.indices where items[idx].isRasterImage {
                            items[idx].hasSpoiler = nextValue
                        }
                        isHeaderOptionsPresented = false
                    }
                }
            }
        }
        .padding(GramgramSpacing.sm)
        .frame(width: 280)
    }


}
