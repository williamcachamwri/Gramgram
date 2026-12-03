import SwiftUI

/// Poll whose per-option voters are shown (`tdesktop` `PollVotesBox` / `getPollVoters`).
public struct PollVotersTarget: Identifiable, Equatable, Sendable {
    public let chatId: Int64
    public let messageId: Int64
    public let question: String
    public let options: [PollOptionItem]

    public var id: String { "poll-voters-\(chatId)-\(messageId)" }
}

public struct PollVoterRow: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let name: String
    public let avatarFileId: Int32?
    public let colorSlot: PeerColorSlot
    public let isChat: Bool
}

extension GramgramStore {
    /// Whether voters can be listed: public (non-anonymous) poll with at least one vote.
    public static func canInspectPollVoters(_ poll: PollAttachment) -> Bool {
        !poll.isAnonymous && poll.totalVoterCount > 0
    }

    /// One page of voters for `optionIndex` (`getPollVoters`).
    public func fetchPollVoters(
        chatId: Int64,
        messageId: Int64,
        optionIndex: Int,
        offset: Int,
        limit: Int = 50
    ) async -> (rows: [PollVoterRow], totalCount: Int) {
        guard let resp = try? await engine.send([
            "@type": "getPollVoters",
            "chat_id": .int(chatId),
            "message_id": .int(messageId),
            "option_id": .int(Int64(optionIndex)),
            "offset": .int(Int64(offset)),
            "limit": .int(Int64(limit))
        ]) else {
            return ([], 0)
        }

        var rows: [PollVoterRow] = []
        for sender in resp["senders"].arrayValue ?? [] {
            if sender.typeName == "messageSenderUser", let uid = sender["user_id"].int64Value {
                if usersById[uid] == nil,
                   let json = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                   let profile = TDLibMapper.parseUser(json) {
                    usersById[profile.id] = profile
                }
                let user = usersById[uid]
                if let avatarId = user?.avatarFileId, localFileURLs[avatarId] == nil {
                    downloadFile(fileId: avatarId, priority: 14)
                }
                rows.append(PollVoterRow(
                    id: uid,
                    name: user?.fullName ?? "User",
                    avatarFileId: user?.avatarFileId,
                    colorSlot: .from(peerId: uid),
                    isChat: false
                ))
            } else if sender.typeName == "messageSenderChat", let cid = sender["chat_id"].int64Value {
                let chat = dialogsById[cid]
                rows.append(PollVoterRow(
                    id: cid,
                    name: chat?.title ?? "Channel",
                    avatarFileId: chat?.avatarFileId,
                    colorSlot: .from(peerId: cid),
                    isChat: true
                ))
            }
        }
        return (rows, resp["total_count"].intValue ?? rows.count)
    }
}

/// Apple Contacts-style list of who voted for which option.
public struct PollVotersSheetView: View {
    @Bindable public var store: GramgramStore
    public let target: PollVotersTarget

    @State private var selectedOption: Int
    @State private var rowsByOption: [Int: [PollVoterRow]] = [:]
    @State private var totalsByOption: [Int: Int] = [:]
    @State private var isLoading = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore, target: PollVotersTarget) {
        self.store = store
        self.target = target
        let firstWithVotes = target.options.first(where: { $0.voterCount > 0 })?.index ?? 0
        self._selectedOption = State(initialValue: firstWithVotes)
    }

    private var currentRows: [PollVoterRow] { rowsByOption[selectedOption] ?? [] }

    private var canLoadMore: Bool {
        currentRows.count < (totalsByOption[selectedOption] ?? 0)
    }

    public var body: some View {
        VStack(spacing: 0) {
            header

            optionPills
                .padding(.bottom, 8)

            Divider().opacity(0.45)

            if currentRows.isEmpty && isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if currentRows.isEmpty {
                ContentUnavailableView(
                    "No Votes",
                    systemImage: "chart.bar",
                    description: Text("Nobody chose this option yet.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(currentRows) { row in
                            voterRow(row)
                        }

                        if canLoadMore {
                            Button {
                                Task { await load(option: selectedOption, reset: false) }
                            } label: {
                                Text(isLoading ? "Loading…" : "Show More")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoading)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
            }
        }
        .frame(width: 400, height: 480)
        .task(id: selectedOption) {
            if rowsByOption[selectedOption] == nil {
                await load(option: selectedOption, reset: true)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Poll Results")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Text(target.question)
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var optionPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(target.options) { option in
                    let isSelected = option.index == selectedOption
                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            selectedOption = option.index
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(option.text.text)
                                .lineLimit(1)
                            Text("\(option.voterCount)")
                                .monospacedDigit()
                                .opacity(0.75)
                        }
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : GramgramPalette.primaryLabel)
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .background(
                            Capsule().fill(
                                isSelected
                                    ? GramgramPalette.iMessageBlue
                                    : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func voterRow(_ row: PollVoterRow) -> some View {
        Button {
            guard !row.isChat else { return }
            dismiss()
            store.inspectedPeerUserId = row.id
        } label: {
            HStack(spacing: 10) {
                PeerAvatarView(
                    peerID: row.id,
                    title: row.name,
                    avatarURL: store.fileURL(for: row.avatarFileId),
                    size: 34,
                    overridePalette: TelegramPeerColor(slot: row.colorSlot),
                    isDecorative: true
                )
                Text(row.name)
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load(option: Int, reset: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let existing = reset ? [] : (rowsByOption[option] ?? [])
        let page = await store.fetchPollVoters(
            chatId: target.chatId,
            messageId: target.messageId,
            optionIndex: option,
            offset: existing.count
        )
        var merged = existing
        for row in page.rows where !merged.contains(where: { $0.id == row.id }) {
            merged.append(row)
        }
        rowsByOption[option] = merged
        totalsByOption[option] = page.totalCount
    }
}
