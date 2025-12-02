import AppKit
import SwiftUI

/// Primary resizable macOS 26 Tahoe workspace booting straight into the cached desktop workspace on Frame 0
/// via `store.shouldPresentWorkspaceImmediately`, with floating inset Apple Messages Liquid Glass sidebars,
/// AppKit `SidebarResizeDividerRepresentable` (`240...380pt` <-> `76pt` Avatar-Only Rail), top-center
/// `LiquidGlassToastBannerView` (`.liquidGlassToast`), `BotMiniWebAppSheetView`, `MyProfileContactsSheetView`,
/// inline Custom Emoji lookup environment, and draggable `FloatingCallPanelController` sync.
public struct MainWorkspaceWindowView: View {
    @Bindable public var store: GramgramStore
    @Bindable public var router: WorkspaceSheetRouter
    @Binding public var isSidebarVisible: Bool
    @Binding public var isSidebarCompact: Bool

    @AppStorage("gramgram.ui.sidebarWidth") private var sidebarWidth: Double = 300
    @State private var isForumTopicsColumnVisible = false
    @State private var composerFocusTick: Int = 0

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        isSidebarVisible: Binding<Bool>,
        isSidebarCompact: Binding<Bool> = .constant(false)
    ) {
        self.store = store
        self.router = router
        self._isSidebarVisible = isSidebarVisible
        self._isSidebarCompact = isSidebarCompact
    }

    private var shouldShowWorkspace: Bool {
        store.shouldPresentWorkspaceImmediately && !AppWindowScreenshotExporter.isAuthCaptureOverrideEnabled
    }

    private var effectiveCompactSidebar: Bool {
        AppWindowScreenshotExporter.shared.isCompactSidebarOverride ?? isSidebarCompact
    }


}
