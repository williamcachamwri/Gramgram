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

    private var visibleGifts: [CatalogStarGiftOption] {
        showLimitedOnly ? gifts.filter(\.isLimited) : gifts
    }

    public var body: some View {
        VStack(spacing: 0) {
            topGlassHeader

            if let picked = selectedGiftForConfirm {
                giftSendConfirmationBody(for: picked)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        recipientHeroHeader

                        giftPremiumTiersSection

                        starGiftsGridSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 22)
                }
                .scrollContentBackground(.hidden)
                .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
            }
        }
        .frame(width: 446, height: 620)
        .task {
            let loaded = await store.fetchGiftCatalogAndPremiumOptions(for: recipientUserId)
            gifts = loaded.gifts
            premiumTiers = loaded.premiumTiers
            isLoading = false
        }
    }

    private var topGlassHeader: some View {
        HStack {
            Button {
                if selectedGiftForConfirm != nil {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        selectedGiftForConfirm = nil
                        errorMessage = nil
                    }
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: selectedGiftForConfirm != nil ? "chevron.left" : "xmark")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(TactilePressButtonStyle())
            .messagesCircularActionGlass()

            Spacer()

            Text(selectedGiftForConfirm != nil ? "Send Gift" : "Gifts")
                .font(.system(size: 15, weight: .semibold))

            Spacer()

            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(red: 1.0, green: 0.76, blue: 0.14))
                Text("\(store.ownedStarCount)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }


}
