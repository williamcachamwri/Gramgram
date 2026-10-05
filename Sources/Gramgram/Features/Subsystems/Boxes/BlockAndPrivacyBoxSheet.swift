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

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                Text("Privacy & Blocked")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                if isLoading {
                    ProgressView().controlSize(.small)
                }

                Spacer()

                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isBlockPickerExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isBlockPickerExpanded ? "xmark" : "nosign")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .help("Block Peer")

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.vertical, GramgramSpacing.md)
        }
    }

    private var privacyAudienceSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            Text("Privacy")
                .font(GramgramTypography.rowTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            VStack(spacing: 0) {
                ForEach(Array(Self.privacySpecs.enumerated()), id: \.element.id) { index, spec in
                    privacyRuleRow(for: spec)
                    if index < Self.privacySpecs.count - 1 {
                        Divider()
                            .opacity(0.40)
                            .padding(.leading, 48)
                    }
                }
            }
            .subsystemGroupCard(cornerRadius: 14)
        }
    }

    private func privacyRuleRow(for spec: PrivacySettingSpec) -> some View {
        let currentMode = rulesByKey[spec.key]?.mode ?? .allowContacts

        return HStack(spacing: GramgramSpacing.sm) {
            Image(systemName: spec.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(spec.title)
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Text(spec.subtitle)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            Spacer()

            Picker(
                spec.title,
                selection: Binding(
                    get: { currentMode },
                    set: { newMode in
                        rulesByKey[spec.key] = PrivacyRuleSummary(settingKey: spec.key, mode: newMode)
                        Task {
                            do {
                                try await store.updatePrivacyRule(settingKey: spec.key, mode: newMode)
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    }
                )
            ) {
                ForEach(PrivacyRuleMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .frame(width: 146)
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.vertical, GramgramSpacing.sm)
    }

    private var sessionCallRoutingSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            Text("Incoming Calls by Device")
                .font(GramgramTypography.rowTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            if store.activeSessions.isEmpty {
                Text("No active device sessions loaded yet.")
                    .font(GramgramTypography.sidebarSecondary)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(GramgramSpacing.md)
                    .subsystemGroupCard(cornerRadius: 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.activeSessions.enumerated()), id: \.element.id) { index, session in
                        HStack(spacing: GramgramSpacing.sm) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: GramgramSpacing.xs) {
                                    Text("\(session.deviceModel) · \(session.applicationName)")
                                        .font(GramgramTypography.rowTitle)
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                    if session.isCurrent {
                                        Text("This Mac")
                                            .font(GramgramTypography.sectionLabel)
                                            .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                                    }
                                }
                                Text("\(session.platform) \(session.systemVersion)")
                                    .font(GramgramTypography.captionMeta)
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }

                            Spacer()

                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { session.canAcceptCalls },
                                    set: { allow in
                                        Task {
                                            do {
                                                try await store.toggleSessionCanAcceptCalls(sessionId: session.id, canAcceptCalls: allow)
                                            } catch {
                                                errorMessage = error.localizedDescription
                                            }
                                        }
                                    }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(SubsystemTahoeStyle.messagesBlue)
                        }
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.vertical, GramgramSpacing.sm)

                        if index < store.activeSessions.count - 1 {
                            Divider()
                                .opacity(0.40)
                                .padding(.leading, GramgramSpacing.md)
                        }
                    }
                }
                .subsystemGroupCard(cornerRadius: 14)
            }
        }
    }

    private var blockedSendersSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            HStack {
                Text("Blocked (\(store.blockedSenders.count))")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()
            }

            if isBlockPickerExpanded {
                blockPeerPickerCard
            }

            if store.blockedSenders.isEmpty {
                HStack(spacing: GramgramSpacing.sm) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("No blocked contacts or chats.")
                        .font(GramgramTypography.sidebarSecondary)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(GramgramSpacing.md)
                .subsystemGroupCard(cornerRadius: 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.blockedSenders.enumerated()), id: \.element.id) { index, blocked in
                        HStack(spacing: GramgramSpacing.sm) {
                            PeerAvatarView(
                                peerID: blocked.peerId,
                                title: blocked.title,
                                avatarURL: store.fileURL(for: blocked.avatarFileId),
                                size: 36
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(blocked.title)
                                    .font(GramgramTypography.rowTitle)
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                if blocked.handle.isEmpty == false {
                                    Text(blocked.handle)
                                        .font(GramgramTypography.captionMeta)
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                            }

                            Spacer()

                            Button("Unblock") {
                                Task {
                                    do {
                                        try await store.setSenderBlocked(id: blocked.peerId, isChat: blocked.isChat, isBlocked: false)
                                    } catch {
                                        errorMessage = error.localizedDescription
                                    }
                                }
                            }
                            .font(GramgramTypography.controlLabel)
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                        }
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.vertical, GramgramSpacing.xs)

                        if index < store.blockedSenders.count - 1 {
                            Divider()
                                .opacity(0.40)
                                .padding(.leading, SubsystemTahoeStyle.avatarRowDividerInset)
                        }
                    }
                }
                .subsystemGroupCard(cornerRadius: 14)
            }
        }
    }

    private var blockPeerPickerCard: some View {
        let candidates = blockableDialogs.prefix(25)
        return VStack(spacing: GramgramSpacing.sm) {
            SubsystemSearchPill(prompt: "Search Peer to Block", text: $blockSearchQuery)

            VStack(spacing: 0) {
                if candidates.isEmpty {
                    Text("No matching conversations.")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(GramgramSpacing.md)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(candidates)) { dialog in
                                let isChatSender = dialog.kind != .direct && dialog.kind != .bot
                                let targetId = isChatSender ? dialog.id : dialog.peerId
                                HStack(spacing: GramgramSpacing.sm) {
                                    PeerAvatarView(dialog: dialog, avatarURL: store.fileURL(for: dialog.avatarFileId), size: 32)
                                    Text(dialog.title)
                                        .font(GramgramTypography.bodyMessage)
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    Spacer()
                                    Button("Block", role: .destructive) {
                                        Task {
                                            do {
                                                try await store.setSenderBlocked(id: targetId, isChat: isChatSender, isBlocked: true)
                                            } catch {
                                                errorMessage = error.localizedDescription
                                            }
                                        }
                                    }
                                    .font(GramgramTypography.controlLabel)
                                    .foregroundStyle(SubsystemTahoeStyle.callHangupRed)
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, GramgramSpacing.md)
                                .padding(.vertical, GramgramSpacing.xs)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .frame(maxHeight: 160)
                }
            }
            .subsystemGroupCard(cornerRadius: 14)
        }
    }

    private func reloadAllPrivacyState() async {
        isLoading = true
        await store.loadBlockedSenders()
        await store.refreshActiveSessions()
        for spec in Self.privacySpecs {
            let summary = await store.fetchPrivacyRule(settingKey: spec.key)
            rulesByKey[spec.key] = summary
        }
        isLoading = false
    }
}
