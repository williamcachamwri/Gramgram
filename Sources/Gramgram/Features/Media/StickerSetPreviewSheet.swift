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


}
