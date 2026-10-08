import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of `tdesktop/Telegram/SourceFiles/boxes/contacts_box.cpp` and `add_contact_box.cpp`.
///
/// Features native inset Liquid Glass sheet translucency (zero opaque dark background slab), bold `16pt` Apple Messages header,
/// circular `.glass` `+` button, `#0A84FF` `.glassProminent` capsule `Done` button, rounded iMessage `Search` pill,
/// compact `Online / Name` segmented picker, `40pt` `PeerAvatarView` rows with `64pt` inset hairlines, and circular `.glass`
/// Call & Message quick-action buttons with `.symbolEffect(.bounce)`.
public struct ContactsDirectorySheet: View {
    public enum SortOrder: String, CaseIterable, Identifiable, Sendable {
        case byPresence
        case alphabetical

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .byPresence: "Online"
            case .alphabetical: "Name"
            }
        }
    }

    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText: String = ""
    @State private var sortOrder: SortOrder = .byPresence
    @State private var isAddContactExpanded: Bool = false
    @State private var newFirstName: String = ""
    @State private var newLastName: String = ""
    @State private var newPhoneNumber: String = ""
    @State private var isLoadingContacts: Bool = false
    @State private var isSubmittingNewContact: Bool = false
    @State private var inlineErrorMessage: String?
    @State private var hoveredUserId: Int64?
    @State private var callBounceUserId: Int64 = 0
    @State private var messageBounceUserId: Int64 = 0

    public init(store: GramgramStore) {
        self.store = store
    }

    private var filteredContacts: [TelegramUserProfile] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = store.contacts.filter { contact in
            guard trimmed.isEmpty == false else { return true }
            return contact.fullName.localizedStandardContains(trimmed)
                || contact.username.localizedStandardContains(trimmed)
                || contact.phoneNumber.localizedStandardContains(trimmed)
        }

        return matching.sorted { lhs, rhs in
            if sortOrder == .byPresence {
                let lhsOnline = lhs.presence.isOnlineIndicatorVisible
                let rhsOnline = rhs.presence.isOnlineIndicatorVisible
                if lhsOnline != rhsOnline {
                    return lhsOnline && !rhsOnline
                }
            }
            return lhs.fullName.localizedCaseInsensitiveCompare(rhs.fullName) == .orderedAscending
        }
    }

    private var canSubmitNewContact: Bool {
        newFirstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && newPhoneNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && !isSubmittingNewContact
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            if isAddContactExpanded {
                addContactFormSection
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.sm)
            }

            filterToolbar
                .padding(.horizontal, GramgramSpacing.lg)
                .padding(.bottom, GramgramSpacing.sm)

            Divider()
                .opacity(0.45)

            contactsContentArea
        }
        .frame(minWidth: 500, idealWidth: 540, minHeight: 500, idealHeight: 580)
        .task {
            isLoadingContacts = true
            await store.loadContacts()
            isLoadingContacts = false
        }
    }

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                HStack(alignment: .firstTextBaseline, spacing: GramgramSpacing.xs) {
                    Text("Contacts")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    if store.contacts.isEmpty == false {
                        Text("\(store.contacts.count)")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }

                Spacer()

                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                        isAddContactExpanded.toggle()
                        inlineErrorMessage = nil
                    }
                } label: {
                    Image(systemName: isAddContactExpanded ? "xmark" : "person.badge.plus")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .help(isAddContactExpanded ? "Close New Contact Form" : "Add Contact")
                .accessibilityLabel(isAddContactExpanded ? "Close New Contact Form" : "Add Contact")

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.top, GramgramSpacing.md)
            .padding(.bottom, GramgramSpacing.sm)
        }
    }

    private var addContactFormSection: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            Text("New Contact")
                .font(GramgramTypography.sectionTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            HStack(spacing: GramgramSpacing.sm) {
                TextField("First Name", text: $newFirstName)
                    .textFieldStyle(.roundedBorder)
                    .font(GramgramTypography.bodyMessage)

                TextField("Last Name", text: $newLastName)
                    .textFieldStyle(.roundedBorder)
                    .font(GramgramTypography.bodyMessage)
            }

            HStack(spacing: GramgramSpacing.sm) {
                TextField("Phone (+1 415 555 0199)", text: $newPhoneNumber)
                    .textFieldStyle(.roundedBorder)
                    .font(GramgramTypography.bodyMessage)
                    .onSubmit {
                        submitNewContact()
                    }

                Button("Add") {
                    submitNewContact()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .disabled(!canSubmitNewContact)
            }

            if let inlineErrorMessage {
                Text(inlineErrorMessage)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.destructive)
            }
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private var filterToolbar: some View {
        HStack(spacing: GramgramSpacing.sm) {
            SubsystemSearchPill(prompt: "Search", text: $searchText)

            Picker("Sort Contacts", selection: $sortOrder) {
                ForEach(SortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.regular)
            .frame(width: 136)
        }
    }

    @ViewBuilder
    private var contactsContentArea: some View {
        let contacts = filteredContacts
        if isLoadingContacts && store.contacts.isEmpty {
            VStack(spacing: GramgramSpacing.sm) {
                ProgressView()
                Text("Syncing contacts…")
                    .font(GramgramTypography.sidebarSecondary)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if contacts.isEmpty {
            ContentUnavailableView {
                Label(
                    searchText.isEmpty ? "No Contacts" : "No Results",
                    systemImage: searchText.isEmpty ? "person.crop.circle" : "magnifyingglass"
                )
            } description: {
                Text(
                    searchText.isEmpty
                        ? "Synced Telegram contacts appear here, or tap + to add someone by phone number."
                        : "Check the spelling or try a new search."
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(contacts.enumerated()), id: \.element.id) { index, contact in
                        contactRow(for: contact)

                        if index < contacts.count - 1 {
                            Divider()
                                .opacity(0.40)
                                .padding(.leading, SubsystemTahoeStyle.avatarRowDividerInset)
                        }
                    }
                }
                .padding(.horizontal, GramgramSpacing.md)
                .padding(.vertical, GramgramSpacing.xs)
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        }
    }


}
