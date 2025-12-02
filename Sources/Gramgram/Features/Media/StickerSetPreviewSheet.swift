import AppKit
import SwiftUI

/// Native macOS 26 Liquid Glass Telegram Sticker Pack Preview & Install Sheet (`tdesktop/boxes/sticker_set_box.cpp` port).
///
/// Loads `store.getStickerSet(setId:)`, renders a 5-column animated/static sticker grid (click to send immediately),
/// features an enlarged **`220 × 220pt` Floating Liquid Glass Sticker Preview Loupe** on hold/hover-hold/right-click,
/// and provides a `.glassProminent` **Add / Remove Pack** action (`store.changeStickerSet`).
public struct StickerSetPreviewSheet: View {
    @Bindable public var store: GramgramStore
    public let setId: Int64
    public let onDismiss: (() -> Void)?

    @State private var stickerSet: StickerSetSummary?
    @State private var isLoading = true
    @State private var isTogglingInstall = false
    @State private var loupeSticker: StickerItem?

    private let columns = Array(repeating: GridItem(.flexible(minimum: 68, maximum: 84), spacing: 8), count: 5)

    public init(
        store: GramgramStore,
        setId: Int64,
        onDismiss: (() -> Void)? = nil
    ) {
        self.store = store
        self.setId = setId
        self.onDismiss = onDismiss
    }

    private func closeSheet() {
        if let onDismiss {
            onDismiss()
        } else {
            store.dismissStickerSetPreview()
        }
    }

    private var isCurrentlyInstalled: Bool {
        if let installedFlag = stickerSet?.isInstalled, installedFlag {
            return true
        }
        return store.installedStickerSets.contains { $0.id == setId }
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                sheetHeader
                Divider().opacity(0.5)

                if isLoading && stickerSet == nil {
                    VStack(spacing: GramgramSpacing.sm) {
                        ProgressView()
                        Text("Loading Sticker Pack…")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let pack = stickerSet {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: GramgramSpacing.xs) {
                            ForEach(pack.stickers) { sticker in
                                StickerPackSheetCell(
                                    store: store,
                                    sticker: sticker,
                                    onSend: {
                                        closeSheet()
                                        Task {
                                            await store.sendSticker(sticker)
                                        }
                                    },
                                    onShowLoupe: {
                                        loupeSticker = sticker
                                    }
                                )
                            }
                        }
                        .padding(GramgramSpacing.md)
                        .padding(.bottom, 64)
                    }
                    .overlay(alignment: .bottom) {
                        bottomInstallBar(for: pack)
                    }
                } else {
                    ContentUnavailableView(
                        "Sticker Pack Unavailable",
                        systemImage: "sparkles.rectangle.stack",
                        description: Text("This Telegram sticker pack could not be loaded.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .blur(radius: loupeSticker != nil ? 4 : 0)

            if let activeSticker = loupeSticker {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture {
                        loupeSticker = nil
                    }

                StickerLoupePreviewView(
                    sticker: activeSticker,
                    primarySlot: store.fileSlot(for: activeSticker.fileId),
                    secondarySlot: activeSticker.thumbnailFileId.map { store.fileSlot(for: $0) },
                    onSendSticker: {
                        Task {
                            await store.sendSticker(activeSticker)
                            closeSheet()
                        }
                    },
                    onOpenStickerPack: nil,
                    onDismiss: {
                        loupeSticker = nil
                    }
                )
            }
        }
        .frame(width: 444, height: 500)
        .background(GramgramPalette.windowBackground)
        .task(id: setId) {
            isLoading = true
            stickerSet = await store.getStickerSet(setId: setId)
            isLoading = false
        }
        .onKeyPress(.escape) {
            if loupeSticker != nil {
                loupeSticker = nil
                return .handled
            }
            closeSheet()
            return .handled
        }
    }

    // MARK: - Header & Floating Action Bar

    private var sheetHeader: some View {
        HStack(spacing: GramgramSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: GramgramSpacing.xs) {
                    Text(stickerSet?.title ?? "Sticker Pack")
                        .font(GramgramTypography.headerTitle)
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    if stickerSet?.isOfficial == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                }

                if let pack = stickerSet {
                    let total = max(pack.count, pack.stickers.count)
                    Text("\(total) \(total == 1 ? "sticker" : "stickers") · Click to send · Right-click to preview")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }

            Spacer()

            Button("Close Sticker Pack", systemImage: "xmark") {
                closeSheet()
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 28, height: 28)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.vertical, GramgramSpacing.sm)
    }

    private func bottomInstallBar(for pack: StickerSetSummary) -> some View {
        let installed = isCurrentlyInstalled
        let count = max(pack.count, pack.stickers.count)

        return GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack {
                if installed {
                    Button {
                        togglePackInstallation(targetInstalled: false)
                    } label: {
                        Label(
                            isTogglingInstall ? "Removing…" : "Remove Pack",
                            systemImage: "trash"
                        )
                        .font(GramgramTypography.controlLabel)
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                    .disabled(isTogglingInstall)
                } else {
                    Button {
                        togglePackInstallation(targetInstalled: true)
                    } label: {
                        Label(
                            isTogglingInstall ? "Adding…" : "Add \(count) Stickers",
                            systemImage: "plus.circle.fill"
                        )
                        .font(GramgramTypography.controlLabel)
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(GramgramPalette.iMessageBlue)
                    .disabled(isTogglingInstall)
                }
            }
            .padding(.vertical, GramgramSpacing.sm)
        }
        .frame(maxWidth: .infinity)
    }

    private func togglePackInstallation(targetInstalled: Bool) {
        isTogglingInstall = true
        Task {
            await store.changeStickerSet(setId: setId, isInstalled: targetInstalled)
            stickerSet?.isInstalled = targetInstalled
            isTogglingInstall = false
        }
    }
}

private struct StickerPackSheetCell: View {
    let store: GramgramStore
    let sticker: StickerItem
    let onSend: () -> Void
    let onShowLoupe: () -> Void

    @State private var decodedImage: NSImage?
    @State private var isHovered = false

    private var mainSlot: FileTransferSlot {
        store.fileSlot(for: sticker.fileId)
    }

    private var thumbSlot: FileTransferSlot? {
        sticker.thumbnailFileId.map { store.fileSlot(for: $0) }
    }

    private var staticURL: URL? {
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
            ZStack(alignment: .bottomTrailing) {
                switch sticker.format {
                case .webp:
                    let warm = decodedImage ?? MinithumbnailImageDecoder.cachedImage(at: staticURL, maxPixelSize: 192)
                    if let warm {
                        Image(nsImage: warm)
                            .resizable()
                            .interpolation(.high)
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

                if !sticker.emoji.isEmpty && isHovered {
                    Text(sticker.emoji)
                        .font(.system(size: 11))
                        .padding(2)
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
        }
        .task(id: staticURL ?? URL(fileURLWithPath: "/packcell-\(sticker.fileId)")) {
            if mainSlot.localURL == nil, sticker.fileId != 0 {
                store.downloadFile(fileId: sticker.fileId, priority: 18)
            }
            if thumbSlot?.localURL == nil, let thumbId = sticker.thumbnailFileId, thumbId != 0 {
                store.downloadFile(fileId: thumbId, priority: 22)
            }
            if sticker.format == .webp, let staticURL {
                guard MinithumbnailImageDecoder.cachedImage(at: staticURL, maxPixelSize: 192) == nil else { return }
                let img = await MinithumbnailImageDecoder.decodeAsync(at: staticURL, maxPixelSize: 192)
                guard !Task.isCancelled else { return }
                decodedImage = img
            }
        }
        .contextMenu {
            Button("Send Sticker", systemImage: "paperplane", action: onSend)
            Button("Enlarge Preview", systemImage: "arrow.up.left.and.arrow.down.right", action: onShowLoupe)
        }
        .accessibilityLabel(sticker.emoji.isEmpty ? "Sticker" : "Sticker \(sticker.emoji)")
    }
}
