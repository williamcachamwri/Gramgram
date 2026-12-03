import AppKit
import AVFoundation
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
        var videoDurationSeconds: Int = 0
        var byteSize: Int64

        var isRasterImage: Bool {
            MediaEditorGeometry.isRasterImageFile(stagedURL) && baseImage != nil && !isVideoFile
        }

        var isVideoFile: Bool {
            ["mp4", "mov", "m4v"].contains(stagedURL.pathExtension.lowercased())
        }

        var isEphemeralEligibleMedia: Bool {
            isRasterImage || isVideoFile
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
    @State private var sendInHighResolution: Bool = true
    @State private var groupAsAlbum: Bool = true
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

    private var hasAnyVideoFile: Bool {
        items.contains(where: \.isVideoFile)
    }

    private var hasAnySendableMedia: Bool {
        items.contains(where: \.isEphemeralEligibleMedia)
    }

    private var hasAnyEphemeralMedia: Bool {
        items.contains(where: \.isEphemeralEligibleMedia)
    }

    private var allItemsAreRasterImages: Bool {
        items.isEmpty == false && items.allSatisfy(\.isRasterImage)
    }

    private var allItemsAreVideoFiles: Bool {
        items.isEmpty == false && items.allSatisfy(\.isVideoFile)
    }

    private var allRasterItemsHaveSpoiler: Bool {
        let rasters = items.filter(\.isRasterImage)
        return rasters.isEmpty == false && rasters.allSatisfy(\.hasSpoiler)
    }

    private var headerTitle: String {
        let count = items.count
        if sendAsDocument || !hasAnySendableMedia {
            return count <= 1 ? "Send File" : "Send \(count) Files"
        }
        if allItemsAreVideoFiles {
            return count <= 1 ? "Send Video" : "Send \(count) Videos"
        }
        if allItemsAreRasterImages {
            return count <= 1 ? "Send Photo" : "Send \(count) Photos"
        }
        return "Send \(count) Media"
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

            quickMediaSendOptionsStrip
                .padding(.horizontal, GramgramSpacing.lg)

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

    @ViewBuilder
    private var quickMediaSendOptionsStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if hasAnySendableMedia {
                    Toggle(
                        isOn: Binding(
                            get: { !sendAsDocument },
                            set: { sendAsDocument = !$0 }
                        )
                    ) {
                        Text(allItemsAreVideoFiles ? "Send as Video" : (hasAnyVideoFile ? "Compress Media" : "Compress Images"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .toggleStyle(.checkbox)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                    .help("Uncheck to send uncompressed original files (Send as Document)")
                }

                if items.count >= 2 && !sendAsDocument {
                    Toggle(isOn: $groupAsAlbum) {
                        Text("Group as Album")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .toggleStyle(.checkbox)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                }

                Spacer(minLength: 4)

                if hasAnyRasterImage && !sendAsDocument {
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            sendInHighResolution.toggle()
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: sendInHighResolution ? "sparkles" : "photo")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(sendInHighResolution ? "HD 2560p" : "SD 1280p")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(sendInHighResolution ? .white : GramgramPalette.primaryLabel)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(sendInHighResolution ? SubsystemTahoeStyle.messagesBlue : Color.primary.opacity(0.08))
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Toggle High-Resolution (2560px) vs Standard (1280px) photo quality")
                }

                if hasAnyEphemeralMedia && !sendAsDocument {
                    let allSpoiled = items.filter(\.isEphemeralEligibleMedia).allSatisfy(\.hasSpoiler)
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            let nextVal = !allSpoiled
                            for idx in items.indices where items[idx].isEphemeralEligibleMedia {
                                items[idx].hasSpoiler = nextVal
                            }
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: allSpoiled ? "eye.slash.fill" : "eye.slash")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("Spoiler")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(allSpoiled ? .white : GramgramPalette.primaryLabel)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(allSpoiled ? SubsystemTahoeStyle.messagesBlue : Color.primary.opacity(0.08))
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Hide media behind a tap-to-reveal Spoiler blur")
                }
            }

            if sendAsDocument && hasAnyRasterImage {
                Text("Sending uncompressed original image file(s) with full EXIF & pixel resolution.")
                    .font(.system(size: 11))
                    .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
            }
        }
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

    private func popoverMenuRow(
        title: String,
        systemImage: String,
        isChecked: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: GramgramSpacing.sm) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .frame(width: 20)

                Text(title)
                    .font(GramgramTypography.bodyMessage)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                if isChecked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                }
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
    }

    // MARK: - Media Preview Cards + Per-Photo `[⋯ | ✕]` Liquid Glass Pill (Images 3 & 5)

    @ViewBuilder
    private var mediaPreviewSection: some View {
        if items.isEmpty {
            ContentUnavailableView(
                "No Media Selected",
                systemImage: "photo.on.rectangle.angled",
                description: Text("Click Add to attach photos or files.")
            )
            .frame(height: 200)
            .padding(.horizontal, GramgramSpacing.lg)
        } else if items.count == 1 {
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                attachmentPreviewCard(for: 0, maxCardHeight: 268)

                if items[0].isRasterImage && !sendAsDocument {
                    HStack(spacing: GramgramSpacing.xs) {
                        Text("Click on the photo to edit.")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)

                        if items[0].adjustments.hasGeometricTransforms {
                            Text("· Edited")
                                .font(GramgramTypography.captionMeta.weight(.semibold))
                                .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                        }
                    }
                }
            }
            .padding(.horizontal, GramgramSpacing.lg)
        } else {
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: GramgramSpacing.sm) {
                        ForEach(Array(items.indices), id: \.self) { idx in
                            attachmentPreviewCard(for: idx, maxCardHeight: 196)
                        }
                    }
                }
                .frame(maxHeight: 292)

                if hasAnyRasterImage && !sendAsDocument {
                    Text("Click on any photo to crop or rotate.")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }
            .padding(.horizontal, GramgramSpacing.lg)
        }
    }

    @ViewBuilder
    private func attachmentPreviewCard(for index: Int, maxCardHeight: CGFloat) -> some View {
        let item = items[index]
        ZStack(alignment: .topTrailing) {
            if item.isRasterImage && !sendAsDocument,
               let preview = item.renderedPreviewImage ?? item.baseImage {
                ZStack(alignment: .topLeading) {
                    Button {
                        openEditor(for: index)
                    } label: {
                        ZStack {
                            Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08)

                            Image(nsImage: preview)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: maxCardHeight)
                                .blur(radius: item.hasSpoiler ? 20 : 0)

                            if item.hasSpoiler {
                                spoilerShimmerOverlay
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 148, maxHeight: maxCardHeight)
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Click to crop or rotate")

                    if let destructLabel = selfDestructLabel(for: item.selfDestructSeconds) {
                        Label(destructLabel, systemImage: item.selfDestructSeconds == 0 ? "1.circle.fill" : "timer")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.56), in: Capsule())
                            .padding(10)
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                            lineWidth: 0.75
                        )
                }
            } else if item.isVideoFile && !sendAsDocument {
                ZStack(alignment: .topLeading) {
                    ZStack {
                        Color.black.opacity(0.84)

                        if let preview = item.renderedPreviewImage ?? item.baseImage {
                            Image(nsImage: preview)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: maxCardHeight)
                                .blur(radius: item.hasSpoiler ? 20 : 0)
                        }

                        if item.hasSpoiler {
                            spoilerShimmerOverlay
                        } else {
                            Circle()
                                .fill(.black.opacity(0.54))
                                .frame(width: 48, height: 48)
                                .overlay {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                        .offset(x: 1.5)
                                }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 148, maxHeight: maxCardHeight)

                    HStack(spacing: 6) {
                        Label(
                            item.videoDurationSeconds > 0
                                ? String(format: "%d:%02d", item.videoDurationSeconds / 60, item.videoDurationSeconds % 60)
                                : "Video",
                            systemImage: "video.fill"
                        )
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.58), in: Capsule())

                        if let destructLabel = selfDestructLabel(for: item.selfDestructSeconds) {
                            Label(destructLabel, systemImage: item.selfDestructSeconds == 0 ? "1.circle.fill" : "timer")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(.black.opacity(0.58), in: Capsule())
                        }
                    }
                    .padding(10)
                    .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                            lineWidth: 0.75
                        )
                }
            } else {
                documentPreviewRowCard(for: item)
            }

            floatingAttachmentControlsPill(for: index)
                .padding(10)
        }
    }

    private var spoilerShimmerOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial.opacity(0.72))

            TimelineView(.periodic(from: .now, by: 0.9)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    let cols = max(6, Int(size.width / 26))
                    let rows = max(4, Int(size.height / 24))
                    for r in 0..<rows {
                        for c in 0..<cols {
                            let seed = Double((r * 31 + c * 17) % 19)
                            let alpha = 0.16 + 0.34 * abs(sin(phase * 1.4 + seed))
                            let x = (CGFloat(c) + 0.5) * (size.width / CGFloat(cols))
                            let y = (CGFloat(r) + 0.5) * (size.height / CGFloat(rows))
                            let dotRect = CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)
                            context.fill(Path(ellipseIn: dotRect), with: .color(.white.opacity(alpha)))
                        }
                    }
                }
            }

            Label("Spoiler", systemImage: "eye.slash.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.black.opacity(0.55), in: Capsule())
        }
        .allowsHitTesting(false)
    }

    private func documentPreviewRowCard(for item: EditableAttachmentItem) -> some View {
        let ext = item.stagedURL.pathExtension.uppercased()
        let formattedSize = ByteCountFormatter.string(fromByteCount: max(item.byteSize, 0), countStyle: .file)
        let meta = ext.isEmpty ? formattedSize : "\(formattedSize) · \(ext)"

        return HStack(spacing: GramgramSpacing.md) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.stagedURL.path(percentEncoded: false)))
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.stagedURL.lastPathComponent)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Text(meta)
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)
            }

            Spacer(minLength: 68)
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.vertical, GramgramSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .subsystemGroupCard(cornerRadius: 16)
    }

    private func floatingAttachmentControlsPill(for index: Int) -> some View {
        let item = items[index]
        return HStack(spacing: 0) {
            Menu {
                Button {
                    replaceAttachment(at: index)
                } label: {
                    Label("Replace attachment", systemImage: "arrow.triangle.2.circlepath")
                }

                if item.isEphemeralEligibleMedia && !sendAsDocument {
                    if item.isRasterImage {
                        Button {
                            openEditor(for: index)
                        } label: {
                            Label("Edit Image", systemImage: "paintbrush.pointed")
                        }
                    }

                    Button {
                        items[index].hasSpoiler.toggle()
                    } label: {
                        Label(
                            item.hasSpoiler ? "Remove Spoiler" : "Hide with Spoiler",
                            systemImage: "eye.slash"
                        )
                    }

                    if isPrivateDirectHumanChat {
                        Menu {
                            selfDestructMenuButton(title: "Off", seconds: nil, index: index)
                            Divider()
                            selfDestructMenuButton(title: "View Once", seconds: 0, index: index)
                            selfDestructMenuButton(title: "3s", seconds: 3, index: index)
                            selfDestructMenuButton(title: "5s", seconds: 5, index: index)
                            selfDestructMenuButton(title: "10s", seconds: 10, index: index)
                            selfDestructMenuButton(title: "30s", seconds: 30, index: index)
                            selfDestructMenuButton(title: "1m", seconds: 60, index: index)
                        } label: {
                            Label("Self-Destruct Timer", systemImage: "timer")
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .help("Attachment Options")

            Rectangle()
                .fill(.white.opacity(0.22))
                .frame(width: 0.75, height: 14)

            Button {
                removeAttachment(at: index)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Remove Attachment")
        }
        .padding(.horizontal, 2)
        .background(.black.opacity(0.56), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
        }
    }

    private func selfDestructMenuButton(title: String, seconds: Int?, index: Int) -> some View {
        let isSelected = items.indices.contains(index) && items[index].selfDestructSeconds == seconds
        return Button {
            guard items.indices.contains(index) else { return }
            items[index].selfDestructSeconds = seconds
        } label: {
            if isSelected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func selfDestructLabel(for seconds: Int?) -> String? {
        guard let seconds else { return nil }
        return seconds == 0 ? "View Once" : "\(seconds)s"
    }

    // MARK: - Schedule Row, Caption Input + Emoji Popover, and Bottom Bar (Image 3)

    private var scheduleRow: some View {
        HStack(spacing: GramgramSpacing.sm) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(SubsystemTahoeStyle.messagesBlue)

            DatePicker(
                "Schedule",
                selection: $scheduledDate,
                in: Date().addingTimeInterval(60)...,
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
            .datePickerStyle(.compact)

            Spacer()

            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    isScheduling = false
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
            .buttonStyle(.plain)
            .help("Clear Schedule")
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, 8)
        .subsystemGroupCard(cornerRadius: 12)
    }

    private var captionSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Caption")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isCaptionFocused ? SubsystemTahoeStyle.messagesBlue : GramgramPalette.secondaryLabel)

            HStack(alignment: .bottom, spacing: GramgramSpacing.xs) {
                TextField("Add a caption…", text: $captionText, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.plain)
                    .font(GramgramTypography.bodyMessage)
                    .focused($isCaptionFocused)

                Button {
                    isEmojiPopoverPresented.toggle()
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(
                            isEmojiPopoverPresented
                                ? SubsystemTahoeStyle.messagesBlue
                                : GramgramPalette.secondaryLabel
                        )
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Insert Emoji")
                .accessibilityLabel("Insert Emoji")
                .popover(isPresented: $isEmojiPopoverPresented, arrowEdge: .top) {
                    captionEmojiPopoverContent
                }
            }
            .padding(.bottom, 6)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(
                        isCaptionFocused
                            ? SubsystemTahoeStyle.messagesBlue
                            : (colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14))
                    )
                    .frame(height: isCaptionFocused ? 1.5 : 1.0)
            }
        }
    }

    private var captionEmojiPopoverContent: some View {
        let columns = Array(repeating: GridItem(.fixed(32), spacing: 4), count: 8)
        return VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            Text("Emoji")
                .font(GramgramTypography.captionMeta)
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .padding(.horizontal, 4)

            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Self.quickCaptionEmojis, id: \.self) { emoji in
                    Button {
                        captionText += emoji
                    } label: {
                        Text(emoji)
                            .font(.system(size: 20))
                            .frame(width: 32, height: 32)
                            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(GramgramSpacing.sm)
    }

    private var isPrivateDirectHumanChat: Bool {
        store.dialogsById[payload.chatId]?.kind == .direct
    }

    private var activeBatchSelfDestructSeconds: Int? {
        items.first(where: \.isEphemeralEligibleMedia)?.selfDestructSeconds
    }

    private func applyBatchSelfDestruct(_ seconds: Int?) {
        if seconds != nil {
            isScheduling = false
        }
        for i in items.indices where items[i].isEphemeralEligibleMedia {
            items[i].selfDestructSeconds = seconds
        }
    }

    private var bottomActionBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                Button("Add") {
                    openAddAttachmentsPanel()
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .disabled(isUploading || isPackingZip)

                if isPrivateDirectHumanChat && hasAnyEphemeralMedia && !sendAsDocument {
                    Menu {
                        Button {
                            applyBatchSelfDestruct(nil)
                        } label: {
                            Label("Do Not Auto-Delete", systemImage: activeBatchSelfDestructSeconds == nil ? "checkmark" : "photo")
                        }
                        Divider()
                        Button {
                            applyBatchSelfDestruct(0)
                        } label: {
                            Label("View Once", systemImage: activeBatchSelfDestructSeconds == 0 ? "checkmark" : "1.circle")
                        }
                        Button {
                            applyBatchSelfDestruct(3)
                        } label: {
                            Label("3 Seconds", systemImage: activeBatchSelfDestructSeconds == 3 ? "checkmark" : "timer")
                        }
                        Button {
                            applyBatchSelfDestruct(5)
                        } label: {
                            Label("5 Seconds", systemImage: activeBatchSelfDestructSeconds == 5 ? "checkmark" : "timer")
                        }
                        Button {
                            applyBatchSelfDestruct(10)
                        } label: {
                            Label("10 Seconds", systemImage: activeBatchSelfDestructSeconds == 10 ? "checkmark" : "timer")
                        }
                        Button {
                            applyBatchSelfDestruct(30)
                        } label: {
                            Label("30 Seconds", systemImage: activeBatchSelfDestructSeconds == 30 ? "checkmark" : "timer")
                        }
                        Button {
                            applyBatchSelfDestruct(60)
                        } label: {
                            Label("1 Minute", systemImage: activeBatchSelfDestructSeconds == 60 ? "checkmark" : "timer")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: activeBatchSelfDestructSeconds == nil ? "timer" : "flame.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text(selfDestructLabel(for: activeBatchSelfDestructSeconds) ?? "Timer")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(activeBatchSelfDestructSeconds != nil ? SubsystemTahoeStyle.messagesBlue : GramgramPalette.primaryLabel)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .help("Self-Destruct Timer")
                }

                Spacer()

                if isUploading {
                    ProgressView()
                        .controlSize(.small)
                }

                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.cancelAction)
                .disabled(isUploading)

                Button(isScheduling ? "Schedule" : "Send") {
                    commitSend()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(isUploading || isPackingZip || items.isEmpty || captionText.count > 1024)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.top, 2)
        }
    }

    // MARK: - 2. Inline Crop & Rotate Editor Mode (`editor_crop.cpp`)

    private func cropAndRotateEditorView(for index: Int) -> some View {
        let item = items[index]
        let orientedSize = MediaEditorGeometry.orientedImageSize(
            for: item.rawPixelSize.width > 0 ? item.rawPixelSize : CGSize(width: 800, height: 600),
            quarterTurnsClockwise: item.adjustments.quarterTurnsClockwise
        )

        return VStack(spacing: 0) {
            GlassEffectContainer(spacing: GramgramSpacing.sm) {
                HStack(spacing: GramgramSpacing.sm) {
                    Button {
                        finishEditingImage(at: index)
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                            .font(GramgramTypography.controlLabel)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)

                    Spacer()

                    VStack(spacing: 1) {
                        Text("Edit Image")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Text("\(Int(orientedSize.width)) × \(Int(orientedSize.height)) px")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }

                    Spacer()

                    if item.adjustments.hasGeometricTransforms {
                        Button("Reset") {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                items[index].adjustments = MediaItemAdjustments()
                            }
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                    }

                    Button("Done") {
                        finishEditingImage(at: index)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                }
                .padding(.horizontal, GramgramSpacing.lg)
                .padding(.vertical, GramgramSpacing.sm)
            }

            Divider().opacity(0.45)

            ZStack {
                Color.black.opacity(0.20)

                if let nsImage = item.baseImage {
                    GeometryReader { proxy in
                        let stageRect = CGRect(origin: .zero, size: proxy.size)
                            .insetBy(dx: GramgramSpacing.xl, dy: GramgramSpacing.lg)
                        let fittedRect = MediaEditorGeometry.fittedImageRect(
                            orientedImageSize: orientedSize,
                            in: stageRect
                        )
                        let cropRect = MediaEditorGeometry.cropOverlayRect(
                            normalizedCropRect: item.adjustments.normalizedCropRect,
                            in: fittedRect
                        )

                        ZStack {
                            orientedPreviewImageView(
                                nsImage: nsImage,
                                adjustments: item.adjustments,
                                fittedRect: fittedRect
                            )

                            cropDimmingAndGridOverlay(fittedRect: fittedRect, cropRect: cropRect)

                            ForEach(CropCorner.allCases, id: \.self) { corner in
                                cropCornerHandle(
                                    corner: corner,
                                    itemIndex: index,
                                    orientedSize: orientedSize,
                                    fittedRect: fittedRect,
                                    cropRect: cropRect
                                )
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.45)

            GlassEffectContainer(spacing: GramgramSpacing.xs) {
                VStack(spacing: GramgramSpacing.sm) {
                    HStack(spacing: GramgramSpacing.xs) {
                        ForEach(MediaCropAspectRatio.allCases) { ratio in
                            let isSelected = item.adjustments.aspectRatio == ratio
                            Button {
                                selectAspectRatio(ratio, for: index, orientedSize: orientedSize)
                            } label: {
                                Text(ratio.title)
                                    .font(GramgramTypography.controlLabel)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .tint(isSelected ? SubsystemTahoeStyle.messagesBlue : nil)
                        }
                    }

                    HStack(spacing: GramgramSpacing.sm) {
                        Button {
                            rotateImage(at: index, deltaQuarterTurns: -1)
                        } label: {
                            Label("Rotate Left", systemImage: "rotate.left")
                                .font(GramgramTypography.controlLabel)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)

                        Button {
                            rotateImage(at: index, deltaQuarterTurns: 1)
                        } label: {
                            Label("Rotate Right", systemImage: "rotate.right")
                                .font(GramgramTypography.controlLabel)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)

                        Button {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                items[index].adjustments.isFlippedHorizontally.toggle()
                            }
                        } label: {
                            Label("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                .font(GramgramTypography.controlLabel)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                    }
                }
                .padding(.horizontal, GramgramSpacing.lg)
                .padding(.vertical, GramgramSpacing.md)
            }
        }
    }

    private func orientedPreviewImageView(
        nsImage: NSImage,
        adjustments: MediaItemAdjustments,
        fittedRect: CGRect
    ) -> some View {
        let turns = adjustments.quarterTurnsClockwise
        let drawWidth = (turns % 2 == 1) ? fittedRect.height : fittedRect.width
        let drawHeight = (turns % 2 == 1) ? fittedRect.width : fittedRect.height

        return Image(nsImage: nsImage)
            .resizable()
            .interpolation(.high)
            .frame(width: drawWidth, height: drawHeight)
            .scaleEffect(x: adjustments.isFlippedHorizontally ? -1.0 : 1.0, y: 1.0)
            .rotationEffect(.degrees(Double(turns * 90)))
            .position(x: fittedRect.midX, y: fittedRect.midY)
    }

    private func cropDimmingAndGridOverlay(fittedRect: CGRect, cropRect: CGRect) -> some View {
        Canvas { context, _ in
            var maskPath = Path()
            maskPath.addRect(fittedRect)
            maskPath.addRect(cropRect)
            context.fill(maskPath, with: .color(Color.black.opacity(0.45)), style: FillStyle(eoFill: true))

            context.stroke(
                Path(cropRect),
                with: .color(Color.white.opacity(0.92)),
                lineWidth: 1.5
            )

            var gridPath = Path()
            for step in 1...2 {
                let fraction = CGFloat(step) / 3.0
                let x = cropRect.minX + cropRect.width * fraction
                gridPath.move(to: CGPoint(x: x, y: cropRect.minY))
                gridPath.addLine(to: CGPoint(x: x, y: cropRect.maxY))

                let y = cropRect.minY + cropRect.height * fraction
                gridPath.move(to: CGPoint(x: cropRect.minX, y: y))
                gridPath.addLine(to: CGPoint(x: cropRect.maxX, y: y))
            }
            context.stroke(gridPath, with: .color(Color.white.opacity(0.32)), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }

    private func cropCornerHandle(
        corner: CropCorner,
        itemIndex: Int,
        orientedSize: CGSize,
        fittedRect: CGRect,
        cropRect: CGRect
    ) -> some View {
        let position: CGPoint = switch corner {
        case .topLeading: CGPoint(x: cropRect.minX, y: cropRect.minY)
        case .topTrailing: CGPoint(x: cropRect.maxX, y: cropRect.minY)
        case .bottomLeading: CGPoint(x: cropRect.minX, y: cropRect.maxY)
        case .bottomTrailing: CGPoint(x: cropRect.maxX, y: cropRect.maxY)
        }

        return Circle()
            .fill(Color.white)
            .frame(width: 14, height: 14)
            .overlay {
                Circle().strokeBorder(SubsystemTahoeStyle.messagesBlue, lineWidth: 2)
            }
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .position(position)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard items.indices.contains(itemIndex),
                              fittedRect.width > 1,
                              fittedRect.height > 1
                        else {
                            return
                        }
                        if dragStartCropRect == nil {
                            dragStartCropRect = items[itemIndex].adjustments.normalizedCropRect
                        }
                        guard let base = dragStartCropRect else { return }
                        let dx = value.translation.width / fittedRect.width
                        let dy = value.translation.height / fittedRect.height
                        applyCornerDelta(
                            corner: corner,
                            itemIndex: itemIndex,
                            orientedSize: orientedSize,
                            base: base,
                            dx: dx,
                            dy: dy
                        )
                    }
                    .onEnded { _ in
                        dragStartCropRect = nil
                    }
            )
    }

    private func applyCornerDelta(
        corner: CropCorner,
        itemIndex: Int,
        orientedSize: CGSize,
        base: CGRect,
        dx: CGFloat,
        dy: CGFloat
    ) {
        var minX = base.minX
        var maxX = base.maxX
        var minY = base.minY
        var maxY = base.maxY

        switch corner {
        case .topLeading:
            minX = min(base.maxX - 0.12, max(0.0, base.minX + dx))
            minY = min(base.maxY - 0.12, max(0.0, base.minY + dy))
        case .topTrailing:
            maxX = max(base.minX + 0.12, min(1.0, base.maxX + dx))
            minY = min(base.maxY - 0.12, max(0.0, base.minY + dy))
        case .bottomLeading:
            minX = min(base.maxX - 0.12, max(0.0, base.minX + dx))
            maxY = max(base.minY + 0.12, min(1.0, base.maxY + dy))
        case .bottomTrailing:
            maxX = max(base.minX + 0.12, min(1.0, base.maxX + dx))
            maxY = max(base.minY + 0.12, min(1.0, base.maxY + dy))
        }

        let candidate = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        var updated = items[itemIndex].adjustments
        if updated.aspectRatio == .free {
            updated.normalizedCropRect = MediaEditorGeometry.clampedNormalizedRect(candidate)
        } else {
            updated.normalizedCropRect = MediaEditorGeometry.aspectConstrainedNormalizedRect(
                aspectRatio: updated.aspectRatio,
                orientedImageSize: orientedSize,
                around: candidate
            )
        }
        items[itemIndex].adjustments = updated
    }

    private func selectAspectRatio(_ ratio: MediaCropAspectRatio, for index: Int, orientedSize: CGSize) {
        guard items.indices.contains(index) else { return }
        var updated = items[index].adjustments
        updated.aspectRatio = ratio
        updated.normalizedCropRect = MediaEditorGeometry.aspectConstrainedNormalizedRect(
            aspectRatio: ratio,
            orientedImageSize: orientedSize,
            around: updated.normalizedCropRect
        )
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            items[index].adjustments = updated
        }
    }

    private func rotateImage(at index: Int, deltaQuarterTurns: Int) {
        guard items.indices.contains(index) else { return }
        var updated = items[index].adjustments
        updated.quarterTurnsClockwise = ((updated.quarterTurnsClockwise + deltaQuarterTurns) % 4 + 4) % 4
        let raw = items[index].rawPixelSize.width > 0 ? items[index].rawPixelSize : CGSize(width: 800, height: 600)
        let nextSize = MediaEditorGeometry.orientedImageSize(
            for: raw,
            quarterTurnsClockwise: updated.quarterTurnsClockwise
        )
        updated.normalizedCropRect = MediaEditorGeometry.aspectConstrainedNormalizedRect(
            aspectRatio: updated.aspectRatio,
            orientedImageSize: nextSize,
            around: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            items[index].adjustments = updated
        }
    }

    private func openEditor(for index: Int) {
        guard items.indices.contains(index), items[index].isRasterImage else { return }
        dragStartCropRect = nil
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            editingItemIndex = index
        }
    }

    private func finishEditingImage(at index: Int) {
        if items.indices.contains(index) {
            refreshRenderedPreview(at: index)
        }
        dragStartCropRect = nil
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            editingItemIndex = nil
        }
    }

    // MARK: - Staging, Add / Replace / Remove, ZIP Packaging & Send Execution

    private func stageInitialItemsIfNeeded() {
        guard !didInitializeItems else { return }
        didInitializeItems = true
        errorMessage = nil

        var built: [EditableAttachmentItem] = []
        for rawURL in payload.fileURLs {
            do {
                let entry = try buildEditableItem(from: rawURL)
                built.append(entry)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        items = built
        if !hasAnySendableMedia {
            sendAsDocument = true
        } else if store.composerSendWithSpoiler {
            for idx in items.indices where items[idx].isEphemeralEligibleMedia {
                items[idx].hasSpoiler = true
            }
        }
        hydrateVideoPreviewsAsync()
    }

    private func hydrateVideoPreviewsAsync() {
        let videoTargets = items.filter(\.isVideoFile).map { (id: $0.id, url: $0.stagedURL) }
        guard !videoTargets.isEmpty else { return }
        Task {
            for target in videoTargets {
                let asset = AVURLAsset(url: target.url)
                var durSec = 0
                if let cmDur = try? await asset.load(.duration) {
                    let s = CMTimeGetSeconds(cmDur)
                    if s.isFinite && s > 0 {
                        durSec = max(1, Int(s.rounded()))
                    }
                }
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 960, height: 960)
                if let cgRes = try? await gen.image(at: CMTime(seconds: 0.1, preferredTimescale: 600)) {
                    let cg = cgRes.image
                    let nsImg = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    await MainActor.run {
                        if let idx = items.firstIndex(where: { $0.id == target.id }) {
                            items[idx].baseImage = nsImg
                            items[idx].renderedPreviewImage = nsImg
                            items[idx].rawPixelSize = CGSize(width: cg.width, height: cg.height)
                            items[idx].videoDurationSeconds = durSec
                        }
                    }
                }
            }
        }
    }

    private func buildEditableItem(from rawURL: URL) throws -> EditableAttachmentItem {
        let staged = try MediaEditorGeometry.stageReadableMediaFile(rawURL)
        let byteSize = (try? staged.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        let ext = staged.pathExtension.lowercased()

        var baseImage: NSImage?
        var pixelSize: CGSize = .zero
        let videoDuration: Int = 0

        if ["mp4", "mov", "m4v"].contains(ext) {
            baseImage = NSWorkspace.shared.icon(forFile: staged.path(percentEncoded: false))
        } else if MediaEditorGeometry.isRasterImageFile(staged),
                  let loaded = NSImage(contentsOf: staged) {
            baseImage = loaded
            if let src = CGImageSourceCreateWithURL(staged as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
               let h = props[kCGImagePropertyPixelHeight] as? CGFloat {
                pixelSize = CGSize(width: w, height: h)
            } else {
                pixelSize = loaded.size
            }
        }

        return EditableAttachmentItem(
            id: UUID(),
            originalURL: rawURL,
            stagedURL: staged,
            adjustments: MediaItemAdjustments(),
            hasSpoiler: false,
            selfDestructSeconds: nil,
            baseImage: baseImage,
            renderedPreviewImage: baseImage,
            rawPixelSize: pixelSize,
            videoDurationSeconds: videoDuration,
            byteSize: byteSize
        )
    }

    private func refreshRenderedPreview(at index: Int) {
        guard items.indices.contains(index) else { return }
        let item = items[index]
        guard item.isRasterImage else { return }
        if !item.adjustments.hasGeometricTransforms {
            items[index].renderedPreviewImage = item.baseImage
            return
        }
        if let cg = MediaEditorGeometry.renderPreviewCGImage(from: item.stagedURL, adjustments: item.adjustments) {
            items[index].renderedPreviewImage = NSImage(
                cgImage: cg,
                size: NSSize(width: cg.width, height: cg.height)
            )
        }
    }

    private func openAddAttachmentsPanel() {
        let panel = NSOpenPanel()
        panel.title = "Add Attachments"
        panel.prompt = "Add"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.item]

        guard panel.runModal() == .OK, panel.urls.isEmpty == false else { return }
        errorMessage = nil
        for pickedURL in panel.urls {
            do {
                let entry = try buildEditableItem(from: pickedURL)
                items.append(entry)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        if !hasAnySendableMedia {
            sendAsDocument = true
        }
    }

    private func replaceAttachment(at index: Int) {
        guard items.indices.contains(index) else { return }
        let panel = NSOpenPanel()
        panel.title = "Replace Attachment"
        panel.prompt = "Replace"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.item]

        guard panel.runModal() == .OK, let replacementURL = panel.url else { return }
        errorMessage = nil
        do {
            var replaced = try buildEditableItem(from: replacementURL)
            replaced.hasSpoiler = items[index].hasSpoiler && replaced.isEphemeralEligibleMedia
            replaced.selfDestructSeconds = replaced.isEphemeralEligibleMedia ? items[index].selfDestructSeconds : nil
            items[index] = replaced
            if !hasAnySendableMedia {
                sendAsDocument = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeAttachment(at index: Int) {
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
        if items.isEmpty {
            dismiss()
        } else if !hasAnySendableMedia {
            sendAsDocument = true
        }
    }

    private func packAttachmentsIntoZip() {
        guard !isPackingZip, items.isEmpty == false else { return }
        isPackingZip = true
        errorMessage = nil
        let sourceURLs = items.map(\.stagedURL)

        Task {
            do {
                let zipURL = try await MediaEditorGeometry.packFilesIntoZipArchive(sourceURLs)
                let zipItem = try buildEditableItem(from: zipURL)
                items = [zipItem]
                sendAsDocument = true
                editingItemIndex = nil
                isPackingZip = false
            } catch {
                errorMessage = error.localizedDescription
                isPackingZip = false
            }
        }
    }

    private func commitSend() {
        guard !isUploading, !isPackingZip, items.isEmpty == false else { return }
        errorMessage = nil
        isUploading = true

        let trimmedCaption = captionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let forceDocument = sendAsDocument
        let useHD = sendInHighResolution
        let useAlbum = groupAsAlbum
        let silent = sendWithoutSound
        let scheduleTarget: Date? = isScheduling ? scheduledDate : nil
        let effect = selectedEffectEmoji
        let snapshotItems = items

        Task {
            do {
                var preparedBatch: [PreparedMediaSendItem] = []
                preparedBatch.reserveCapacity(snapshotItems.count)

                for entry in snapshotItems {
                    let itemAsDocument = forceDocument || (!entry.isRasterImage && !entry.isVideoFile)
                    let finalURL: URL
                    if entry.isRasterImage && !itemAsDocument && entry.adjustments.hasGeometricTransforms {
                        finalURL = try MediaEditorGeometry.renderAdjustedImageIfNeeded(
                            sourceURL: entry.stagedURL,
                            adjustments: entry.adjustments,
                            compressAsJPEG: false
                        )
                    } else {
                        finalURL = try MediaEditorGeometry.stageReadableMediaFile(entry.stagedURL)
                    }

                    let finalPath = finalURL.path(percentEncoded: false)
                    guard finalPath.isEmpty == false,
                          FileManager.default.isReadableFile(atPath: finalPath)
                    else {
                        throw MediaStagingError.unreadableSource(entry.originalURL.lastPathComponent)
                    }

                    preparedBatch.append(
                        PreparedMediaSendItem(
                            url: finalURL,
                            sendAsDocument: itemAsDocument,
                            sendInHighResolution: useHD,
                            groupAsAlbum: useAlbum,
                            hasSpoiler: !itemAsDocument && entry.hasSpoiler,
                            selfDestructSeconds: !itemAsDocument ? entry.selfDestructSeconds : nil
                        )
                    )
                }

                try await store.sendPreparedMediaBatch(
                    preparedBatch,
                    chatId: payload.chatId,
                    caption: trimmedCaption,
                    disableNotification: silent,
                    scheduleDate: scheduleTarget,
                    effectEmoji: effect,
                    replyToMessageId: payload.replyToMessageId
                )

                store.composerSendWithSpoiler = false
                isUploading = false
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isUploading = false
            }
        }
    }
}
