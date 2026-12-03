import SwiftUI

// MARK: - Live Group Call Models (`Data::GroupCall` / `Data::GroupCallParticipant`)

public struct LiveGroupCallInfo: Equatable, Sendable {
    public var id: Int32
    public var title: String
    public var canBeManaged: Bool
    public var canToggleMuteNewParticipants: Bool
    public var muteNewParticipants: Bool
    public var participantCount: Int
    public var isJoined: Bool
    public var scheduledStartDate: Int
    public var isRtmpStream: Bool
}

public struct GroupCallJoinAsOption: Identifiable, Equatable, Sendable {
    public let key: String
    public let peerId: Int64
    public let isChat: Bool
    public let title: String
    public let avatarFileId: Int32?

    public var id: String { key }

    var senderJSON: TDJSON {
        isChat
            ? ["@type": "messageSenderChat", "chat_id": .int(peerId)]
            : ["@type": "messageSenderUser", "user_id": .int(peerId)]
    }
}

public struct LiveGroupCallParticipant: Identifiable, Equatable, Sendable {
    public let key: String
    public let peerId: Int64
    public let isChat: Bool
    public var name: String
    public var avatarFileId: Int32?
    public var colorSlot: PeerColorSlot
    public var bio: String
    public var isCurrentUser: Bool
    public var isSpeaking: Bool
    public var isHandRaised: Bool
    public var hasVideo: Bool
    public var audioSsrc: UInt32
    public var volumeLevel: Int
    public var videoEndpointId: String?
    public var videoSourceGroups: [GroupVideoSourceGroupSpec]
    public var isMutedForAll: Bool
    public var isMutedForMe: Bool
    public var canUnmuteSelf: Bool
    public var canBeMutedForAll: Bool
    public var canBeUnmutedForAll: Bool
    public var canBeMutedForMe: Bool
    public var canBeUnmutedForMe: Bool
    public var order: Int64

    public var id: String { key }
}

// MARK: - Store: Group Call State, Updates & Permission-Gated Actions

extension GramgramStore {
    static func groupCallParticipantKey(_ sender: TDJSON) -> (key: String, peerId: Int64, isChat: Bool)? {
        if sender.typeName == "messageSenderUser", let uid = sender["user_id"].int64Value { return ("u\(uid)", uid, false) }
        if sender.typeName == "messageSenderChat", let cid = sender["chat_id"].int64Value { return ("c\(cid)", cid, true) }
        return nil
    }

    private static func parseParticipantVideoInfo(_ info: TDJSON) -> (endpointId: String, groups: [GroupVideoSourceGroupSpec])? {
        guard info != .null,
              let endpoint = info["endpoint_id"].stringValue,
              !endpoint.isEmpty
        else { return nil }
        var groups: [GroupVideoSourceGroupSpec] = []
        for grp in info["source_groups"].arrayValue ?? [] {
            let sem = grp["semantics"].stringValue ?? ""
            let ids = (grp["source_ids"].arrayValue ?? []).compactMap { item -> UInt32? in
                guard let raw = item.int32Value else { return nil }
                return UInt32(bitPattern: raw)
            }
            if !sem.isEmpty, !ids.isEmpty {
                groups.append(GroupVideoSourceGroupSpec(semantics: sem, sourceIds: ids))
            }
        }
        return (endpoint, groups)
    }

    internal func applyLiveGroupCall(_ json: TDJSON) {
        guard let id = json["id"].int32Value else { return }
        let isJoined = json["is_joined"].boolValue ?? false
        let isActive = json["is_active"].boolValue ?? true
        liveGroupCallInfoById[id] = LiveGroupCallInfo(
            id: id,
            title: json["title"].stringValue ?? "",
            canBeManaged: json["can_be_managed"].boolValue ?? false,
            canToggleMuteNewParticipants: json["can_toggle_mute_new_participants"].boolValue ?? false,
            muteNewParticipants: json["mute_new_participants"].boolValue ?? false,
            participantCount: json["participant_count"].intValue ?? 0,
            isJoined: isJoined,
            scheduledStartDate: json["scheduled_start_date"].intValue ?? 0,
            isRtmpStream: json["is_rtmp_stream"].boolValue ?? false
        )
        if !isActive, CallMediaController.shared.activeGroupCallId == id {
            CallMediaController.shared.leaveGroupCallAudio()
        }
    }

    internal func applyLiveGroupCallParticipant(groupCallId: Int32, _ json: TDJSON) {
        guard let ids = Self.groupCallParticipantKey(json["participant_id"]) else { return }
        let order = Int64(json["order"].stringValue ?? "") ?? json["order"].int64Value ?? 0

        var list = liveGroupCallParticipantsById[groupCallId] ?? []
        guard order != 0 else {
            list.removeAll { $0.key == ids.key }
            liveGroupCallParticipantsById[groupCallId] = list
            syncGroupIncomingVideoIfNeeded(groupCallId: groupCallId)
            return
        }

        let user = ids.isChat ? nil : usersById[ids.peerId]
        let chat = ids.isChat ? dialogsById[ids.peerId] : nil
        if !ids.isChat, user == nil {
            Task { [weak self] in
                guard let self,
                      let resp = try? await self.engine.send(["@type": "getUser", "user_id": .int(ids.peerId)]),
                      let profile = TDLibMapper.parseUser(resp)
                else { return }
                self.usersById[profile.id] = profile
                self.refreshLiveParticipantIdentity(groupCallId: groupCallId, key: ids.key)
            }
        }

        let rawAudioSource = json["audio_source_id"].int32Value ?? 0
        let audioSsrc = UInt32(bitPattern: rawAudioSource)
        let primaryVideo = Self.parseParticipantVideoInfo(json["video_info"])
            ?? Self.parseParticipantVideoInfo(json["screen_sharing_video_info"])
        let isCurrent = json["is_current_user"].boolValue ?? false
        let mutedForAll = json["is_muted_for_all_users"].boolValue ?? false
        let canUnmuteSelf = json["can_unmute_self"].boolValue ?? true

        // Mirror admin forced-mute onto local WebRTC microphone capture immediately (`calls_group_call.cpp`)
        if isCurrent, mutedForAll, CallMediaController.shared.activeGroupCallId == groupCallId, !CallMediaController.shared.isGroupCallMuted {
            CallMediaController.shared.setGroupMuted(true)
        }

        let participant = LiveGroupCallParticipant(
            key: ids.key,
            peerId: ids.peerId,
            isChat: ids.isChat,
            name: user?.fullName ?? chat?.title ?? "Participant",
            avatarFileId: user?.avatarFileId ?? chat?.avatarFileId,
            colorSlot: .from(peerId: ids.peerId),
            bio: json["bio"].stringValue ?? "",
            isCurrentUser: isCurrent,
            isSpeaking: json["is_speaking"].boolValue ?? false,
            isHandRaised: json["is_hand_raised"].boolValue ?? false,
            hasVideo: primaryVideo != nil,
            audioSsrc: audioSsrc,
            volumeLevel: json["volume_level"].intValue ?? 10_000,
            videoEndpointId: primaryVideo?.endpointId,
            videoSourceGroups: primaryVideo?.groups ?? [],
            isMutedForAll: mutedForAll,
            isMutedForMe: json["is_muted_for_current_user"].boolValue ?? false,
            canUnmuteSelf: canUnmuteSelf,
            canBeMutedForAll: json["can_be_muted_for_all_users"].boolValue ?? false,
            canBeUnmutedForAll: json["can_be_unmuted_for_all_users"].boolValue ?? false,
            canBeMutedForMe: json["can_be_muted_for_current_user"].boolValue ?? false,
            canBeUnmutedForMe: json["can_be_unmuted_for_current_user"].boolValue ?? false,
            order: order
        )

        if let idx = list.firstIndex(where: { $0.key == ids.key }) {
            list[idx] = participant
        } else {
            list.append(participant)
        }
        list.sort { lhs, rhs in
            if lhs.isCurrentUser != rhs.isCurrentUser { return lhs.isCurrentUser }
            return lhs.order > rhs.order
        }
        liveGroupCallParticipantsById[groupCallId] = list
        syncGroupIncomingVideoIfNeeded(groupCallId: groupCallId)
    }

    private func syncGroupIncomingVideoIfNeeded(groupCallId: Int32) {
        let media = CallMediaController.shared
        guard CallMediaEngine.isAvailable,
              media.activeGroupCallId == groupCallId,
              media.isGroupCallJoinedAudio
        else { return }
        let list = liveGroupCallParticipantsById[groupCallId] ?? []
        let specs: [GroupParticipantVideoSpec] = list.compactMap { p in
            guard !p.isCurrentUser, let ep = p.videoEndpointId, !ep.isEmpty else { return nil }
            return GroupParticipantVideoSpec(
                endpointId: ep,
                audioSsrc: p.audioSsrc,
                userId: p.peerId,
                sourceGroups: p.videoSourceGroups
            )
        }
        media.syncGroupIncomingVideo(specs)
    }

    private func refreshLiveParticipantIdentity(groupCallId: Int32, key: String) {
        guard var list = liveGroupCallParticipantsById[groupCallId],
              let idx = list.firstIndex(where: { $0.key == key }),
              let user = usersById[list[idx].peerId]
        else { return }
        list[idx].name = user.fullName
        list[idx].avatarFileId = user.avatarFileId
        liveGroupCallParticipantsById[groupCallId] = list
    }

    /// Loads call info and the first page of participants; later changes arrive as TDLib updates.
    public func loadLiveGroupCall(groupCallId: Int32) async {
        guard groupCallId != 0 else { return }
        if let resp = try? await engine.send(["@type": "getGroupCall", "group_call_id": .int(Int64(groupCallId))]) {
            applyLiveGroupCall(resp)
        }
        _ = try? await engine.send([
            "@type": "loadGroupCallParticipants",
            "group_call_id": .int(Int64(groupCallId)),
            "limit": 60
        ])
    }

    /// Loads available identities (`getVideoChatAvailableParticipants`) the user may speak as in `chatId`.
    public func loadGroupCallJoinAsOptions(chatId: Int64) async -> [GroupCallJoinAsOption] {
        var result: [GroupCallJoinAsOption] = []
        if let me = currentUser {
            result.append(
                GroupCallJoinAsOption(
                    key: "u\(me.id)",
                    peerId: me.id,
                    isChat: false,
                    title: me.fullName,
                    avatarFileId: me.avatarFileId
                )
            )
        }
        guard let resp = try? await engine.send([
            "@type": "getVideoChatAvailableParticipants",
            "chat_id": .int(chatId)
        ]) else {
            return result
        }
        for sender in resp["participant_ids"].arrayValue ?? [] {
            guard let ids = Self.groupCallParticipantKey(sender),
                  !result.contains(where: { $0.key == ids.key })
            else { continue }
            if ids.isChat {
                if dialogsById[ids.peerId] == nil,
                   let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(ids.peerId)])
                {
                    ingestChat(chatJson)
                }
                let chat = dialogsById[ids.peerId]
                result.append(
                    GroupCallJoinAsOption(
                        key: ids.key,
                        peerId: ids.peerId,
                        isChat: true,
                        title: chat?.title ?? "Channel",
                        avatarFileId: chat?.avatarFileId
                    )
                )
            } else {
                let user = usersById[ids.peerId]
                result.append(
                    GroupCallJoinAsOption(
                        key: ids.key,
                        peerId: ids.peerId,
                        isChat: false,
                        title: user?.fullName ?? "Account",
                        avatarFileId: user?.avatarFileId
                    )
                )
            }
        }
        return result
    }

    /// Joins real WebRTC audio/video in `groupCallId` via `GroupInstanceCustomImpl` + TDLib `joinVideoChat`.
    public func joinLiveGroupCallAudio(
        groupCallId: Int32,
        chatId: Int64,
        joinAs: GroupCallJoinAsOption? = nil
    ) async {
        guard CallMediaEngine.isAvailable, groupCallId != 0 else { return }
        guard await ensureCallPermission(.microphone) else { return }

        // Hang up any ongoing direct call before entering a group voice chat (`Calls::Instance` exclusivity)
        if let directId = activeCall?.id {
            await discardCall(callId: directId)
        }

        do {
            try await CallMediaController.shared.joinGroupCallAudio(
                groupCallId: groupCallId,
                startMuted: true
            ) { [weak self] ssrc, payloadJson in
                guard let self else { return "" }
                var req: [String: TDJSON] = [
                    "@type": "joinVideoChat",
                    "group_call_id": .int(Int64(groupCallId)),
                    "join_parameters": [
                        "@type": "groupCallJoinParameters",
                        "audio_source_id": .int(Int64(Int32(bitPattern: ssrc))),
                        "payload": .string(payloadJson),
                        "is_muted": true,
                        "is_my_video_enabled": false
                    ],
                    "invite_hash": ""
                ]
                if let joinAs {
                    req["participant_id"] = joinAs.senderJSON
                }
                let resp = try await self.engine.send(req)
                return resp["text"].stringValue ?? ""
            }
            TelegramCallSoundPlayer.shared.playOneShot("group_call_start")
            await loadLiveGroupCall(groupCallId: groupCallId)
            syncGroupIncomingVideoIfNeeded(groupCallId: groupCallId)
        } catch {
            presentToast((error as? TDLibError)?.message ?? error.localizedDescription, kind: .error)
        }
    }

    /// Toggles own microphone in `groupCallId`, or raises/lowers hand when muted by admins (`canUnmuteSelf == false`).
    public func toggleSelfGroupCallMicrophoneOrHand(groupCallId: Int32) async {
        let media = CallMediaController.shared
        guard media.activeGroupCallId == groupCallId, media.isGroupCallJoinedAudio else { return }

        let meParticipant = (liveGroupCallParticipantsById[groupCallId] ?? []).first(where: \.isCurrentUser)
        if media.isGroupCallMuted, let meParticipant, !meParticipant.canUnmuteSelf {
            let nextHand = !meParticipant.isHandRaised
            await setGroupCallHandRaised(groupCallId: groupCallId, raised: nextHand)
            return
        }

        let nextMuted = !media.isGroupCallMuted
        media.setGroupMuted(nextMuted)
        if let meParticipant {
            _ = try? await engine.send([
                "@type": "toggleGroupCallParticipantIsMuted",
                "group_call_id": .int(Int64(groupCallId)),
                "participant_id": senderJSON(for: meParticipant),
                "is_muted": .bool(nextMuted)
            ])
        } else if currentUser?.id != nil {
            await toggleGroupCallMicMuted(groupCallId: groupCallId, isMuted: nextMuted)
        }
    }

    public func setGroupCallHandRaised(groupCallId: Int32, raised: Bool) async {
        let list = liveGroupCallParticipantsById[groupCallId] ?? []
        let sender: TDJSON
        if let me = list.first(where: \.isCurrentUser) {
            sender = senderJSON(for: me)
        } else if let uid = currentUser?.id {
            sender = ["@type": "messageSenderUser", "user_id": .int(uid)]
        } else {
            return
        }
        do {
            _ = try await engine.send([
                "@type": "toggleGroupCallParticipantIsHandRaised",
                "group_call_id": .int(Int64(groupCallId)),
                "participant_id": sender,
                "is_hand_raised": .bool(raised)
            ])
            presentToast(raised ? "Hand raised — admins were notified" : "Hand lowered", kind: .info)
        } catch {
            presentToast(error.message, kind: .error)
        }
    }

    public func toggleSelfGroupCallVideo(groupCallId: Int32, isScreencast: Bool = false) async {
        let media = CallMediaController.shared
        guard CallMediaEngine.isAvailable, media.activeGroupCallId == groupCallId, media.isGroupCallJoinedAudio else { return }

        let currentlyOn = isScreencast ? media.isGroupScreenSharing : media.isGroupCameraOn
        if currentlyOn {
            media.setGroupVideoEnabled(false, isScreencast: isScreencast)
            if !isScreencast {
                _ = try? await engine.send([
                    "@type": "toggleGroupCallIsMyVideoEnabled",
                    "group_call_id": .int(Int64(groupCallId)),
                    "is_my_video_enabled": false
                ])
            }
            return
        }

        if !isScreencast {
            guard await ensureCallPermission(.camera) else { return }
        }
        media.setGroupVideoEnabled(true, isScreencast: isScreencast)
        if !isScreencast {
            _ = try? await engine.send([
                "@type": "toggleGroupCallIsMyVideoEnabled",
                "group_call_id": .int(Int64(groupCallId)),
                "is_my_video_enabled": true
            ])
        }
    }

    public func setGroupCallParticipantVolume(
        groupCallId: Int32,
        participant: LiveGroupCallParticipant,
        percent: Int
    ) async {
        let clampedPercent = min(max(percent, 1), 200)
        let tdVolume = clampedPercent * 100 // TDLib `1...20000` (`10000` == 100%)
        CallMediaController.shared.setGroupParticipantVolume(
            ssrc: participant.audioSsrc,
            volume: Double(clampedPercent) / 100.0
        )
        _ = try? await engine.send([
            "@type": "setGroupCallParticipantVolumeLevel",
            "group_call_id": .int(Int64(groupCallId)),
            "participant_id": senderJSON(for: participant),
            "volume_level": .int(Int64(tdVolume))
        ])
    }

    private func senderJSON(for participant: LiveGroupCallParticipant) -> TDJSON {
        participant.isChat
            ? ["@type": "messageSenderChat", "chat_id": .int(participant.peerId)]
            : ["@type": "messageSenderUser", "user_id": .int(participant.peerId)]
    }

    /// Permission-gated mute control: only offers what TDLib flagged (`can_be_*`), mirroring `tdesktop` menus.
    public func setGroupCallParticipantMuted(groupCallId: Int32, participant: LiveGroupCallParticipant, muted: Bool) async {
        do {
            _ = try await engine.send([
                "@type": "toggleGroupCallParticipantIsMuted",
                "group_call_id": .int(Int64(groupCallId)),
                "participant_id": senderJSON(for: participant),
                "is_muted": .bool(muted)
            ])
        } catch {
            presentToast(error.message, kind: .error)
        }
    }

    public func setGroupCallMuteNewParticipants(groupCallId: Int32, mute: Bool) async {
        liveGroupCallInfoById[groupCallId]?.muteNewParticipants = mute
        do {
            _ = try await engine.send([
                "@type": "toggleGroupCallMuteNewParticipants",
                "group_call_id": .int(Int64(groupCallId)),
                "mute_new_participants": .bool(mute)
            ])
        } catch {
            liveGroupCallInfoById[groupCallId]?.muteNewParticipants = !mute
            presentToast(error.message, kind: .error)
        }
    }

    public func renameGroupCall(groupCallId: Int32, title: String) async {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != liveGroupCallInfoById[groupCallId]?.title else { return }
        liveGroupCallInfoById[groupCallId]?.title = clean
        _ = try? await engine.send([
            "@type": "setGroupCallTitle",
            "group_call_id": .int(Int64(groupCallId)),
            "title": .string(clean)
        ])
    }
}
