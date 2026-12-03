import SwiftUI

/// Identity a message can be posted as (`getChatAvailableMessageSenders`): yourself, an anonymous admin,
/// or a channel you manage.
public struct SendAsOption: Identifiable, Equatable, Sendable {
    public let key: String
    public let title: String
    public let subtitle: String
    public let peerId: Int64
    public let avatarFileId: Int32?
    public let needsPremium: Bool
    public let json: TDJSON

    public var id: String { key }
}

extension GramgramStore {
    static func sendAsKey(from sender: TDJSON) -> String? {
        if sender.typeName == "messageSenderUser", let uid = sender["user_id"].int64Value { return "u\(uid)" }
        if sender.typeName == "messageSenderChat", let cid = sender["chat_id"].int64Value { return "c\(cid)" }
        return nil
    }

    internal func applyChatMessageSender(_ sender: TDJSON, chatId: Int64) {
        if let key = Self.sendAsKey(from: sender) {
            if selectedSendAsKeyByChatId[chatId] != key { selectedSendAsKeyByChatId[chatId] = key }
        } else if selectedSendAsKeyByChatId[chatId] != nil {
            selectedSendAsKeyByChatId.removeValue(forKey: chatId)
        }
    }

    /// Loads the identities available for `chatId`; the picker appears only when there is more than one.
    public func loadSendAsOptions(for chatId: Int64) async {
        guard let kind = dialogsById[chatId]?.kind, kind == .supergroup || kind == .channel else {
            sendAsOptionsByChatId.removeValue(forKey: chatId)
            return
        }
        guard let resp = try? await engine.send([
            "@type": "getChatAvailableMessageSenders",
            "chat_id": .int(chatId)
        ]) else {
            sendAsOptionsByChatId.removeValue(forKey: chatId)
            return
        }

        var options: [SendAsOption] = []
        for entry in resp["senders"].arrayValue ?? [] {
            let sender = entry["sender"]
            guard let key = Self.sendAsKey(from: sender) else { continue }
            var title = "Unknown"
            var subtitle = ""
            var peerId: Int64 = 0
            var avatar: Int32?

            if sender.typeName == "messageSenderUser", let uid = sender["user_id"].int64Value {
                peerId = uid
                if usersById[uid] == nil,
                   let json = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                   let profile = TDLibMapper.parseUser(json) {
                    usersById[profile.id] = profile
                }
                title = usersById[uid]?.fullName ?? "You"
                subtitle = (uid == currentUser?.id) ? "Personal account" : ""
                avatar = usersById[uid]?.avatarFileId
            } else if sender.typeName == "messageSenderChat", let cid = sender["chat_id"].int64Value {
                peerId = cid
                if dialogsById[cid] == nil,
                   let json = try? await engine.send(["@type": "getChat", "chat_id": .int(cid)]) {
                    ingestChat(json)
                }
                title = dialogsById[cid]?.title ?? "Channel"
                subtitle = (cid == chatId) ? "Anonymous admin" : "Channel"
                avatar = dialogsById[cid]?.avatarFileId
            }
            if let avatar, localFileURLs[avatar] == nil { downloadFile(fileId: avatar, priority: 20) }
            options.append(SendAsOption(
                key: key,
                title: title,
                subtitle: subtitle,
                peerId: peerId,
                avatarFileId: avatar,
                needsPremium: entry["needs_premium"].boolValue ?? false,
                json: sender
            ))
        }
        sendAsOptionsByChatId[chatId] = options.count > 1 ? options : nil
        if sendAsOptionsByChatId[chatId] == nil { sendAsOptionsByChatId.removeValue(forKey: chatId) }
    }

    public func selectSendAs(_ option: SendAsOption, chatId: Int64) async {
        let previous = selectedSendAsKeyByChatId[chatId]
        selectedSendAsKeyByChatId[chatId] = option.key
        do {
            _ = try await engine.send([
                "@type": "setChatMessageSender",
                "chat_id": .int(chatId),
                "message_sender_id": option.json
            ])
        } catch {
            if let previous { selectedSendAsKeyByChatId[chatId] = previous } else {
                selectedSendAsKeyByChatId.removeValue(forKey: chatId)
            }
            presentToast((error as? TDLibError)?.message ?? error.localizedDescription, kind: .error)
        }
    }
}

/// Small avatar at the leading edge of the composer that opens the identity list.
struct SendAsPickerButton: View {
    @Bindable var store: GramgramStore
    let chatId: Int64

    @State private var isPresented = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if let options = store.sendAsOptionsByChatId[chatId], options.count > 1 {
            let currentKey = store.selectedSendAsKeyByChatId[chatId]
            let current = options.first(where: { $0.key == currentKey }) ?? options[0]

            Button {
                isPresented.toggle()
            } label: {
                PeerAvatarView(
                    peerID: current.peerId,
                    title: current.title,
                    avatarURL: store.fileURL(for: current.avatarFileId),
                    size: 24,
                    isDecorative: true
                )
                .frame(width: 24, height: 24)
            }
            .buttonStyle(TactilePressButtonStyle())
            .focusEffectDisabled()
            .help("Send as \(current.title)")
            .accessibilityLabel("Send as \(current.title)")
            .popover(isPresented: $isPresented, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send As")
                        .font(GramgramTypography.sectionLabel)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)

                    ForEach(options) { option in
                        Button {
                            guard !option.needsPremium else {
                                store.presentToast("Telegram Premium is required to send as this channel", kind: .info)
                                return
                            }
                            isPresented = false
                            Task { await store.selectSendAs(option, chatId: chatId) }
                        } label: {
                            HStack(spacing: 8) {
                                PeerAvatarView(
                                    peerID: option.peerId,
                                    title: option.title,
                                    avatarURL: store.fileURL(for: option.avatarFileId),
                                    size: 30,
                                    isDecorative: true
                                )
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(option.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    if !option.subtitle.isEmpty {
                                        Text(option.subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                    }
                                }
                                Spacer(minLength: 8)
                                if option.needsPremium {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                                } else if option.key == current.key {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(GramgramPalette.iMessageBlue)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .frame(width: 244)
            }
        }
    }
}
