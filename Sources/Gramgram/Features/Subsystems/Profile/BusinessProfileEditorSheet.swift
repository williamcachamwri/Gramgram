import SwiftUI

/// Editor for the user's Telegram Business profile: location, weekly opening hours and start page.
public struct BusinessProfileEditorSheet: View {
    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss

    @State private var draft = BusinessProfileDraft()
    @State private var original = BusinessProfileDraft()
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    public init(store: GramgramStore) {
        self.store = store
    }

    private var hasChanges: Bool { draft != original }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: GramgramSpacing.md) {
                        if !store.canEditBusinessProfile && !original.hasAnyContent {
                            premiumNotice
                        }
                        locationCard
                        hoursCard
                        startPageCard

                        if let errorMessage {
                            Text(errorMessage)
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.destructive)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(GramgramSpacing.lg)
                }
            }
        }
        .frame(minWidth: 460, idealWidth: 500, minHeight: 560, idealHeight: 680)
        .task {
            let loaded = await store.loadMyBusinessProfile()
            draft = loaded
            original = loaded
            isLoading = false
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: GramgramSpacing.xs) {
            Button("Cancel") { dismiss() }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.cancelAction)
                .disabled(isSaving)

            Spacer()

            VStack(spacing: 1) {
                Text("Business Profile")
                    .font(.system(size: 14, weight: .semibold))
                Text("Telegram Business")
                    .font(.system(size: 11))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            Spacer()

            Button {
                save()
            } label: {
                HStack(spacing: 6) {
                    if isSaving { ProgressView().controlSize(.small) }
                    Text("Save").font(.system(size: 13, weight: .semibold))
                }
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(SubsystemTahoeStyle.messagesBlue)
            .keyboardShortcut(.defaultAction)
            .disabled(isSaving || isLoading || !hasChanges)
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.vertical, GramgramSpacing.sm)
    }

    private var premiumNotice: some View {
        HStack(spacing: 10) {
            Image(systemName: "briefcase.fill")
                .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
            Text("Telegram Business features require a Telegram Premium account. Changes may be rejected by Telegram.")
                .font(.system(size: 12.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
            Spacer(minLength: 0)
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    // MARK: Sections

    private func sectionLabel(_ title: String, footer: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GramgramPalette.secondaryLabel)
            if let footer {
                Text(footer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var locationCard: some View {
        VStack(spacing: 6) {
            sectionLabel("Location", footer: "Shown on your profile. Leave empty to remove.")
            VStack(alignment: .leading, spacing: 0) {
                TextField("Business address", text: $draft.address, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...3)
                    .padding(GramgramSpacing.md)
                    .onChange(of: draft.address) { _, new in
                        if new != original.address {
                            draft.latitude = nil
                            draft.longitude = nil
                        } else {
                            draft.latitude = original.latitude
                            draft.longitude = original.longitude
                        }
                    }
            }
            .subsystemGroupCard(cornerRadius: 14)
        }
    }

    private var hoursCard: some View {
        VStack(spacing: 6) {
            sectionLabel("Opening Hours", footer: "Time zone: \(draft.timeZoneId)")
            VStack(spacing: 0) {
                Toggle("Show opening hours on my profile", isOn: $draft.hoursEnabled)
                    .padding(GramgramSpacing.md)

                ForEach($draft.days) { $day in
                    Divider().padding(.leading, GramgramSpacing.md).opacity(0.55)
                    dayRow($day)
                }
                .disabled(!draft.hoursEnabled)
                .opacity(draft.hoursEnabled ? 1 : 0.45)
            }
            .subsystemGroupCard(cornerRadius: 14)
        }
    }

    private func dayRow(_ day: Binding<BusinessWeekdayHours>) -> some View {
        HStack(spacing: 10) {
            Toggle(day.wrappedValue.name, isOn: day.isOpen)
                .frame(minWidth: 150, alignment: .leading)

            Spacer(minLength: 0)

            if day.wrappedValue.isOpen {
                DatePicker("", selection: minuteBinding(day.openMinute, upper: 1439), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Text("–").foregroundStyle(GramgramPalette.tertiaryLabel)
                DatePicker("", selection: minuteBinding(day.closeMinute, upper: 1440), displayedComponents: .hourAndMinute)
                    .labelsHidden()
            } else {
                Text("Closed")
                    .font(.system(size: 12.5))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.vertical, 8)
    }

    private var startPageCard: some View {
        VStack(spacing: 6) {
            sectionLabel("Start Page", footer: "Shown at the top of an empty chat with you. Leave both empty to remove.")
            VStack(spacing: 0) {
                TextField("Title", text: $draft.startPageTitle)
                    .textFieldStyle(.plain)
                    .padding(GramgramSpacing.md)
                    .onChange(of: draft.startPageTitle) { _, v in
                        if v.count > 32 { draft.startPageTitle = String(v.prefix(32)) }
                    }
                Divider().padding(.leading, GramgramSpacing.md).opacity(0.55)
                TextField("Message", text: $draft.startPageMessage, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(2...5)
                    .padding(GramgramSpacing.md)
                    .onChange(of: draft.startPageMessage) { _, v in
                        if v.count > 70 { draft.startPageMessage = String(v.prefix(70)) }
                    }
            }
            .subsystemGroupCard(cornerRadius: 14)
        }
    }

    // MARK: Helpers

    /// Maps minutes-from-midnight to a `Date` on today's date for `DatePicker`.
    private func minuteBinding(_ minutes: Binding<Int>, upper: Int) -> Binding<Date> {
        Binding<Date>(
            get: {
                Calendar.current.date(byAdding: .minute, value: minutes.wrappedValue,
                                      to: Calendar.current.startOfDay(for: Date())) ?? Date()
            },
            set: { date in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                let value = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
                minutes.wrappedValue = min(max(value, 0), upper)
            }
        )
    }

    private func save() {
        errorMessage = nil
        if let bad = draft.days.first(where: { $0.isOpen && $0.closeMinute <= $0.openMinute }), draft.hoursEnabled {
            errorMessage = "\(bad.name): closing time must be after opening time."
            return
        }
        isSaving = true
        Task {
            do {
                try await store.saveMyBusinessProfile(draft)
                await store.refreshMyFullProfile()
                isSaving = false
                dismiss()
            } catch let tdErr as TDLibError {
                isSaving = false
                errorMessage = tdErr.message
            } catch {
                isSaving = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
