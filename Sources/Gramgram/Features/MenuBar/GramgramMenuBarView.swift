import AppKit
import SwiftUI

/// Custom crisp `@2x` macOS Status Bar Template Icon + compact unread badge for `MenuBarExtra`.
/// Uses `isTemplate = true` so macOS automatically renders pure monochrome white/black matching
/// Control Center, Wi-Fi, and Spotlight in the system menu bar.
public struct GramgramStatusBarLabelView: View {
    public let unreadCount: Int

    public init(unreadCount: Int) {
        self.unreadCount = unreadCount
    }

    private static let templateGlyph: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()

            // Back companion dialogue pillow (upper-right, subtle cutout separation)
            let backPath = NSBezierPath()
            backPath.appendRoundedRect(NSRect(x: 6.8, y: 7.4, width: 9.8, height: 7.6), xRadius: 3.6, yRadius: 3.6)
            // Small organic right tail
            let rightTail = NSBezierPath()
            rightTail.move(to: NSPoint(x: 13.8, y: 7.8))
            rightTail.line(to: NSPoint(x: 16.5, y: 6.4))
            rightTail.line(to: NSPoint(x: 15.6, y: 9.4))
            rightTail.close()
            backPath.append(rightTail)

            // Mask out a 1.3pt separation halo around the front pillow so both layers read crisply in monochrome!
            let cutoutHalo = NSBezierPath()
            cutoutHalo.appendRoundedRect(NSRect(x: 0.3, y: 2.2, width: 12.2, height: 9.6), xRadius: 4.6, yRadius: 4.6)

            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 18, height: 18))
            clip.append(cutoutHalo.reversed)
            clip.windingRule = .nonZero
            clip.addClip()
            backPath.fill()
            NSGraphicsContext.restoreGraphicsState()

            // Primary foreground dialogue pillow (lower-left)
            let frontPath = NSBezierPath()
            frontPath.appendRoundedRect(NSRect(x: 1.4, y: 3.3, width: 10.2, height: 7.8), xRadius: 3.8, yRadius: 3.8)
            let leftTail = NSBezierPath()
            leftTail.move(to: NSPoint(x: 4.2, y: 3.6))
            leftTail.line(to: NSPoint(x: 1.4, y: 2.2))
            leftTail.line(to: NSPoint(x: 2.4, y: 5.2))
            leftTail.close()
            frontPath.append(leftTail)
            frontPath.fill()

            return true
        }
        img.isTemplate = true
        return img
    }()

    public var body: some View {
        HStack(spacing: 3.5) {
            Image(nsImage: Self.templateGlyph)
                .interpolation(.high)

            if unreadCount > 0 {
                Text(GramgramStore.formatCompactCount(unreadCount))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
            }
        }
    }
}

/// Behind-window Gaussian blur (`NSVisualEffectView`) for the macOS `MenuBarExtra` Control-Center-style popover.
private struct MenuBarPopoverGaussianBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = material
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.state = .active
    }
}

/// Filter tabs inside the redesigned macOS 26 Tahoe Liquid Glass `MenuBarExtra` companion window.
private enum MenuBarDialogFilter: String, CaseIterable, Identifiable {
    case unread = "Unread"
    case recent = "Recent"
    case pinned = "Pinned"

    var id: String { rawValue }
}

/// Redesigned Control-Center-grade macOS 26 Tahoe Liquid Glass `MenuBarExtra` companion window:
/// - Translucent behind-window Gaussian blur + subtle sapphire optical bloom
/// - Clean segmented filter (`Unread` / `Recent` / `Pinned`), red unread counter capsule, and quick header actions
/// - Zero cluttered always-open text fields: clicking `[↩]` on any row smoothly expands an inline iMessage reply capsule!
public struct GramgramMenuBarView: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter?

    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedFilter: MenuBarDialogFilter = .unread
    @State private var replyingChatId: Int64?
    @State private var quickReplyText: String = ""
    @State private var hoveredChatId: Int64?
    @State private var sentConfirmationChatId: Int64?
    @FocusState private var isReplyFieldFocused: Bool

    public init(store: GramgramStore, router: WorkspaceSheetRouter? = nil) {
        self.store = store
        self.router = router
    }

    private var filteredMenuDialogs: [DialogSummary] {
        let mainDialogs = store.dialogs.filter { !$0.isArchived }
        switch selectedFilter {
        case .unread:
            let unread = mainDialogs.filter { $0.unreadCount > 0 || $0.isMarkedAsUnread }
            if !unread.isEmpty {
                return Array(
                    unread.sorted { lhs, rhs in
                        if lhs.isMuted != rhs.isMuted { return !lhs.isMuted }
                        return lhs.lastActivityAt > rhs.lastActivityAt
                    }.prefix(7)
                )
            }
            return Array(mainDialogs.prefix(6))

        case .recent:
            return Array(mainDialogs.prefix(7))

        case .pinned:
            let pinned = mainDialogs.filter { $0.isPinned(in: .main) }
            return Array((pinned.isEmpty ? mainDialogs : pinned).prefix(7))
        }
    }

    private var miniAppIcon: NSImage? {
        if let url = Bundle.main.url(forResource: "gramgram-icon", withExtension: "png"),
           let img = NSImage(contentsOf: url)
        {
            return img
        }
        return NSApp.applicationIconImage
    }

    public var body: some View {
        ZStack {
            if reduceTransparency {
                Rectangle().fill(GramgramPalette.windowBackground)
            } else {
                MenuBarPopoverGaussianBlur(material: colorScheme == .dark ? .hudWindow : .popover)

                RadialGradient(
                    colors: [
                        Color(red: 0.16, green: 0.30, blue: 0.96).opacity(colorScheme == .dark ? 0.22 : 0.10),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.18, y: 0.04),
                    startRadius: 8,
                    endRadius: 220
                )
                .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 10) {
                headerSection

                if store.shouldPresentWorkspaceImmediately {
                    filterSegmentedStrip
                    dialogListSection
                } else {
                    unauthenticatedPromptCard
                }

                footerActionStrip
            }
            .padding(14)
        }
        .frame(width: 372)
    }

    // MARK: - 1. Header Bar (`AppIcon` + Live Status + Red Unread Capsule + Quick Glass Buttons)

    private var headerSection: some View {
        HStack(spacing: 10) {
            if let icon = miniAppIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.20), radius: 4, y: 2)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text("Gramgram")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    if store.totalUnreadCount > 0 {
                        Text(GramgramStore.formatCompactCount(store.totalUnreadCount))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color(red: 1.0, green: 0.23, blue: 0.19)))
                    }
                }

                HStack(spacing: 5) {
                    Circle()
                        .fill(store.connectionState.isOnlineAndSynced ? GramgramPalette.onlineIndicator : Color.orange)
                        .frame(width: 6, height: 6)

                    Text(store.connectionState.isOnlineAndSynced ? "Connected · TDLib" : store.connectionState.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if store.shouldPresentWorkspaceImmediately {
                    headerCircleButton(systemName: "square.and.pencil", helpText: "New Message") {
                        AboutGramgramWindowController.focusExistingMainWorkspaceWindow {
                            openWindow(id: "main-workspace")
                        }
                        store.beginComposingNewMessage()
                    }
                }

                headerCircleButton(systemName: "info.circle", helpText: "About Gramgram") {
                    AboutGramgramWindowController.shared.showWindow()
                }
            }
        }
    }

    private func headerCircleButton(systemName: String, helpText: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06))
                )
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.35), lineWidth: 0.6)
                }
        }
        .buttonStyle(TactilePressButtonStyle())
        .help(helpText)
    }

    // MARK: - 2. Segmented Filter Pill (`Unread` | `Recent` | `Pinned`)

    private var filterSegmentedStrip: some View {
        HStack(spacing: 4) {
            ForEach(MenuBarDialogFilter.allCases) { tab in
                let isSelected = (selectedFilter == tab)
                Button {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        selectedFilter = tab
                        replyingChatId = nil
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? GramgramPalette.primaryLabel : GramgramPalette.secondaryLabel)
                        .frame(maxWidth: .infinity)
                        .frame(height: 25)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10))
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.45), lineWidth: 0.6)
                                    }
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04))
        )
    }

    // MARK: - 3. Clean Conversation Rows + On-Demand Inline Quick Reply

    @ViewBuilder
    private var dialogListSection: some View {
        let items = filteredMenuDialogs
        if items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                Text("All caught up")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            let calculatedHeight = min(324, CGFloat(items.count) * 54 + (replyingChatId != nil ? 42 : 0))
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(items) { dialog in
                        menuDialogRow(dialog)
                    }
                }
            }
            .frame(height: calculatedHeight)
        }
    }

    private func menuDialogRow(_ dialog: DialogSummary) -> some View {
        let isHovered = (hoveredChatId == dialog.id)
        let isReplying = (replyingChatId == dialog.id)
        let justSent = (sentConfirmationChatId == dialog.id)
        let canReply = store.effectivePermissions(for: dialog.id).canSendBasicMessages

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    store.selectedChatList = .main
                    store.selectedChatId = dialog.id
                    AboutGramgramWindowController.focusExistingMainWorkspaceWindow {
                        openWindow(id: "main-workspace")
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            PeerAvatarView(
                                dialog: dialog,
                                avatarURL: store.fileURL(for: dialog.avatarFileId) ?? dialog.avatarLocalURL,
                                size: 36,
                                isDecorative: true
                            )

                            if dialog.presence == .online {
                                Circle()
                                    .fill(GramgramPalette.onlineIndicator)
                                    .frame(width: 9, height: 9)
                                    .overlay {
                                        Circle()
                                            .strokeBorder(GramgramPalette.windowBackground, lineWidth: 1.5)
                                    }
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(dialog.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)

                                if dialog.isMuted {
                                    Image(systemName: "speaker.slash.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                                }

                                Spacer(minLength: 4)

                                if !isHovered {
                                    Text(GramgramStore.formatSidebarTimestamp(dialog.lastActivityAt))
                                        .font(.system(size: 10.5).monospacedDigit())
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                            }

                            HStack(spacing: 6) {
                                Text(
                                    justSent
                                        ? "✓ Sent quick reply"
                                        : (dialog.lastMessagePreview.isEmpty ? "No messages" : dialog.lastMessagePreview)
                                )
                                .font(.system(size: 11.5))
                                .foregroundStyle(justSent ? GramgramPalette.onlineIndicator : GramgramPalette.secondaryLabel)
                                .lineLimit(1)

                                Spacer(minLength: 4)

                                if dialog.unreadCount > 0 && !isHovered {
                                    Text(GramgramStore.formatCompactCount(dialog.unreadCount))
                                        .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            Capsule().fill(
                                                dialog.isMuted
                                                    ? Color.secondary.opacity(0.55)
                                                    : Color(red: 1.0, green: 0.23, blue: 0.19)
                                            )
                                        )
                                }
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isHovered || isReplying {
                    HStack(spacing: 4) {
                        if canReply {
                            Button {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                                    if replyingChatId == dialog.id {
                                        replyingChatId = nil
                                    } else {
                                        replyingChatId = dialog.id
                                        quickReplyText = ""
                                        DispatchQueue.main.async {
                                            isReplyFieldFocused = true
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: isReplying ? "xmark" : "arrowshape.turn.up.left.fill")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(isReplying ? GramgramPalette.secondaryLabel : GramgramPalette.iMessageBlue)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(Color.primary.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                            .help(isReplying ? "Cancel Reply" : "Quick Reply")
                        }
                    }
                }
            }

            if isReplying {
                HStack(spacing: 6) {
                    TextField("Reply to \(dialog.title)…", text: $quickReplyText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .focused($isReplyFieldFocused)
                        .onSubmit {
                            submitInlineQuickReply(for: dialog.id)
                        }

                    Button {
                        submitInlineQuickReply(for: dialog.id)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(
                                quickReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? GramgramPalette.tertiaryLabel
                                    : GramgramPalette.iMessageBlue
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(quickReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06))
                        .overlay {
                            Capsule()
                                .strokeBorder(GramgramPalette.iMessageBlue.opacity(0.45), lineWidth: 0.8)
                        }
                )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    (isHovered || isReplying)
                        ? Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06)
                        : Color.primary.opacity(colorScheme == .dark ? 0.045 : 0.025)
                )
        )
        .onHover { hovering in
            hoveredChatId = hovering ? dialog.id : (hoveredChatId == dialog.id ? nil : hoveredChatId)
        }
    }

    private var unauthenticatedPromptCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(GramgramPalette.iMessageBlue)

            Text("Sign In to Gramgram")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)

            Text("Open the workspace to scan a Telegram QR code or sign in with your phone number.")
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    // MARK: - 4. Sleek Footer Action Strip

    private var footerActionStrip: some View {
        HStack(spacing: 8) {
            Button {
                AboutGramgramWindowController.focusExistingMainWorkspaceWindow {
                    openWindow(id: "main-workspace")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Open Gramgram")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(
                    Capsule()
                        .fill(GramgramPalette.iMessageBlue.gradient)
                )
            }
            .buttonStyle(TactilePressButtonStyle())

            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                    )
            }
            .buttonStyle(TactilePressButtonStyle())
        }
        .padding(.top, 2)
    }

    private func submitInlineQuickReply(for chatId: Int64) {
        let trimmed = quickReplyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.sendQuickReply(trimmed, to: chatId)
        quickReplyText = ""
        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
            replyingChatId = nil
            sentConfirmationChatId = chatId
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if sentConfirmationChatId == chatId {
                sentConfirmationChatId = nil
            }
        }
    }
}
