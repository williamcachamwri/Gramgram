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
    @State private var openPeriodSeconds: Int = 0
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

    private var resolvedCorrectIndex: Int? {
        guard pollKind == .quiz, let correctOptionID else { return nil }
        return nonEmptyOptions.firstIndex(where: { $0.id == correctOptionID })
    }

    private var validationProblem: String? {
        if targetChatId == nil {
            return "Select a conversation before creating a poll."
        }
        let cleanQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanQuestion.isEmpty {
            return nil
        }
        if cleanQuestion.count > 255 {
            return "Poll question must be 255 characters or fewer."
        }
        if nonEmptyOptions.count < 2 {
            return "Add at least two answer options."
        }
        if options.contains(where: { $0.text.count > 100 }) {
            return "Each poll option must be 100 characters or fewer."
        }
        if pollKind == .quiz && resolvedCorrectIndex == nil {
            return "Select the correct answer option for Quiz Mode."
        }
        if quizExplanation.count > 200 {
            return "Quiz explanation must be 200 characters or fewer."
        }
        return nil
    }

    private var canSubmit: Bool {
        guard targetChatId != nil, !isSending else { return false }
        let cleanQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQuestion.isEmpty, cleanQuestion.count <= 255 else { return false }
        guard nonEmptyOptions.count >= 2, nonEmptyOptions.count <= 10 else { return false }
        guard options.allSatisfy({ $0.text.count <= 100 }) else { return false }
        if pollKind == .quiz && resolvedCorrectIndex == nil {
            return false
        }
        return quizExplanation.count <= 200
    }

    public var body: some View {
        ZStack(alignment: .top) {
            AvatarAtmosphericBackdropView(
                avatarURL: resolvedDialogAvatarURL,
                fallbackPeerID: targetDialog?.peerId ?? targetChatId ?? 0,
                fallbackColorSlot: targetDialog?.colorSlot,
                height: 190,
                intensity: 0.55
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topNavigationBar

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: GramgramSpacing.md) {
                        modeCapsuleBar

                        questionCardSection

                        optionsCardSection

                        settingsSwitchCardSection

                        if pollKind == .quiz {
                            quizExplanationCardSection
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if let problem = errorMessage ?? validationProblem {
                            Text(problem)
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.destructive)
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.top, GramgramSpacing.xs)
                    .padding(.bottom, GramgramSpacing.xl)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 448, idealWidth: 472, minHeight: 500, idealHeight: 560)
        .onChange(of: pollKind) { _, newKind in
            if newKind == .quiz, correctOptionID == nil {
                correctOptionID = options.first?.id
            }
        }
    }

    // MARK: - Clean Apple Messages / Contacts Sheet Navigation Header

    private var topNavigationBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            ZStack {
                HStack(spacing: GramgramSpacing.sm) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)
                    .focusEffectDisabled()
                    .keyboardShortcut(.cancelAction)

                    Spacer()

                    if isSending {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Button("Send") {
                        submitPoll()
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(GramgramPalette.iMessageBlue)
                    .controlSize(.regular)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
                }

                VStack(spacing: 1) {
                    Text("New Poll")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    if let dialog = targetDialog {
                        Text(dialog.title)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }
                }
                .allowsHitTesting(false)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.top, 14)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Segmented Liquid Glass Mode Capsule (`Regular` | `Multiple` | `Quiz`)

    private var modeCapsuleBar: some View {
        HStack(spacing: 2) {
            ForEach(PollKind.allCases) { kind in
                let isSelected = pollKind == kind
                Button {
                    withAnimation(GramgramMotion.resolved(.spring(duration: 0.24, bounce: 0.06), reduceMotion: reduceMotion)) {
                        pollKind = kind
                    }
                } label: {
                    Text(kind.title)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : GramgramPalette.primaryLabel)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(GramgramPalette.iMessageBlue)
                                    .matchedGeometryEffect(id: "poll-mode-active-pill", in: pollModeNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .adaptiveFunctionalGlass(
            in: Capsule(),
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    // MARK: - `Contacts.app` Grouped Question & Options Cards

    private var questionCardSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Question")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Spacer()

                if !question.isEmpty {
                    Text("\(question.count)/255")
                        .font(GramgramTypography.tabularMeta)
                        .foregroundStyle(question.count > 255 ? GramgramPalette.destructive : GramgramPalette.tertiaryLabel)
                }
            }
            .padding(.horizontal, 4)

            TextField("Ask a question…", text: $question, axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .messagesInspectorGroupCard(cornerRadius: 12)
        }
    }

    private var optionsCardSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(pollKind == .quiz ? "Options · Select Correct Answer" : "Options")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Spacer()

                Text("\(options.count)/10")
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 42)
                            .opacity(0.45)
                    }
                    flushOptionRow(index: index, option: option)
                }

                if options.count < 10 {
                    Divider()
                        .padding(.leading, 42)
                        .opacity(0.45)

                    Button {
                        withAnimation(GramgramMotion.resolved(.spring(duration: 0.24, bounce: 0.06), reduceMotion: reduceMotion)) {
                            options.append(EditableOption())
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(GramgramPalette.iMessageBlue)
                                .frame(width: 18, height: 18)

                            Text("Add Option")
                                .font(.system(size: 13.5, weight: .regular))
                                .foregroundStyle(GramgramPalette.iMessageBlue)

                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .messagesInspectorGroupCard(cornerRadius: 12)
        }
    }

    private func flushOptionRow(index: Int, option: EditableOption) -> some View {
        let isCorrect = correctOptionID == option.id

        return HStack(spacing: 10) {
            if pollKind == .quiz {
                Button {
                    withAnimation(GramgramMotion.resolved(.spring(duration: 0.22, bounce: 0.12), reduceMotion: reduceMotion)) {
                        correctOptionID = option.id
                    }
                } label: {
                    ZStack {
                        if isCorrect {
                            Circle()
                                .fill(GramgramPalette.onlineIndicator)
                                .frame(width: 18, height: 18)
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                        } else {
                            Circle()
                                .strokeBorder(GramgramPalette.tertiaryLabel.opacity(0.65), lineWidth: 1.5)
                                .frame(width: 18, height: 18)
                        }
                    }
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Mark Option \(index + 1) as Correct Answer")
            } else {
                Circle()
                    .strokeBorder(GramgramPalette.tertiaryLabel.opacity(0.55), lineWidth: 1.5)
                    .frame(width: 16, height: 16)
                    .frame(width: 18, height: 18)
            }

            TextField(
                "Option \(index + 1)",
                text: Binding(
                    get: { options.first(where: { $0.id == option.id })?.text ?? "" },
                    set: { updated in
                        if let i = options.firstIndex(where: { $0.id == option.id }) {
                            options[i].text = updated
                        }
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .frame(maxWidth: .infinity, alignment: .leading)

            if options.count > 2 {
                Button {
                    withAnimation(GramgramMotion.resolved(.spring(duration: 0.22, bounce: 0.06), reduceMotion: reduceMotion)) {
                        options.removeAll { $0.id == option.id }
                        if correctOptionID == option.id {
                            correctOptionID = options.first?.id
                        }
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Remove Option \(index + 1)")
                .accessibilityLabel("Remove Option \(index + 1)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9.5)
    }

    private var settingsSwitchCardSection: some View {
        let isChannelTarget = targetDialog?.kind == .channel
        let binding = Binding<Bool>(
            get: { isChannelTarget ? true : isAnonymous },
            set: { isAnonymous = $0 }
        )
        let timerLabel: String = switch openPeriodSeconds {
        case 0: "Off"
        case 15: "15 Seconds"
        case 30: "30 Seconds"
        case 60: "1 Minute"
        case 300: "5 Minutes"
        case 600: "10 Minutes"
        default: "\(openPeriodSeconds)s"
        }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: GramgramSpacing.sm) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Anonymous Voting")
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    if isChannelTarget {
                        Text("Channel polls are always anonymous")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }

                Spacer()

                Toggle("Anonymous Voting", isOn: binding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(GramgramPalette.iMessageBlue)
                    .disabled(isChannelTarget)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()
                .padding(.leading, 14)
                .opacity(0.45)

            HStack(spacing: GramgramSpacing.sm) {
                Text("Poll Timer")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                Menu {
                    ForEach([(0, "Off"), (15, "15 Seconds"), (30, "30 Seconds"), (60, "1 Minute"), (300, "5 Minutes"), (600, "10 Minutes")], id: \.0) { secs, title in
                        Button {
                            openPeriodSeconds = secs
                        } label: {
                            if openPeriodSeconds == secs {
                                Label(title, systemImage: "checkmark")
                            } else {
                                Text(title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(timerLabel)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(openPeriodSeconds > 0 ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .messagesInspectorGroupCard(cornerRadius: 12)
    }

    private var quizExplanationCardSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Explanation")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Spacer()

                if !quizExplanation.isEmpty {
                    Text("\(quizExplanation.count)/200")
                        .font(GramgramTypography.tabularMeta)
                        .foregroundStyle(quizExplanation.count > 200 ? GramgramPalette.destructive : GramgramPalette.tertiaryLabel)
                }
            }
            .padding(.horizontal, 4)

            TextField("Shown after answering (optional)…", text: $quizExplanation, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .messagesInspectorGroupCard(cornerRadius: 12)
        }
    }

    private func submitPoll() {
        guard let chatId = targetChatId, canSubmit else { return }
        errorMessage = nil
        isSending = true
        let optionStrings = nonEmptyOptions.map(\.text)
        let isChannelTarget = targetDialog?.kind == .channel
        let effectiveAnonymous = isChannelTarget ? true : isAnonymous
        let allowMultiple = pollKind == .multipleAnswers
        let isQuiz = pollKind == .quiz
        let correctIndex = resolvedCorrectIndex
        let explanation = quizExplanation.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            do {
                try await store.sendPoll(
                    chatId: chatId,
                    question: question,
                    options: optionStrings,
                    isAnonymous: effectiveAnonymous,
                    allowMultipleAnswers: allowMultiple,
                    isQuiz: isQuiz,
                    correctOptionIndex: correctIndex,
                    quizExplanation: explanation.isEmpty ? nil : explanation
                )
                isSending = false
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSending = false
            }
        }
    }
}
