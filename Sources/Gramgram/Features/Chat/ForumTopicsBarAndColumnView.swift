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


}
