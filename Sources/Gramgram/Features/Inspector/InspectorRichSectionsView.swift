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


}
