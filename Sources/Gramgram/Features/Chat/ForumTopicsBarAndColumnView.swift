import SwiftUI

/// Compact horizontal Liquid Glass Forum Topics pill bar displayed beneath the conversation header
/// when viewing a Forum Supergroup (`dialog.isForum == true`) without the side column open.
public struct ForumTopicsFloatingBar: View {
    @Bindable public var store: GramgramStore
    @Binding public var isSideColumnVisible: Bool

    @Namespace private var topicPillNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        store: GramgramStore,
        isSideColumnVisible: Binding<Bool>
    ) {
        self.store = store
        self._isSideColumnVisible = isSideColumnVisible
    }

    public var body: some View {
        let topics = store.activeForumTopics
        let chatId = store.selectedChatId ?? 0
        let canManageTopics = chatId != 0 && store.effectivePermissions(for: chatId).canManageTopics

        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        topicChip(
                            id: nil,
                            title: "All Messages",
                            symbolName: "bubble.left.and.bubble.right.fill",
                            iconColor: GramgramPalette.iMessageBlue,
                            unreadBadge: ""
                        )

                        ForEach(topics) { topic in
                            topicChip(
                                id: topic.id,
                                title: topic.name,
                                symbolName: topic.isGeneral ? "number" : (topic.isClosed ? "lock.fill" : "bubble.left.fill"),
                                iconColor: Self.topicTintColor(rgb: topic.iconColorRGB),
                                unreadBadge: topic.formattedUnreadCount
                            )
                            .contextMenu {
                                if canManageTopics {
                                    Button(topic.isPinned ? "Unpin Topic" : "Pin Topic", systemImage: topic.isPinned ? "pin.slash" : "pin") {
                                        Task { await store.toggleForumTopicPinnedState(chatId: chatId, topic: topic) }
                                    }
                                    if !topic.isGeneral {
                                        Button("Edit Topic…", systemImage: "pencil") {
                                            store.editingForumTopic = topic
                                            store.forumTopicEditorChatId = chatId
                                        }
                                    }
                                    Button(topic.isClosed ? "Reopen Topic" : "Close Topic", systemImage: topic.isClosed ? "lock.open" : "lock") {
                                        Task { await store.toggleForumTopicClosedState(chatId: chatId, topic: topic) }
                                    }
                                    if !topic.isGeneral {
                                        Divider()
                                        Button("Delete Topic", systemImage: "trash", role: .destructive) {
                                            Task { await store.deleteForumTopic(chatId: chatId, topicId: topic.id) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                }

                if canManageTopics {
                    Button {
                        store.editingForumTopic = nil
                        store.forumTopicEditorChatId = chatId
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .help("New Forum Topic")
                }

                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isSideColumnVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.squares.leading")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(TactilePressButtonStyle())
                .help("Expand Forum Topics Column")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
    }

    private func topicChip(
        id: Int64?,
        title: String,
        symbolName: String,
        iconColor: Color,
        unreadBadge: String
    ) -> some View {
        let isSelected = (store.selectedForumTopicId == id)

        return Button {
            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                store.selectForumTopic(id)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbolName)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isSelected ? .white : iconColor)

                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : GramgramPalette.primaryLabel)
                    .lineLimit(1)

                if !unreadBadge.isEmpty {
                    Text(unreadBadge)
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(isSelected ? GramgramPalette.iMessageBlue : .white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white : GramgramPalette.iMessageBlue)
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(GramgramPalette.iMessageBlue)
                        .matchedGeometryEffect(id: "active-forum-topic-chip", in: topicPillNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    static func topicTintColor(rgb: Int32) -> Color {
        guard rgb > 0 else { return GramgramPalette.iMessageBlue }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

/// `tdesktop`-style collapsible vertical Forum Topics side column (`Zalo` supergroup in Image 3).
public struct ForumTopicsSideColumnView: View {
    @Bindable public var store: GramgramStore
    @Binding public var isVisible: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        store: GramgramStore,
        isVisible: Binding<Bool>
    ) {
        self.store = store
        self._isVisible = isVisible
    }

    public var body: some View {
        let topics = store.activeForumTopics
        let chatId = store.selectedChatId ?? 0
        let canManageTopics = chatId != 0 && store.effectivePermissions(for: chatId).canManageTopics

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Topics", systemImage: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                if canManageTopics {
                    Button {
                        store.editingForumTopic = nil
                        store.forumTopicEditorChatId = chatId
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                    .buttonStyle(.plain)
                    .help("New Forum Topic")
                }

                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isVisible = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }
                .buttonStyle(.plain)
                .help("Collapse Topics Column")
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 4) {
                    topicSideRow(
                        id: nil,
                        title: "All Messages",
                        subtitle: "\(topics.count) topics",
                        symbolName: "tray.full.fill",
                        tint: GramgramPalette.iMessageBlue,
                        unreadBadge: "",
                        isClosed: false
                    )

                    ForEach(topics) { topic in
                        topicSideRow(
                            id: topic.id,
                            title: topic.name,
                            subtitle: topic.lastMessagePreview,
                            symbolName: topic.isGeneral ? "number" : "bubble.left.fill",
                            tint: ForumTopicsFloatingBar.topicTintColor(rgb: topic.iconColorRGB),
                            unreadBadge: topic.formattedUnreadCount,
                            isClosed: topic.isClosed
                        )
                        .contextMenu {
                            if canManageTopics {
                                Button(topic.isPinned ? "Unpin Topic" : "Pin Topic", systemImage: topic.isPinned ? "pin.slash" : "pin") {
                                    Task { await store.toggleForumTopicPinnedState(chatId: chatId, topic: topic) }
                                }
                                if !topic.isGeneral {
                                    Button("Edit Topic…", systemImage: "pencil") {
                                        store.editingForumTopic = topic
                                        store.forumTopicEditorChatId = chatId
                                    }
                                }
                                Button(topic.isClosed ? "Reopen Topic" : "Close Topic", systemImage: topic.isClosed ? "lock.open" : "lock") {
                                    Task { await store.toggleForumTopicClosedState(chatId: chatId, topic: topic) }
                                }
                                if !topic.isGeneral {
                                    Divider()
                                    Button("Delete Topic", systemImage: "trash", role: .destructive) {
                                        Task { await store.deleteForumTopic(chatId: chatId, topicId: topic.id) }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)
            }
        }
        .frame(width: 184)
        .messagesFloatingSidebarGlass(cornerRadius: 18)
    }

    private func topicSideRow(
        id: Int64?,
        title: String,
        subtitle: String,
        symbolName: String,
        tint: Color,
        unreadBadge: String,
        isClosed: Bool
    ) -> some View {
        let isSelected = (store.selectedForumTopicId == id)
        let selectionFill = GramgramPalette.sidebarSelectionFill(
            colorScheme: colorScheme,
            highContrast: contrast == .increased
        )

        return Button {
            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                store.selectForumTopic(id)
            }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(isSelected ? Color.white.opacity(0.22) : tint.opacity(0.16))
                        .frame(width: 28, height: 28)

                    Image(systemName: symbolName)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isSelected ? .white : tint)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        Text(title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : GramgramPalette.primaryLabel)
                            .lineLimit(1)

                        if isClosed {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(isSelected ? .white.opacity(0.8) : GramgramPalette.tertiaryLabel)
                        }
                    }

                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(isSelected ? .white.opacity(0.82) : GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 2)

                if !unreadBadge.isEmpty {
                    Text(unreadBadge)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isSelected ? GramgramPalette.iMessageBlue : .white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white : GramgramPalette.iMessageBlue)
                        )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(selectionFill) : AnyShapeStyle(.clear))
            )
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
