import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - Send a Gift & Gift Telegram Premium Sheet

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

    private func giftSendConfirmationBody(for gift: CatalogStarGiftOption) -> some View {
        let stickerSlot = gift.sticker.map { store.fileSlot(for: $0.fileId) }
        let thumbSlot = gift.sticker?.thumbnailFileId.map { store.fileSlot(for: $0) }
        let totalStars = gift.starCount + (payForCollectibleUpgrade ? gift.upgradeStarCount : 0)

        return VStack(spacing: 16) {
            Spacer(minLength: 4)

            Group {
                if let st = gift.sticker, st.format == .tgs, let tgsURL = stickerSlot?.localURL {
                    TgsAnimatedStickerView(
                        tgsFileURL: tgsURL,
                        fallbackThumbnailURL: thumbSlot?.localURL,
                        minithumbnailData: st.minithumbnail?.jpegData,
                        emoji: st.emoji
                    )
                } else {
                    Text(gift.sticker?.emoji ?? "🎁")
                        .font(.system(size: 64))
                }
            }
            .frame(width: 104, height: 104)

            Text("Gift for \(recipientName)")
                .font(.system(size: 16, weight: .bold))

            VStack(spacing: 0) {
                TextField("Add a personal message (Optional)…", text: $giftPersonalNote, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .lineLimit(1...3)
                    .padding(12)

                Divider().opacity(0.4)

                HStack {
                    Text("Hide My Name")
                        .font(.system(size: 13.5, weight: .medium))
                    Spacer()
                    Toggle("", isOn: $hideSenderName)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(GramgramPalette.iMessageBlue)
                }
                .padding(12)

                if gift.upgradeStarCount > 0 {
                    Divider().opacity(0.4)
                    HStack {
                        Text("Upgrade to Collectible (+⭐ \(gift.upgradeStarCount))")
                            .font(.system(size: 13.5, weight: .medium))
                        Spacer()
                        Toggle("", isOn: $payForCollectibleUpgrade)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(GramgramPalette.iMessageBlue)
                    }
                    .padding(12)
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 14)

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.destructive)
            }

            Spacer()

            Button {
                guard !isSending else { return }
                isSending = true
                errorMessage = nil
                Task {
                    do {
                        try await store.sendStarGiftToPeer(
                            giftId: gift.id,
                            recipientUserId: recipientUserId,
                            message: giftPersonalNote,
                            isPrivate: hideSenderName,
                            payForUpgrade: payForCollectibleUpgrade
                        )
                        isSending = false
                        dismiss()
                    } catch {
                        errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                        isSending = false
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if isSending {
                        ProgressView().controlSize(.small).tint(.white)
                    }
                    Text("Send Gift for ⭐ \(totalStars)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 38)
            }
            .buttonStyle(TactilePressButtonStyle())
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                tint: GramgramPalette.iMessageBlue,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
        .padding(20)
    }
}

// MARK: - Collectible / Received Gift Detail Sheet

public struct ReceivedGiftDetailSheetView: View {
    @Bindable public var store: GramgramStore
    public let gift: ReceivedPeerGiftItem

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isWorking = false
    @State private var isUpgradeConfirmPresented = false
    @State private var keepOriginalDetails = true
    @State private var isResalePresented = false
    @State private var resalePrice = ""
    @State private var upgradePreview: (models: Int, symbols: Int, backdrops: Int)?

    private var isMine: Bool {
        guard let me = store.currentUser else { return false }
        return gift.ownerName == me.fullName
    }

    public init(store: GramgramStore, gift: ReceivedPeerGiftItem) {
        self.store = store
        self.gift = gift
    }

    private func colorFromRGB(_ rgb: Int?, fallback: Color) -> Color {
        guard let rgb else { return fallback }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    private func formatRarity(_ permille: Int?) -> String? {
        guard let permille, permille > 0 else { return nil }
        let pct = Double(permille) / 10.0
        return pct < 1.0 ? String(format: "%.1f%%", pct) : String(format: "%.0f%%", pct)
    }

    public var body: some View {
        let stickerSlot = gift.sticker.map { store.fileSlot(for: $0.fileId) }
        let thumbSlot = gift.sticker?.thumbnailFileId.map { store.fileSlot(for: $0) }
        let centerColor = colorFromRGB(gift.backdropCenterRGB, fallback: Color(red: 0.78, green: 0.46, blue: 0.24))
        let edgeColor = colorFromRGB(gift.backdropEdgeRGB, fallback: Color(red: 0.52, green: 0.28, blue: 0.14))

        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                LinearGradient(
                    colors: [centerColor, edgeColor],
                    startPoint: .top,
                    endPoint: .bottom
                )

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
                                  let img = MinithumbnailImageDecoder.cachedImage(at: url, maxPixelSize: 220) ?? NSImage(contentsOf: url)
                        {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                        } else {
                            Text(gift.sticker?.emoji ?? "🎁")
                                .font(.system(size: 64))
                        }
                    }
                    .frame(width: 104, height: 104)
                    .padding(.top, 22)

                    Text(
                        gift.collectibleNumber != nil
                            ? "\(gift.title) #\((gift.collectibleNumber ?? 0).formatted(.number))"
                            : gift.title
                    )
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)

                    Text(gift.isCollectible ? "Collectible Gift" : "Telegram Star Gift")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.18)))
                        .padding(.bottom, 16)
                }
                .frame(maxWidth: .infinity)

                HStack(spacing: 8) {
                    if let exportUrl = gift.exportUrl {
                        Menu {
                            Button("Copy Collectible Link", systemImage: "link") {
                                store.copyToPasteboard(exportUrl)
                            }
                            Button("Open in Browser", systemImage: "safari") {
                                if let u = URL(string: exportUrl) { NSWorkspace.shared.open(u) }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                        }
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(.plain)
                        .frame(width: 28, height: 28)
                        .messagesCircularActionGlass()
                    }

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .frame(width: 28, height: 28)
                    .messagesCircularActionGlass()
                }
                .padding(12)
            }

            VStack(spacing: 14) {
                VStack(spacing: 0) {
                    attributeRow(label: "Owner", value: gift.ownerName, badge: nil)

                    if let model = gift.modelName {
                        Divider().opacity(0.35).padding(.leading, 14)
                        attributeRow(label: "Model", value: model, badge: formatRarity(gift.modelRarityPermille))
                    }

                    if let symbol = gift.symbolName {
                        Divider().opacity(0.35).padding(.leading, 14)
                        attributeRow(label: "Symbol", value: symbol, badge: formatRarity(gift.symbolRarityPermille))
                    }

                    if let backdrop = gift.backdropName {
                        Divider().opacity(0.35).padding(.leading, 14)
                        attributeRow(label: "Backdrop", value: backdrop, badge: formatRarity(gift.backdropRarityPermille))
                    }

                    if let issued = gift.issuedCount, let total = gift.totalIssuedCount, total > 0 {
                        Divider().opacity(0.35).padding(.leading, 14)
                        attributeRow(
                            label: "Availability",
                            value: "\(issued.formatted(.number)) of \(total.formatted(.number)) issued",
                            badge: nil
                        )
                    }

                    if gift.starCount > 0 {
                        Divider().opacity(0.35).padding(.leading, 14)
                        attributeRow(label: "Value", value: "⭐ \(gift.starCount.formatted(.number)) Stars", badge: nil)
                    }
                }
                .messagesInspectorGroupCard(cornerRadius: 14)

                if !gift.messageText.isEmpty {
                    Text("\"\(gift.messageText)\"")
                        .font(.system(size: 12.5))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .multilineTextAlignment(.center)
                }

                if isMine { giftActions }

                Button {
                    dismiss()
                } label: {
                    Text("OK")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(TactilePressButtonStyle())
                .adaptiveFunctionalGlass(
                    in: Capsule(),
                    interactive: true,
                    tint: GramgramPalette.iMessageBlue,
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
            }
            .padding(18)
        }
        .frame(width: 356)
    }

    // MARK: Owner actions: upgrade, convert to Stars, resale

    @ViewBuilder
    private var giftActions: some View {
        VStack(spacing: 0) {
            if !gift.isCollectible && gift.canBeUpgraded {
                actionRow("Upgrade to Collectible", symbol: "sparkles", detail: gift.upgradeStarCount > 0 ? "⭐ \(gift.upgradeStarCount)" : "Prepaid") {
                    isUpgradeConfirmPresented = true
                    Task { upgradePreview = await store.giftAvailabilityPreview(giftId: gift.giftId) }
                }
                .popover(isPresented: $isUpgradeConfirmPresented, arrowEdge: .bottom) { upgradeConfirm }
            }
            if !gift.isCollectible && gift.convertStarCount > 0 {
                if gift.canBeUpgraded { Divider().opacity(0.35).padding(.leading, 14) }
                actionRow("Convert to Stars", symbol: "star.circle", detail: "⭐ \(gift.convertStarCount)") {
                    perform("Converted to \(gift.convertStarCount) Stars") {
                        try await store.convertGiftToStars(receivedGiftId: gift.receivedGiftId)
                    }
                }
            }
            if gift.isCollectible {
                actionRow("Sell on Marketplace…", symbol: "tag", detail: nil) { isResalePresented = true }
                    .popover(isPresented: $isResalePresented, arrowEdge: .bottom) { resalePopover }
                Divider().opacity(0.35).padding(.leading, 14)
                actionRow("Cancel Listing", symbol: "tag.slash", detail: nil) {
                    perform("Listing removed") {
                        try await store.setGiftResalePrice(receivedGiftId: gift.receivedGiftId, stars: 0)
                    }
                }
            }
        }
        .disabled(isWorking)
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    private func actionRow(_ title: String, symbol: String, detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(GramgramPalette.iMessageBlue)
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer()
                if let detail { Text(detail).font(.system(size: 12.5)).foregroundStyle(GramgramPalette.secondaryLabel) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var upgradeConfirm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Upgrade to Collectible").font(.system(size: 14, weight: .semibold))
            Text("Gets a random model, symbol and backdrop and a unique number.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            if let p = upgradePreview {
                Text("\(p.models) models · \(p.symbols) symbols · \(p.backdrops) backdrops possible")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Toggle("Keep original details", isOn: $keepOriginalDetails)
            Button(gift.upgradeStarCount > 0 ? "Upgrade for ⭐ \(gift.upgradeStarCount)" : "Upgrade") {
                isUpgradeConfirmPresented = false
                perform("Gift upgraded") {
                    try await store.upgradeGift(
                        receivedGiftId: gift.receivedGiftId,
                        keepOriginalDetails: keepOriginalDetails,
                        starCount: gift.upgradeStarCount
                    )
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(width: 280)
    }

    private var resalePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Resale Price").font(.system(size: 14, weight: .semibold))
            TextField("Price in Stars", text: $resalePrice)
                .textFieldStyle(.roundedBorder)
            Button("List for Sale") {
                guard let stars = Int64(resalePrice), stars > 0 else { return }
                isResalePresented = false
                perform("Listed for ⭐ \(stars)") {
                    try await store.setGiftResalePrice(receivedGiftId: gift.receivedGiftId, stars: stars)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(Int64(resalePrice) == nil)
        }
        .padding(16)
        .frame(width: 240)
    }

    private func perform(_ successTitle: String, _ work: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            do {
                try await work()
                store.presentToast(successTitle, kind: .success)
            } catch let e as TDLibError {
                store.presentToast(e.message, kind: .error)
            } catch {
                store.presentToast(error.localizedDescription, kind: .error)
            }
            isWorking = false
        }
    }

    private func attributeRow(label: String, value: String, badge: String?) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .frame(width: 84, alignment: .leading)

            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .lineLimit(1)

            if let badge {
                Text(badge)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
            }

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

// MARK: - Admin Recent Actions (Event Log) Sheet

public struct ChatAdminEventLogSheetView: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64

    @Environment(\.dismiss) private var dismiss
    @State private var events: [ChatAdminEventItem] = []
    @State private var isLoading: Bool = true
    @State private var filterQuery: String = ""

    public init(store: GramgramStore, chatId: Int64) {
        self.store = store
        self.chatId = chatId
    }

    private var filteredEvents: [ChatAdminEventItem] {
        let needle = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return events }
        return events.filter {
            $0.actorName.localizedStandardContains(needle)
                || $0.actionSummary.localizedStandardContains(needle)
                || $0.detailSnippet.localizedStandardContains(needle)
        }
    }

    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(TactilePressButtonStyle())
                .messagesCircularActionGlass()

                Spacer()

                Text("Recent Admin Actions")
                    .font(.system(size: 15, weight: .semibold))

                Spacer()

                Color.clear.frame(width: 30, height: 30)
            }

            SubsystemSearchPill(prompt: "Search actions or admins", text: $filterQuery)

            if isLoading {
                Spacer()
                ProgressView()
                Spacer()
            } else if filteredEvents.isEmpty {
                Spacer()
                Text("No recent admin actions recorded in the last 48 hours.")
                    .font(.system(size: 13))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filteredEvents.enumerated()), id: \.element.id) { idx, item in
                            HStack(alignment: .top, spacing: 10) {
                                PeerAvatarView(
                                    peerID: item.actorUserId,
                                    title: item.actorName,
                                    avatarURL: store.fileURL(for: item.actorAvatarFileId),
                                    size: 32,
                                    isDecorative: true
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(item.actorName)
                                            .font(.system(size: 13, weight: .semibold))
                                        Text("· \(item.actionSummary)")
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(GramgramPalette.iMessageBlue)
                                        Spacer()
                                        Text(FastTimeFormatter.shortTime(for: item.timestamp))
                                            .font(.system(size: 11))
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                    }

                                    if !item.detailSnippet.isEmpty {
                                        Text(item.detailSnippet)
                                            .font(.system(size: 12))
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)

                            if idx + 1 < filteredEvents.count {
                                Divider().opacity(0.35).padding(.leading, 56)
                            }
                        }
                    }
                    .messagesInspectorGroupCard(cornerRadius: 14)
                }
            }
        }
        .padding(18)
        .frame(width: 480, height: 540)
        .task {
            events = await store.fetchChatAdminEventLog(chatId: chatId)
            isLoading = false
        }
    }
}

// MARK: - Peer Shareable QR Code Popover

public struct PeerLinkQRCodePopoverView: View {
    public let title: String
    public let linkURL: String

    public init(title: String, linkURL: String) {
        self.title = title
        self.linkURL = linkURL
    }

    public var body: some View {
        VStack(spacing: 10) {
            if let qrImage = Self.makeQRCode(from: linkURL) {
                Image(nsImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 156, height: 156)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white)
                    )
            }

            Text(title)
                .font(.system(size: 13.5, weight: .semibold))

            Text(linkURL.replacingOccurrences(of: "https://", with: ""))
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.iMessageBlue)
        }
        .padding(16)
    }

    private static func makeQRCode(from string: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImg, size: NSSize(width: 160, height: 160))
    }
}

// MARK: - Saved Messages Reaction Tags Filter Strip

public struct SavedMessagesReactionTagsBarView: View {
    @Bindable public var store: GramgramStore

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(store: GramgramStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                Button {
                    store.selectedSavedMessagesTagEmoji = nil
                } label: {
                    Text("All")
                        .font(.system(size: 11.5, weight: store.selectedSavedMessagesTagEmoji == nil ? .semibold : .medium))
                        .foregroundStyle(store.selectedSavedMessagesTagEmoji == nil ? Color.white : GramgramPalette.primaryLabel)
                        .padding(.horizontal, 10)
                        .frame(height: 25)
                        .background {
                            if store.selectedSavedMessagesTagEmoji == nil {
                                Capsule().fill(GramgramPalette.iMessageBlue)
                            }
                        }
                }
                .buttonStyle(.plain)

                ForEach(store.savedMessagesTags) { tag in
                    let isSelected = (store.selectedSavedMessagesTagEmoji == tag.emoji)
                    Button {
                        store.selectedSavedMessagesTagEmoji = isSelected ? nil : tag.emoji
                    } label: {
                        HStack(spacing: 4) {
                            if let ceId = tag.customEmojiId, ceId != 0 {
                                CustomEmojiInlineIconView(store: store, customEmojiId: ceId, size: 14, allowsAnimation: true)
                            } else {
                                Text(tag.emoji)
                                    .font(.system(size: 12.5))
                            }
                            Text("\(tag.count)")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? Color.white : GramgramPalette.secondaryLabel)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 25)
                        .background {
                            if isSelected {
                                Capsule().fill(GramgramPalette.iMessageBlue)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
        }
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }
}
