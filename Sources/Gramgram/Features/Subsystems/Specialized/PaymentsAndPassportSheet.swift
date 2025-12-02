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


}
