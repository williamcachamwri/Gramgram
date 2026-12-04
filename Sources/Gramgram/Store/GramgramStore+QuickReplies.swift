import Foundation

/// A Telegram Business quick reply (`/name` shortcut).
public struct QuickReplyShortcut: Identifiable, Hashable, Sendable {
    public let id: Int32
    public var name: String
    public var messageCount: Int
    public var previewText: String
}

extension GramgramStore {
    func applyQuickReplyShortcutUpdate(_ json: TDJSON) {
        guard let id = json["id"].int32Value else { return }
        let content = json["first_message"]["content"]
        let preview = content["text"]["text"].stringValue
            ?? content["caption"]["text"].stringValue
            ?? "Media"
        let item = QuickReplyShortcut(
            id: id,
            name: json["name"].stringValue ?? "",
            messageCount: json["message_count"].intValue ?? 1,
            previewText: preview
        )
        if let idx = quickReplyShortcuts.firstIndex(where: { $0.id == id }) {
            quickReplyShortcuts[idx] = item
        } else {
            quickReplyShortcuts.append(item)
        }
    }

    public func loadQuickReplyShortcuts() async {
        _ = try? await engine.send(["@type": "loadQuickReplyShortcuts"])
    }

    /// Creates a shortcut whose first message is `text`.
    public func createQuickReply(name: String, text: String) async throws {
        _ = try await engine.send([
            "@type": "addQuickReplyShortcutMessage",
            "shortcut_name": .string(name),
            "reply_to_message_id": 0,
            "input_message_content": .object([
                "@type": "inputMessageText",
                "text": .object(["@type": "formattedText", "text": .string(text)])
            ])
        ])
    }

    public func deleteQuickReply(id: Int32) async {
        _ = try? await engine.send(["@type": "deleteQuickReplyShortcut", "shortcut_id": .int(Int64(id))])
        quickReplyShortcuts.removeAll { $0.id == id }
    }
}
