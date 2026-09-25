import AppKit
import SwiftUI

/// 1:1 Apple Messages Contact Info Right Inspector on macOS 26 Tahoe with full Telegram Desktop parity:
/// - **Top-left** circular `.messagesCircularActionGlass()` `✕` (`xmark`) close button.
/// - Centered `80pt` tappable `PeerAvatarView`, bold `19pt` title + VIP Custom Emoji / Premium badge,
///   `"2,971 monthly users"` / live presence subtitle, and **4 circular `44pt` dark-glass icon-only buttons**
///   (`phone.fill`, `video.fill`, `magnifyingglass`, `ellipsis`) inside `GlassEffectContainer(spacing: 14)`.
/// - Prominent full-width `#0A84FF` **`Open App`** button for Bots with Mini Web Apps (`hasMainWebApp` / `botMenuButton.url`).
/// - **4 rounded `14pt` translucent grouped cards (`.messagesInspectorGroupCard(cornerRadius: 14)`)**:
///   1. Identity card (`phone` / `username` + circular copy/call icon + `bio` / `members`).
///   2. iMessage Blue (`#0A84FF`) action rows (`Show Forum Topics`, `Channel Statistics`, `Export Chat History`, `Bot Commands`).
///   3. `Hide Alerts` row with a trailing native macOS `Toggle("", isOn: muteBinding)` switch.
///   4. Standalone Apple Red (`#FF453A`) destructive card (`Block Contact` / `Leave Group` / `Leave Channel`).
/// - Morphing `GlassEffectContainer` tabs (`Media`, `GIFs`, `Files`, `Links`, `Voice`):
///   - `Media` / `GIFs`: strict `1:1` clipped square grids,
///   - `Files`: 100% leading-aligned date-grouped cards (`40×40pt` rounded-square badge + `115 KB · TXT · 10:01`),
///   - `Links`: 1:1 `tdesktop` date-grouped rich link cards (`42×42pt` webpage thumbnail or 7-slot monogram square + Title + 2-line excerpt + `#0A84FF` URL).
public struct ChatInspectorColumnView: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter
    @Binding public var isForumTopicsColumnVisible: Bool

    @State private var selectedFilter: SharedMediaFilter = .media
    @State private var isConfirmingClearHistory = false
    @State private var isConfirmingLeave = false
    @State private var isUsernameQRPresented = false
    @Namespace private var inspectorGlassNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        isForumTopicsColumnVisible: Binding<Bool> = .constant(false)
    ) {
        self.store = store
        self.router = router
        self._isForumTopicsColumnVisible = isForumTopicsColumnVisible
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if AppWindowScreenshotExporter.isCaptureEnvironmentEnabled {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        inspectorInnerContent
                        Spacer(minLength: 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
                }
            } else {
                ScrollView {
                    inspectorInnerContent
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            // Top-left circular Liquid Glass `✕` close button
            Button {
                withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                    store.isInspectorVisible = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(TactilePressButtonStyle())
            .messagesCircularActionGlass()
            .padding(.leading, 12)
            .padding(.top, 12)
            .help("Close Conversation Info (⌥⌘I)")
            .accessibilityLabel("Close Inspector")
        }
        .frame(width: 304)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .messagesFloatingSidebarGlass(cornerRadius: 18)
    }

    @ViewBuilder
    private var inspectorInnerContent: some View {
        if let dialog = store.selectedDialog {
            let fullInfo = store.activePeerFullInfo
            let avatarSlot = dialog.avatarFileId.map { store.fileSlot(for: $0) }
            let resolvedAvatarURL = dialog.avatarLocalURL ?? avatarSlot?.localURL
            let menuURL = dialog.botMenuButton?.url ?? fullInfo?.botMenuButton?.url
            let hasMiniApp = dialog.hasMainWebApp
                || (fullInfo?.hasMainWebApp == true)
                || (menuURL != nil && !(menuURL ?? "").isEmpty)

            ZStack(alignment: .top) {
                AvatarAtmosphericBackdropView(
                    avatarURL: resolvedAvatarURL,
                    fallbackPeerID: dialog.peerId,
                    fallbackColorSlot: dialog.colorSlot,
                    height: 290
                )
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 12) {
                    peerHeroAndCircularActions(for: dialog, fullInfo: fullInfo)

                    if hasMiniApp {
                        openBotMiniAppProminentButton(for: dialog, fullInfo: fullInfo, menuURL: menuURL)
                    }

                    identityDetailsCard(for: dialog)

                    if let extras = store.activeRichPeerExtras, extras.chatId == dialog.id {
                        InspectorRichSectionsView(store: store, dialog: dialog, extras: extras)
                    }

                    blueActionRowsCard(for: dialog)

                    if dialog.kind != .savedMessages {
                        hideAlertsSwitchCard(for: dialog)
                    }

                    destructiveActionCard(for: dialog)

                    sharedMediaTabsSection(for: dialog)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 24)
                .padding(.bottom, 20)
            }
            .task(id: InspectorLoadKey(chatId: dialog.id, filter: selectedFilter)) {
                await store.loadSharedMedia(filter: selectedFilter, chatId: dialog.id)
            }
            .task(id: dialog.id) {
                if store.activeRichPeerExtras?.chatId != dialog.id {
                    // Let the inspector column's 120fps Liquid Glass spring slide-in finish cleanly before hydrating rich extras
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    await store.loadRichPeerExtras(for: dialog.id)
                }
            }
        } else {
            VStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "info.circle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                Text("No Conversation Selected")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, GramgramSpacing.xxl)
        }
    }


}
