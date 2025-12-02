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

    private var headerBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                Text("Calls")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Spacer()

                Picker("Call Filter", selection: $filter) {
                    ForEach(HistoryFilter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 140)

                if showsDoneButton {
                    Button("Done") {
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                    .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, GramgramSpacing.lg)
            .padding(.vertical, GramgramSpacing.md)
        }
    }

    @ViewBuilder
    private var historyContentArea: some View {
        if isLoading && store.callHistory.isEmpty {
            VStack(spacing: GramgramSpacing.sm) {
                ProgressView()
                Text("Loading calls…")
                    .font(GramgramTypography.sidebarSecondary)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.callHistory.isEmpty {
            ContentUnavailableView(
                filter == .missed ? "No Missed Calls" : "No Recent Calls",
                systemImage: filter == .missed ? "phone.badge.checkmark" : "phone",
                description: Text(
                    filter == .missed
                        ? "You have no missed incoming Telegram calls."
                        : "End-to-end encrypted voice and video calls appear here."
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(store.callHistory.enumerated()), id: \.element.id) { index, entry in
                        callHistoryRow(entry)

                        if index < store.callHistory.count - 1 {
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

    private func callHistoryRow(_ entry: CallHistoryEntry) -> some View {
        let isHovered = hoveredEntryId == entry.id
        let directionSymbol = entry.isOutgoing ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill"

        return GlassEffectContainer(spacing: GramgramSpacing.xs) {
            HStack(spacing: GramgramSpacing.sm) {
                PeerAvatarView(
                    peerID: entry.peerId,
                    title: entry.peerTitle,
                    avatarURL: store.fileURL(for: entry.avatarFileId),
                    size: 40
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.peerTitle)
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(entry.isMissed ? SubsystemTahoeStyle.callHangupRed : GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    HStack(spacing: GramgramSpacing.xxs) {
                        Image(systemName: entry.isVideo ? "video.fill" : directionSymbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(entry.isMissed ? SubsystemTahoeStyle.callHangupRed : GramgramPalette.secondaryLabel)

                        Text(callSubtitle(for: entry))
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(GramgramPalette.tertiaryLabel)

                HStack(spacing: GramgramSpacing.xs) {
                    Button {
                        redialBounceId = entry.id
                        initiateRedial(userId: entry.peerId, isVideo: false)
                    } label: {
                        Image(systemName: "phone.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .symbolEffect(.bounce, value: redialBounceId == entry.id)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Voice Call")

                    Button {
                        initiateRedial(userId: entry.peerId, isVideo: true)
                    } label: {
                        Image(systemName: "video.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Video Call")
                }
                .opacity(isHovered ? 1.0 : 0.75)
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, GramgramSpacing.xs)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.065) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .onTapGesture {
            store.selectedChatId = entry.chatId
            if showsDoneButton {
                dismiss()
            }
        }
        .onHover { hovering in
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                hoveredEntryId = hovering ? entry.id : (hoveredEntryId == entry.id ? nil : hoveredEntryId)
            }
        }
        .task(id: entry.avatarFileId) {
            if let fileId = entry.avatarFileId, store.fileURL(for: fileId) == nil {
                store.downloadFile(fileId: fileId)
            }
        }
        .contextMenu {
            Button("Open Conversation", systemImage: "message.fill") {
                store.selectedChatId = entry.chatId
                if showsDoneButton {
                    dismiss()
                }
            }
            Button("Voice Call", systemImage: "phone.fill") {
                initiateRedial(userId: entry.peerId, isVideo: false)
            }
            Button("Video Call", systemImage: "video.fill") {
                initiateRedial(userId: entry.peerId, isVideo: true)
            }
        }
    }

    private func callSubtitle(for entry: CallHistoryEntry) -> String {
        let kindPrefix = entry.isOutgoing ? "Outgoing" : (entry.isMissed ? "Missed" : "Incoming")
        if entry.durationSeconds > 0 {
            let mins = entry.durationSeconds / 60
            let secs = entry.durationSeconds % 60
            let formatted = String(format: "%d:%02d", mins, secs)
            return "\(kindPrefix) · \(formatted)"
        }
        if entry.discardReason.isEmpty == false {
            return "\(kindPrefix) · \(entry.discardReason)"
        }
        return kindPrefix
    }

    private func initiateRedial(userId: Int64, isVideo: Bool) {
        callErrorMessage = nil
        Task {
            do {
                try await store.startCall(userId: userId, isVideo: isVideo)
                if showsDoneButton {
                    dismiss()
                }
            } catch {
                callErrorMessage = error.localizedDescription
            }
        }
    }
}
