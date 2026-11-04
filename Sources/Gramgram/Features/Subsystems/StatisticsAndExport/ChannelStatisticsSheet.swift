import Charts
import SwiftUI

/// Native macOS Tahoe Swift Charts port of `tdesktop/Telegram/SourceFiles/statistics/` and `info/channel_statistics/`.
///
/// Queries real TDLib `getChatStatistics` (`store.fetchChatStatistics(chatId:isDark:)`) and renders KPI delta cards
/// alongside interactive multi-series `Charts` visualizations over translucent Liquid Glass sheet surfaces.
public struct ChannelStatisticsSheet: View {
    @Bindable public var store: GramgramStore
    public let chatId: Int64?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var statistics: ChatStatisticsData?
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, chatId: Int64? = nil) {
        self.store = store
        self.chatId = chatId
    }

    private var resolvedChatId: Int64? {
        chatId ?? store.selectedChatId
    }

    private var resolvedDialogTitle: String {
        guard let id = resolvedChatId else { return "Statistics" }
        return store.dialogsById[id]?.title ?? "Statistics"
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().opacity(0.45)

            contentArea
        }
        .frame(minWidth: 620, idealWidth: 680, minHeight: 540, idealHeight: 660)
        .task(id: resolvedChatId) {
            await loadStatistics()
        }
    }


}
