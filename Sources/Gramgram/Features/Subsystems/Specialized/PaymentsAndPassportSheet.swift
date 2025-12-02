import SwiftUI

/// Native macOS Tahoe Liquid Glass port of `tdesktop/Telegram/SourceFiles/payments/`, `wallet/`, and `passport/`.
///
/// Queries real TDLib Stars balance & transaction ledger (`getStarTransactions`) and encrypted
/// Telegram Passport identity elements (`getAllPassportElements` / `deletePassportElement`) with zero mockup data.
public struct PaymentsAndPassportSheet: View {
    public enum Tab: String, CaseIterable, Identifiable, Sendable {
        case starsAndPayments
        case passport

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .starsAndPayments: "Stars & Payments"
            case .passport: "Passport"
            }
        }
    }

    private struct StarTransactionRecord: Identifiable, Hashable {
        let id: String
        let starCount: Int64
        let date: Date
        let partnerDescription: String
    }

    private struct PassportElementRecord: Identifiable, Hashable {
        let typeName: String
        let label: String
        let summary: String

        var id: String { typeName }
    }

    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: Tab
    @State private var starBalance: Int64 = 0
    @State private var starTransactions: [StarTransactionRecord] = []
    @State private var isLoadingStars: Bool = false
    @State private var starsError: String?

    @State private var twoFactorPassword: String = ""
    @State private var passportElements: [PassportElementRecord] = []
    @State private var hasUnlockedPassport: Bool = false
    @State private var isLoadingPassport: Bool = false
    @State private var passportError: String?

    public init(store: GramgramStore, initialTab: Tab = .starsAndPayments) {
        self.store = store
        self._selectedTab = State(initialValue: initialTab)
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().opacity(0.45)

            switch selectedTab {
            case .starsAndPayments:
                starsAndPaymentsContent
            case .passport:
                passportContent
            }
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 480, idealHeight: 560)
        .task {
            await loadStarLedger()
        }
    }

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                Picker("Subsystem", selection: $selectedTab) {
                    ForEach(Tab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 240)

                Spacer()

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.vertical, GramgramSpacing.md)
        }
    }

    private var starsAndPaymentsContent: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.lg) {
            HStack(spacing: GramgramSpacing.md) {
                Image(systemName: "star.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(Color(nsColor: .systemYellow))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Telegram Stars")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("\(starBalance.formatted()) Stars")
                        .font(GramgramTypography.authTitle.monospacedDigit())
                        .foregroundStyle(GramgramPalette.primaryLabel)
                }

                Spacer()

                Button {
                    Task { await loadStarLedger() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(isLoadingStars)
            }
            .padding(GramgramSpacing.md)
            .subsystemGroupCard(cornerRadius: 14)

            if isLoadingStars && starTransactions.isEmpty {
                VStack(spacing: GramgramSpacing.sm) {
                    ProgressView()
                    Text("Loading Stars ledger…")
                        .font(GramgramTypography.sidebarSecondary)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if starTransactions.isEmpty {
                ContentUnavailableView(
                    "No Transactions",
                    systemImage: "creditcard",
                    description: Text(starsError ?? "Purchases, bot invoices, and creator Star reactions appear here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(starTransactions.enumerated()), id: \.element.id) { index, tx in
                            HStack(spacing: GramgramSpacing.sm) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tx.partnerDescription)
                                        .font(GramgramTypography.rowTitle)
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                    Text(tx.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(GramgramTypography.tabularMeta)
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }

                                Spacer()

                                Text("\(tx.starCount >= 0 ? "+" : "")\(tx.starCount.formatted()) ★")
                                    .font(GramgramTypography.rowTitle.monospacedDigit())
                                    .foregroundStyle(tx.starCount >= 0 ? SubsystemTahoeStyle.callAcceptGreen : GramgramPalette.primaryLabel)
                            }
                            .padding(.horizontal, GramgramSpacing.md)
                            .padding(.vertical, GramgramSpacing.sm)

                            if index < starTransactions.count - 1 {
                                Divider()
                                    .opacity(0.40)
                                    .padding(.leading, GramgramSpacing.md)
                            }
                        }
                    }
                    .subsystemGroupCard(cornerRadius: 14)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .padding(GramgramSpacing.lg)
    }

    private var passportContent: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.lg) {
            if !hasUnlockedPassport {
                VStack(alignment: .leading, spacing: GramgramSpacing.md) {
                    HStack(spacing: GramgramSpacing.sm) {
                        Image(systemName: "person.text.rectangle.fill")
                            .font(GramgramTypography.authTitle)
                            .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Telegram Passport")
                                .font(GramgramTypography.sectionTitle)
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text("Enter your Two-Step Verification password to decrypt saved identity elements.")
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                    }

                    HStack(spacing: GramgramSpacing.sm) {
                        SecureField("Two-Step Verification Password", text: $twoFactorPassword)
                            .textFieldStyle(.roundedBorder)
                            .font(GramgramTypography.bodyMessage)
                            .onSubmit {
                                unlockPassport()
                            }

                        Button("Unlock") {
                            unlockPassport()
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.capsule)
                        .tint(SubsystemTahoeStyle.messagesBlue)
                        .disabled(twoFactorPassword.isEmpty || isLoadingPassport)
                    }

                    if let passportError {
                        Text(passportError)
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.destructive)
                    }
                }
                .padding(GramgramSpacing.md)
                .subsystemGroupCard(cornerRadius: 14)

                Spacer()
            } else if passportElements.isEmpty {
                ContentUnavailableView(
                    "No Saved Passport Elements",
                    systemImage: "checkmark.shield",
                    description: Text("Your Telegram Passport vault contains zero stored identity documents.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(passportElements.enumerated()), id: \.element.id) { index, elem in
                            HStack(spacing: GramgramSpacing.sm) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(elem.label)
                                        .font(GramgramTypography.rowTitle)
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                    Text(elem.summary)
                                        .font(GramgramTypography.captionMeta)
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                                Spacer()
                                Button("Remove", role: .destructive) {
                                    deletePassportElement(typeName: elem.typeName)
                                }
                                .font(GramgramTypography.controlLabel)
                                .foregroundStyle(SubsystemTahoeStyle.callHangupRed)
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, GramgramSpacing.md)
                            .padding(.vertical, GramgramSpacing.sm)

                            if index < passportElements.count - 1 {
                                Divider()
                                    .opacity(0.40)
                                    .padding(.leading, GramgramSpacing.md)
                            }
                        }
                    }
                    .subsystemGroupCard(cornerRadius: 14)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .padding(GramgramSpacing.lg)
    }

    private func loadStarLedger() async {
        guard store.authState.isReady, let myId = store.currentUser?.id else { return }
        isLoadingStars = true
        starsError = nil
        do {
            let resp = try await store.engine.send([
                "@type": "getStarTransactions",
                "owner_id": [
                    "@type": "messageSenderUser",
                    "user_id": .int(myId)
                ],
                "subscription_id": "",
                "direction": .null,
                "offset": "",
                "limit": 50
            ])
            starBalance = resp["star_amount"]["star_count"].int64Value ?? resp["star_count"].int64Value ?? 0
            var parsed: [StarTransactionRecord] = []
            for item in resp["transactions"].arrayValue ?? [] {
                let id = item["id"].stringValue ?? UUID().uuidString
                let count = item["star_amount"]["star_count"].int64Value ?? item["star_count"].int64Value ?? 0
                let ts = Date(timeIntervalSince1970: TimeInterval(item["date"].int64Value ?? 0))
                let sourceType = item["type"]["@type"].stringValue ?? item["partner"]["@type"].stringValue ?? "Telegram Stars"
                parsed.append(StarTransactionRecord(id: id, starCount: count, date: ts, partnerDescription: sourceType))
            }
            starTransactions = parsed
        } catch {
            starsError = error.localizedDescription
        }
        isLoadingStars = false
    }

    private func unlockPassport() {
        guard !twoFactorPassword.isEmpty else { return }
        isLoadingPassport = true
        passportError = nil
        let password = twoFactorPassword
        Task {
            do {
                let resp = try await store.engine.send([
                    "@type": "getAllPassportElements",
                    "password": .string(password)
                ])
                var items: [PassportElementRecord] = []
                for el in resp["elements"].arrayValue ?? [] {
                    let rawType = el.typeName ?? "passportElement"
                    let cleanLabel = rawType.replacing("passportElement", with: "")
                    let summary = el["value"].stringValue
                        ?? el["email_address"].stringValue
                        ?? el["phone_number"].stringValue
                        ?? "Encrypted document stored in Telegram Passport"
                    items.append(
                        PassportElementRecord(
                            typeName: rawType.replacing("passportElement", with: "passportElementType"),
                            label: cleanLabel.isEmpty ? "Identity Element" : cleanLabel,
                            summary: summary
                        )
                    )
                }
                passportElements = items
                hasUnlockedPassport = true
                twoFactorPassword = ""
            } catch {
                passportError = error.localizedDescription
            }
            isLoadingPassport = false
        }
    }

    private func deletePassportElement(typeName: String) {
        Task {
            do {
                _ = try await store.engine.send([
                    "@type": "deletePassportElement",
                    "type": ["@type": .string(typeName)]
                ])
                passportElements.removeAll { $0.typeName == typeName }
            } catch {
                passportError = error.localizedDescription
            }
        }
    }
}
