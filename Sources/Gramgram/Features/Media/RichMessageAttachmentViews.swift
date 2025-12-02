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

// MARK: - 2. Telegram Gift / Collectible Gift / Gifted Premium / Stars Card (`history_view_gift.cpp`)

public struct TelegramGiftAttachmentView: View {
    public let store: GramgramStore
    public let gift: TelegramGiftAttachment
    public let isOutgoing: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var primaryFg: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryFg: Color {
        isOutgoing ? .white.opacity(0.78) : GramgramPalette.secondaryLabel
    }

    public var body: some View {
        VStack(alignment: .center, spacing: 8) {
            if let sticker = gift.sticker {
                StickerBubbleView(
                    store: store,
                    sticker: sticker,
                    isAnimatedEmojiOverride: true,
                    timestampText: nil
                )
                .frame(width: 96, height: 96)
            } else {
                ZStack {
                    Circle()
                        .fill(
                            isOutgoing
                                ? Color.white.opacity(0.18)
                                : GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.16 : 0.10)
                        )
                        .frame(width: 56, height: 56)

                    Image(systemName: gift.starCount > 0 ? "star.fill" : "gift.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(isOutgoing ? Color.white : GramgramPalette.iMessageBlue)
                }
                .padding(.top, 2)
            }

            VStack(spacing: 2) {
                Text(gift.kindTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primaryFg)
                    .multilineTextAlignment(.center)

                if !gift.subtitle.isEmpty {
                    Text(gift.subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(secondaryFg)
                        .multilineTextAlignment(.center)
                }
            }

            if !gift.caption.text.isEmpty {
                FormattedTextView(
                    content: gift.caption,
                    isOutgoingBubble: isOutgoing,
                    baseFont: .system(size: 12.5, weight: .regular),
                    baseFontSize: 12.5,
                    lineSpacing: 1.5
                )
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
            }

            if let codeSlug = gift.giftCodeSlug, !codeSlug.isEmpty {
                Button {
                    if let url = URL(string: "https://t.me/giftcode/\(codeSlug)") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text("Open Gift Link")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isOutgoing ? GramgramPalette.iMessageBlue : .white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(isOutgoing ? Color.white : GramgramPalette.iMessageBlue)
                        )
                }
                .buttonStyle(TactilePressButtonStyle())
                .padding(.top, 2)
            } else {
                Button {
                    let parsedCollectibleNumber: Int? = {
                        let source = "\(gift.kindTitle) \(gift.subtitle)"
                        guard let hashIdx = source.firstIndex(of: "#") else { return nil }
                        let digits = source[source.index(after: hashIdx)...].prefix { $0.isNumber }
                        return Int(digits)
                    }()
                    store.inspectedReceivedGift = ReceivedPeerGiftItem(
                        id: "bubble-gift-\(gift.kindTitle.hashValue)-\(gift.starCount)",
                        receivedGiftId: "",
                        giftId: 0,
                        title: gift.kindTitle,
                        collectibleNumber: parsedCollectibleNumber,
                        isCollectible: gift.isUpgradedCollectible,
                        ownerName: store.selectedDialog?.title ?? "Recipient",
                        senderName: "",
                        date: .now,
                        messageText: gift.caption.text,
                        starCount: gift.starCount,
                        convertStarCount: gift.starCount,
                        modelName: gift.isUpgradedCollectible ? gift.subtitle : nil,
                        modelRarityPermille: nil,
                        symbolName: nil,
                        symbolRarityPermille: nil,
                        backdropName: nil,
                        backdropRarityPermille: nil,
                        backdropCenterRGB: nil,
                        backdropEdgeRGB: nil,
                        issuedCount: nil,
                        totalIssuedCount: nil,
                        exportUrl: nil,
                        sticker: gift.sticker
                    )
                } label: {
                    Text("View Gift")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isOutgoing ? GramgramPalette.iMessageBlue : .white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(isOutgoing ? Color.white : GramgramPalette.iMessageBlue)
                        )
                }
                .buttonStyle(TactilePressButtonStyle())
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
        .frame(minWidth: 216, maxWidth: 272)
    }
}

// MARK: - 3. Interactive Telegram Checklist / Todo List Card (`messageChecklist`, `history_view_todo_list.cpp`)

public struct ChecklistAttachmentView: View {
    public let store: GramgramStore
    public let chatId: Int64
    public let messageId: Int64
    public let checklist: ChecklistAttachment
    public let isOutgoing: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var primaryFg: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryFg: Color {
        isOutgoing ? .white.opacity(0.76) : GramgramPalette.secondaryLabel
    }

    private var dividerColor: Color {
        isOutgoing ? Color.white.opacity(0.16) : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08)
    }

    public var body: some View {
        let completedCount = checklist.items.filter(\.isCompleted).count
        let canToggle = isOutgoing || checklist.othersCanMarkTasksAsDone

        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                FormattedTextView(
                    content: checklist.title,
                    isOutgoingBubble: isOutgoing,
                    baseFont: .system(size: 14, weight: .semibold),
                    baseFontSize: 14,
                    lineSpacing: 2
                )

                Text("\(completedCount) of \(checklist.items.count) completed")
                    .font(.system(size: 11.5, weight: .regular).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(secondaryFg)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(checklist.items.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 {
                        Rectangle()
                            .fill(dividerColor)
                            .frame(height: 0.5)
                            .padding(.leading, 28)
                    }

                    Button {
                        guard canToggle else { return }
                        Task {
                            await store.toggleChecklistTask(
                                chatId: chatId,
                                messageId: messageId,
                                taskId: item.id,
                                isCompleted: item.isCompleted
                            )
                        }
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            ZStack {
                                if item.isCompleted {
                                    Circle()
                                        .fill(isOutgoing ? Color.white : GramgramPalette.iMessageBlue)
                                        .frame(width: 18, height: 18)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(isOutgoing ? GramgramPalette.iMessageBlue : .white)
                                } else {
                                    Circle()
                                        .strokeBorder(
                                            isOutgoing ? Color.white.opacity(0.68) : GramgramPalette.secondaryLabel.opacity(0.55),
                                            lineWidth: 1.5
                                        )
                                        .frame(width: 18, height: 18)
                                }
                            }
                            .frame(width: 18, height: 18)
                            .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.bottom] - 3 }

                            Text(item.text.text)
                                .font(.system(size: 13))
                                .strikethrough(item.isCompleted)
                                .foregroundStyle(item.isCompleted ? secondaryFg : primaryFg)
                                .multilineTextAlignment(.leading)

                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6.5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canToggle)
                }
            }
        }
        .padding(.vertical, 2)
        .frame(minWidth: 236, maxWidth: 300, alignment: .leading)
    }
}

// MARK: - 4. 1:1 `tdesktop` `Iv::RichPage` Rich Message Card (`messageRichMessage` — Headings, Lists, Code, Quotes, Tables, Photos, Buttons)

public struct RichMessageBlocksAttachmentView: View {
    public let store: GramgramStore
    public let message: ChatMessage
    public let blocks: [InstantViewBlock]
    public let isRTL: Bool
    public let isFull: Bool
    public let isOutgoing: Bool
    public let onEntityAction: (FormattedEntityAction) -> Void

    @Environment(\.colorScheme) private var colorScheme

    public init(
        store: GramgramStore,
        message: ChatMessage,
        blocks: [InstantViewBlock],
        isRTL: Bool,
        isFull: Bool,
        isOutgoing: Bool,
        onEntityAction: @escaping (FormattedEntityAction) -> Void
    ) {
        self.store = store
        self.message = message
        self.blocks = blocks
        self.isRTL = isRTL
        self.isFull = isFull
        self.isOutgoing = isOutgoing
        self.onEntityAction = onEntityAction
    }

    private var primaryFg: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryFg: Color {
        isOutgoing ? .white.opacity(0.80) : GramgramPalette.secondaryLabel
    }

    private var accentFg: Color {
        isOutgoing ? .white : GramgramPalette.iMessageBlue
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                renderBlock(block)
            }
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .frame(minWidth: 180, maxWidth: message.isChannelPost ? 430 : 380, alignment: .leading)
        .task(id: "\(message.chatId)-\(message.id)-\(isFull)") {
            if !isFull || blocks.isEmpty {
                await store.hydrateFullRichMessageIfNeeded(chatId: message.chatId, messageId: message.id)
            }
        }
    }

    @ViewBuilder
    private func renderBlock(_ block: InstantViewBlock) -> some View {
        switch block {
        case .kicker(_, let text):
            Text(text.text.uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(accentFg)

        case .title(_, let text):
            FormattedTextView(
                content: text,
                isOutgoingBubble: isOutgoing,
                baseFont: .system(size: 16.5, weight: .bold),
                baseFontSize: 16.5,
                lineSpacing: 2,
                onEntityAction: onEntityAction
            )

        case .subtitle(_, let text):
            FormattedTextView(
                content: text,
                isOutgoingBubble: isOutgoing,
                baseFont: .system(size: 14, weight: .medium),
                baseFontSize: 14,
                lineSpacing: 2,
                onEntityAction: onEntityAction
            )

        case .authorDate(_, let author, let date):
            HStack(spacing: 5) {
                if !author.isEmpty {
                    Text(author)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(secondaryFg)
                }
                if let date {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryFg)
                }
            }

        case .header(_, let text, let level):
            let size: CGFloat = level <= 1 ? 15.5 : (level == 2 ? 14.5 : 13.5)
            FormattedTextView(
                content: text,
                isOutgoingBubble: isOutgoing,
                baseFont: .system(size: size, weight: .bold),
                baseFontSize: size,
                lineSpacing: 2,
                onEntityAction: onEntityAction
            )
            .padding(.top, 2)

        case .paragraph(_, let content):
            if !content.text.isEmpty {
                FormattedTextView(
                    content: content,
                    isOutgoingBubble: isOutgoing,
                    baseFont: GramgramTypography.bodyMessage,
                    baseFontSize: 13,
                    lineSpacing: 2.2,
                    onEntityAction: onEntityAction
                )
            }

        case .blockquote(_, let text, let credit):
            HStack(alignment: .top, spacing: 8) {
                Capsule()
                    .fill(accentFg)
                    .frame(width: 2.5)

                VStack(alignment: .leading, spacing: 3) {
                    FormattedTextView(
                        content: text,
                        isOutgoingBubble: isOutgoing,
                        baseFont: .system(size: 13),
                        baseFontSize: 13,
                        lineSpacing: 2,
                        onEntityAction: onEntityAction
                    )
                    if !credit.text.isEmpty {
                        Text("— \(credit.text)")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(secondaryFg)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isOutgoing ? Color.white.opacity(0.14) : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
            )

        case .preformatted(_, let code, let language):
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(language.isEmpty ? "CODE" : language.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(secondaryFg)
                    Spacer()
                    Button {
                        store.copyToPasteboard(code)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(accentFg)
                    }
                    .buttonStyle(.plain)
                }

                Text(code)
                    .font(GramgramTypography.codeBlock)
                    .foregroundStyle(primaryFg)
                    .textSelection(.enabled)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isOutgoing ? Color.black.opacity(0.22) : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.055))
            )

        case .photo(_, let photo, let caption):
            VStack(alignment: .leading, spacing: 4) {
                ProgressivePhotoMediaView(
                    store: store,
                    message: message,
                    photo: photo,
                    maxBubbleWidth: message.isChannelPost ? 396 : 344,
                    maxBubbleHeight: 320,
                    fillsMaxBubbleWidth: false,
                    topCorners: 12,
                    bottomCorners: 12
                )
                if !caption.text.isEmpty {
                    FormattedTextView(
                        content: caption,
                        isOutgoingBubble: isOutgoing,
                        baseFont: .system(size: 12),
                        baseFontSize: 12,
                        onEntityAction: onEntityAction
                    )
                }
            }

        case .list(_, let items, let isOrdered):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(isOrdered ? "\(idx + 1)." : "•")
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(accentFg)
                            .frame(minWidth: 14, alignment: .trailing)

                        FormattedTextView(
                            content: item,
                            isOutgoingBubble: isOutgoing,
                            baseFont: GramgramTypography.bodyMessage,
                            baseFontSize: 13,
                            lineSpacing: 2,
                            onEntityAction: onEntityAction
                        )
                    }
                }
            }

        case .table(_, let headers, let rows):
            VStack(alignment: .leading, spacing: 0) {
                if !headers.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                            Text(h)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(primaryFg)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    Rectangle().fill(secondaryFg.opacity(0.25)).frame(height: 0.5)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            FormattedTextView(
                                content: cell,
                                isOutgoingBubble: isOutgoing,
                                baseFont: .system(size: 12),
                                baseFontSize: 12,
                                onEntityAction: onEntityAction
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    if rIdx + 1 < rows.count {
                        Rectangle().fill(secondaryFg.opacity(0.18)).frame(height: 0.5)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isOutgoing ? Color.white.opacity(0.12) : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
            )

        case .button(_, let text, let url):
            Button {
                if let parsed = URL(string: url) {
                    Task { await store.openTelegramOrExternalURL(parsed) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(text)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5, weight: .bold))
                }
                .foregroundStyle(isOutgoing ? GramgramPalette.iMessageBlue : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isOutgoing ? Color.white : GramgramPalette.iMessageBlue)
                )
            }
            .buttonStyle(TactilePressButtonStyle())

        case .divider:
            Rectangle()
                .fill(secondaryFg.opacity(0.24))
                .frame(height: 0.5)
                .padding(.vertical, 2)
        }
    }
}
