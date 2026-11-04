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

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(resolvedDialogTitle)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    if let statistics {
                        Text(
                            "\(statistics.periodStart.formatted(date: .abbreviated, time: .omitted)) – \(statistics.periodEnd.formatted(date: .abbreviated, time: .omitted))"
                        )
                        .font(GramgramTypography.tabularMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    } else {
                        Text("Channel & Supergroup Analytics")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }

                Spacer()

                Button {
                    Task { await loadStatistics() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(isLoading || resolvedChatId == nil)
                .help("Reload Statistics")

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

    @ViewBuilder

}
