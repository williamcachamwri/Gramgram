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


}
