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

    internal func applyLiveGroupCall(_ json: TDJSON) {
        guard let id = json["id"].int32Value else { return }
        liveGroupCallInfoById[id] = LiveGroupCallInfo(
            id: id,
            title: json["title"].stringValue ?? "",
            canBeManaged: json["can_be_managed"].boolValue ?? false,
            canToggleMuteNewParticipants: json["can_toggle_mute_new_participants"].boolValue ?? false,
            muteNewParticipants: json["mute_new_participants"].boolValue ?? false,
            participantCount: json["participant_count"].intValue ?? 0,
            isJoined: json["is_joined"].boolValue ?? false,
            scheduledStartDate: json["scheduled_start_date"].intValue ?? 0,
            isRtmpStream: json["is_rtmp_stream"].boolValue ?? false
        )
    }

    internal func applyLiveGroupCallParticipant(groupCallId: Int32, _ json: TDJSON) {
        guard let ids = Self.groupCallParticipantKey(json["participant_id"]) else { return }
        let order = Int64(json["order"].stringValue ?? "") ?? json["order"].int64Value ?? 0

        var list = liveGroupCallParticipantsById[groupCallId] ?? []
        guard order != 0 else {
            list.removeAll { $0.key == ids.key }
            liveGroupCallParticipantsById[groupCallId] = list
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

        let participant = LiveGroupCallParticipant(
            key: ids.key,
            peerId: ids.peerId,
            isChat: ids.isChat,
            name: user?.fullName ?? chat?.title ?? "Participant",
            avatarFileId: user?.avatarFileId ?? chat?.avatarFileId,
            colorSlot: .from(peerId: ids.peerId),
            bio: json["bio"].stringValue ?? "",
            isCurrentUser: json["is_current_user"].boolValue ?? false,
            isSpeaking: json["is_speaking"].boolValue ?? false,
            isHandRaised: json["is_hand_raised"].boolValue ?? false,
            hasVideo: json["video_info"] != .null || json["screen_sharing_video_info"] != .null,
            isMutedForAll: json["is_muted_for_all_users"].boolValue ?? false,
            isMutedForMe: json["is_muted_for_current_user"].boolValue ?? false,
            canUnmuteSelf: json["can_unmute_self"].boolValue ?? true,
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
            presentToast((error as? TDLibError)?.message ?? error.localizedDescription, kind: .error)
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
            presentToast((error as? TDLibError)?.message ?? error.localizedDescription, kind: .error)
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
