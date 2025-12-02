import AppKit
import SwiftUI

/// Clean 1:1 macOS `Messages.app` × `tdesktop` Rich Message Cards (`history_view_giveaway.cpp`,
/// `history_view_gift.cpp`, `history_view_todo_list.cpp`):
/// - Strictly anti-AI-slop: calm Apple typography, hairline separators, real TDLib `.tgs`/`.webp` gift stickers,
///   interactive checklist toggles, and zero neon double-bordered badge clutter.

// MARK: - 1. Telegram Giveaway & Giveaway Winners Card (`messageGiveaway` / `messageGiveawayWinners`)

public struct GiveawayAttachmentView: View {
    public let store: GramgramStore
    public let giveaway: GiveawayAttachment
    public let isOutgoing: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var primaryFg: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryFg: Color {
        isOutgoing ? .white.opacity(0.78) : GramgramPalette.secondaryLabel
    }

    private var accentFg: Color {
        isOutgoing ? .white : GramgramPalette.iMessageBlue
    }

    private var dividerColor: Color {
        isOutgoing ? Color.white.opacity(0.16) : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header row: Clean Apple gift/trophy icon + Title + Prize summary
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            isOutgoing
                                ? Color.white.opacity(0.18)
                                : GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.16 : 0.10)
                        )
                        .frame(width: 36, height: 36)

                    Image(systemName: giveaway.isCompletedWinnersCard ? "trophy.fill" : "gift.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(accentFg)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(giveaway.isCompletedWinnersCard ? "Giveaway Winners" : "Giveaway Prizes")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(primaryFg)

                    Text(giveaway.prizeSummary)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(secondaryFg)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)
            }

            Rectangle()
                .fill(dividerColor)
                .frame(height: 0.5)

            // Participating channels or selected winners
            if giveaway.isCompletedWinnersCard && !giveaway.winnerUserIds.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(giveaway.winnerCount.formatted()) \(giveaway.winnerCount == 1 ? "Winner" : "Winners") Selected")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(secondaryFg)

                    FlowingPeerPillsView(
                        store: store,
                        userIds: Array(giveaway.winnerUserIds.prefix(6)),
                        chatIds: [],
                        isOutgoing: isOutgoing
                    )
                }
            } else if !giveaway.boostedChatIds.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(giveaway.onlyNewSubscribers ? "Subscribe to New Channels" : "Participants")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(secondaryFg)

                    FlowingPeerPillsView(
                        store: store,
                        userIds: [],
                        chatIds: Array(giveaway.boostedChatIds.prefix(4)),
                        isOutgoing: isOutgoing
                    )
                }
            }

            // Selection Date Footer
            HStack(spacing: 5) {
                Image(systemName: giveaway.isCompletedWinnersCard ? "checkmark.circle" : "calendar")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryFg)

                Text(
                    giveaway.isCompletedWinnersCard
                        ? "Drawn \(giveaway.winnersSelectionDate.formatted(date: .abbreviated, time: .shortened))"
                        : "Winners drawn \(giveaway.winnersSelectionDate.formatted(date: .abbreviated, time: .shortened))"
                )
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(secondaryFg)

                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 2)
        .frame(minWidth: 248, maxWidth: 308, alignment: .leading)
    }
}

private struct FlowingPeerPillsView: View {
    let store: GramgramStore
    let userIds: [Int64]
    let chatIds: [Int64]
    let isOutgoing: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(chatIds, id: \.self) { cid in
                let title = store.dialogsById[cid]?.title ?? "Channel"
                Button {
                    store.selectedChatId = cid
                } label: {
                    peerChipLabel(title: title, symbol: "megaphone.fill")
                }
                .buttonStyle(.plain)
            }

            ForEach(userIds, id: \.self) { uid in
                let name = store.usersById[uid]?.fullName ?? "User #\(uid)"
                Button {
                    Task { _ = await store.openPrivateChat(userId: uid) }
                } label: {
                    peerChipLabel(title: name, symbol: "person.fill")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func peerChipLabel(title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .opacity(0.65)
        }
        .foregroundStyle(isOutgoing ? Color.white : GramgramPalette.iMessageBlue)
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(
            Capsule()
                .fill(
                    isOutgoing
                        ? Color.white.opacity(0.16)
                        : GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.14 : 0.09)
                )
        )
    }
}

