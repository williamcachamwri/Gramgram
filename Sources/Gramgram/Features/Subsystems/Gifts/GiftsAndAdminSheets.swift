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

    private var recipientHeroHeader: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 1.0, green: 0.78, blue: 0.22).opacity(0.28),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 12,
                            endRadius: 56
                        )
                    )
                    .frame(width: 108, height: 108)

                PeerAvatarView(
                    peerID: recipientUserId,
                    title: recipientName,
                    avatarURL: store.fileURL(for: recipientAvatarFileId),
                    size: 68,
                    isDecorative: true
                )
            }

            Text("Gift Telegram Premium")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(GramgramPalette.primaryLabel)

            Text("Give \(recipientName) exclusive features or a collectible Star Gift.")
                .font(.system(size: 12))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .multilineTextAlignment(.center)
        }
    }

    private var giftPremiumTiersSection: some View {
        HStack(spacing: 8) {
            ForEach(premiumTiers.prefix(3)) { tier in
                Button {
                    Task {
                        do {
                            try await store.giftTelegramPremiumWithStars(
                                recipientUserId: recipientUserId,
                                monthCount: tier.monthCount,
                                starCount: tier.starCount,
                                message: ""
                            )
                            dismiss()
                        } catch {
                            store.presentNativeAlert(
                                title: "Gift Premium",
                                message: (error as? TDLibError)?.message ?? error.localizedDescription
                            )
                        }
                    }
                } label: {
                    VStack(spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "gift.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [GramgramPalette.iMessageBlue, Color.purple],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)

                            if tier.discountPercent > 0 {
                                Text("-\(tier.discountPercent)%")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(GramgramPalette.iMessageBlue))
                            }
                        }

                        Text("\(tier.monthCount) Months")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)

                        Text(tier.formattedPrice)
                            .font(.system(size: 11))
                            .foregroundStyle(GramgramPalette.secondaryLabel)

                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color(red: 1.0, green: 0.76, blue: 0.14))
                            Text("\(tier.starCount)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.10))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(red: 1.0, green: 0.76, blue: 0.14).opacity(0.14)))
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .messagesInspectorGroupCard(cornerRadius: 14)
                }
                .buttonStyle(TactilePressButtonStyle())
            }
        }
    }

    private var starGiftsGridSection: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("Send a Gift")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Text("Gifts can be displayed on \(recipientName)'s profile or converted to Stars.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 4) {
                ForEach([false, true], id: \.self) { limitedTab in
                    let active = (showLimitedOnly == limitedTab)
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            showLimitedOnly = limitedTab
                        }
                    } label: {
                        Text(limitedTab ? "Limited & Collectible" : "All Gifts")
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? Color.white : GramgramPalette.primaryLabel)
                            .padding(.horizontal, 14)
                            .frame(height: 28)
                            .background {
                                if active {
                                    Capsule()
                                        .fill(GramgramPalette.iMessageBlue)
                                        .matchedGeometryEffect(id: "giftTabCapsule", in: filterPillNamespace)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )

            if isLoading {
                ProgressView()
                    .padding(.vertical, 32)
            } else if visibleGifts.isEmpty {
                Text("No gifts in this category right now.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .padding(.vertical, 28)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    ForEach(visibleGifts) { gift in
                        giftCatalogTile(gift)
                    }
                }
            }
        }
    }

    private func giftCatalogTile(_ gift: CatalogStarGiftOption) -> some View {
        let stickerSlot = gift.sticker.map { store.fileSlot(for: $0.fileId) }
        let thumbSlot = gift.sticker?.thumbnailFileId.map { store.fileSlot(for: $0) }

        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                selectedGiftForConfirm = gift
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 8) {
                    Group {
                        if let st = gift.sticker, st.format == .tgs, let tgsURL = stickerSlot?.localURL {
                            TgsAnimatedStickerView(
                                tgsFileURL: tgsURL,
                                fallbackThumbnailURL: thumbSlot?.localURL,
                                minithumbnailData: st.minithumbnail?.jpegData,
                                emoji: st.emoji
                            )
                        } else if let url = thumbSlot?.localURL ?? stickerSlot?.localURL,
                                  let img = MinithumbnailImageDecoder.cachedImage(at: url, maxPixelSize: 160) ?? NSImage(contentsOf: url)
                        {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                        } else {
                            Text(gift.sticker?.emoji ?? "🎁")
                                .font(.system(size: 38))
                        }
                    }
                    .frame(width: 64, height: 64)
                    .allowsHitTesting(false)

                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color(red: 1.0, green: 0.76, blue: 0.14))
                        Text("\(gift.starCount)")
                            .font(.system(size: 11.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.10))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(Color(red: 1.0, green: 0.76, blue: 0.14).opacity(0.15)))
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .messagesInspectorGroupCard(cornerRadius: 14)

                if gift.isLimited {
                    Text("Limited")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(GramgramPalette.iMessageBlue))
                        .padding(6)
                }
            }
        }
        .buttonStyle(TactilePressButtonStyle())
    }


}
