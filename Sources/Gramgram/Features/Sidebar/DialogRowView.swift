import SwiftUI

/// Apple Messages (iMessage) macOS Tahoe conversation row with full Telegram metadata.
public struct DialogRowView: View, Equatable {
    public let dialog: DialogSummary
    public let isSelected: Bool
    public let isPinned: Bool
    public let showsBottomSeparator: Bool
    public let store: GramgramStore?
    public let onSelect: () -> Void
    public let onOpenStory: (() -> Void)?
    public let onOpenWebApp: (() -> Void)?
    public let onTogglePin: () -> Void
    public let onMovePinUp: (() -> Void)?
    public let onMovePinDown: (() -> Void)?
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
        onOpenStory: (() -> Void)? = nil,
        onOpenWebApp: (() -> Void)? = nil,
        onTogglePin: @escaping () -> Void,
        onMovePinUp: (() -> Void)? = nil,
        onMovePinDown: (() -> Void)? = nil,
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
        self.onOpenStory = onOpenStory
        self.onOpenWebApp = onOpenWebApp
        self.onTogglePin = onTogglePin
        self.onMovePinUp = onMovePinUp
        self.onMovePinDown = onMovePinDown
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

                dialogAvatarWithOptionalStoryRing(cutoutColor: cutoutColor)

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

    @ViewBuilder
    private func dialogAvatarWithOptionalStoryRing(cutoutColor: Color) -> some View {
        let avatarSlot = dialog.avatarFileId.flatMap { store?.fileSlot(for: $0) }
        let resolvedAvatarURL = dialog.avatarLocalURL ?? avatarSlot?.localURL ?? store?.fileURL(for: dialog.avatarFileId)
        let storyState = dialog.activeStoryState
        if storyState != .none, dialog.kind != .savedMessages {
            Button {
                if let onOpenStory {
                    onOpenStory()
                } else {
                    onSelect()
                }
            } label: {
                ZStack(alignment: .bottom) {
                    ZStack {
                        segmentedDialogStoryOutline(
                            state: storyState,
                            totalSegments: min(max(dialog.storySegmentTotal, 1), 24),
                            unreadSegments: min(max(dialog.storySegmentUnread, 0), 24)
                        )
                        .frame(width: 48, height: 48)

                        PeerAvatarView(
                            dialog: dialog,
                            avatarURL: resolvedAvatarURL,
                            size: 40,
                            badgeCutoutColor: cutoutColor,
                            isDecorative: true
                        )
                    }

                    if storyState == .live {
                        Text("LIVE")
                            .font(.system(size: 7.5, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.8)
                            .background(Capsule().fill(Color(red: 1.0, green: 0.21, blue: 0.42)))
                            .offset(y: 2)
                    }
                }
                .frame(width: 48, height: 48)
                .contentShape(Circle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .help("View Story")
            .onAppear {
                if resolvedAvatarURL == nil, let fid = dialog.avatarFileId {
                    store?.downloadFile(fileId: fid, priority: 32)
                }
            }
        } else {
            PeerAvatarView(
                dialog: dialog,
                avatarURL: resolvedAvatarURL,
                size: 44,
                badgeCutoutColor: cutoutColor,
                isDecorative: true
            )
            .frame(width: 48, height: 44)
            .onAppear {
                if resolvedAvatarURL == nil, let fid = dialog.avatarFileId {
                    store?.downloadFile(fileId: fid, priority: 32)
                }
            }
        }
    }

    /// C++ `tdesktop` `Ui::PaintOutlineSegments` (`dialogs_row.cpp:548–580`): Renders single or multi-story in
    /// arc segments (`read` segments muted grey + `unread` segments in gradient blue-cyan / close-friends green).
    @ViewBuilder
    private func segmentedDialogStoryOutline(
        state: ActiveStoryRingState,
        totalSegments: Int,
        unreadSegments: Int
    ) -> some View {
        if state == .live || totalSegments <= 1 {
            Circle()
                .strokeBorder(
                    storyRingStroke(for: state),
                    lineWidth: state == .read ? 1.55 : 2.15
                )
        } else {
            let clampedUnread = min(max(unreadSegments, 0), totalSegments)
            let readCount = max(0, totalSegments - clampedUnread)
            let gapDegrees: Double = totalSegments <= 6 ? 11.0 : max(4.5, 90.0 / Double(totalSegments))
            let stepDegrees: Double = 360.0 / Double(totalSegments)
            let arcSweep: Double = max(3.0, stepDegrees - gapDegrees)

            ZStack {
                ForEach(0..<totalSegments, id: \.self) { idx in
                    let isUnreadSeg = idx >= readCount
                    let segState: ActiveStoryRingState = isUnreadSeg ? state : .read
                    let startDeg = -90.0 + Double(idx) * stepDegrees + gapDegrees * 0.5
                    let trimStart = (startDeg + 90.0) / 360.0
                    let trimEnd = trimStart + (arcSweep / 360.0)

                    Circle()
                        .inset(by: 1.1)
                        .trim(from: trimStart, to: trimEnd)
                        .stroke(
                            storyRingStroke(for: segState),
                            style: StrokeStyle(
                                lineWidth: isUnreadSeg ? 2.15 : 1.50,
                                lineCap: .round
                            )
                        )
                        .rotationEffect(.degrees(-90))
                }
            }
        }
    }

    private func storyRingStroke(for state: ActiveStoryRingState) -> AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(Color.white.opacity(state == .read ? 0.52 : 0.94))
        }
        switch state {
        case .live:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color(red: 1.0, green: 0.21, blue: 0.45), Color(red: 0.96, green: 0.34, blue: 0.72)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .closeFriends:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color(red: 0.20, green: 0.84, blue: 0.44), Color(red: 0.16, green: 0.76, blue: 0.54)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .unread:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [GramgramPalette.iMessageBlue, Color(red: 0.22, green: 0.78, blue: 0.98)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .read, .none:
            return AnyShapeStyle(GramgramPalette.secondaryLabel.opacity(0.45))
        }
    }

    // MARK: - Leading Unread Dot Column (Exact iMessage Placement)

    private var unreadLeadingDotColumn: some View {
        Circle()
            .fill(
                isSelected
                    ? Color.white
                    : (dialog.isMuted ? GramgramPalette.secondaryLabel.opacity(0.55) : GramgramPalette.iMessageBlue)
            )
            .frame(width: 8, height: 8)
            .opacity(hasUnreadIndicator ? 1 : 0)
            .frame(width: 10)
    }

    // MARK: - Top Row: Peer Icon + Bold 13.5pt Title + VIP / Custom Emoji Badges + Short Date

    private var topTitleAndDateRow: some View {
        let primaryFg: Color = isSelected ? GramgramPalette.sidebarSelectionPrimaryText : GramgramPalette.primaryLabel
        let secondaryFg: Color = isSelected ? GramgramPalette.sidebarSelectionSecondaryText : GramgramPalette.secondaryLabel

        return HStack(alignment: .center, spacing: 4) {
            if let kindSymbol = peerKindPrefixSymbol {
                Image(systemName: kindSymbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(
                        isSelected
                            ? GramgramPalette.sidebarSelectionSecondaryText
                            : (dialog.kind == .secretChat ? GramgramPalette.onlineIndicator : GramgramPalette.secondaryLabel)
                    )
            }

            Text(dialog.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(primaryFg)
                .lineLimit(1)

            if dialog.isVerified {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(isSelected ? .white : GramgramPalette.iMessageBlue)
            }

            if let customEmojiId = dialog.emojiStatusCustomEmojiId, let store {
                CustomEmojiInlineIconView(
                    store: store,
                    customEmojiId: customEmojiId,
                    size: 14,
                    allowsAnimation: false
                )
            } else if dialog.isPremium {
                TelegramPremiumStarBadge(
                    size: 12,
                    monochromeTint: isSelected ? .white : nil
                )
            }

            if dialog.isScam || dialog.isFake {
                Text(dialog.isScam ? "SCAM" : "FAKE")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(isSelected ? .white : GramgramPalette.destructive)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(isSelected ? .white : GramgramPalette.destructive, lineWidth: 1)
                    )
            }

            if dialog.isMuted {
                AnimatedSymbolIcon(
                    systemName: "bell.slash.fill",
                    preset: .muteBellSlash,
                    trigger: dialog.isMuted,
                    size: 10,
                    weight: .medium,
                    foreground: isSelected ? GramgramPalette.sidebarSelectionSecondaryText : GramgramPalette.tertiaryLabel
                )
            }

            Spacer(minLength: GramgramSpacing.xs)

            if dialog.lastMessageIsOutgoing, dialog.draftText.isEmpty, let status = dialog.lastMessageDeliveryStatus {
                TelegramReadCheckmarksView(
                    status: status,
                    size: 10,
                    tint: isSelected ? GramgramPalette.sidebarSelectionSecondaryText : GramgramPalette.iMessageBlue
                )
            }

            if !dialog.formattedLastActivity.isEmpty {
                Text(dialog.formattedLastActivity)
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(secondaryFg)
            }
        }
    }

    // MARK: - Bottom Row: 2-Line Preview + WebApp `Open` Pill / Mention / Unread Pill / Pin

    private var bottomTwoLinePreviewRow: some View {
        HStack(alignment: .top, spacing: GramgramSpacing.xs) {
            previewAttributedLine
                .font(.system(size: 12.5, weight: .regular))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            trailingBadgesCluster
        }
        .frame(minHeight: 30, alignment: .top)
    }

    private var previewAttributedLine: Text {
        let selectedSecondary = GramgramPalette.sidebarSelectionSecondaryText

        if dialog.kind == .secretChat {
            if dialog.secretChatState == .closed {
                return Text("Secret chat cancelled")
                    .foregroundStyle(isSelected ? selectedSecondary : GramgramPalette.tertiaryLabel)
            } else if dialog.secretChatState == .pending && dialog.lastMessagePreview.isEmpty && dialog.lastMessageMediaBadge == nil {
                return Text("Waiting for \(dialog.title) to get online…")
                    .foregroundStyle(isSelected ? .white : GramgramPalette.iMessageBlue)
                    .fontWeight(.medium)
            }
        }

        if dialog.presence.isActiveChatAction {
            return Text(dialog.presence.subtitle)
                .foregroundStyle(isSelected ? .white : GramgramPalette.iMessageBlue)
                .fontWeight(.medium)
        }

        if !dialog.draftText.isEmpty {
            let tag = Text("Draft: ")
                .foregroundStyle(isSelected ? .white : GramgramPalette.destructive)
                .fontWeight(.medium)
            let body = Text(dialog.draftText)
                .foregroundStyle(isSelected ? selectedSecondary : GramgramPalette.secondaryLabel)
            return Text("\(tag)\(body)")
        }

        var composed = Text("")
        if let prefix = dialog.lastSenderPrefix, !prefix.isEmpty {
            let author = Text("\(prefix): ")
                .foregroundStyle(isSelected ? .white.opacity(0.92) : GramgramPalette.primaryLabel.opacity(0.84))
                .fontWeight(.medium)
            composed = Text("\(composed)\(author)")
        }

        if let badge = dialog.lastMessageMediaBadge, !badge.isEmpty {
            let mediaTag = Text(dialog.lastMessagePreview.isEmpty ? badge : "\(badge) · ")
                .foregroundStyle(isSelected ? .white.opacity(0.92) : GramgramPalette.secondaryLabel)
                .fontWeight(.medium)
            composed = Text("\(composed)\(mediaTag)")
        }

        if !dialog.lastMessagePreview.isEmpty {
            let preview = Text(dialog.lastMessagePreview)
                .foregroundStyle(isSelected ? selectedSecondary : GramgramPalette.secondaryLabel)
            composed = Text("\(composed)\(preview)")
        } else if dialog.lastMessageMediaBadge == nil {
            let fallbackText = dialog.formattedBotActiveUsers ?? dialog.presence.subtitle
            let fallback = Text(fallbackText)
                .foregroundStyle(isSelected ? selectedSecondary : GramgramPalette.tertiaryLabel)
            composed = Text("\(composed)\(fallback)")
        }

        return composed
    }

    @ViewBuilder
    private var trailingBadgesCluster: some View {
        HStack(spacing: GramgramSpacing.xxs) {
            if dialog.hasMainWebApp, let onOpenWebApp {
                Button {
                    onOpenWebApp()
                } label: {
                    Text("Open")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? GramgramPalette.iMessageBlue : .white)
                        .padding(.horizontal, 9)
                        .frame(height: 21)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white : GramgramPalette.iMessageBlue)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(TactilePressButtonStyle())
                .focusEffectDisabled()
                .help("Open \(dialog.title) Mini App")
            }

            if dialog.unreadReactionCount > 0 {
                Image(systemName: "heart.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(isSelected ? GramgramPalette.iMessageBlue : .white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(isSelected ? Color.white : Color.pink))
            }

            if dialog.unreadMentionCount > 0 {
                Text("@")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isSelected ? GramgramPalette.iMessageBlue : .white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(isSelected ? Color.white : GramgramPalette.iMessageBlue))
            }

            if dialog.unreadCount > 1, !dialog.formattedUnreadCount.isEmpty {
                Text(dialog.formattedUnreadCount)
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(isSelected ? GramgramPalette.iMessageBlue : .white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(
                            isSelected
                                ? Color.white
                                : (dialog.isMuted ? GramgramPalette.secondaryLabel.opacity(0.55) : GramgramPalette.iMessageBlue)
                        )
                    )
            } else if isPinned && !hasUnreadIndicator && !dialog.hasMainWebApp {
                AnimatedSymbolIcon(
                    systemName: "pin.fill",
                    preset: .pinTiltDrop,
                    trigger: isPinned,
                    size: 10,
                    weight: .medium,
                    foreground: isSelected ? GramgramPalette.sidebarSelectionSecondaryText : GramgramPalette.tertiaryLabel
                )
                .rotationEffect(.degrees(45))
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        if dialog.hasMainWebApp, let onOpenWebApp {
            Button("Open Mini App", systemImage: "macwindow", action: onOpenWebApp)
            Divider()
        }

        Button(
            isPinned ? "Unpin Conversation" : "Pin Conversation",
            systemImage: isPinned ? "pin.slash" : "pin",
            action: onTogglePin
        )

        if isPinned {
            if let onMovePinUp {
                Button("Move Pin Up", systemImage: "arrow.up", action: onMovePinUp)
            }
            if let onMovePinDown {
                Button("Move Pin Down", systemImage: "arrow.down", action: onMovePinDown)
            }
        }

        if dialog.kind != .savedMessages {
            Button(
                dialog.isArchived ? "Unarchive Conversation" : "Archive Conversation",
                systemImage: dialog.isArchived ? "tray.and.arrow.up" : "archivebox",
                action: onToggleArchive
            )
        }

        Button(
            hasUnreadIndicator ? "Mark as Read" : "Mark as Unread",
            systemImage: hasUnreadIndicator ? "envelope.open" : "envelope.badge",
            action: onToggleUnread
        )

        if dialog.kind != .savedMessages {
            Button(
                dialog.isMuted ? "Unmute Notifications" : "Mute Notifications",
                systemImage: dialog.isMuted ? "bell" : "bell.slash",
                action: onToggleMute
            )
        }

        Divider()

        Button("Conversation Info", systemImage: "info.circle", action: onInspectInfo)

        if !dialog.handle.isEmpty {
            Button("Copy \(dialog.handle)", systemImage: "doc.on.doc", action: onCopyHandle)
        }

        Button("Export Chat History…", systemImage: "square.and.arrow.up", action: onExportHistory)

        Divider()

        Button("Clear History…", systemImage: "trash", role: .destructive) {
            isConfirmingClearHistory = true
        }

        if dialog.kind.isGroupOrChannel {
            Button(
                dialog.kind == .channel ? "Leave Channel…" : "Leave Group…",
                systemImage: "rectangle.portrait.and.arrow.right",
                role: .destructive
            ) {
                isConfirmingLeave = true
            }
        }
    }

    private var peerKindPrefixSymbol: String? {
        if dialog.isForum {
            return "bubble.left.and.bubble.right.fill"
        }
        return switch dialog.kind {
        case .channel:
            "megaphone.fill"
        case .basicGroup, .supergroup:
            "person.2.fill"
        case .bot:
            "cpu"
        case .secretChat:
            "lock.fill"
        case .savedMessages, .replies, .direct:
            nil
        }
    }

    private func rowBackgroundStyle(selectionFill: Color) -> AnyShapeStyle {
        if isSelected {
            AnyShapeStyle(selectionFill)
        } else if isHovered {
            AnyShapeStyle(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.045))
        } else {
            AnyShapeStyle(.clear)
        }
    }

    private var accessibilityDescription: String {
        var parts = [dialog.title]
        if dialog.unreadCount > 0 {
            parts.append("\(dialog.unreadCount) unread")
        }
        if !dialog.draftText.isEmpty {
            parts.append("Draft: \(dialog.draftText)")
        } else if !dialog.lastMessagePreview.isEmpty {
            parts.append(dialog.lastMessagePreview)
        }
        return parts.joined(separator: ", ")
    }
}
