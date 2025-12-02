import SwiftUI

/// Pixel-accurate Apple Messages (iMessage) macOS Tahoe conversation row with full Telegram metadata:
/// - Telegram Premium / VIP custom emoji status (`CustomEmojiInlineIconView`) or `TelegramPremiumStarBadge` next to titles,
/// - Compact `#0A84FF` **`Open`** capsule (`height: 21pt`) on trailing side for Bots with `hasMainWebApp`,
/// - Conforms to `Equatable` (`nonisolated static func ==`) so unchanged rows skip body evaluation in O(1).
public struct DialogRowView: View, Equatable {
    public let dialog: DialogSummary
    public let isSelected: Bool
    public let isPinned: Bool
    public let showsBottomSeparator: Bool
    public let store: GramgramStore?
    public let onSelect: () -> Void
    public let onOpenWebApp: (() -> Void)?
    public let onTogglePin: () -> Void
    public let onToggleArchive: () -> Void
    public let onToggleUnread: () -> Void
    public let onToggleMute: () -> Void
    public let onCopyHandle: () -> Void
    public let onInspectInfo: () -> Void
    public let onExportHistory: () -> Void
    public let onClearHistory: () -> Void
    public let onLeaveChat: () -> Void

    @State private var isHovered = false
    @State private var isConfirmingClearHistory = false
    @State private var isConfirmingLeave = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated public static func == (lhs: DialogRowView, rhs: DialogRowView) -> Bool {
        lhs.dialog == rhs.dialog
            && lhs.isSelected == rhs.isSelected
            && lhs.isPinned == rhs.isPinned
            && lhs.showsBottomSeparator == rhs.showsBottomSeparator
    }

    public init(
        dialog: DialogSummary,
        isSelected: Bool,
        isPinned: Bool,
        showsBottomSeparator: Bool = true,
        store: GramgramStore? = nil,
        onSelect: @escaping () -> Void,
        onOpenWebApp: (() -> Void)? = nil,
        onTogglePin: @escaping () -> Void,
        onToggleArchive: @escaping () -> Void,
        onToggleUnread: @escaping () -> Void,
        onToggleMute: @escaping () -> Void,
        onCopyHandle: @escaping () -> Void,
        onInspectInfo: @escaping () -> Void,
        onExportHistory: @escaping () -> Void,
        onClearHistory: @escaping () -> Void,
        onLeaveChat: @escaping () -> Void
    ) {
        self.dialog = dialog
        self.isSelected = isSelected
        self.isPinned = isPinned
        self.showsBottomSeparator = showsBottomSeparator
        self.store = store
        self.onSelect = onSelect
        self.onOpenWebApp = onOpenWebApp
        self.onTogglePin = onTogglePin
        self.onToggleArchive = onToggleArchive
        self.onToggleUnread = onToggleUnread
        self.onToggleMute = onToggleMute
        self.onCopyHandle = onCopyHandle
        self.onInspectInfo = onInspectInfo
        self.onExportHistory = onExportHistory
        self.onClearHistory = onClearHistory
        self.onLeaveChat = onLeaveChat
    }

    private var hasUnreadIndicator: Bool {
        dialog.unreadCount > 0 || dialog.isMarkedAsUnread
    }

    public var body: some View {
        let highContrast = contrast == .increased
        let selectionFill = GramgramPalette.sidebarSelectionFill(colorScheme: colorScheme, highContrast: highContrast)
        let cutoutColor: Color = isSelected
            ? selectionFill
            : (colorScheme == .dark ? Color(red: 0.12, green: 0.12, blue: 0.14) : GramgramPalette.windowBackground)

        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: GramgramSpacing.xs) {
                unreadLeadingDotColumn

                PeerAvatarView(
                    dialog: dialog,
                    avatarURL: dialog.avatarLocalURL,
                    size: 44,
                    badgeCutoutColor: cutoutColor,
                    isDecorative: true
                )

                VStack(alignment: .leading, spacing: 2) {
                    topTitleAndDateRow
                    bottomTwoLinePreviewRow
                }
                .padding(.leading, 2)
            }
            .padding(.leading, 6)
            .padding(.trailing, GramgramSpacing.sm)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(
                    cornerRadius: GramgramPalette.sidebarSelectionCornerRadius,
                    style: .continuous
                )
                .fill(rowBackgroundStyle(selectionFill: selectionFill))
            }
            .contentShape(
                .rect(cornerRadius: GramgramPalette.sidebarSelectionCornerRadius)
            )
            .onTapGesture(perform: onSelect)
            .onHover { hovering in
                if isHovered != hovering {
                    isHovered = hovering
                }
            }

            Rectangle()
                .fill(GramgramPalette.separator.opacity(0.55))
                .frame(height: 0.5)
                .padding(.leading, 68)
                .padding(.trailing, GramgramSpacing.sm)
                .opacity(showsBottomSeparator && !isSelected ? 1 : 0)
        }
        .contextMenu {
            contextMenuItems
        }
        .confirmationDialog(
            "Clear chat history in \"\(dialog.title)\"?",
            isPresented: $isConfirmingClearHistory,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive, action: onClearHistory)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes messages in this conversation for your account.")
        }
        .confirmationDialog(
            dialog.kind == .channel ? "Leave \"\(dialog.title)\"?" : "Leave group \"\(dialog.title)\"?",
            isPresented: $isConfirmingLeave,
            titleVisibility: .visible
        ) {
            Button(dialog.kind == .channel ? "Leave Channel" : "Leave Group", role: .destructive, action: onLeaveChat)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can rejoin later only if the conversation is public or you have an invite link.")
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityAddTraits(.isButton)
    }


}
