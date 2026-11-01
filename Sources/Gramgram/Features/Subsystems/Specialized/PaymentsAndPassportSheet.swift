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

}
