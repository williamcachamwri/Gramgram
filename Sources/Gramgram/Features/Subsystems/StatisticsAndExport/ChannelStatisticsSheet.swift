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
    private var contentArea: some View {
        if resolvedChatId == nil {
            ContentUnavailableView(
                "No Channel or Group Selected",
                systemImage: "chart.line.uptrend.xyaxis",
                description: Text("Select a channel or supergroup where you have administrator analytics access.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isLoading && statistics == nil {
            VStack(spacing: GramgramSpacing.sm) {
                ProgressView()
                Text("Fetching statistics…")
                    .font(GramgramTypography.sidebarSecondary)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let statistics {
            ScrollView {
                VStack(alignment: .leading, spacing: GramgramSpacing.xl) {
                    overviewMetricsGrid(for: statistics)

                    if statistics.charts.isEmpty {
                        ContentUnavailableView(
                            "No Time-Series Graphs",
                            systemImage: "chart.xyaxis.line",
                            description: Text("Telegram returned summary counters without daily chart series for this period.")
                        )
                        .padding(GramgramSpacing.xl)
                    } else {
                        ForEach(statistics.charts) { series in
                            chartCard(for: series)
                        }
                    }
                }
                .padding(GramgramSpacing.lg)
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        } else {
            ContentUnavailableView {
                Label("Statistics Unavailable", systemImage: "chart.bar.xaxis")
            } description: {
                Text(
                    errorMessage
                        ?? "Telegram provides statistics for channels and supergroups that meet minimum member thresholds and administrator permissions."
                )
            } actions: {
                Button("Retry") {
                    Task { await loadStatistics() }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func overviewMetricsGrid(for data: ChatStatisticsData) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: GramgramSpacing.md),
                GridItem(.flexible(), spacing: GramgramSpacing.md),
                GridItem(.flexible(), spacing: GramgramSpacing.md)
            ],
            spacing: GramgramSpacing.md
        ) {
            metricCard(
                title: data.isChannel ? "Subscribers" : "Members",
                metric: data.memberCount
            )

            if let meanViews = data.meanViewCount {
                metricCard(title: "Views per Post", metric: meanViews)
            }

            if let meanShares = data.meanShareCount {
                metricCard(title: "Shares per Post", metric: meanShares)
            }

            if let messages = data.messageCount {
                metricCard(title: "Messages", metric: messages)
            }

            if let viewers = data.viewerCount {
                metricCard(title: "Viewing Members", metric: viewers)
            }

            if let senders = data.senderCount {
                metricCard(title: "Posting Members", metric: senders)
            }

            if data.enabledNotificationsPercentage > 0 {
                VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                    Text("Notifications Enabled")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)

                    Text(String(format: "%.1f%%", data.enabledNotificationsPercentage))
                        .font(GramgramTypography.authTitle.monospacedDigit())
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    ProgressView(value: min(max(data.enabledNotificationsPercentage / 100.0, 0.0), 1.0))
                        .tint(SubsystemTahoeStyle.messagesBlue)
                }
                .padding(GramgramSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .subsystemGroupCard(cornerRadius: 14)
            }
        }
    }

    private func metricCard(title: String, metric: StatisticalMetricValue) -> some View {
        let delta = metric.value - metric.previousValue
        let isPositive = delta >= 0

        return VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            Text(title)
                .font(GramgramTypography.captionMeta)
                .foregroundStyle(GramgramPalette.secondaryLabel)

            Text(Int(metric.value.rounded()).formatted())
                .font(GramgramTypography.authTitle.monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(GramgramPalette.primaryLabel)

            HStack(spacing: GramgramSpacing.xxs) {
                Image(systemName: isPositive ? "arrow.up.right" : "arrow.down.right")
                    .font(GramgramTypography.captionMeta)
                Text(String(format: "%@%.1f%%", isPositive ? "+" : "", metric.growthRatePercentage))
                    .font(GramgramTypography.tabularMeta)
            }
            .foregroundStyle(isPositive ? SubsystemTahoeStyle.callAcceptGreen : SubsystemTahoeStyle.callHangupRed)
        }
        .padding(GramgramSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private func chartCard(for chart: StatisticalChartSeries) -> some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.md) {
            Text(chart.title)
                .font(GramgramTypography.sectionTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            if let err = chart.errorMessage, chart.points.isEmpty {
                Text(err)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            } else if chart.points.isEmpty {
                Text("No data points recorded for this interval.")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            } else {
                let distinctSeries = Set(chart.points.map(\.seriesName))
                Chart(chart.points) { point in
                    LineMark(
                        x: .value("Date", point.timestamp),
                        y: .value("Count", point.value)
                    )
                    .foregroundStyle(by: .value("Series", point.seriesName))
                    .interpolationMethod(.catmullRom)

                    if distinctSeries.count == 1 {
                        AreaMark(
                            x: .value("Date", point.timestamp),
                            y: .value("Count", point.value)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [SubsystemTahoeStyle.messagesBlue.opacity(0.24), SubsystemTahoeStyle.messagesBlue.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)
                    }
                }
                .chartLegend(distinctSeries.count > 1 ? .visible : .hidden)
                .frame(height: 216)
            }
        }
        .padding(GramgramSpacing.md)
        .subsystemGroupCard(cornerRadius: 14)
    }

    private func loadStatistics() async {
        guard let targetId = resolvedChatId else { return }
        isLoading = true
        errorMessage = nil
        do {
            statistics = try await store.fetchChatStatistics(
                chatId: targetId,
                isDark: colorScheme == .dark
            )
        } catch {
            statistics = nil
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
