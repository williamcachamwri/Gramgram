import AppKit
import SwiftUI

/// `1:1 tdesktop` (`settings_local_storage.cpp`) Local Storage Analyzer & Cache Clear Experience:
/// - Multi-segment Liquid Glass arc ring (`kChartMorphDuration = 0.65s`) that sweeps smoothly as categories are toggled or purged
/// - `contentTransition(.numericText())` rolling byte readout
/// - Selective category checkboxes (`Photos`, `Videos`, `Files`, `Music & Voice`, `Stickers & GIFs`, `Other`)
/// - 25 drifting celebration sparkles (`kCompleteParticlesCount = 25` in `settings_local_storage.cpp:65`) rendered at 120fps on purge completion
struct TDesktopStorageAnalyzerView: View {
    @Bindable var store: GramgramStore
    @State private var selectedCategories: Set<StorageCategoryKind> = Set(StorageCategoryKind.allCases)
    @State private var isClearing = false
    @State private var sweepProgress: CGFloat = 1.0
    @State private var celebrationBurstDate: Date?
    @State private var lastFreedFormatted: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct CompleteParticle: Sendable {
        let seedAngle: Double
        let speed: Double
        let wobblePhase: Double
        let wobbleFreq: Double
        let size: CGFloat
        let category: StorageCategoryKind
    }

    private static let particles: [CompleteParticle] = (0..<25).map { idx in
        let categories = StorageCategoryKind.allCases
        let golden = Double(idx) * 2.399963229728653
        return CompleteParticle(
            seedAngle: golden,
            speed: 54.0 + Double((idx * 19) % 68),
            wobblePhase: Double(idx) * 0.73,
            wobbleFreq: 2.2 + Double(idx % 4) * 0.65,
            size: CGFloat(4.5 + Double(idx % 5) * 1.35),
            category: categories[idx % categories.count]
        )
    }

    private func color(for category: StorageCategoryKind) -> Color {
        switch category {
        case .photos:
            return Color(red: 0.20, green: 0.60, blue: 0.98)
        case .videos:
            return Color(red: 0.44, green: 0.40, blue: 0.96)
        case .documents:
            return Color(red: 0.18, green: 0.76, blue: 0.54)
        case .audioVoice:
            return Color(red: 0.96, green: 0.55, blue: 0.22)
        case .stickersGifs:
            return Color(red: 0.94, green: 0.34, blue: 0.62)
        case .other:
            return Color(red: 0.56, green: 0.62, blue: 0.70)
        }
    }

    private var stats: StorageStatisticsSummary {
        store.storageStatistics
    }

    private var selectedByteCount: Int64 {
        let sum = selectedCategories.reduce(Int64(0)) { $0 + stats.bytes(for: $1) }
        if stats.categoryBytes.isEmpty && selectedCategories.count == StorageCategoryKind.allCases.count {
            return stats.filesByteSize
        }
        return sum
    }

    private var slices: [(category: StorageCategoryKind, start: CGFloat, end: CGFloat, bytes: Int64)] {
        let total = max(Int64(1), StorageCategoryKind.allCases.reduce(Int64(0)) { $0 + stats.bytes(for: $1) })
        var cursor: CGFloat = 0
        var result: [(StorageCategoryKind, CGFloat, CGFloat, Int64)] = []
        for cat in StorageCategoryKind.allCases {
            let b = stats.bytes(for: cat)
            guard b > 0, selectedCategories.contains(cat) else { continue }
            let fraction = max(0.018, CGFloat(Double(b) / Double(total))) * sweepProgress
            let next = min(1.0, cursor + fraction)
            result.append((cat, cursor, next, b))
            cursor = next
        }
        if result.isEmpty && stats.filesByteSize > 0 && sweepProgress > 0.01 && !selectedCategories.isEmpty {
            result.append((.photos, 0, sweepProgress, stats.filesByteSize))
        }
        return result
    }

    var body: some View {
        VStack(spacing: GramgramSpacing.md) {
            // Hero Segmented Ring + Particle Burst Stage
            ZStack {
                if let burstStart = celebrationBurstDate, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 120.0)) { timeline in
                        let elapsed = timeline.date.timeIntervalSince(burstStart)
                        Canvas { ctx, canvasSize in
                            guard elapsed >= 0, elapsed <= 1.45 else { return }
                            let progress = elapsed / 1.45
                            let fade = max(0.0, 1.0 - pow(progress, 1.45))
                            let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                            for p in Self.particles {
                                let dist = 42.0 + p.speed * pow(progress, 0.72) * 1.25
                                let drift = sin(elapsed * p.wobbleFreq + p.wobblePhase) * 9.0
                                let x = center.x + CGFloat(cos(p.seedAngle) * dist + drift)
                                let y = center.y + CGFloat(sin(p.seedAngle) * dist - elapsed * 18.0)
                                let s = p.size * CGFloat(0.45 + 0.65 * (1.0 - progress))
                                let rect = CGRect(x: x - s * 0.5, y: y - s * 0.5, width: s, height: s)
                                ctx.opacity = fade
                                ctx.fill(Path(ellipseIn: rect), with: .color(color(for: p.category)))
                            }
                        }
                    }
                    .frame(width: 240, height: 184)
                    .allowsHitTesting(false)
                }

                ZStack {
                    Circle()
                        .stroke(GramgramPalette.separator, lineWidth: 15)
                        .frame(width: 146, height: 146)

                    if slices.isEmpty || stats.filesByteSize == 0 {
                        Circle()
                            .trim(from: 0, to: 1.0)
                            .stroke(
                                Color.green.opacity(0.78),
                                style: StrokeStyle(lineWidth: 15, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 146, height: 146)
                    } else {
                        ForEach(slices, id: \.category) { slice in
                            Circle()
                                .trim(from: slice.start, to: max(slice.start + 0.004, slice.end - 0.008))
                                .stroke(
                                    color(for: slice.category),
                                    style: StrokeStyle(lineWidth: 15, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .frame(width: 146, height: 146)
                        }
                    }

                    VStack(spacing: 3) {
                        if let freed = lastFreedFormatted, stats.filesByteSize == 0 {
                            Image(systemName: "sparkles")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.green)
                                .transition(.scale.combined(with: .opacity))
                            Text("All Clean")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text("Freed \(freed)")
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        } else {
                            Text(ByteCountFormatter.string(fromByteCount: max(0, Int64(Double(selectedByteCount) * Double(sweepProgress))), countStyle: .file))
                                .font(.system(size: 18, weight: .bold).monospacedDigit())
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .contentTransition(.numericText())
                            Text(isClearing ? "Clearing…" : "\(stats.fileCount.formatted()) cached files")
                                .font(.system(size: 11))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, GramgramSpacing.xs)

            // Selective Category Breakdown Rows (`settings_local_storage.cpp`)
            VStack(spacing: 6) {
                ForEach(StorageCategoryKind.allCases) { cat in
                    let bytes = stats.bytes(for: cat)
                    let count = stats.count(for: cat)
                    let isSelected = selectedCategories.contains(cat)
                    let share = stats.filesByteSize > 0
                        ? Double(bytes) / Double(max(1, stats.filesByteSize))
                        : 0.0

                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                            if isSelected && selectedCategories.count > 1 {
                                _ = selectedCategories.remove(cat)
                            } else {
                                _ = selectedCategories.insert(cat)
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(isSelected ? color(for: cat) : GramgramPalette.tertiaryLabel)

                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(color(for: cat).opacity(0.16))
                                    .frame(width: 26, height: 26)
                                Image(systemName: cat.sfSymbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(color(for: cat))
                            }

                            VStack(alignment: .leading, spacing: 1) {
                                Text(cat.title)
                                    .font(GramgramTypography.rowTitle)
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                Text(count > 0 ? "\(count.formatted()) items · \(Int(round(share * 100)))%" : "0 items")
                                    .font(GramgramTypography.captionMeta)
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }

                            Spacer()

                            Text(ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file))
                                .font(GramgramTypography.tabularMeta)
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .contentTransition(.numericText())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            // Database & Action Footer
            HStack(spacing: GramgramSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Encrypted Message Database: \(stats.formattedDatabaseSize)")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Text("Cloud media stays safe in Telegram and re-streams at Retina quality instantly.")
                        .font(.system(size: 11))
                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                }

                Spacer()

                Button {
                    Task { await store.refreshStorageStatistics() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.glass)
                .help("Refresh Storage Breakdown")

                Button {
                    triggerAnimatedClear()
                } label: {
                    Label(
                        isClearing
                            ? "Clearing…"
                            : "Clear Selected (\(ByteCountFormatter.string(fromByteCount: max(0, selectedByteCount), countStyle: .file)))",
                        systemImage: "sparkles"
                    )
                    .contentTransition(.numericText())
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.accent)
                .disabled(isClearing || selectedCategories.isEmpty || !store.authState.isReady)
            }
        }
    }

    private func triggerAnimatedClear() {
        guard !isClearing else { return }
        isClearing = true
        lastFreedFormatted = nil

        if !reduceMotion {
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.62)) {
                sweepProgress = 0.02
            }
        }

        Task { @MainActor in
            let cats = selectedCategories
            async let freedTask = store.optimizeStorage(categories: cats)
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(480))
            }
            let freedBytes = await freedTask
            lastFreedFormatted = ByteCountFormatter.string(fromByteCount: max(0, freedBytes), countStyle: .file)
            celebrationBurstDate = Date()

            withAnimation(.spring(response: 0.44, dampingFraction: 0.82)) {
                sweepProgress = 1.0
                isClearing = false
            }

            try? await Task.sleep(for: .milliseconds(1600))
            if let burst = celebrationBurstDate, Date().timeIntervalSince(burst) >= 1.5 {
                celebrationBurstDate = nil
            }
        }
    }
}
