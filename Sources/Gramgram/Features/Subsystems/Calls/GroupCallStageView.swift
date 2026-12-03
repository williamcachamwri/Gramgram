import SwiftUI

/// Group / supergroup / channel voice & video chat stage modeled after FaceTime on macOS and `tdesktop`
/// `Calls::GroupCall` (`calls_group_call.cpp`), backed by `tgcalls::GroupInstanceCustomImpl` when available.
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
    @State private var joinAsOptions: [GroupCallJoinAsOption] = []
    @State private var selectedJoinAs: GroupCallJoinAsOption?
    @State private var mediaController = CallMediaController.shared

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore, chatId: Int64) {
        self.store = store
        self.chatId = chatId
    }

    private var groupCallId: Int32 { snapshot?.groupCallId ?? 0 }
    private var info: LiveGroupCallInfo? { store.liveGroupCallInfoById[groupCallId] }
    private var participants: [LiveGroupCallParticipant] { store.liveGroupCallParticipantsById[groupCallId] ?? [] }
    private var canManage: Bool { info?.canBeManaged ?? snapshot?.canBeManaged ?? false }
    private var isJoinedAudioHere: Bool {
        mediaController.activeGroupCallId == groupCallId && mediaController.isGroupCallJoinedAudio
    }
    private var currentParticipant: LiveGroupCallParticipant? {
        participants.first(where: \.isCurrentUser)
    }

    private let columns = [GridItem(.adaptive(minimum: 136, maximum: 210), spacing: 10)]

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
        .frame(width: 500, height: 600)
        .environment(\.colorScheme, .dark)
        .task {
            let aliases = await store.loadGroupCallJoinAsOptions(chatId: chatId)
            joinAsOptions = aliases
            selectedJoinAs = aliases.first

            let hasActive = (store.dialogsById[chatId]?.activeGroupCallId ?? 0) != 0
            snapshot = await store.loadOrStartGroupCallSnapshot(chatId: chatId, createIfMissing: !hasActive && canStart)
            if let id = snapshot?.groupCallId {
                await store.loadLiveGroupCall(groupCallId: id)
                if CallMediaEngine.isAvailable && mediaController.activeGroupCallId != id {
                    await store.joinLiveGroupCallAudio(groupCallId: id, chatId: chatId, joinAs: selectedJoinAs)
                } else {
                    TelegramCallSoundPlayer.shared.playOneShot("group_call_start")
                }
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

                HStack(spacing: 6) {
                    if isJoinedAudioHere {
                        Circle()
                            .fill(mediaController.isGroupCallConnected ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                    }
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.72))
                }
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
        let countText = "\(count) \(count == 1 ? "participant" : "participants")"
        if mediaController.activeGroupCallId == groupCallId && mediaController.isGroupCallConnecting {
            return "\(countText) · connecting audio…"
        }
        if isJoinedAudioHere {
            return mediaController.isGroupCallConnected ? "\(countText) · connected" : "\(countText) · connecting…"
        }
        return countText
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
                        GroupCallTile(
                            store: store,
                            mediaController: mediaController,
                            groupCallId: groupCallId,
                            participant: participant
                        )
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

            if CallMediaEngine.isAvailable && isJoinedAudioHere {
                Menu("Volume (\(participant.volumeLevel / 100)%)") {
                    ForEach([25, 50, 100, 150, 200], id: \.self) { pct in
                        Button("\(pct)%") {
                            Task {
                                await store.setGroupCallParticipantVolume(
                                    groupCallId: groupCallId,
                                    participant: participant,
                                    percent: pct
                                )
                            }
                        }
                    }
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
        let needsHandRaise = isJoinedAudioHere
            && mediaController.isGroupCallMuted
            && (currentParticipant?.canUnmuteSelf == false)
        let handRaised = currentParticipant?.isHandRaised == true
        let videoActive = isJoinedAudioHere && (mediaController.isGroupCameraOn || mediaController.isGroupScreenSharing)

        return VStack(spacing: 10) {
            if !CallMediaEngine.isAvailable {
                Label("You can see who's here, but audio and video aren't available in this version.", systemImage: "speaker.slash")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            } else if !isJoinedAudioHere && !mediaController.isGroupCallConnecting {
                Button {
                    Task { await store.joinLiveGroupCallAudio(groupCallId: groupCallId, chatId: chatId, joinAs: selectedJoinAs) }
                } label: {
                    Label("Join Audio", systemImage: "waveform")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(SubsystemTahoeStyle.callAcceptGreen)
            }

            HStack(spacing: 14) {
                if CallMediaEngine.isAvailable && isJoinedAudioHere {
                    controlButton(
                        symbol: videoActive ? "video.fill" : "video.slash.fill",
                        title: videoActive ? "Turn Camera Off" : "Turn Camera On",
                        prominent: videoActive
                    ) {
                        Task { await store.toggleSelfGroupCallVideo(groupCallId: groupCallId, isScreencast: false) }
                    }

                    if needsHandRaise {
                        controlButton(
                            symbol: "hand.raised.fill",
                            title: handRaised ? "Lower Hand" : "Raise Hand to Speak",
                            prominent: handRaised
                        ) {
                            Task { await store.toggleSelfGroupCallMicrophoneOrHand(groupCallId: groupCallId) }
                        }
                    } else {
                        controlButton(
                            symbol: mediaController.isGroupCallMuted ? "mic.slash.fill" : "mic.fill",
                            title: mediaController.isGroupCallMuted ? "Unmute Microphone" : "Mute Microphone",
                            prominent: !mediaController.isGroupCallMuted
                        ) {
                            Task { await store.toggleSelfGroupCallMicrophoneOrHand(groupCallId: groupCallId) }
                        }
                    }
                }

                controlButton(symbol: "person.badge.plus", title: "Add People", prominent: isInvitePopoverPresented) {
                    if store.contacts.isEmpty { Task { await store.loadContacts() } }
                    inviteSearchQuery = ""
                    selectedInviteIds.removeAll()
                    isInvitePopoverPresented.toggle()
                }
                .popover(isPresented: $isInvitePopoverPresented, arrowEdge: .top) {
                    if let snap = snapshot { invitePopover(snap: snap) }
                }

                moreOptionsMenu

                leaveButton
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 36))
        }
        .padding(.bottom, 20)
    }

    private var moreOptionsMenu: some View {
        Menu {
            if CallMediaEngine.isAvailable && isJoinedAudioHere {
                Button {
                    Task { await store.toggleSelfGroupCallVideo(groupCallId: groupCallId, isScreencast: true) }
                } label: {
                    Label(
                        mediaController.isGroupScreenSharing ? "Stop Sharing Screen" : "Share Screen",
                        systemImage: "rectangle.inset.filled.and.person.filled"
                    )
                }

                Button {
                    mediaController.setGroupNoiseSuppression(!mediaController.isGroupNoiseSuppressionEnabled)
                } label: {
                    Label(
                        mediaController.isGroupNoiseSuppressionEnabled ? "Noise Suppression: On" : "Noise Suppression: Off",
                        systemImage: "waveform.badge.minus"
                    )
                }

                if !mediaController.inputDevices.isEmpty {
                    Menu("Microphone") {
                        Button("System Default") { mediaController.selectInputDevice(uid: "") }
                        Divider()
                        ForEach(mediaController.inputDevices) { dev in
                            Button(dev.name) { mediaController.selectInputDevice(uid: dev.uid) }
                        }
                    }
                }

                if !mediaController.outputDevices.isEmpty {
                    Menu("Audio Output") {
                        Button("System Default") { mediaController.selectOutputDevice(uid: "") }
                        Divider()
                        ForEach(mediaController.outputDevices) { dev in
                            Button(dev.name) { mediaController.selectOutputDevice(uid: dev.uid) }
                        }
                    }
                }

                Divider()
            }

            if CallMediaEngine.isAvailable && joinAsOptions.count > 1 {
                Menu("Display As") {
                    ForEach(joinAsOptions) { opt in
                        Button {
                            selectedJoinAs = opt
                            Task {
                                await store.joinLiveGroupCallAudio(groupCallId: groupCallId, chatId: chatId, joinAs: opt)
                            }
                        } label: {
                            HStack {
                                Text(opt.title)
                                if selectedJoinAs?.key == opt.key { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
            }

            if let info, info.canToggleMuteNewParticipants {
                Button {
                    Task { await store.setGroupCallMuteNewParticipants(groupCallId: groupCallId, mute: !info.muteNewParticipants) }
                } label: {
                    Label(
                        info.muteNewParticipants ? "Allow New Members to Speak" : "Mute New Members",
                        systemImage: info.muteNewParticipants ? "mic.fill" : "mic.slash.fill"
                    )
                }
            }

            if let link = snapshot?.inviteLink, !link.isEmpty {
                Button {
                    store.copyToPasteboard(link)
                    store.presentToast("Invite link copied", kind: .copied)
                } label: {
                    Label("Copy Invite Link", systemImage: "link")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.white.opacity(0.16)))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("More Voice Chat Options")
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
                        if let id = snapshot?.groupCallId {
                            await store.loadLiveGroupCall(groupCallId: id)
                            if CallMediaEngine.isAvailable {
                                await store.joinLiveGroupCallAudio(groupCallId: id, chatId: chatId, joinAs: selectedJoinAs)
                            }
                        }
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

/// One participant tile: FaceTime-style live video or gradient avatar card with mute / hand / speaking indicators.
private struct GroupCallTile: View {
    @Bindable var store: GramgramStore
    var mediaController: CallMediaController
    let groupCallId: Int32
    let participant: LiveGroupCallParticipant

    var body: some View {
        let stops = TelegramPeerColor(slot: participant.colorSlot).monogramGradientStops(highContrast: false)
        let isHere = mediaController.activeGroupCallId == groupCallId && mediaController.isGroupCallJoinedAudio
        let isMuted = participant.isCurrentUser && isHere
            ? mediaController.isGroupCallMuted
            : (participant.isMutedForAll || participant.isMutedForMe)
        let liveRms = isHere
            ? (participant.isCurrentUser ? mediaController.micAudioLevel : (mediaController.groupAudioLevelsBySsrc[participant.audioSsrc] ?? 0))
            : 0
        let activelySpeaking = !isMuted && (participant.isSpeaking || liveRms > 0.06)
        let showingLocalVideo = participant.isCurrentUser && isHere && (mediaController.isGroupCameraOn || mediaController.isGroupScreenSharing)
        let remoteEndpoint = (!participant.isCurrentUser && isHere) ? participant.videoEndpointId : nil

        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [(stops.first ?? .blue).opacity(0.55), (stops.last ?? .purple).opacity(0.35)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if showingLocalVideo {
                CallPixelBufferView(
                    pipe: mediaController.localGroupVideoPipe,
                    mirrored: !mediaController.isGroupScreenSharing
                )
            } else if let ep = remoteEndpoint, !ep.isEmpty {
                CallPixelBufferView(
                    pipe: mediaController.groupVideoPipe(for: ep),
                    mirrored: false
                )
            } else {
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
            }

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
            .background(Capsule().fill(Color.black.opacity(0.46)))
            .padding(8)
        }
        .frame(height: 138)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 5) {
                if participant.isHandRaised {
                    badge("hand.raised.fill", tint: Color.yellow)
                }
                if participant.hasVideo || showingLocalVideo {
                    badge("video.fill", tint: Color.white)
                }
            }
            .padding(8)
        }
        .overlay {
            if activelySpeaking {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.green, lineWidth: 3)
            }
        }
        .animation(.easeOut(duration: 0.18), value: activelySpeaking)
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
