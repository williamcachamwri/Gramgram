import SwiftUI

/// Pre-conversation safety prompt TDLib attaches to a chat (`chat.action_bar`), shown above the history in
/// `tdesktop` (`history_view_contact_status.cpp`).
public enum ChatActionBarKind: Equatable, Sendable {
    case reportSpam
    case reportAddBlock
    case addContact
    case joinRequest(title: String, isChannel: Bool)

    static func parse(_ json: TDJSON) -> ChatActionBarKind? {
        switch json.typeName {
        case "chatActionBarReportSpam":
            .reportSpam
        case "chatActionBarReportAddBlock":
            .reportAddBlock
        case "chatActionBarAddContact":
            .addContact
        case "chatActionBarJoinRequest":
            .joinRequest(
                title: json["title"].stringValue ?? "",
                isChannel: json["is_channel"].boolValue ?? false
            )
        default:
            nil
        }
    }
}

extension GramgramStore {
    /// Hides the action bar for good (`removeChatActionBar`).
    public func dismissChatActionBar(chatId: Int64) async {
        chatActionBarByChatId.removeValue(forKey: chatId)
        _ = try? await engine.send(["@type": "removeChatActionBar", "chat_id": .int(chatId)])
    }

    internal func applyChatActionBar(_ json: TDJSON, chatId: Int64) {
        if let kind = ChatActionBarKind.parse(json) {
            chatActionBarByChatId[chatId] = kind
        } else if chatActionBarByChatId[chatId] != nil {
            chatActionBarByChatId.removeValue(forKey: chatId)
        }
    }
}

/// Floating Liquid Glass strip with the stranger / join-request actions, matching the other header accessories.
struct ChatActionBarFloatingView: View {
    @Bindable var store: GramgramStore
    let dialog: DialogSummary

    @State private var isWorking = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let kind = store.chatActionBarByChatId[dialog.id], isRelevant(kind) {
            HStack(spacing: 8) {
                Image(systemName: symbol(for: kind))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)

                Text(message(for: kind))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Spacer(minLength: 6)

                actions(for: kind)

                Button {
                    Task { await store.dismissChatActionBar(chatId: dialog.id) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help("Dismiss")
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, 6)
            .adaptiveFunctionalGlass(
                in: Capsule(),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion), value: kind)
        }
    }

    private func isRelevant(_ kind: ChatActionBarKind) -> Bool {
        switch kind {
        case .reportSpam, .reportAddBlock, .addContact:
            dialog.kind == .direct
        case .joinRequest:
            true
        }
    }

    private func symbol(for kind: ChatActionBarKind) -> String {
        switch kind {
        case .reportSpam, .reportAddBlock: "exclamationmark.shield"
        case .addContact: "person.crop.circle.badge.plus"
        case .joinRequest: "person.badge.clock"
        }
    }

    private func message(for kind: ChatActionBarKind) -> String {
        switch kind {
        case .reportSpam, .reportAddBlock:
            "\(dialog.title) is not in your contacts"
        case .addContact:
            "Add \(dialog.title) to your contacts"
        case .joinRequest(let title, let isChannel):
            "Your request to join \(title.isEmpty ? (isChannel ? "this channel" : "this group") : title) is pending"
        }
    }

    @ViewBuilder
    private func actions(for kind: ChatActionBarKind) -> some View {
        switch kind {
        case .reportSpam, .reportAddBlock:
            barButton("Add Contact", tint: GramgramPalette.iMessageBlue) {
                await store.addPeerUserToContacts(userId: dialog.peerId, fullName: dialog.title, phone: "")
                await store.dismissChatActionBar(chatId: dialog.id)
            }
            barButton("Block", tint: GramgramPalette.destructive) {
                try? await store.setSenderBlocked(id: dialog.peerId, isChat: false, isBlocked: true)
                await store.dismissChatActionBar(chatId: dialog.id)
            }
            barButton("Report Spam", tint: GramgramPalette.destructive) {
                try? await store.submitChatReport(chatId: dialog.id, reasonKeywords: ["spam"], comment: "")
                await store.dismissChatActionBar(chatId: dialog.id)
                store.presentToast("Reported as spam", kind: .info)
            }
        case .addContact:
            barButton("Add", tint: GramgramPalette.iMessageBlue) {
                await store.addPeerUserToContacts(userId: dialog.peerId, fullName: dialog.title, phone: "")
                await store.dismissChatActionBar(chatId: dialog.id)
            }
        case .joinRequest:
            EmptyView()
        }
    }

    private func barButton(_ title: String, tint: Color, action: @escaping () async -> Void) -> some View {
        Button {
            guard !isWorking else { return }
            isWorking = true
            Task {
                await action()
                isWorking = false
            }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .disabled(isWorking)
    }
}
