import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Creation mode for `CreateGroupOrChannelSheet`, mapping `tdesktop` group, supergroup/forum, and channel flows.
public enum GroupOrChannelCreationMode: String, CaseIterable, Identifiable, Sendable {
    case basicGroup
    case supergroup
    case channel

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .basicGroup: "Group"
        case .supergroup: "Supergroup"
        case .channel: "Channel"
        }
    }

    public var namePlaceholder: String {
        switch self {
        case .basicGroup: "Group Name"
        case .supergroup: "Supergroup Name"
        case .channel: "Channel Name"
        }
    }

    public var subtitle: String {
        switch self {
        case .basicGroup: "Private group chat for friends and small teams."
        case .supergroup: "Community group with admin roles, unified history, and optional Topics."
        case .channel: "Broadcast announcements to unlimited subscribers."
        }
    }

    public var symbolName: String {
        switch self {
        case .basicGroup: "person.2.fill"
        case .supergroup: "person.3.fill"
        case .channel: "megaphone.fill"
        }
    }
}

/// Sleek, minimalist 1:1 Apple `Messages.app` & `Contacts.app` macOS Tahoe Liquid Glass sheet
/// for creating **Groups**, **Supergroups (with Forum Topics)**, and **Channels**.
public struct CreateGroupOrChannelSheet: View {
    private struct CandidateMember: Identifiable, Hashable {
        let userId: Int64
        let title: String
        let subtitle: String
        let avatarFileId: Int32?
        let colorSlot: PeerColorSlot
        let isOnline: Bool

        var id: Int64 { userId }
    }

    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var modePillNamespace

    @State private var mode: GroupOrChannelCreationMode
    @State private var title: String = ""
    @State private var aboutDescription: String = ""
    @State private var enableForumTopics: Bool = false
    @State private var selectedAvatarURL: URL?
    @State private var selectedAvatarPreview: NSImage?
    @State private var memberSearchQuery: String = ""
    @State private var selectedUserIds: [Int64] = []
    @State private var isCreating: Bool = false
    @State private var errorMessage: String?

    @FocusState private var isTitleFieldFocused: Bool

    public init(store: GramgramStore, initialMode: GroupOrChannelCreationMode = .basicGroup) {
        self.store = store
        self._mode = State(initialValue: initialMode)
    }

    private var candidateMembers: [CandidateMember] {
        var seen = Set<Int64>()
        if let meId = store.currentUser?.id {
            seen.insert(meId)
        }
        var items: [CandidateMember] = []

        // 1. Direct message conversations (always have rich hydrated names & avatars!)
        let dmByPeerId: [Int64: DialogSummary] = Dictionary(
            store.dialogs
                .filter { $0.kind == .direct && $0.peerId > 0 }
                .map { ($0.peerId, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for contact in store.contacts where !contact.isBot {
            guard seen.insert(contact.id).inserted else { continue }
            let dm = dmByPeerId[contact.id]
            let rawName = contact.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackTitle = dm?.title.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? (!contact.username.isEmpty ? "@\(contact.username)" : (!contact.phoneNumber.isEmpty ? "+\(contact.phoneNumber)" : ""))
            let resolvedTitle = !rawName.isEmpty ? rawName : fallbackTitle
            guard !resolvedTitle.isEmpty else { continue }

            let sub: String = if !contact.username.isEmpty {
                "@\(contact.username)"
            } else if !contact.phoneNumber.isEmpty {
                contact.phoneNumber.hasPrefix("+") ? contact.phoneNumber : "+\(contact.phoneNumber)"
            } else {
                contact.presence.subtitle
            }

            items.append(
                CandidateMember(
                    userId: contact.id,
                    title: resolvedTitle,
                    subtitle: sub,
                    avatarFileId: contact.avatarFileId ?? dm?.avatarFileId,
                    colorSlot: contact.colorSlot,
                    isOnline: contact.presence.isOnlineIndicatorVisible || dm?.presence == .online
                )
            )
        }

        for dialog in store.dialogs where dialog.kind == .direct && dialog.peerId > 0 {
            guard seen.insert(dialog.peerId).inserted else { continue }
            let cleanTitle = dialog.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanTitle.isEmpty else { continue }
            items.append(
                CandidateMember(
                    userId: dialog.peerId,
                    title: cleanTitle,
                    subtitle: dialog.handle.isEmpty ? dialog.presence.subtitle : dialog.handle,
                    avatarFileId: dialog.avatarFileId,
                    colorSlot: dialog.colorSlot,
                    isOnline: dialog.presence == .online
                )
            )
        }

        let needle = memberSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return items
            .filter { member in
                guard !needle.isEmpty else { return true }
                return member.title.localizedStandardContains(needle)
                    || member.subtitle.localizedStandardContains(needle)
            }
            .sorted { lhs, rhs in
                if lhs.isOnline != rhs.isOnline { return lhs.isOnline && !rhs.isOnline }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    private var canSubmit: Bool {
        let hasTitle = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasTitle && !isCreating else { return false }
        if mode == .basicGroup {
            return !selectedUserIds.isEmpty
        }
        return true
    }

    public var body: some View {
        VStack(spacing: 0) {
            floatingHeaderBar

            ScrollView {
                VStack(spacing: 16) {
                    liquidGlassModeSwitcher

                    avatarAndIdentityHeroCard

                    membersSelectionSection

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GramgramPalette.destructive)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 20)
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        }
        .frame(width: 468, height: 590)
        .onAppear {
            DispatchQueue.main.async {
                isTitleFieldFocused = true
            }
        }
        .task {
            await store.loadContacts()
        }
    }

    // MARK: - Top Liquid Glass Header Bar

    private var floatingHeaderBar: some View {
        HStack(spacing: 12) {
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
            .keyboardShortcut(.cancelAction)
            .help("Cancel")

            Spacer()

            Text("New \(mode.title)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .contentTransition(.interpolate)

            Spacer()

            Button {
                submitCreation()
            } label: {
                HStack(spacing: 5) {
                    if isCreating {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white)
                    }
                    Text("Create")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canSubmit ? Color.white : GramgramPalette.tertiaryLabel)
                }
                .padding(.horizontal, 14)
                .frame(height: 30)
            }
            .buttonStyle(TactilePressButtonStyle())
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: canSubmit,
                tint: canSubmit ? GramgramPalette.iMessageBlue : nil,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
            .keyboardShortcut(.defaultAction)
            .disabled(!canSubmit)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Sliding Liquid Glass Segmented Switcher (`Group` | `Supergroup` | `Channel`)

    private var liquidGlassModeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(GroupOrChannelCreationMode.allCases) { item in
                let isActive = (mode == item)
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        mode = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.symbolName)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                    }
                    .foregroundStyle(isActive ? Color.white : GramgramPalette.primaryLabel)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background {
                        if isActive {
                            Capsule()
                                .fill(GramgramPalette.iMessageBlue)
                                .matchedGeometryEffect(id: "activeCreationModeCapsule", in: modePillNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    // MARK: - Clean Apple Contacts-Style Avatar + Flush Title/Description Card

    private var avatarAndIdentityHeroCard: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Button {
                    chooseAvatarImage()
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        if let preview = selectedAvatarPreview {
                            Image(nsImage: preview)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 72, height: 72)
                                .clipShape(Circle())
                        } else if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            PeerAvatarView(
                                peerID: Int64(abs(title.hashValue % 10_000) + 1),
                                title: title,
                                avatarURL: nil,
                                size: 72,
                                overridePalette: TelegramPeerColor(slot: .blue),
                                isDecorative: true
                            )
                        } else {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                GramgramPalette.iMessageBlue.opacity(0.24),
                                                GramgramPalette.iMessageBlue.opacity(0.10)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                Image(systemName: mode.symbolName)
                                    .font(.system(size: 26, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                            }
                            .frame(width: 72, height: 72)
                        }

                        ZStack {
                            Circle()
                                .fill(GramgramPalette.iMessageBlue)
                            Image(systemName: "camera.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 24, height: 24)
                    }
                }
                .buttonStyle(TactilePressButtonStyle())
                .help("Choose Photo")

                Text(mode.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 0) {
                TextField(mode.namePlaceholder, text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .focused($isTitleFieldFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                if mode != .basicGroup {
                    Divider()
                        .opacity(0.45)
                        .padding(.leading, 14)

                    TextField("Description (Optional)", text: $aboutDescription, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .lineLimit(1...3)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                }

                if mode == .supergroup {
                    Divider()
                        .opacity(0.45)
                        .padding(.leading, 14)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Forum Topics")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text("Split discussions into dedicated topic threads")
                                .font(.system(size: 11.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        Spacer()
                        Toggle("", isOn: $enableForumTopics)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(GramgramPalette.iMessageBlue)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 14)
        }
    }

    // MARK: - Clean Members / Subscribers Picker with Selected Chips

    private var membersSelectionSection: some View {
        let allCandidates = candidateMembers
        let selectedMap = Dictionary(uniqueKeysWithValues: allCandidates.map { ($0.userId, $0) })

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(mode == .channel ? "Invite Subscribers (Optional)" : "Add Members")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Spacer()

                if !selectedUserIds.isEmpty {
                    Text("\(selectedUserIds.count) selected")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, 4)

            if !selectedUserIds.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(selectedUserIds, id: \.self) { uid in
                            if let item = selectedMap[uid] {
                                HStack(spacing: 5) {
                                    PeerAvatarView(
                                        peerID: item.userId,
                                        title: item.title,
                                        avatarURL: store.fileURL(for: item.avatarFileId),
                                        size: 18,
                                        overridePalette: TelegramPeerColor(slot: item.colorSlot),
                                        isDecorative: true
                                    )
                                    Text(item.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Button {
                                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                            selectedUserIds.removeAll { $0 == uid }
                                        }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.white.opacity(0.84))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.leading, 4)
                                .padding(.trailing, 7)
                                .padding(.vertical, 3.5)
                                .background(Capsule().fill(GramgramPalette.iMessageBlue))
                                .transition(.scale(scale: 0.88).combined(with: .opacity))
                            }
                        }
                    }
                }
            }

            SubsystemSearchPill(prompt: "Search people", text: $memberSearchQuery)

            VStack(spacing: 0) {
                if allCandidates.isEmpty {
                    VStack(spacing: 4) {
                        Image(systemName: "person.2")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Text(memberSearchQuery.isEmpty ? "No Contacts Found" : "No Matching People")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        if mode == .basicGroup && memberSearchQuery.isEmpty {
                            Text("Switch to Supergroup or Channel to create without initial members.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(allCandidates.enumerated()), id: \.element.id) { index, member in
                                memberRow(member)
                                if index + 1 < allCandidates.count {
                                    Divider()
                                        .opacity(0.38)
                                        .padding(.leading, 62)
                                }
                            }
                        }
                    }
                    .frame(minHeight: 168, maxHeight: 220)
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 14)
        }
    }

    private func memberRow(_ member: CandidateMember) -> some View {
        let isSelected = selectedUserIds.contains(member.userId)

        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                if let idx = selectedUserIds.firstIndex(of: member.userId) {
                    selectedUserIds.remove(at: idx)
                } else {
                    selectedUserIds.append(member.userId)
                }
            }
        } label: {
            HStack(spacing: 11) {
                PeerAvatarView(
                    peerID: member.userId,
                    title: member.title,
                    avatarURL: store.fileURL(for: member.avatarFileId),
                    size: 36,
                    isOnline: member.isOnline,
                    overridePalette: TelegramPeerColor(slot: member.colorSlot),
                    isDecorative: true
                )

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(member.title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    if !member.subtitle.isEmpty {
                        Text(member.subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(member.isOnline ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }
                }

                Spacer()

                ZStack {
                    if isSelected {
                        Circle()
                            .fill(GramgramPalette.iMessageBlue)
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Circle()
                            .strokeBorder(GramgramPalette.tertiaryLabel.opacity(0.65), lineWidth: 1.5)
                    }
                }
                .frame(width: 20, height: 20)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: member.avatarFileId) {
            if let fileId = member.avatarFileId, store.fileURL(for: fileId) == nil {
                store.downloadFile(fileId: fileId)
            }
        }
    }

    // MARK: - Actions

    private func chooseAvatarImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) {
            selectedAvatarURL = url
            selectedAvatarPreview = img
        }
    }

    private func submitCreation() {
        guard canSubmit else { return }
        errorMessage = nil
        isCreating = true
        let memberList = selectedUserIds
        let avatarURL = selectedAvatarURL

        Task {
            do {
                let createdChatId: Int64
                switch mode {
                case .basicGroup:
                    createdChatId = try await store.createBasicGroup(title: title, userIds: memberList)
                case .supergroup:
                    createdChatId = try await store.createSupergroupOrChannel(
                        title: title,
                        description: aboutDescription,
                        isChannel: false,
                        isForum: enableForumTopics,
                        memberUserIds: memberList
                    )
                case .channel:
                    createdChatId = try await store.createSupergroupOrChannel(
                        title: title,
                        description: aboutDescription,
                        isChannel: true,
                        isForum: false,
                        memberUserIds: memberList
                    )
                }

                if let avatarURL, let staged = try? GramgramStore.stageUploadFile(avatarURL) {
                    _ = try? await store.engine.send([
                        "@type": "setChatPhoto",
                        "chat_id": .int(createdChatId),
                        "photo": [
                            "@type": "inputChatPhotoStatic",
                            "photo": [
                                "@type": "inputFileLocal",
                                "path": .string(staged.path(percentEncoded: false))
                            ]
                        ]
                    ])
                }

                isCreating = false
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isCreating = false
            }
        }
    }
}
