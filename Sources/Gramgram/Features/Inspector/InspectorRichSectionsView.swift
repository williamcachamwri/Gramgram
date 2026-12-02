import AppKit
import SwiftUI

/// Modular rich profile & admin cards rendered inside `ChatInspectorColumnView` matching:
/// - **Image 4**: Personal Channel card, Profile Music pill, Business Hours & Location, `Add to Contacts`,
///   `🎁 Gifts` showcase (`Image 6` on click), and `👥 Groups in Common`.
/// - **#7 & #8**: Channel/Group Boosts status, Pending Join Requests (`Approve` / `Dismiss`),
///   Similar Channels/Bots, Recent Admin Actions, Auto-Delete Timer, Chat Translation & Atmosphere Tint.
struct InspectorRichSectionsView: View {
    @Bindable var store: GramgramStore
    let dialog: DialogSummary
    let extras: ActiveRichPeerExtras

    @State private var isHoursExpanded: Bool = false
    @State private var hoveredGiftId: String? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let audioTitle = extras.profileAudioTitle, let audioFid = extras.profileAudioFileId {
                profileAudioPill(title: audioTitle, performer: extras.profileAudioPerformer ?? "", fileId: audioFid)
            }

            if let personalChannel = extras.personalChannelChat {
                personalChannelCard(personalChannel)
            }

            if extras.businessOpeningHoursSummary != nil || extras.businessLocationAddress != nil || !extras.isContact {
                businessAndAddContactCard
            }

            if let boost = extras.boostStatus, (boost.level > 0 || boost.boostCount > 0) {
                boostStatusCard(boost)
            }

            if !extras.pendingJoinRequests.isEmpty {
                pendingJoinRequestsCard
            }

            if !extras.receivedGifts.isEmpty || extras.giftCount > 0 {
                receivedGiftsCard
            }

            if !extras.groupsInCommon.isEmpty {
                peerListSectionCard(
                    title: "\(max(extras.groupsInCommonCount, extras.groupsInCommon.count)) Groups in Common",
                    icon: "person.2.fill",
                    dialogs: extras.groupsInCommon
                )
            }

            if !extras.similarChats.isEmpty {
                peerListSectionCard(
                    title: dialog.kind == .bot ? "Similar Bots" : "Similar Channels",
                    icon: "sparkles",
                    dialogs: extras.similarChats
                )
            }

            chatUtilitiesAndAdminCard
        }
    }

    // MARK: - 1. Profile Audio Pill (`🎵 Artist - Song ›` in Image 4)

    private func profileAudioPill(title: String, performer: String, fileId: Int32) -> some View {
        let slot = store.fileSlot(for: fileId)

        return Button {
            if let localURL = slot.localURL ?? store.fileURL(for: fileId) {
                GlobalAudioPlayerController.shared.playOrToggle(
                    track: .init(
                        id: "profile-audio-\(fileId)",
                        chatId: dialog.id,
                        messageId: 0,
                        title: title,
                        artist: performer,
                        isVoiceNote: false,
                        localURL: localURL,
                        duration: Double(max(1, extras.profileAudioDuration))
                    )
                )
            } else {
                store.downloadFile(fileId: fileId, priority: 26)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "music.note")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)

                Text(performer.isEmpty ? title : "\(performer) — \(title)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
        .buttonStyle(TactilePressButtonStyle())
        .task(id: fileId) {
            if store.fileURL(for: fileId) == nil {
                store.downloadFile(fileId: fileId, priority: 18)
            }
        }
    }

    // MARK: - 2. Personal Channel Card (Image 4)

    private func personalChannelCard(_ channel: DialogSummary) -> some View {
        Button {
            store.selectedChatId = channel.id
        } label: {
            HStack(spacing: 10) {
                PeerAvatarView(
                    dialog: channel,
                    avatarURL: channel.avatarLocalURL,
                    size: 38,
                    isDecorative: true
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(channel.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)
                        Spacer()
                        Text("Channel")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }

                    if !channel.lastMessagePreview.isEmpty {
                        Text(channel.lastMessagePreview)
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .messagesInspectorGroupCard(cornerRadius: 14)
        }
        .buttonStyle(TactilePressButtonStyle())
    }

    // MARK: - 3. Business Hours, Location & `Add to Contacts` Card (Image 4)

    private var businessAndAddContactCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            var hasRow = false

            if let hours = extras.businessOpeningHoursSummary {
                let _ = { hasRow = true }()
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("business hours")
                            .font(.system(size: 11))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Spacer()
                        Text("local time")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
                    }
                    HStack(spacing: 6) {
                        Text(extras.businessIsOpenNow ? "Open" : "Closed")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(extras.businessIsOpenNow ? Color(red: 0.19, green: 0.82, blue: 0.35) : GramgramPalette.destructive)
                        Text("· \(hours)")
                            .font(.system(size: 13))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            if let address = extras.businessLocationAddress {
                if hasRow { Divider().opacity(0.35).padding(.leading, 14) }
                let _ = { hasRow = true }()
                Button {
                    if let lat = extras.businessLatitude, let lon = extras.businessLongitude,
                       let mapURL = URL(string: "http://maps.apple.com/?ll=\(lat),\(lon)&q=\(address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")
                    {
                        NSWorkspace.shared.open(mapURL)
                    } else {
                        store.copyToPasteboard(address)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("location")
                            .font(.system(size: 11))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Text(address)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }

            if !extras.isContact && dialog.kind == .direct && dialog.peerId != 0 {
                if hasRow { Divider().opacity(0.35).padding(.leading, 14) }
                Button {
                    let phone = store.activePeerFullInfo?.phoneNumber ?? ""
                    Task {
                        await store.addPeerUserToContacts(
                            userId: dialog.peerId,
                            fullName: dialog.title,
                            phone: phone
                        )
                    }
                } label: {
                    HStack {
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("Add to Contacts")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    // MARK: - 4. Received Star Gifts & Collectibles Card (Images 4 & 6)

    private var receivedGiftsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("\(max(extras.giftCount, extras.receivedGifts.count)) Gifts", systemImage: "gift.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                if dialog.kind == .direct && dialog.peerId != 0 {
                    Button("Send Gift") {
                        store.sendGiftTargetUserId = dialog.peerId
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if !extras.receivedGifts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(extras.receivedGifts) { gift in
                            let stSlot = gift.sticker.map { store.fileSlot(for: $0.fileId) }
                            let thSlot = gift.sticker?.thumbnailFileId.map { store.fileSlot(for: $0) }
                            let isHoveredGift = (hoveredGiftId == gift.id)

                            Button {
                                store.inspectedReceivedGift = gift
                            } label: {
                                VStack(spacing: 4) {
                                    Group {
                                        // 120fps NFT optimization: render crisp static `.webp` thumbnail by default;
                                        // mount CoreAnimation `.tgs` vector tree ONLY when hovered (or in detail sheet)!
                                        if isHoveredGift,
                                           let st = gift.sticker,
                                           st.format == .tgs,
                                           let tgsURL = stSlot?.localURL
                                        {
                                            TgsAnimatedStickerView(
                                                tgsFileURL: tgsURL,
                                                fallbackThumbnailURL: thSlot?.localURL,
                                                minithumbnailData: st.minithumbnail?.jpegData,
                                                emoji: st.emoji
                                            )
                                        } else if let thumbURL = thSlot?.localURL,
                                                  let img = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 112)
                                        {
                                            Image(nsImage: img)
                                                .resizable()
                                                .interpolation(.high)
                                                .scaledToFit()
                                        } else if let st = gift.sticker,
                                                  st.format == .webp,
                                                  let webpURL = stSlot?.localURL,
                                                  let img = MinithumbnailImageDecoder.cachedImage(at: webpURL, maxPixelSize: 112)
                                        {
                                            Image(nsImage: img)
                                                .resizable()
                                                .interpolation(.high)
                                                .scaledToFit()
                                        } else if let miniData = gift.sticker?.minithumbnail?.jpegData,
                                                  let mini = MinithumbnailImageDecoder.cachedDataImage(miniData, cacheKey: "gift-mini-\(gift.id)")
                                                      ?? MinithumbnailImageDecoder.decode(data: miniData, cacheKey: "gift-mini-\(gift.id)")
                                        {
                                            Image(nsImage: mini)
                                                .resizable()
                                                .interpolation(.high)
                                                .scaledToFit()
                                        } else if let st = gift.sticker, st.format == .tgs, let tgsURL = stSlot?.localURL {
                                            TgsAnimatedStickerView(
                                                tgsFileURL: tgsURL,
                                                fallbackThumbnailURL: thSlot?.localURL,
                                                minithumbnailData: st.minithumbnail?.jpegData,
                                                emoji: st.emoji
                                            )
                                        } else {
                                            Text(gift.sticker?.emoji ?? "🎁").font(.system(size: 26))
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    .allowsHitTesting(false)

                                    Text(gift.isCollectible ? "#\(gift.collectibleNumber ?? 1)" : "⭐ \(gift.starCount)")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(gift.isCollectible ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel)
                                        .lineLimit(1)
                                }
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(Color.primary.opacity(colorScheme == .dark ? (isHoveredGift ? 0.13 : 0.08) : (isHoveredGift ? 0.08 : 0.04)))
                                )
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .onHover { hovering in
                                if hovering {
                                    hoveredGiftId = gift.id
                                    if let st = gift.sticker, st.format == .tgs, stSlot?.localURL == nil {
                                        store.downloadFile(fileId: st.fileId, priority: 24)
                                    }
                                } else if hoveredGiftId == gift.id {
                                    hoveredGiftId = nil
                                }
                            }
                            .task(id: thSlot?.localURL) {
                                if let thumbURL = thSlot?.localURL,
                                   MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 112) == nil
                                {
                                    _ = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: 112)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
        }
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    // MARK: - 5. Boost Status Card (#7)

    private func boostStatusCard(_ boost: ChatBoostSummary) -> some View {
        let denom = max(1, boost.nextLevelBoostCount - boost.currentLevelBoostCount)
        let num = max(0, boost.boostCount - boost.currentLevelBoostCount)
        let pct = min(1.0, Double(num) / Double(denom))

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("Level \(boost.level)", systemImage: "bolt.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                Spacer()
                Text("\(boost.boostCount) boosts")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(GramgramPalette.iMessageBlue).frame(width: geo.size.width * pct)
                }
            }
            .frame(height: 5)

            if !boost.boostUrl.isEmpty {
                Button {
                    store.copyToPasteboard(boost.boostUrl)
                } label: {
                    Text("Copy Boost Link")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    // MARK: - 6. Pending Join Requests Card (#7)

    private var pendingJoinRequestsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(extras.pendingJoinRequests.count) Join Requests")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .padding(.horizontal, 12)
                .padding(.top, 10)

            ForEach(extras.pendingJoinRequests.prefix(6)) { req in
                HStack(spacing: 8) {
                    PeerAvatarView(
                        peerID: req.userId,
                        title: req.fullName,
                        avatarURL: store.fileURL(for: req.avatarFileId),
                        size: 30,
                        overridePalette: TelegramPeerColor(slot: req.colorSlot),
                        isDecorative: true
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(req.fullName)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                        if !req.username.isEmpty {
                            Text("@\(req.username)")
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                    }

                    Spacer()

                    Button("Approve") {
                        Task { await store.handleChatJoinRequest(chatId: dialog.id, userId: req.userId, approve: true) }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(GramgramPalette.iMessageBlue))
                    .buttonStyle(TactilePressButtonStyle())

                    Button {
                        Task { await store.handleChatJoinRequest(chatId: dialog.id, userId: req.userId, approve: false) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }
        }
        .padding(.bottom, 8)
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    // MARK: - 7. Groups in Common & Similar Channels/Bots Card

    private func peerListSectionCard(title: String, icon: String, dialogs: [DialogSummary]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

            ForEach(Array(dialogs.prefix(5).enumerated()), id: \.element.id) { idx, item in
                if idx > 0 {
                    Divider().opacity(0.35).padding(.leading, 50)
                }
                Button {
                    store.selectedChatId = item.id
                } label: {
                    HStack(spacing: 9) {
                        PeerAvatarView(dialog: item, avatarURL: item.avatarLocalURL, size: 30, isDecorative: true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .lineLimit(1)
                            if !item.handle.isEmpty {
                                Text(item.handle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 4)
        .messagesInspectorGroupCard(cornerRadius: 14)
    }

    // MARK: - 8. Auto-Delete Timer, Chat Translation, Theme Tint & Admin Log (#7 & #8)

    private var chatUtilitiesAndAdminCard: some View {
        let currentTimerLabel: String = switch extras.autoDeleteTimeSeconds {
        case 0: "Off"
        case 1..<60: "\(extras.autoDeleteTimeSeconds)s"
        case 60..<3600: "\(extras.autoDeleteTimeSeconds / 60)m"
        case 3600: "1 Hour"
        case 86400: "24 Hours"
        case 604800: "7 Days"
        case 2592000: "1 Month"
        case 31536000: "1 Year"
        default:
            extras.autoDeleteTimeSeconds >= 86400
                ? "\(extras.autoDeleteTimeSeconds / 86400)d"
                : "\(max(1, extras.autoDeleteTimeSeconds / 3600))h"
        }
        let isTranslateOn = store.autoTranslateEnabledChatIds.contains(dialog.id)
        let perms = store.effectivePermissions(for: dialog.id)
        let canEditAutoDelete = dialog.kind == .direct || dialog.kind == .secretChat || perms.canChangeInfo
        let supportsAutoDeleteTimer = dialog.kind != .savedMessages
            && dialog.kind != .bot
            && (canEditAutoDelete || extras.autoDeleteTimeSeconds > 0)

        return VStack(alignment: .leading, spacing: 0) {
            if supportsAutoDeleteTimer {
                HStack {
                    Text(dialog.kind == .secretChat ? "Self-Destruct Timer" : "Auto-Delete Messages")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Spacer()

                    if canEditAutoDelete {
                        Menu {
                            Button("Off") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 0) } }
                            Divider()
                            if dialog.kind == .secretChat {
                                Button("5 Seconds") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 5) } }
                                Button("30 Seconds") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 30) } }
                                Button("1 Minute") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 60) } }
                                Button("1 Hour") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 3600) } }
                                Button("24 Hours") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 86400) } }
                                Button("7 Days") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 604800) } }
                            } else {
                                Button("24 Hours (1 Day)") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 86400) } }
                                Button("7 Days (1 Week)") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 604800) } }
                                Button("1 Month (30 Days)") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 2592000) } }
                                Button("1 Year") { Task { await store.setChatAutoDeleteTimer(chatId: dialog.id, seconds: 31536000) } }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(currentTimerLabel)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(.plain)
                        .fixedSize()
                    } else {
                        Text(currentTimerLabel)
                            .font(.system(size: 12.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().opacity(0.35).padding(.leading, 14)
            }

            HStack {
                Text("Translate Conversation")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { isTranslateOn },
                        set: { enabled in
                            if enabled {
                                store.autoTranslateEnabledChatIds.insert(dialog.id)
                                for msg in store.activeMessages.suffix(12) where !msg.text.isEmpty && store.translatedTextByMessageId[msg.id] == nil {
                                    Task { await store.translateMessage(msg) }
                                }
                            } else {
                                store.autoTranslateEnabledChatIds.remove(dialog.id)
                                store.clearTranslationsForChat(dialog.id)
                            }
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(GramgramPalette.iMessageBlue)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            Divider().opacity(0.35).padding(.leading, 14)

            HStack(spacing: 8) {
                Text("Chat Backdrop")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Spacer()

                Button {
                    store.perChatBackdropTintByChatId.removeValue(forKey: dialog.id)
                } label: {
                    Circle()
                        .strokeBorder(GramgramPalette.secondaryLabel, lineWidth: 1.2)
                        .frame(width: 15, height: 15)
                }
                .buttonStyle(.plain)
                .help("Default Canvas")

                ForEach([PeerColorSlot.blue, .violet, .green, .orange, .pink], id: \.self) { slot in
                    let isActive = (store.perChatBackdropTintByChatId[dialog.id] == slot)
                    let tint = TelegramPeerColor(slot: slot).monogramGradientStops(highContrast: false).first ?? GramgramPalette.iMessageBlue
                    Button {
                        store.perChatBackdropTintByChatId[dialog.id] = slot
                    } label: {
                        Circle()
                            .fill(tint)
                            .frame(width: 15, height: 15)
                            .overlay {
                                if isActive {
                                    Circle().strokeBorder(.white, lineWidth: 1.8)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if extras.isAdminOrCreator {
                Divider().opacity(0.35).padding(.leading, 14)

                Button {
                    store.adminEventLogChatId = dialog.id
                } label: {
                    HStack {
                        Text("Recent Admin Actions")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                        Spacer()
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .messagesInspectorGroupCard(cornerRadius: 14)
    }
}
