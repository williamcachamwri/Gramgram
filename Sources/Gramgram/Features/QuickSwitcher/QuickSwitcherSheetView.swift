import SwiftUI

/// Keyboard-driven `⌘K` Quick Switcher sheet for jumping across TDLib conversations, contacts, and `@public` handles.
public struct QuickSwitcherSheetView: View {
    @Bindable public var store: GramgramStore
    @Environment(\.dismiss) private var dismiss

    @State private var filterText = ""
    @State private var highlightedIndex = 0
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var isSearchFieldFocused: Bool

    public init(store: GramgramStore) {
        self.store = store
    }

    private enum SwitcherTarget: Identifiable {
        case dialog(DialogSummary)
        case contact(TelegramUserProfile)

        var id: String {
            switch self {
            case .dialog(let d): "dialog-\(d.id)"
            case .contact(let c): "contact-\(c.id)"
            }
        }
    }

    private var matchingTargets: [SwitcherTarget] {
        let trimmed = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return store.dialogs.prefix(30).map(SwitcherTarget.dialog)
        }

        let localDialogs = store.dialogs.filter {
            $0.title.localizedStandardContains(trimmed)
                || $0.handle.localizedStandardContains(trimmed)
                || $0.lastMessagePreview.localizedStandardContains(trimmed)
        }
        let seenChatIds = Set(localDialogs.map(\.id))
        let seenPeerIds = Set(localDialogs.map(\.peerId))

        let publicDialogs = store.publicSearchDialogs.filter { !seenChatIds.contains($0.id) }
        let matchingContacts = store.contacts.filter { contact in
            !seenPeerIds.contains(contact.id)
                && (contact.fullName.localizedStandardContains(trimmed)
                    || contact.username.localizedStandardContains(trimmed)
                    || contact.phoneNumber.localizedStandardContains(trimmed))
        }

        return localDialogs.map(SwitcherTarget.dialog)
            + matchingContacts.map(SwitcherTarget.contact)
            + publicDialogs.map(SwitcherTarget.dialog)
    }


}
