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


}
