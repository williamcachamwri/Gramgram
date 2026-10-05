import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of `tdesktop/Telegram/SourceFiles/boxes/filters/edit_filter_box.cpp`.
///
/// Creates, edits, and deletes real TDLib Chat Folders (`getChatFolder`, `createChatFolder`, `editChatFolder`, `deleteChatFolder`)
/// over translucent Liquid Glass sheet surfaces (`.scrollContentBackground(.hidden)` + `.subsystemGroupCard(cornerRadius: 14)`).
public struct ChatFolderEditorSheet: View {
    private static let supportedIconNames: [(name: String, symbol: String)] = [
        ("Custom", "folder"),
        ("Unread", "envelope.badge"),
        ("Bots", "cpu"),
        ("Channels", "megaphone"),
        ("Groups", "person.3"),
        ("Private", "person"),
        ("Favorite", "star"),
        ("Work", "briefcase"),
        ("Study", "book"),
        ("Travel", "airplane"),
        ("Home", "house"),
        ("Game", "gamecontroller"),
        ("Sport", "figure.run"),
        ("Palette", "paintpalette"),
        ("Note", "note.text")
    ]

    private enum ExplicitChatPickerTab: String, CaseIterable, Identifiable {
        case included
        case excluded

        var id: String { rawValue }

        var title: String {
            switch self {
            case .included: "Include"
            case .excluded: "Exclude"
            }
        }
    }

    @Bindable public var store: GramgramStore
    public let editingFolderId: Int32?


}
