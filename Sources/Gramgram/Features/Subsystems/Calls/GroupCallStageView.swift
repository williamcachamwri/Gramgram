import SwiftUI

/// Group / supergroup / channel voice & video chat sheet. Participants and their permissions come live from
/// TDLib (`updateGroupCallParticipant`), laid out as FaceTime-style tiles.
public struct GroupVoiceChatSheetView: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64

    @State private var snapshot: ActiveGroupCallSnapshot?
    @State private var isLoading = true
    @State private var isInvitePopoverPresented = false
    @State private var inviteSearchQuery = ""
    @State private var selectedInviteIds: Set<Int64> = []
    @State private var isRenaming = false
    @State private var draftTitle = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore, chatId: Int64) {
        self.store = store
        self.chatId = chatId
    }

    private var groupCallId: Int32 { snapshot?.groupCallId ?? 0 }
    private var info: LiveGroupCallInfo? { store.liveGroupCallInfoById[groupCallId] }
    private var participants: [LiveGroupCallParticipant] { store.liveGroupCallParticipantsById[groupCallId] ?? [] }
    private var canManage: Bool { info?.canBeManaged ?? snapshot?.canBeManaged ?? false }

    private let columns = [GridItem(.adaptive(minimum: 128, maximum: 190), spacing: 10)]

    public var body: some View {
        let canStart = store.effectivePermissions(for: chatId).canManageVideoChats

        ZStack {
            backdrop

            VStack(spacing: 0) {
                header

                if isLoading {
                    Spacer()
                    ProgressView("Connecting to Voice Chat…")
                        .environment(\.colorScheme, .dark)
                    Spacer()
                } else if snapshot != nil {
                    participantsGrid
                    controlBar
                } else {
                    emptyState(canStart: canStart)
                }
            }
        }
        .frame(width: 480, height: 580)
        .environment(\.colorScheme, .dark)
        .task {
            let hasActive = (store.dialogsById[chatId]?.activeGroupCallId ?? 0) != 0
            snapshot = await store.loadOrStartGroupCallSnapshot(chatId: chatId, createIfMissing: !hasActive && canStart)
            if let id = snapshot?.groupCallId {
                await store.loadLiveGroupCall(groupCallId: id)
                TelegramCallSoundPlayer.shared.playOneShot("group_call_start")
            }
            isLoading = false
        }
    }

    // MARK: Chrome

    private var backdrop: some View {
        let stops = TelegramPeerColor(slot: .from(peerId: chatId)).monogramGradientStops(highContrast: false)
        return ZStack {
            LinearGradient(
                colors: [(stops.first ?? .blue).opacity(0.7), (stops.last ?? .purple).opacity(0.45), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Color.black.opacity(0.35)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if isRenaming {
                    TextField("Title", text: $draftTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 18, weight: .semibold))
                        .onSubmit { commitRename() }
                        .onExitCommand { isRenaming = false }
                } else {
                    Button {
                        guard canManage else { return }
                        draftTitle = info?.title.isEmpty == false ? (info?.title ?? "") : (snapshot?.title ?? "")
                        isRenaming = true
                    } label: {
                        Text(displayTitle)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help(canManage ? "Rename Voice Chat" : displayTitle)
                }

                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.7))
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.16)))
            }
            .buttonStyle(TactilePressButtonStyle())
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var displayTitle: String {
        if let title = info?.title, !title.isEmpty { return title }
        return snapshot?.title ?? (store.dialogsById[chatId]?.title ?? "Voice Chat")
    }

    private var subtitle: String {
        let count = max(participants.count, info?.participantCount ?? snapshot?.participantCount ?? 0)
        if let date = info?.scheduledStartDate, date > 0 {
            return "Starts \(Date(timeIntervalSince1970: TimeInterval(date)).formatted(date: .abbreviated, time: .shortened))"
        }
        return "\(count) \(count == 1 ? "participant" : "participants")"
    }

    // MARK: Participants

    private var participantsGrid: some View {
        ScrollView {
            if participants.isEmpty {
                Text("No one is speaking yet")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .padding(.top, 60)
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(participants) { participant in
                        GroupCallTile(store: store, participant: participant)
                            .contextMenu { participantMenu(participant) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
            }
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func participantMenu(_ participant: LiveGroupCallParticipant) -> some View {
        if !participant.isCurrentUser {
            if participant.isMutedForAll, participant.canBeUnmutedForAll {
                Button(participant.isHandRaised ? "Allow to Speak" : "Unmute for Everyone", systemImage: "mic.fill") {
                    Task { await store.setGroupCallParticipantMuted(groupCallId: groupCallId, participant: participant, muted: false) }
                }
            } else if !participant.isMutedForAll, participant.canBeMutedForAll {
                Button("Mute for Everyone", systemImage: "mic.slash.fill") {
                    Task { await store.setGroupCallParticipantMuted(groupCallId: groupCallId, participant: participant, muted: true) }
                }
            }

            if participant.isMutedForMe, participant.canBeUnmutedForMe {
                Button("Unmute for Me", systemImage: "speaker.wave.2.fill") {
                    Task { await store.setGroupCallParticipantMuted(groupCallId: groupCallId, participant: participant, muted: false) }
                }
            } else if !participant.isMutedForMe, participant.canBeMutedForMe, !participant.canBeMutedForAll {
                Button("Mute for Me", systemImage: "speaker.slash.fill") {
                    Task { await store.setGroupCallParticipantMuted(groupCallId: groupCallId, participant: participant, muted: true) }
                }
            }

            if !participant.isChat {
                Divider()
                Button("View Profile", systemImage: "person.crop.circle") {
                    dismiss()
                    store.inspectedPeerUserId = participant.peerId
                }
            }
        }
    }

    // MARK: Controls

    private var controlBar: some View {
        VStack(spacing: 10) {
            if !CallMediaEngine.isAvailable {
                Label("You can see who's here, but audio and video aren't available in this version.", systemImage: "speaker.slash")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            HStack(spacing: 14) {
                controlButton(symbol: "person.badge.plus", title: "Add People", prominent: isInvitePopoverPresented) {
                    if store.contacts.isEmpty { Task { await store.loadContacts() } }
                    inviteSearchQuery = ""
                    selectedInviteIds.removeAll()
                    isInvitePopoverPresented.toggle()
                }
                .popover(isPresented: $isInvitePopoverPresented, arrowEdge: .top) {
                    if let snap = snapshot { invitePopover(snap: snap) }
                }

                if let link = snapshot?.inviteLink, !link.isEmpty {
                    controlButton(symbol: "link", title: "Copy Invite Link") {
                        store.copyToPasteboard(link)
                        store.presentToast("Invite link copied", kind: .copied)
                    }
                }

                if let info, info.canToggleMuteNewParticipants {
                    controlButton(
                        symbol: info.muteNewParticipants ? "mic.slash.fill" : "mic.fill",
                        title: info.muteNewParticipants ? "New Members Are Muted" : "Mute New Members",
                        prominent: info.muteNewParticipants
                    ) {
                        Task { await store.setGroupCallMuteNewParticipants(groupCallId: groupCallId, mute: !info.muteNewParticipants) }
                    }
                }

                leaveButton
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 36))
        }
        .padding(.bottom, 20)
    }

    private func controlButton(symbol: String, title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(prominent ? Color(red: 0.08, green: 0.09, blue: 0.18) : Color.white)
                .frame(width: 52, height: 52)
                .background(Circle().fill(prominent ? Color.white : Color.white.opacity(0.16)))
                .contentShape(Circle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .help(title)
        .accessibilityLabel(title)
    }

    private var leaveButton: some View {
        Menu {
            Button("Leave Voice Chat") { leave(forEveryone: false) }
            if snapshot?.canBeManaged == true || canManage {
                Button("End Voice Chat for Everyone", role: .destructive) { leave(forEveryone: true) }
            }
        } label: {
            Image(systemName: "phone.down.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 52, height: 52)
                .background(Circle().fill(SubsystemTahoeStyle.callHangupRed))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Leave")
    }

    private func leave(forEveryone: Bool) {
        guard let id = snapshot?.groupCallId else { return }
        Task {
            await store.endOrLeaveGroupCall(groupCallId: id, endForEveryone: forEveryone, chatId: chatId)
            dismiss()
        }
    }

    private func commitRename() {
        isRenaming = false
        Task { await store.renameGroupCall(groupCallId: groupCallId, title: draftTitle) }
    }

    // MARK: Empty State

    private func emptyState(canStart: Bool) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 46))
                .foregroundStyle(Color.white.opacity(0.9))
            Text("No Active Voice Chat")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white)
            if canStart {
                Button("Start Voice Chat") {
                    isLoading = true
                    Task {
                        snapshot = await store.loadOrStartGroupCallSnapshot(chatId: chatId, createIfMissing: true)
                        if let id = snapshot?.groupCallId { await store.loadLiveGroupCall(groupCallId: id) }
                        isLoading = false
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
            } else {
                Text("Only group or channel administrators with Manage Voice Chats permission can start one.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            Spacer()
        }
    }

    // MARK: Invite

    private func invitePopover(snap: ActiveGroupCallSnapshot) -> some View {
        let alreadyIn = Set(participants.map(\.peerId))
        let query = inviteSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let pool = store.contacts.filter { !$0.isBot && !alreadyIn.contains($0.id) }
        let filtered = query.isEmpty ? pool : pool.filter {
            $0.fullName.localizedCaseInsensitiveContains(query) || $0.username.localizedCaseInsensitiveContains(query)
        }

        return VStack(alignment: .leading, spacing: 10) {
            Text("Invite to Voice Chat")
                .font(.system(size: 13.5, weight: .semibold))

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                TextField("Search contacts…", text: $inviteSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.primary.opacity(0.08), in: Capsule())

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filtered.prefix(40)) { person in
                        let chosen = selectedInviteIds.contains(person.id)
                        Button {
                            if chosen { selectedInviteIds.remove(person.id) } else { selectedInviteIds.insert(person.id) }
                        } label: {
                            HStack(spacing: 8) {
                                PeerAvatarView(
                                    peerID: person.id,
                                    title: person.fullName,
                                    avatarURL: store.fileURL(for: person.avatarFileId),
                                    size: 28,
                                    overridePalette: TelegramPeerColor(slot: person.colorSlot),
                                    isDecorative: true
                                )
                                Text(person.fullName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(chosen ? GramgramPalette.iMessageBlue : GramgramPalette.tertiaryLabel)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 180)

            HStack {
                Spacer()
                Button("Invite") {
                    let ids = Array(selectedInviteIds)
                    isInvitePopoverPresented = false
                    Task {
                        await store.inviteParticipantsToGroupCall(groupCallId: snap.groupCallId, userIds: ids)
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .controlSize(.small)
                .disabled(selectedInviteIds.isEmpty)
            }
        }
        .padding(12)
        .frame(width: 264)
    }
}

/// One participant tile: gradient avatar card with name, mute / hand / video badges and a speaking ring.
private struct GroupCallTile: View {
    @Bindable var store: GramgramStore
    let participant: LiveGroupCallParticipant

    var body: some View {
        let stops = TelegramPeerColor(slot: participant.colorSlot).monogramGradientStops(highContrast: false)
        let isMuted = participant.isMutedForAll || participant.isMutedForMe

        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [(stops.first ?? .blue).opacity(0.55), (stops.last ?? .purple).opacity(0.35)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack {
                Spacer(minLength: 6)
                PeerAvatarView(
                    peerID: participant.peerId,
                    title: participant.name,
                    avatarURL: store.fileURL(for: participant.avatarFileId),
                    size: 58,
                    overridePalette: TelegramPeerColor(slot: participant.colorSlot),
                    isDecorative: true
                )
                Spacer(minLength: 22)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 5) {
                if isMuted {
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(participant.isCurrentUser ? "You" : participant.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.38)))
            .padding(8)
        }
        .frame(height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 5) {
                if participant.isHandRaised {
                    badge("hand.raised.fill", tint: Color.yellow)
                }
                if participant.hasVideo {
                    badge("video.fill", tint: Color.white)
                }
            }
            .padding(8)
        }
        .overlay {
            if participant.isSpeaking {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.green, lineWidth: 3)
            }
        }
        .animation(.easeOut(duration: 0.18), value: participant.isSpeaking)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(participant.name)\(isMuted ? ", muted" : "")\(participant.isHandRaised ? ", hand raised" : "")")
    }

    private func badge(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Color.black.opacity(0.4)))
    }
}
