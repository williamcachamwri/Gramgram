import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of `tdesktop/Telegram/SourceFiles/calls/calls_box_controller.cpp`.
///
/// Displays real TDLib VoIP and video call history (`searchCallMessages`) over native translucent Liquid Glass sheet
/// material with `40pt` `PeerAvatarView` rows, `64pt` inset hairlines, and circular `.glass` Voice / Video redial buttons.
public struct CallsHistoryPanelView: View {
    public enum HistoryFilter: String, CaseIterable, Identifiable, Sendable {
        case all
        case missed

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .all: "All"
            case .missed: "Missed"
            }
        }
    }

    @Bindable public var store: GramgramStore
    public let showsDoneButton: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var filter: HistoryFilter = .all
    @State private var isLoading: Bool = false
    @State private var hoveredEntryId: Int64?
    @State private var callErrorMessage: String?
    @State private var redialBounceId: Int64 = 0

    public init(store: GramgramStore, showsDoneButton: Bool = true) {
        self.store = store
        self.showsDoneButton = showsDoneButton
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().opacity(0.45)

            if let callErrorMessage {
                HStack(spacing: GramgramSpacing.xs) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(GramgramPalette.destructive)
                    Text(callErrorMessage)
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.destructive)
                    Spacer()
                }
                .padding(.horizontal, GramgramSpacing.lg)
                .padding(.vertical, GramgramSpacing.xs)
                Divider().opacity(0.45)
            }

            historyContentArea
        }
        .frame(minWidth: 460, idealWidth: 500, minHeight: 460, idealHeight: 540)
        .task(id: filter) {
            isLoading = true
            await store.loadCallHistory(onlyMissed: filter == .missed)
            isLoading = false
        }
    }


}
