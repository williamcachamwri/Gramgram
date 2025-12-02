import SwiftUI

/// Authentic `tdesktop` (`history_view_poll.cpp`) × macOS `Messages.app` Poll card:
/// - **Zero AI-Slop Clutter**: No uppercase tracked badge pills, no nested double borders, no heavy neon blocks.
/// - **Pre-vote**: Question (`14pt .semibold`) + calm secondary subtitle (`Anonymous Poll` / `Quiz`), followed by
///   clean Apple `Contacts.app` / `Messages.app` borderless choice rows with `18pt` circular radio/selection rings and hairline dividers.
/// - **Voted / Closed**: Right-aligned `36pt` tabular percentage column (`68%`) + subtle status checkmark on the left,
///   option text above, and a sleek `4pt` spring-animated capsule progress bar directly underneath.
public struct PollAttachmentView: View {
    public let poll: PollAttachment
    public let isOutgoing: Bool
    public let onSubmitVote: ([Int]) -> Void

    @State private var stagedMultiSelections: Set<Int> = []
    @State private var hoveredOptionIndex: Int?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        poll: PollAttachment,
        isOutgoing: Bool = false,
        onSubmitVote: @escaping ([Int]) -> Void
    ) {
        self.poll = poll
        self.isOutgoing = isOutgoing
        self.onSubmitVote = onSubmitVote
    }

    /// Convenience initializer from raw fields when constructing a poll view outside `PollAttachment`.
    public init(
        pollId: Int64 = 0,
        question: String,
        options: [PollOptionItem],
        totalVoterCount: Int,
        isAnonymous: Bool = true,
        allowsMultipleAnswers: Bool = false,
        isQuiz: Bool = false,
        correctOptionIndex: Int? = nil,
        explanation: String? = nil,
        isClosed: Bool = false,
        isOutgoing: Bool = false,
        onSubmitVote: @escaping ([Int]) -> Void
    ) {
        self.poll = PollAttachment(
            pollId: pollId,
            question: FormattedTextContent(text: question),
            options: options,
            totalVoterCount: totalVoterCount,
            isAnonymous: isAnonymous,
            allowsMultipleAnswers: allowsMultipleAnswers,
            isQuiz: isQuiz,
            correctOptionIndex: correctOptionIndex,
            explanation: explanation.map { FormattedTextContent(text: $0) },
            isClosed: isClosed
        )
        self.isOutgoing = isOutgoing
        self.onSubmitVote = onSubmitVote
    }

    private var accentBlue: Color {
        GramgramPalette.iMessageBlue
    }

    private var hasUserVoted: Bool {
        poll.options.contains(where: \.isChosen)
    }

    private var showsResults: Bool {
        hasUserVoted || poll.isClosed
    }

    private var calmSubtitle: String {
        if poll.isClosed {
            return poll.isQuiz ? "Final Quiz Results" : "Final Results"
        }
        var parts: [String] = []
        if poll.isQuiz {
            parts.append(poll.isAnonymous ? "Anonymous Quiz" : "Quiz")
        } else {
            parts.append(poll.isAnonymous ? "Anonymous Poll" : "Poll")
        }
        if poll.allowsMultipleAnswers {
            parts.append("Multiple Answers")
        }
        return parts.joined(separator: " · ")
    }

    private var primaryFg: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryFg: Color {
        isOutgoing ? .white.opacity(0.76) : GramgramPalette.secondaryLabel
    }

    private var dividerColor: Color {
        isOutgoing
            ? Color.white.opacity(0.16)
            : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08)
    }


}
