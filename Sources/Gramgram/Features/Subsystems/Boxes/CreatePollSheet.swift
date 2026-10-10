import SwiftUI

/// Authentic macOS Tahoe `Contacts.app` + `Messages.app` Liquid Glass Poll composer (`create_poll_box.cpp`):
/// - Clean top navigation bar (`Cancel` | `New Poll` + conversation subtitle | `Send`) with subtle avatar backdrop wash.
/// - Zero gimmicky hero icon circles or numbered badges (strictly anti-AI-slop).
/// - Morphing Liquid Glass segmented mode bar (`Regular` | `Multiple` | `Quiz`) and borderless `Contacts.app` grouped cards.
public struct CreatePollSheet: View {
    public enum PollKind: String, CaseIterable, Identifiable, Sendable {
        case singleChoice
        case multipleAnswers
        case quiz

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .singleChoice: "Regular"
            case .multipleAnswers: "Multiple"
            case .quiz: "Quiz"
            }
        }
    }

    private struct EditableOption: Identifiable, Hashable {
        let id: UUID
        var text: String

        init(id: UUID = UUID(), text: String = "") {
            self.id = id
            self.text = text
        }
    }

    @Bindable public var store: GramgramStore
    private let explicitChatId: Int64?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @Namespace private var pollModeNamespace

    @State private var question: String = ""
    @State private var options: [EditableOption] = [
        EditableOption(),
        EditableOption()
    ]
    @State private var pollKind: PollKind = .singleChoice
    @State private var isAnonymous: Bool = true
    @State private var correctOptionID: UUID?
    @State private var quizExplanation: String = ""
    @State private var isSending: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, chatId: Int64? = nil) {
        self.store = store
        self.explicitChatId = chatId
    }

    private var targetChatId: Int64? {
        explicitChatId ?? store.selectedChatId
    }

    private var targetDialog: DialogSummary? {
        if let id = targetChatId, let found = store.dialogsById[id] {
            return found
        }
        return store.selectedDialog
    }

    private var resolvedDialogAvatarURL: URL? {
        guard let dialog = targetDialog else { return nil }
        if let local = dialog.avatarLocalURL {
            return local
        }
        if let fileId = dialog.avatarFileId {
            return store.fileSlot(for: fileId).localURL
        }
        return nil
    }

    private var nonEmptyOptions: [EditableOption] {
        options.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
    }


}
