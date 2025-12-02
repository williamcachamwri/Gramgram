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

    @Environment(\.dismiss) private var dismiss

    @State private var detail = ChatFolderDetail(
        title: "",
        iconName: "Custom",
        excludeArchived: true,
        includeContacts: true,
        includeNonContacts: false,
        includeBots: false,
        includeGroups: true,
        includeChannels: false
    )
    @State private var explicitPickerTab: ExplicitChatPickerTab = .included
    @State private var chatFilterSearch: String = ""
    @State private var isLoadingExisting: Bool = false
    @State private var isSaving: Bool = false
    @State private var isConfirmingDelete: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, editingFolderId: Int32? = nil) {
        self.store = store
        self.editingFolderId = editingFolderId
    }

    private var hasAnyIncludedCriteria: Bool {
        detail.includeContacts
            || detail.includeNonContacts
            || detail.includeGroups
            || detail.includeChannels
            || detail.includeBots
            || !detail.includedChatIds.isEmpty
    }

    private var canSave: Bool {
        let trimmed = detail.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty == false && trimmed.count <= 12 && hasAnyIncludedCriteria && !isSaving
    }

    private var filteredDialogs: [DialogSummary] {
        let needle = chatFilterSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.dialogs.filter { dialog in
            guard needle.isEmpty == false else { return true }
            return dialog.title.localizedStandardContains(needle)
                || dialog.handle.localizedStandardContains(needle)
        }
    }


}
