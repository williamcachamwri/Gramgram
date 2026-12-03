import SwiftUI

/// Apple Notes-style to-do list composer (`tdesktop` `EditTodoListBox`).
public struct CreateChecklistSheet: View {
    private struct EditableTask: Identifiable, Hashable {
        let id = UUID()
        var text = ""
    }

    @Bindable public var store: GramgramStore
    private let explicitChatId: Int64?

    @State private var title = ""
    @State private var tasks: [EditableTask] = [EditableTask(), EditableTask()]
    @State private var othersCanAdd = false
    @State private var othersCanMark = true
    @State private var isSending = false
    @State private var errorMessage: String?
    @FocusState private var focusedTaskId: UUID?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let maxTasks = 30

    public init(store: GramgramStore, chatId: Int64? = nil) {
        self.store = store
        self.explicitChatId = chatId
    }

    private var targetChatId: Int64? { explicitChatId ?? store.selectedChatId }

    private var filledTaskCount: Int {
        tasks.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private var canSend: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filledTaskCount > 0 && !isSending
            && targetChatId != nil
    }

    private var isGroupChat: Bool {
        guard let id = targetChatId, let kind = store.dialogsById[id]?.kind else { return false }
        return kind == .basicGroup || kind == .supergroup
    }

    public var body: some View {
        VStack(spacing: 0) {
            header

            Divider().opacity(0.45)

            ScrollView {
                VStack(alignment: .leading, spacing: GramgramSpacing.md) {
                    TextField("Title", text: $title)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 14, weight: .semibold))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tasks")
                            .font(GramgramTypography.sectionLabel)
                            .foregroundStyle(GramgramPalette.secondaryLabel)

                        ForEach($tasks) { $task in
                            HStack(spacing: 8) {
                                Image(systemName: "circle")
                                    .font(.system(size: 14))
                                    .foregroundStyle(GramgramPalette.tertiaryLabel)

                                TextField("New task", text: $task.text)
                                    .textFieldStyle(.plain)
                                    .focused($focusedTaskId, equals: task.id)
                                    .onSubmit { addTask(after: task.id) }

                                if tasks.count > 1 {
                                    Button {
                                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                            tasks.removeAll { $0.id == task.id }
                                        }
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                        }

                        if tasks.count < Self.maxTasks {
                            Button {
                                addTask(after: tasks.last?.id)
                            } label: {
                                Label("Add Task", systemImage: "plus.circle.fill")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                    }

                    if isGroupChat {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle("Others can add tasks", isOn: $othersCanAdd)
                            Toggle("Others can mark tasks as done", isOn: $othersCanMark)
                        }
                        .font(GramgramTypography.controlLabel)
                        .tint(GramgramPalette.iMessageBlue)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.destructive)
                    }
                }
                .padding(GramgramSpacing.lg)
            }
        }
        .frame(width: 420, height: 500)
    }

    private var header: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.cancelAction)

            Spacer()

            Text("New Checklist")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(GramgramPalette.primaryLabel)

            Spacer()

            Button("Send") { send() }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(GramgramPalette.iMessageBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSend)
        }
        .padding(.horizontal, GramgramSpacing.lg)
        .padding(.vertical, GramgramSpacing.md)
    }

    private func addTask(after id: UUID?) {
        guard tasks.count < Self.maxTasks else { return }
        let fresh = EditableTask()
        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
            if let id, let idx = tasks.firstIndex(where: { $0.id == id }) {
                tasks.insert(fresh, at: idx + 1)
            } else {
                tasks.append(fresh)
            }
        }
        focusedTaskId = fresh.id
    }

    private func send() {
        guard canSend, let chatId = targetChatId else { return }
        isSending = true
        errorMessage = nil
        let titleSnapshot = title
        let taskTexts = tasks.map(\.text)
        let canAdd = isGroupChat && othersCanAdd
        let canMark = isGroupChat && othersCanMark
        Task {
            do {
                try await store.sendChecklist(
                    chatId: chatId,
                    title: titleSnapshot,
                    tasks: taskTexts,
                    othersCanAddTasks: canAdd,
                    othersCanMarkTasksAsDone: canMark
                )
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isSending = false
            }
        }
    }
}
