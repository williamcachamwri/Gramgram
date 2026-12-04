import SwiftUI

/// Calls as an in-window page: Recents list on the left, a colored contact card on the right.
struct CallsPageView: View {
    @Bindable var store: GramgramStore

    @State private var showMissedOnly = false
    @State private var searchText = ""
    @State private var selectedId: Int64?
    @State private var errorMessage: String?

    private var entries: [CallHistoryEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.callHistory.filter { q.isEmpty || $0.peerTitle.localizedStandardContains(q) }
    }

    private var selected: CallHistoryEntry? {
        entries.first { $0.id == selectedId } ?? entries.first
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            HStack(alignment: .top, spacing: 12) {
                recentsList
                    .frame(width: 320)
                detailCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .task(id: showMissedOnly) { await store.loadCallHistory(onlyMissed: showMissedOnly) }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Filter", selection: $showMissedOnly) {
                    Label("All Calls", systemImage: "phone").tag(false)
                    Label("Missed", systemImage: "phone.arrow.down.left").tag(true)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .padding(.horizontal, 6)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .menuIndicator(.hidden)
            .fixedSize()

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $searchText).textFieldStyle(.plain)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(width: 240, height: 32)
            .background(Color.primary.opacity(0.08), in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    // MARK: Recents

    private var recentsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(showMissedOnly ? "Missed" : "Recents")
                .font(.system(size: 15, weight: .bold))
                .padding(.horizontal, 8)
                .padding(.bottom, 8)

            if entries.isEmpty {
                ContentUnavailableView(
                    showMissedOnly ? "No Missed Calls" : "No Recent Calls",
                    systemImage: "phone"
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            row(entry)
                            if entry.id != entries.last?.id {
                                Divider().padding(.leading, 62).opacity(0.45)
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 6)
    }

    private func row(_ entry: CallHistoryEntry) -> some View {
        let isSelected = selected?.id == entry.id
        return Button {
            withAnimation(.smooth(duration: 0.25)) { selectedId = entry.id }
        } label: {
            HStack(spacing: 12) {
                avatar(entry, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.peerTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(entry.isMissed ? Color(red: 1, green: 0.27, blue: 0.23) : .primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: entry.isVideo ? "video.fill"
                              : (entry.isOutgoing ? "arrow.up.right" : "arrow.down.left"))
                            .font(.system(size: 9, weight: .bold))
                        Text(subtitle(entry)).lineLimit(1)
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text(dateText(entry.timestamp))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Button {
                    call(entry, video: false)
                } label: {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(red: 0.04, green: 0.52, blue: 1))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.1) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func avatar(_ entry: CallHistoryEntry, size: CGFloat) -> some View {
        PeerAvatarView(
            peerID: entry.peerId,
            title: entry.peerTitle,
            avatarURL: store.fileURL(for: entry.avatarFileId),
            size: size,
            overridePalette: TelegramPeerColor(slot: entry.colorSlot)
        )
        .task(id: entry.avatarFileId) {
            if let f = entry.avatarFileId, store.fileURL(for: f) == nil { store.downloadFile(fileId: f) }
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detailCard: some View {
        if let entry = selected {
            let tint = TelegramPeerColor(slot: entry.colorSlot).monogramGradientStops().last ?? .blue
            let history = store.callHistory.filter { $0.peerId == entry.peerId }
            let contact = store.contacts.first { $0.id == entry.peerId }
            ZStack {
                LinearGradient(
                    colors: [tint.opacity(0.85), tint.opacity(0.55)],
                    startPoint: .top, endPoint: .bottom
                )
                ScrollView {
                    VStack(spacing: 14) {
                        avatar(entry, size: 132)
                            .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                            .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
                            .padding(.top, 34)
                        Text(entry.peerTitle)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)

                        HStack(spacing: 14) {
                            round("bubble.left.fill") { store.selectedChatId = entry.chatId }
                            round("phone.fill") { call(entry, video: false) }
                            round("video.fill") { call(entry, video: true) }
                            round("person.fill") { store.inspectedPeerUserId = entry.peerId }
                        }

                        VStack(spacing: 0) {
                            HStack {
                                Text("Call History").font(.system(size: 13, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            }
                            .padding(.vertical, 10)
                            ForEach(history.prefix(6)) { h in
                                Divider().opacity(0.4)
                                HStack {
                                    Text(h.isMissed ? "Missed Call" : (h.isOutgoing ? "Outgoing Call" : "Incoming Call"))
                                        .font(.system(size: 13))
                                    Spacer()
                                    Text(h.timestamp.formatted(date: .numeric, time: .shortened))
                                        .font(.system(size: 12))
                                }
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.vertical, 10)
                            }
                        }
                        .padding(.horizontal, 14)
                        .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        if let contact, !contact.phoneNumber.isEmpty || !contact.username.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                if !contact.phoneNumber.isEmpty {
                                    field("phone", "+\(contact.phoneNumber.trimmingCharacters(in: CharacterSet(charactersIn: "+")))")
                                }
                                if !contact.username.isEmpty { field("username", "@\(contact.username)") }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        if let errorMessage {
                            Text(errorMessage).font(.system(size: 12)).foregroundStyle(.white)
                        }
                    }
                    .frame(maxWidth: 400)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .id(entry.peerId)
            .transition(.opacity)
        } else {
            Color.clear
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
            Text(value).font(.system(size: 14)).foregroundStyle(.white).textSelection(.enabled)
        }
    }

    private func round(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    // MARK: Helpers

    private func call(_ entry: CallHistoryEntry, video: Bool) {
        errorMessage = nil
        Task {
            do { try await store.startCall(userId: entry.peerId, isVideo: video) }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func subtitle(_ entry: CallHistoryEntry) -> String {
        let kind = entry.isOutgoing ? "Outgoing" : (entry.isMissed ? "Missed" : "Incoming")
        if entry.durationSeconds > 0 {
            return "\(kind) · \(String(format: "%d:%02d", entry.durationSeconds / 60, entry.durationSeconds % 60))"
        }
        return kind
    }

    private func dateText(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: date, to: .now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(date: .numeric, time: .omitted)
    }
}
