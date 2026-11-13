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


}
