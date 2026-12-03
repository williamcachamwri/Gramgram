import SwiftUI

/// A "Saved Messages" sub-chat grouped by where the content was saved from (`tdesktop` `SavedSublist`).
public struct SavedMessagesTopicItem: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case myNotes
        case authorHidden
        case chat(Int64)
    }

    public let id: Int64
    public let kind: Kind
    public let isPinned: Bool
    public let order: Int64
}

extension GramgramStore {
    internal func applySavedMessagesTopicUpdate(_ topic: TDJSON) {
        guard let id = topic["id"].int64Value else { return }
        let type = topic["type"]
        let kind: SavedMessagesTopicItem.Kind
        switch type.typeName {
        case "savedMessagesTopicTypeMyNotes":
            kind = .myNotes
        case "savedMessagesTopicTypeAuthorHidden":
            kind = .authorHidden
        case "savedMessagesTopicTypeSavedFromChat":
            guard let chatId = type["chat_id"].int64Value else { return }
            kind = .chat(chatId)
            if dialogsById[chatId] == nil {
                Task { [weak self] in
                    guard let self,
                          let json = try? await self.engine.send(["@type": "getChat", "chat_id": .int(chatId)])
                    else { return }
                    self.ingestChat(json)
                }
            }
        default:
            return
        }

        let order = Int64(topic["order"].stringValue ?? "") ?? topic["order"].int64Value ?? 0
        let item = SavedMessagesTopicItem(
            id: id,
            kind: kind,
            isPinned: topic["is_pinned"].boolValue ?? false,
            order: order
        )
        var next = savedMessagesTopics
        if let idx = next.firstIndex(where: { $0.id == id }) {
            guard next[idx] != item else { return }
            next[idx] = item
        } else {
            next.append(item)
        }
        next.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.order > rhs.order
        }
        savedMessagesTopics = next
    }

    /// Starts streaming the Saved Messages sub-chats (delivered as `updateSavedMessagesTopic`).
    public func loadSavedMessagesTopics() async {
        _ = try? await engine.send(["@type": "loadSavedMessagesTopics", "limit": 100])
    }

    public func savedMessagesTopicTitle(_ topic: SavedMessagesTopicItem) -> String {
        switch topic.kind {
        case .myNotes: "My Notes"
        case .authorHidden: "Unknown Author"
        case .chat(let chatId): dialogsById[chatId]?.title ?? "Chat"
        }
    }

    public func savedMessagesTopicAvatarFileId(_ topic: SavedMessagesTopicItem) -> Int32? {
        if case .chat(let chatId) = topic.kind { return dialogsById[chatId]?.avatarFileId }
        return nil
    }
}

/// Chip strip for Saved Messages sub-chats, styled like the reaction tag bar.
public struct SavedMessagesTopicsBarView: View {
    @Bindable public var store: GramgramStore

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                chip(title: "All", isSelected: store.selectedSavedMessagesTopicId == nil, avatar: nil, symbol: nil, peerId: 0) {
                    store.selectedSavedMessagesTopicId = nil
                }

                ForEach(store.savedMessagesTopics) { topic in
                    let isSelected = store.selectedSavedMessagesTopicId == topic.id
                    let symbol: String? = switch topic.kind {
                    case .myNotes: "note.text"
                    case .authorHidden: "person.fill.questionmark"
                    case .chat: nil
                    }
                    chip(
                        title: store.savedMessagesTopicTitle(topic),
                        isSelected: isSelected,
                        avatar: store.savedMessagesTopicAvatarFileId(topic),
                        symbol: symbol,
                        peerId: topic.id
                    ) {
                        store.selectedSavedMessagesTopicId = isSelected ? nil : topic.id
                    }
                }
            }
            .padding(3)
        }
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private func chip(
        title: String,
        isSelected: Bool,
        avatar: Int32?,
        symbol: String?,
        peerId: Int64,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                action()
            }
        } label: {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                } else if peerId != 0 {
                    PeerAvatarView(
                        peerID: peerId,
                        title: title,
                        avatarURL: store.fileURL(for: avatar),
                        size: 16,
                        isDecorative: true
                    )
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(isSelected ? Color.white : GramgramPalette.primaryLabel)
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background {
                if isSelected { Capsule().fill(GramgramPalette.iMessageBlue) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
