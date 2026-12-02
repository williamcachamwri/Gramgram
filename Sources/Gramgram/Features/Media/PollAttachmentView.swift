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

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. Clean typographic Question + Calm Subtitle + Live Poll Timer (`history_view_poll.cpp`)
            VStack(alignment: .leading, spacing: 2) {
                FormattedTextView(
                    content: poll.question,
                    isOutgoingBubble: isOutgoing,
                    baseFont: .system(size: 14, weight: .semibold),
                    baseFontSize: 14,
                    lineSpacing: 2
                )

                HStack(spacing: 6) {
                    Text(calmSubtitle)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(secondaryFg)

                    Spacer(minLength: 4)

                    if !poll.isClosed && poll.closeDateUnix > 0 {
                        TimelineView(.periodic(from: .now, by: 1.0)) { context in
                            let closeDate = Date(timeIntervalSince1970: TimeInterval(poll.closeDateUnix))
                            let remaining = max(0, Int(ceil(closeDate.timeIntervalSince(context.date))))
                            if remaining > 0 {
                                let total = Double(max(Int(poll.openPeriodSeconds), remaining, 1))
                                let progress = min(max(Double(remaining) / total, 0.0), 1.0)
                                HStack(spacing: 4) {
                                    Text(String(format: "%d:%02d", remaining / 60, remaining % 60))
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .contentTransition(.numericText(countsDown: true))
                                        .foregroundStyle(secondaryFg)

                                    ZStack {
                                        Circle()
                                            .stroke(secondaryFg.opacity(0.28), lineWidth: 1.5)
                                        Circle()
                                            .trim(from: 0, to: progress)
                                            .stroke(
                                                isOutgoing ? Color.white : accentBlue,
                                                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                                            )
                                            .rotationEffect(.degrees(-90))
                                    }
                                    .frame(width: 11, height: 11)
                                }
                            }
                        }
                    }
                }
            }

            // 2. Options List (Clean Apple Rows Pre-Vote -> Sleek 4pt Bar Results Post-Vote)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(poll.options.enumerated()), id: \.element.id) { idx, option in
                    if idx > 0 && !showsResults {
                        Rectangle()
                            .fill(dividerColor)
                            .frame(height: 0.5)
                            .padding(.leading, 28)
                    }
                    optionRow(option)
                }
            }

            // 3. Quiz Explanation (Clean Left Accent Quote — Zero Box Clutter)
            if showsResults, let explanation = poll.explanation, !explanation.text.isEmpty {
                HStack(alignment: .top, spacing: 7) {
                    Capsule()
                        .fill(isOutgoing ? Color.white.opacity(0.85) : accentBlue)
                        .frame(width: 2.5)

                    FormattedTextView(
                        content: explanation,
                        isOutgoingBubble: isOutgoing,
                        baseFont: .system(size: 12, weight: .regular),
                        baseFontSize: 12,
                        lineSpacing: 1.5
                    )
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            }

            // 4. Multi-Select Submit Action (`tdesktop` bottom action separator) or Calm Voter Count Footer
            if poll.allowsMultipleAnswers && !showsResults && !stagedMultiSelections.isEmpty {
                VStack(spacing: 6) {
                    Rectangle()
                        .fill(dividerColor)
                        .frame(height: 0.5)

                    Button {
                        let chosen = stagedMultiSelections.sorted()
                        guard !chosen.isEmpty else { return }
                        onSubmitVote(chosen)
                    } label: {
                        Text("Submit Vote")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isOutgoing ? .white : accentBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                }
            } else {
                footerMetadataRow
            }
        }
        .padding(.vertical, 2)
        .frame(minWidth: 248, maxWidth: 312, alignment: .leading)
        .animation(
            reduceMotion ? .easeOut(duration: 0.14) : .spring(duration: 0.30, bounce: 0.06),
            value: showsResults
        )
        .contextMenu {
            if hasUserVoted && !poll.isClosed && !poll.isQuiz {
                Button("Retract Vote", systemImage: "arrow.uturn.backward") {
                    stagedMultiSelections.removeAll()
                    onSubmitVote([])
                }
            }
        }
    }

    // MARK: - Option Row (Unvoted Choice vs Voted `36pt %` + `4pt` Progress Bar)

    @ViewBuilder
    private func optionRow(_ option: PollOptionItem) -> some View {
        if showsResults {
            votedResultRow(option)
        } else {
            unvotedInteractiveRow(option)
        }
    }

    private func unvotedInteractiveRow(_ option: PollOptionItem) -> some View {
        let isStaged = stagedMultiSelections.contains(option.index)
        let isHovered = (hoveredOptionIndex == option.index)

        return Button {
            if poll.allowsMultipleAnswers {
                if isStaged {
                    stagedMultiSelections.remove(option.index)
                } else {
                    stagedMultiSelections.insert(option.index)
                }
            } else {
                onSubmitVote([option.index])
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                ZStack {
                    if option.isBeingChosen {
                        ProgressView()
                            .controlSize(.mini)
                    } else if poll.allowsMultipleAnswers && isStaged {
                        Circle()
                            .fill(isOutgoing ? Color.white : accentBlue)
                            .frame(width: 18, height: 18)
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(isOutgoing ? accentBlue : .white)
                    } else {
                        Circle()
                            .strokeBorder(
                                isOutgoing ? Color.white.opacity(0.68) : GramgramPalette.secondaryLabel.opacity(0.55),
                                lineWidth: 1.5
                            )
                            .frame(width: 18, height: 18)
                    }
                }
                .frame(width: 18, height: 18)
                .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.bottom] - 3 }

                FormattedTextView(
                    content: option.text,
                    isOutgoingBubble: isOutgoing,
                    baseFont: .system(size: 13, weight: isStaged ? .medium : .regular),
                    baseFontSize: 13,
                    lineSpacing: 2
                )

                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isHovered
                            ? (isOutgoing ? Color.white.opacity(0.12) : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
                            : .clear
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredOptionIndex = hovering ? option.index : (hoveredOptionIndex == option.index ? nil : hoveredOptionIndex)
        }
    }

    private func votedResultRow(_ option: PollOptionItem) -> some View {
        let isCorrectQuiz = poll.isQuiz && (poll.correctOptionIndex == option.index)
        let isWrongQuiz = poll.isQuiz && option.isChosen && (poll.correctOptionIndex != nil) && (poll.correctOptionIndex != option.index)
        let fraction = min(max(CGFloat(option.votePercentage) / 100.0, 0), 1)

        let barColor: Color = if isOutgoing {
            Color.white.opacity(option.isChosen || isCorrectQuiz ? 0.95 : 0.45)
        } else if isWrongQuiz {
            GramgramPalette.destructive
        } else if isCorrectQuiz {
            GramgramPalette.onlineIndicator
        } else if option.isChosen {
            accentBlue
        } else {
            GramgramPalette.secondaryLabel.opacity(0.52)
        }

        let trackColor: Color = isOutgoing
            ? Color.white.opacity(0.18)
            : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07)

        return HStack(alignment: .top, spacing: 8) {
            // Left Percentage + Status Badge Column (`tdesktop` `history_view_poll.cpp` layout)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(option.votePercentage)%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(primaryFg)

                if isCorrectQuiz {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : GramgramPalette.onlineIndicator)
                } else if isWrongQuiz {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : GramgramPalette.destructive)
                } else if option.isChosen {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : accentBlue)
                }
            }
            .frame(width: 36, alignment: .trailing)
            .padding(.top, 1)

            // Right Label + 4pt Progress Capsule Column
            VStack(alignment: .leading, spacing: 5) {
                FormattedTextView(
                    content: option.text,
                    isOutgoingBubble: isOutgoing,
                    baseFont: .system(size: 13, weight: option.isChosen ? .medium : .regular),
                    baseFontSize: 13,
                    lineSpacing: 2
                )

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(trackColor)
                            .frame(height: 4)

                        Capsule()
                            .fill(barColor)
                            .frame(width: max(4, geo.size.width * fraction), height: 4)
                            .animation(
                                reduceMotion ? .easeOut(duration: 0.14) : .spring(duration: 0.34, bounce: 0.06),
                                value: option.votePercentage
                            )
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
    }

    // MARK: - Calm Footer Row

    private var footerMetadataRow: some View {
        HStack(spacing: 8) {
            let voterLabel = poll.totalVoterCount == 0
                ? "No votes"
                : "\(poll.totalVoterCount.formatted()) \(poll.totalVoterCount == 1 ? "vote" : "votes")"

            Text(voterLabel)
                .font(.system(size: 11.5, weight: .regular).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(secondaryFg)

            Spacer(minLength: 4)

            if hasUserVoted && !poll.isClosed && !poll.isQuiz {
                Button {
                    stagedMultiSelections.removeAll()
                    onSubmitVote([])
                } label: {
                    Text("Retract Vote")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isOutgoing ? .white.opacity(0.92) : accentBlue)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 1)
    }
}
