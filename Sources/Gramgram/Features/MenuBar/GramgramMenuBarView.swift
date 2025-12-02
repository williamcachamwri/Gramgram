import AppKit
import SwiftUI

/// Native macOS menu bar companion (`MenuBarExtra`) displaying live TDLib unread counts,
/// recent active conversations with real avatars, and instant inline TDLib quick-reply.
public struct GramgramMenuBarView: View {
    @Bindable public var store: GramgramStore
    @Environment(\.openWindow) private var openWindow

    @State private var quickReplyDrafts: [Int64: String] = [:]

    public init(store: GramgramStore) {
        self.store = store
    }

    private var prioritizedDialogs: [DialogSummary] {
        let mainDialogs = store.dialogs.filter { !$0.isArchived }
        let unreadFirst = mainDialogs.sorted { lhs, rhs in
            let lhsUnread = lhs.unreadCount > 0 && !lhs.isMuted
            let rhsUnread = rhs.unreadCount > 0 && !rhs.isMuted
            if lhsUnread != rhsUnread { return lhsUnread && !rhsUnread }
            return lhs.sortOrder(in: .main) > rhs.sortOrder(in: .main)
        }
        return Array(unreadFirst.prefix(5))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            headerBar

            Divider()

            if !store.shouldPresentWorkspaceImmediately {
                VStack(spacing: GramgramSpacing.xs) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(GramgramPalette.accent)

                    Text("Sign In to Telegram")
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Text("Open Gramgram to link your phone via QR code or phone number.")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, GramgramSpacing.md)
            } else if prioritizedDialogs.isEmpty {
                Text(store.connectionState.isOnlineAndSynced ? "No active conversations yet." : store.connectionState.title)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, GramgramSpacing.md)
            } else {
                VStack(spacing: GramgramSpacing.xs) {
                    ForEach(prioritizedDialogs) { dialog in
                        menuBarDialogCard(dialog)
                    }
                }
            }

            Divider()

            footerBar
        }
        .padding(GramgramSpacing.md)
        .frame(width: 344)
    }

    private var headerBar: some View {
        HStack(spacing: GramgramSpacing.xs) {
            Label("Gramgram", systemImage: "paperplane.fill")
                .font(GramgramTypography.rowTitle)
                .foregroundStyle(GramgramPalette.primaryLabel)

            Spacer()

            if !store.shouldPresentWorkspaceImmediately {
                Text(store.connectionState.title)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            } else if store.totalUnreadCount > 0 {
                Text("\(GramgramStore.formatCompactCount(store.totalUnreadCount)) unread")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                    .padding(.horizontal, GramgramSpacing.xs)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(GramgramPalette.unreadBadgeFill))
            } else {
                HStack(spacing: GramgramSpacing.xxs) {
                    Circle()
                        .fill(store.connectionState.isOnlineAndSynced ? GramgramPalette.onlineIndicator : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(store.connectionState.isOnlineAndSynced ? "All caught up" : store.connectionState.title)
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }
        }
    }

    private func menuBarDialogCard(_ dialog: DialogSummary) -> some View {
        let draftBinding = Binding<String>(
            get: { quickReplyDrafts[dialog.id, default: ""] },
            set: { quickReplyDrafts[dialog.id] = $0 }
        )

        return VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
            Button {
                store.selectedChatList = .main
                store.selectedChatId = dialog.id
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main-workspace")
            } label: {
                HStack(spacing: GramgramSpacing.xs) {
                    PeerAvatarView(
                        dialog: dialog,
                        avatarURL: store.fileURL(for: dialog.avatarFileId),
                        size: 32
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: GramgramSpacing.xxs) {
                            Text(dialog.title)
                                .font(GramgramTypography.controlLabel)
                                .foregroundStyle(GramgramPalette.primaryLabel)
                                .lineLimit(1)

                            if dialog.isMuted {
                                Image(systemName: "bell.slash.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                            }
                        }

                        HStack(spacing: GramgramSpacing.xxs) {
                            if let badge = dialog.lastMessageMediaBadge {
                                Text(badge)
                                    .font(GramgramTypography.captionMeta)
                                    .foregroundStyle(GramgramPalette.accent)
                                    .lineLimit(1)
                            }
                            if !dialog.lastMessagePreview.isEmpty {
                                Text(dialog.lastMessagePreview)
                                    .font(GramgramTypography.captionMeta)
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer()

                    if dialog.unreadCount > 0, !dialog.formattedUnreadCount.isEmpty {
                        Text(dialog.formattedUnreadCount)
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(dialog.isMuted ? GramgramPalette.secondaryLabel.opacity(0.60) : GramgramPalette.unreadBadgeFill)
                            )
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if dialog.kind != .channel && (dialog.unreadCount > 0 || !draftBinding.wrappedValue.isEmpty) {
                HStack(spacing: GramgramSpacing.xs) {
                    TextField("Reply to \(dialog.title)…", text: draftBinding)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .onSubmit {
                            submitQuickReply(for: dialog.id)
                        }

                    Button("Send Quick Reply", systemImage: "arrow.up.circle.fill") {
                        submitQuickReply(for: dialog.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(GramgramPalette.accent)
                    .disabled(draftBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(GramgramSpacing.xs)
        .gramgramContentCard(cornerRadius: 8)
    }

    private var footerBar: some View {
        HStack {
            Button("Open Gramgram") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main-workspace")
            }
            .buttonStyle(.glassProminent)
            .tint(GramgramPalette.accent)
            .controlSize(.small)

            Spacer()

            Button("Quit") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
    }

    private func submitQuickReply(for chatId: Int64) {
        let text = quickReplyDrafts[chatId, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.sendQuickReply(text, to: chatId)
        quickReplyDrafts[chatId] = ""
    }
}
