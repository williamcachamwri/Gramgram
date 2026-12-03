import AppKit
import SwiftUI

/// Clean, minimal Apple `Messages.app` + `Contacts.app` Liquid Glass popover displayed when left-clicking
/// a reaction count pill (`❤️ 1`, `🔥 1`, `🎉 1`) on any message bubble.
public struct MessageReactionActorsPopoverView: View {
    @Bindable public var store: GramgramStore
    public let message: ChatMessage
    public let initialReaction: MessageReaction
    public let onToggleReaction: (MessageReaction) -> Void
    public let onDismiss: () -> Void

    @State private var selectedFilterKey: String
    @State private var actors: [MessageInteractionActorItem] = []
    @State private var isLoading: Bool = true
    @State private var hoveredActorID: String?
    @State private var hasAppeared: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        store: GramgramStore,
        message: ChatMessage,
        initialReaction: MessageReaction,
        onToggleReaction: @escaping (MessageReaction) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.store = store
        self.message = message
        self.initialReaction = initialReaction
        self.onToggleReaction = onToggleReaction
        self.onDismiss = onDismiss
        let seedKey = Self.filterKey(for: initialReaction)
        self._selectedFilterKey = State(initialValue: message.reactions.count > 1 ? seedKey : "__all__")
    }

    private static func filterKey(for reaction: MessageReaction) -> String {
        if let cid = reaction.customEmojiId, cid != 0 {
            return "ce:\(cid)"
        }
        return TelegramReactionCatalog.colorPresentationEmoji(reaction.emoji)
    }

    private var liveMessage: ChatMessage {
        store.messagesByChatId[message.chatId]?.first(where: { $0.id == message.id }) ?? message
    }

    private var activeReactionForToggle: MessageReaction {
        let reactions = liveMessage.reactions
        if selectedFilterKey != "__all__" {
            if selectedFilterKey.hasPrefix("ce:"),
               let cid = Int64(selectedFilterKey.dropFirst(3)),
               let match = reactions.first(where: { $0.customEmojiId == cid })
            {
                return match
            }
            if let match = reactions.first(where: {
                ($0.customEmojiId == nil || $0.customEmojiId == 0)
                    && TelegramReactionCatalog.colorPresentationEmoji($0.emoji) == selectedFilterKey
            }) {
                return match
            }
        }
        if let cid = initialReaction.customEmojiId, cid != 0,
           let match = reactions.first(where: { $0.customEmojiId == cid })
        {
            return match
        }
        let normalizedInitial = TelegramReactionCatalog.colorPresentationEmoji(initialReaction.emoji)
        if let match = reactions.first(where: { rx in
            let isEmojiOnly = (rx.customEmojiId == nil || rx.customEmojiId == 0)
            return isEmojiOnly && TelegramReactionCatalog.colorPresentationEmoji(rx.emoji) == normalizedInitial
        }) {
            return match
        }
        return initialReaction
    }

    private var reactionActorsOnly: [MessageInteractionActorItem] {
        actors.filter { $0.reactionEmoji != nil || ($0.customEmojiId ?? 0) != 0 }
    }

    private var filteredActors: [MessageInteractionActorItem] {
        let base = reactionActorsOnly
        guard selectedFilterKey != "__all__" else { return base }
        if selectedFilterKey.hasPrefix("ce:"),
           let cid = Int64(selectedFilterKey.dropFirst(3))
        {
            return base.filter { $0.customEmojiId == cid }
        }
        let normalizedTarget = TelegramReactionCatalog.colorPresentationEmoji(selectedFilterKey)
        return base.filter { item in
            guard let emoji = item.reactionEmoji else { return false }
            return TelegramReactionCatalog.colorPresentationEmoji(emoji) == normalizedTarget
        }
    }

    private var totalReactionCount: Int {
        let sum = liveMessage.reactions.reduce(0) { $0 + $1.count }
        return max(sum, reactionActorsOnly.count)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topHeaderAndFilterStrip
                .padding(.horizontal, 12)
                .padding(.top, 11)
                .padding(.bottom, 8)

            Rectangle()
                .fill(GramgramPalette.separator.opacity(0.65))
                .frame(height: 0.5)

            contentListSection
        }
        .frame(width: 288)
        .scaleEffect(hasAppeared ? 1.0 : 0.95, anchor: .top)
        .opacity(hasAppeared ? 1.0 : 0.0)
        .onAppear {
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                    hasAppeared = true
                }
            }
        }
        .task(id: message.id) {
            isLoading = true
            let loaded = await store.fetchMessageViewersAndReactors(
                chatId: message.chatId,
                messageId: message.id,
                isOutgoing: false
            )
            for item in loaded {
                if let avId = item.avatarFileId {
                    store.downloadFile(fileId: avId, priority: 32)
                }
            }
            withAnimation(GramgramMotion.resolved(.spring(response: 0.26, dampingFraction: 0.86), reduceMotion: reduceMotion)) {
                actors = loaded
                isLoading = false
            }
        }
    }

    // MARK: - Header + Reaction Filter Capsules + 1-Click Toggle Pill

    private var topHeaderAndFilterStrip: some View {
        let toggleTarget = activeReactionForToggle
        let isMine = toggleTarget.isSelectedByMe

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("\(totalReactionCount) \(totalReactionCount == 1 ? "Reaction" : "Reactions")")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .contentTransition(.numericText())

                Spacer(minLength: 4)

                Button {
                    onToggleReaction(toggleTarget)
                    if totalReactionCount <= 1 && isMine {
                        onDismiss()
                    }
                } label: {
                    HStack(spacing: 4) {
                        reactionGlyph(for: toggleTarget, size: 13)
                        Text(isMine ? "Remove" : "React")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(isMine ? .white : GramgramPalette.iMessageBlue)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(
                                isMine
                                    ? GramgramPalette.iMessageBlue
                                    : GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.18 : 0.12)
                            )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(TactilePressButtonStyle())
            }

            if liveMessage.reactions.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        filterPill(
                            key: "__all__",
                            count: totalReactionCount
                        ) {
                            Text("All")
                                .font(.system(size: 11.5, weight: .semibold))
                        }

                        ForEach(liveMessage.reactions) { rx in
                            let key = Self.filterKey(for: rx)
                            filterPill(key: key, count: rx.count) {
                                reactionGlyph(for: rx, size: 13)
                            }
                        }
                    }
                }
            }
        }
    }

    private func filterPill<Icon: View>(
        key: String,
        count: Int,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isSelected = (selectedFilterKey == key)
        return Button {
            withAnimation(GramgramMotion.resolved(.spring(response: 0.24, dampingFraction: 0.86), reduceMotion: reduceMotion)) {
                selectedFilterKey = key
            }
        } label: {
            HStack(spacing: 4) {
                icon()
                Text(GramgramStore.formatCompactCount(count))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .opacity(isSelected ? 0.95 : 0.78)
            }
            .foregroundStyle(isSelected ? .white : GramgramPalette.primaryLabel)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(
                        isSelected
                            ? GramgramPalette.iMessageBlue
                            : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressButtonStyle())
    }

    // MARK: - Reactor Rows (`Contacts.app` + `Messages.app` )

    @ViewBuilder
    private var contentListSection: some View {
        if isLoading {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading reactions…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
        } else if !filteredActors.isEmpty {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(filteredActors) { actor in
                        actorRow(actor)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 268)
        } else {
            // Anonymous broadcast channel posts where Telegram hides individual reactor identities
            let activeRx = activeReactionForToggle
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(liveMessage.reactions.prefix(5)) { rx in
                        HStack(spacing: 3.5) {
                            reactionGlyph(for: rx, size: 17)
                            Text(GramgramStore.formatCompactCount(rx.count))
                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(GramgramPalette.primaryLabel)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                        )
                    }
                }

                Text(
                    liveMessage.isChannelPost
                        ? "Individual reactors are hidden in channels."
                        : "\(max(1, activeRx.count)) \(activeRx.count == 1 ? "person" : "people") reacted."
                )
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .padding(.vertical, 18)
        }
    }

    private func actorRow(_ actor: MessageInteractionActorItem) -> some View {
        let isHovered = (hoveredActorID == actor.id)
        let avatarSlot = actor.avatarFileId.map { store.fileSlot(for: $0) }
        let resolvedAvatarURL = avatarSlot?.localURL ?? store.fileURL(for: actor.avatarFileId)

        return Button {
            onDismiss()
            if actor.isUser {
                if actor.peerId == store.currentUser?.id {
                    store.isMyProfilePresented = true
                } else {
                    store.inspectedPeerUserId = actor.peerId
                }
            } else {
                store.selectedChatId = actor.peerId
            }
        } label: {
            HStack(spacing: 10) {
                PeerAvatarView(
                    peerID: actor.peerId,
                    title: actor.displayName,
                    avatarURL: resolvedAvatarURL,
                    size: 32,
                    overridePalette: TelegramPeerColor(slot: actor.colorSlot),
                    isDecorative: true
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(actor.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    if let ts = actor.timestamp {
                        Text(ts.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 10.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }

                Spacer(minLength: 6)

                if let customId = actor.customEmojiId, customId != 0 {
                    CustomEmojiInlineIconView(
                        store: store,
                        customEmojiId: customId,
                        size: 19,
                        allowsAnimation: true
                    )
                } else if let emoji = actor.reactionEmoji {
                    Text(TelegramReactionCatalog.colorPresentationEmoji(emoji))
                        .font(.system(size: 18))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                if isHovered {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.055))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredActorID = actor.id
            } else if hoveredActorID == actor.id {
                hoveredActorID = nil
            }
        }
    }

    @ViewBuilder
    private func reactionGlyph(for reaction: MessageReaction, size: CGFloat) -> some View {
        if let customId = reaction.customEmojiId, customId != 0 {
            CustomEmojiInlineIconView(
                store: store,
                customEmojiId: customId,
                size: size + 1,
                allowsAnimation: true
            )
        } else {
            Text(reaction.emoji.isEmpty ? "❤️" : TelegramReactionCatalog.colorPresentationEmoji(reaction.emoji))
                .font(.system(size: size))
        }
    }
}
