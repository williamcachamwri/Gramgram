import SwiftUI

/// Contacts as an in-window page, modeled on Apple Contacts: alphabetical list on the left, a tinted
/// card-style detail on the right.
struct ContactsPageView: View {
    @Bindable var store: GramgramStore

    @State private var searchText = ""
    @State private var selectedId: Int64?
    @State private var isAddPresented = false
    @State private var isConfirmingRemove = false
    @State private var newFirst = ""
    @State private var newLast = ""
    @State private var newPhone = ""
    @State private var addError: String?
    @State private var isSubmitting = false

    private var filtered: [TelegramUserProfile] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.contacts
            .filter {
                q.isEmpty || $0.fullName.localizedStandardContains(q)
                    || $0.username.localizedStandardContains(q) || $0.phoneNumber.localizedStandardContains(q)
            }
            .sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
    }

    private var sections: [(letter: String, contacts: [TelegramUserProfile])] {
        let grouped = Dictionary(grouping: filtered) { contact -> String in
            let first = contact.fullName.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "#"
            return first.range(of: "^\\p{L}$", options: .regularExpression) != nil ? first : "#"
        }
        return grouped.keys.sorted { a, b in a == "#" ? false : (b == "#" ? true : a < b) }
            .map { ($0, grouped[$0] ?? []) }
    }

    private var selected: TelegramUserProfile? {
        store.contacts.first { $0.id == selectedId }
    }

    var body: some View {
        HStack(spacing: 0) {
            listPane
                .frame(width: 300)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            await store.loadContacts()
            if selectedId == nil { selectedId = filtered.first?.id }
        }
        .confirmationDialog("Remove this contact?", isPresented: $isConfirmingRemove, titleVisibility: .visible) {
            Button("Remove Contact", role: .destructive) {
                if let id = selectedId {
                    Task {
                        await store.removeContacts(userIds: [id])
                        selectedId = filtered.first?.id
                    }
                }
            }
        }
    }

    // MARK: List

    private var listPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer()
                Button {
                    isAddPresented = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .help("New Contact")
                .popover(isPresented: $isAddPresented, arrowEdge: .bottom) { addForm }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $searchText).textFieldStyle(.plain)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .padding(.horizontal, 14)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if searchText.isEmpty, let me = store.currentUser {
                        myCardRow(me)
                    }
                    ForEach(sections, id: \.letter) { section in
                        Text(section.letter)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                        ForEach(section.contacts) { contact in
                            contactRow(contact)
                            if contact.id != section.contacts.last?.id {
                                Divider().padding(.leading, 66).padding(.trailing, 14).opacity(0.5)
                            }
                        }
                    }
                    if filtered.isEmpty {
                        Text(store.contacts.isEmpty ? "No Contacts" : "No Results")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func myCardRow(_ me: TelegramUserProfile) -> some View {
        Button { selectedId = nil } label: {
            HStack(spacing: 12) {
                avatar(me, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(me.fullName).font(.system(size: 13.5, weight: .semibold))
                    Text("My Card").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .background(rowBackground(selectedId == nil))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func contactRow(_ contact: TelegramUserProfile) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.25)) { selectedId = contact.id }
        } label: {
            HStack(spacing: 12) {
                avatar(contact, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(contact.fullName).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text(contact.presence.subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .background(rowBackground(selectedId == contact.id))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rowBackground(_ isSelected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(isSelected ? Color.primary.opacity(0.14) : .clear)
            .padding(.horizontal, 8)
    }

    private func avatar(_ user: TelegramUserProfile, size: CGFloat) -> some View {
        PeerAvatarView(
            peerID: user.id,
            title: user.fullName,
            avatarURL: store.fileURL(for: user.avatarFileId),
            size: size,
            overridePalette: TelegramPeerColor(slot: user.colorSlot)
        )
        .task(id: user.avatarFileId) {
            if let f = user.avatarFileId, store.fileURL(for: f) == nil { store.downloadFile(fileId: f) }
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detailPane: some View {
        let user = selected ?? store.currentUser
        if let user {
            let tint = TelegramPeerColor(slot: user.colorSlot).monogramGradientStops().last ?? .blue
            ZStack {
                LinearGradient(
                    colors: [tint.opacity(0.55), tint.opacity(0.28), Color.black.opacity(0.2)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        avatar(user, size: 168)
                            .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
                            .padding(.top, 36)
                        Text(user.fullName)
                            .font(.system(size: 22, weight: .bold))
                            .padding(.top, 6)
                        if selected != nil { actionRow(user) }

                        VStack(spacing: 10) {
                            if !user.phoneNumber.isEmpty {
                                card(label: "mobile", value: "+\(user.phoneNumber.trimmingCharacters(in: CharacterSet(charactersIn: "+")))")
                            }
                            if !user.username.isEmpty {
                                card(label: "username", value: "@\(user.username)", valueColor: SubsystemTahoeStyle.messagesBlue)
                            }
                            if !user.bio.isEmpty { card(label: "bio", value: user.bio) }
                            card(label: "status", value: user.presence.subtitle)
                            if selected != nil {
                                Button(role: .destructive) { isConfirmingRemove = true } label: {
                                    Text("Remove Contact")
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.red)
                                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                        .frame(maxWidth: 380)
                        .padding(.top, 8)
                        .padding(.bottom, 30)
                    }
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .id(user.id)
            .transition(.opacity)
        } else {
            ContentUnavailableView("No Contact Selected", systemImage: "person.crop.circle")
        }
    }

    private func card(label: String, value: String, valueColor: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11.5)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 14)).foregroundStyle(valueColor).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func actionRow(_ user: TelegramUserProfile) -> some View {
        HStack(spacing: 14) {
            circleAction("bubble.left.fill", help: "Message") {
                Task { _ = await store.openPrivateChat(userId: user.id) }
            }
            circleAction("phone.fill", help: "Call") {
                Task { try? await store.startCall(userId: user.id, isVideo: false) }
            }
            circleAction("video.fill", help: "Video Call") {
                Task { try? await store.startCall(userId: user.id, isVideo: true) }
            }
        }
    }

    private func circleAction(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 46, height: 46)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(help)
    }

    // MARK: Add

    private var addForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New Contact").font(.system(size: 14, weight: .semibold))
            TextField("First name", text: $newFirst)
            TextField("Last name", text: $newLast)
            TextField("Phone number", text: $newPhone)
            if let addError { Text(addError).font(.system(size: 11.5)).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Add") {
                    isSubmitting = true
                    Task {
                        do {
                            try await store.addContact(phoneNumber: newPhone, firstName: newFirst, lastName: newLast)
                            await store.loadContacts()
                            newFirst = ""; newLast = ""; newPhone = ""; addError = nil
                            isAddPresented = false
                        } catch {
                            addError = error.localizedDescription
                        }
                        isSubmitting = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSubmitting || newFirst.trimmingCharacters(in: .whitespaces).isEmpty
                          || newPhone.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 260)
    }
}
