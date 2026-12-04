import SwiftUI

/// Telegram Business automation: quick replies, greeting message, away message and a connected chatbot.
public struct BusinessAutomationSheet: View {
    @Bindable public var store: GramgramStore
    @Environment(\.dismiss) private var dismiss

    enum Audience: String, CaseIterable, Identifiable {
        case everyone = "All Private Chats"
        case newChats = "New Chats Only"
        case existing = "Existing Chats Only"
        case contacts = "Contacts Only"
        case nonContacts = "Non-Contacts Only"
        var id: String { rawValue }

        var recipients: TDJSON {
            func node(existing: Bool, new: Bool, contacts: Bool, non: Bool) -> TDJSON {
                .object([
                    "@type": "businessRecipients",
                    "chat_ids": .array([]),
                    "excluded_chat_ids": .array([]),
                    "select_existing_chats": .bool(existing),
                    "select_new_chats": .bool(new),
                    "select_contacts": .bool(contacts),
                    "select_non_contacts": .bool(non),
                    "exclude_selected": .bool(false)
                ])
            }
            switch self {
            case .everyone: return node(existing: true, new: true, contacts: true, non: true)
            case .newChats: return node(existing: false, new: true, contacts: false, non: false)
            case .existing: return node(existing: true, new: false, contacts: false, non: false)
            case .contacts: return node(existing: false, new: false, contacts: true, non: false)
            case .nonContacts: return node(existing: false, new: false, contacts: false, non: true)
            }
        }

        static func from(_ node: TDJSON) -> Audience {
            let e = node["select_existing_chats"].boolValue ?? false
            let n = node["select_new_chats"].boolValue ?? false
            let c = node["select_contacts"].boolValue ?? false
            let x = node["select_non_contacts"].boolValue ?? false
            if e && n && c && x { return .everyone }
            if n && !e { return .newChats }
            if e && !n { return .existing }
            if c { return .contacts }
            if x { return .nonContacts }
            return .everyone
        }
    }

    enum AwaySchedule: String, CaseIterable, Identifiable {
        case always = "Always Send"
        case outsideHours = "Outside of Opening Hours"
        var id: String { rawValue }
    }

    // Quick replies
    @State private var newName = ""
    @State private var newText = ""
    @State private var quickReplyError: String?

    // Greeting
    @State private var greetingOn = false
    @State private var greetingShortcut: Int32 = 0
    @State private var greetingAudience: Audience = .newChats
    @State private var greetingDays = 7

    // Away
    @State private var awayOn = false
    @State private var awayShortcut: Int32 = 0
    @State private var awayAudience: Audience = .everyone
    @State private var awaySchedule: AwaySchedule = .always
    @State private var awayOfflineOnly = false

    // Chatbot
    @State private var botUsername = ""
    @State private var botCanReply = true
    @State private var botAudience: Audience = .everyone
    @State private var connectedBotId: Int64 = 0

    @State private var isSaving = false
    @State private var isLoading = true
    @State private var errorMessage: String?

    public init(store: GramgramStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass).buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("Business Automation").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button {
                    save()
                } label: {
                    HStack(spacing: 6) {
                        if isSaving { ProgressView().controlSize(.small) }
                        Text("Save").font(.system(size: 13, weight: .semibold))
                    }
                }
                .buttonStyle(.glassProminent).buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .disabled(isSaving || isLoading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider().opacity(0.4)

            if isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    quickRepliesSection
                    greetingSection
                    awaySection
                    chatbotSection
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red).font(.footnote)
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 600, idealHeight: 720)
        .task { await load() }
    }

    // MARK: Sections

    private var quickRepliesSection: some View {
        Section {
            ForEach(store.quickReplyShortcuts) { shortcut in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("/\(shortcut.name)").font(.system(size: 13, weight: .semibold))
                        Text(shortcut.previewText).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        Task { await store.deleteQuickReply(id: shortcut.id) }
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                }
            }
            HStack {
                TextField("Shortcut", text: $newName).frame(width: 130)
                TextField("Message", text: $newText)
                Button("Add") {
                    let name = newName.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "/", with: "")
                    Task {
                        do {
                            try await store.createQuickReply(name: name, text: newText)
                            newName = ""; newText = ""; quickReplyError = nil
                        } catch let e as TDLibError { quickReplyError = e.message } catch { quickReplyError = error.localizedDescription }
                    }
                }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || newText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let quickReplyError { Text(quickReplyError).foregroundStyle(.red).font(.footnote) }
        } header: {
            Text("Quick Replies")
        } footer: {
            Text("Type / in a chat to insert a saved reply.")
        }
    }

    private var greetingSection: some View {
        Section {
            Toggle("Send Greeting Message", isOn: $greetingOn)
            if greetingOn {
                shortcutPicker($greetingShortcut)
                Picker("Recipients", selection: $greetingAudience) {
                    ForEach(Audience.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("No Activity For", selection: $greetingDays) {
                    ForEach([7, 14, 21, 28], id: \.self) { Text("\($0) days").tag($0) }
                }
            }
        } header: { Text("Greeting Message") }
    }

    private var awaySection: some View {
        Section {
            Toggle("Send Away Message", isOn: $awayOn)
            if awayOn {
                shortcutPicker($awayShortcut)
                Picker("Schedule", selection: $awaySchedule) {
                    ForEach(AwaySchedule.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Recipients", selection: $awayAudience) {
                    ForEach(Audience.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Only When Offline", isOn: $awayOfflineOnly)
            }
        } header: { Text("Away Message") }
    }

    private var chatbotSection: some View {
        Section {
            TextField("Bot username", text: $botUsername, prompt: Text("@mybusinessbot"))
            Toggle("Allow Bot to Reply", isOn: $botCanReply)
            Picker("Bot Handles", selection: $botAudience) {
                ForEach(Audience.allCases) { Text($0.rawValue).tag($0) }
            }
            if connectedBotId != 0 {
                Button("Disconnect Bot", role: .destructive) {
                    Task {
                        _ = try? await store.engine.send(["@type": "deleteBusinessConnectedBot", "bot_user_id": .int(connectedBotId)])
                        connectedBotId = 0
                        botUsername = ""
                    }
                }
            }
        } header: { Text("Chatbot") } footer: {
            Text("A connected bot can reply to customers on your behalf. Leave empty for none.")
        }
    }

    private func shortcutPicker(_ selection: Binding<Int32>) -> some View {
        Picker("Reply", selection: selection) {
            Text("Choose…").tag(Int32(0))
            ForEach(store.quickReplyShortcuts) { Text("/\($0.name)").tag($0.id) }
        }
    }

    // MARK: Load / Save

    private func load() async {
        await store.loadQuickReplyShortcuts()
        if let me = store.currentUser?.id,
           let full = try? await store.engine.send(["@type": "getUserFullInfo", "user_id": .int(me)]) {
            let biz = full["business_info"]
            let g = biz["greeting_message_settings"]
            if g != .null {
                greetingOn = true
                greetingShortcut = g["shortcut_id"].int32Value ?? 0
                greetingAudience = Audience.from(g["recipients"])
                greetingDays = g["inactivity_days"].intValue ?? 7
            }
            let a = biz["away_message_settings"]
            if a != .null {
                awayOn = true
                awayShortcut = a["shortcut_id"].int32Value ?? 0
                awayAudience = Audience.from(a["recipients"])
                awayOfflineOnly = a["offline_only"].boolValue ?? false
                awaySchedule = (a["schedule"].typeName == "businessAwayMessageScheduleOutsideOfOpeningHours") ? .outsideHours : .always
            }
        }
        if let bot = try? await store.engine.send(["@type": "getBusinessConnectedBot"]),
           let id = bot["bot_user_id"].int64Value, id != 0 {
            connectedBotId = id
            botCanReply = bot["rights"]["can_reply"].boolValue ?? true
            botAudience = Audience.from(bot["recipients"])
            if let user = try? await store.engine.send(["@type": "getUser", "user_id": .int(id)]),
               let uname = user["usernames"]["active_usernames"].arrayValue?.first?.stringValue {
                botUsername = "@\(uname)"
            }
        }
        isLoading = false
    }

    private func save() {
        errorMessage = nil
        if greetingOn && greetingShortcut == 0 { errorMessage = "Choose a quick reply for the greeting message."; return }
        if awayOn && awayShortcut == 0 { errorMessage = "Choose a quick reply for the away message."; return }
        isSaving = true
        Task {
            do {
                if greetingOn {
                    _ = try await store.engine.send([
                        "@type": "setBusinessGreetingMessageSettings",
                        "greeting_message_settings": .object([
                            "@type": "businessGreetingMessageSettings",
                            "shortcut_id": .int(Int64(greetingShortcut)),
                            "recipients": greetingAudience.recipients,
                            "inactivity_days": .int(Int64(greetingDays))
                        ])
                    ])
                } else {
                    _ = try await store.engine.send(["@type": "setBusinessGreetingMessageSettings"])
                }
                if awayOn {
                    let scheduleType = awaySchedule == .always
                        ? "businessAwayMessageScheduleAlways" : "businessAwayMessageScheduleOutsideOfOpeningHours"
                    _ = try await store.engine.send([
                        "@type": "setBusinessAwayMessageSettings",
                        "away_message_settings": .object([
                            "@type": "businessAwayMessageSettings",
                            "shortcut_id": .int(Int64(awayShortcut)),
                            "recipients": awayAudience.recipients,
                            "schedule": .object(["@type": .string(scheduleType)]),
                            "offline_only": .bool(awayOfflineOnly)
                        ])
                    ])
                } else {
                    _ = try await store.engine.send(["@type": "setBusinessAwayMessageSettings"])
                }

                let uname = botUsername.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
                if !uname.isEmpty {
                    let chat = try await store.engine.send(["@type": "searchPublicChat", "username": .string(uname)])
                    guard let botId = chat["type"]["user_id"].int64Value, botId != 0 else {
                        throw TDLibError(code: 400, message: "@\(uname) is not a bot or user.")
                    }
                    _ = try await store.engine.send([
                        "@type": "setBusinessConnectedBot",
                        "bot": .object([
                            "@type": "businessConnectedBot",
                            "bot_user_id": .int(botId),
                            "recipients": botAudience.recipients,
                            "rights": .object([
                                "@type": "businessBotRights",
                                "can_reply": .bool(botCanReply),
                                "can_read_messages": .bool(true)
                            ])
                        ])
                    ])
                }
                isSaving = false
                dismiss()
            } catch let e as TDLibError {
                isSaving = false
                errorMessage = e.message
            } catch {
                isSaving = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
