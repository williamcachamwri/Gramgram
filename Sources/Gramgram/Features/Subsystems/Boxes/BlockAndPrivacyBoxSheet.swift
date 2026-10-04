import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of `tdesktop/Telegram/SourceFiles/boxes/edit_privacy_box.cpp`.
///
/// Manages live TDLib privacy rules (`getUserPrivacySettingRules` / `setUserPrivacySettingRules`),
/// per-session incoming call routing (`toggleSessionCanAcceptCalls`), and blocked senders (`getBlockedMessageSenders` /
/// `setMessageSenderBlockList`) over translucent Liquid Glass sheet surfaces.
public struct BlockAndPrivacyBoxSheet: View {
    private struct PrivacySettingSpec: Identifiable, Sendable {
        let key: String
        let title: String
        let subtitle: String
        let symbolName: String

        var id: String { key }
    }

    private static let privacySpecs: [PrivacySettingSpec] = [
        PrivacySettingSpec(
            key: "userPrivacySettingShowStatus",
            title: "Last Seen & Online",
            subtitle: "Who can view your live presence timestamp",
            symbolName: "clock.fill"
        ),
        PrivacySettingSpec(
            key: "userPrivacySettingShowPhoneNumber",
            title: "Phone Number",
            subtitle: "Who can see your phone number",
            symbolName: "phone.fill"
        ),
        PrivacySettingSpec(
            key: "userPrivacySettingShowProfilePhoto",
            title: "Profile Photos",
            subtitle: "Who can view your profile picture",
            symbolName: "person.crop.circle.fill"
        ),
        PrivacySettingSpec(
            key: "userPrivacySettingAllowCalls",
            title: "Voice & Video Calls",
            subtitle: "Who is allowed to call you",
            symbolName: "phone.arrow.down.left.fill"
        ),
        PrivacySettingSpec(
            key: "userPrivacySettingShowLinkInForwardedMessages",
            title: "Forwarded Messages",
            subtitle: "Who can link your account in forwards",
            symbolName: "arrowshape.turn.up.right.fill"
        ),
        PrivacySettingSpec(
            key: "userPrivacySettingAllowChatInvites",
            title: "Groups & Channels",
            subtitle: "Who can add you directly to chats",
            symbolName: "person.2.fill"
        )
    ]

    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var rulesByKey: [String: PrivacyRuleSummary] = [:]
    @State private var isLoading: Bool = false
    @State private var isBlockPickerExpanded: Bool = false
    @State private var blockSearchQuery: String = ""
    @State private var errorMessage: String?

    public init(store: GramgramStore) {
        self.store = store
    }

    private var blockableDialogs: [DialogSummary] {
        let blockedIds = Set(store.blockedSenders.map(\.peerId))
        let needle = blockSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.dialogs.filter { dialog in
            guard dialog.kind != .savedMessages else { return false }
            guard !blockedIds.contains(dialog.peerId) && !blockedIds.contains(dialog.id) else { return false }
            guard needle.isEmpty == false else { return true }
            return dialog.title.localizedStandardContains(needle)
                || dialog.handle.localizedStandardContains(needle)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().opacity(0.45)

            ScrollView {
                VStack(alignment: .leading, spacing: GramgramSpacing.xl) {
                    privacyAudienceSection

                    sessionCallRoutingSection

                    blockedSendersSection

                    if let errorMessage {
                        Text(errorMessage)
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.destructive)
                    }
                }
                .padding(GramgramSpacing.lg)
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        }
        .frame(minWidth: 540, idealWidth: 580, minHeight: 540, idealHeight: 640)
        .task {
            await reloadAllPrivacyState()
        }
    }


}
