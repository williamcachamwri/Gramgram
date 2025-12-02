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


}
