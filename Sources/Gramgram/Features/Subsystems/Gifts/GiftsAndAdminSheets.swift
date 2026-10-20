import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - 1. Send a Gift & Gift Telegram Premium Sheet (Image 5 — 1:1 Apple Messages Liquid Glass)

public struct SendGiftCatalogSheetView: View {
    @Bindable public var store: GramgramStore
    public let recipientUserId: Int64

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Namespace private var filterPillNamespace

    @State private var gifts: [CatalogStarGiftOption] = []
    @State private var premiumTiers: [PremiumGiftTierOption] = []
    @State private var isLoading: Bool = true
    @State private var showLimitedOnly: Bool = false
    @State private var selectedGiftForConfirm: CatalogStarGiftOption?
    @State private var giftPersonalNote: String = ""
    @State private var hideSenderName: Bool = false
    @State private var payForCollectibleUpgrade: Bool = false
    @State private var isSending: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, recipientUserId: Int64) {
        self.store = store
        self.recipientUserId = recipientUserId
    }

    private var recipientName: String {
        store.usersById[recipientUserId]?.fullName
            ?? store.dialogs.first(where: { $0.peerId == recipientUserId })?.title
            ?? "Friend"
    }

    private var recipientAvatarFileId: Int32? {
        store.usersById[recipientUserId]?.avatarFileId
            ?? store.dialogs.first(where: { $0.peerId == recipientUserId })?.avatarFileId
    }


}
