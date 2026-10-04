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


}
