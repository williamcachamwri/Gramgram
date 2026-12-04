import SwiftUI

// MARK: - Close action for views hosted as in-window pages

private struct RailPageCloseKey: EnvironmentKey {
    static var defaultValue: (() -> Void)? { nil }
}

extension EnvironmentValues {
    /// Non-nil when a view is hosted as an in-window rail page; call it instead of `dismiss()`.
    var railPageClose: (() -> Void)? {
        get { self[RailPageCloseKey.self] }
        set { self[RailPageCloseKey.self] = newValue }
    }
}

// MARK: - Host

/// Shows the page picked in the workspace rail inside the main window, in place of the chat view.
struct WorkspaceRailPageHost: View {
    @Bindable var store: GramgramStore
    @Bindable var router: WorkspaceSheetRouter

    private var close: () -> Void {
        { [router] in
            withAnimation(.smooth(duration: 0.3)) { router.activeRailPage = nil }
        }
    }

    var body: some View {
        Group {
            switch router.activeRailPage {
            case .profile: MyProfileContactsSheetView(store: store)
            case .settings: SettingsPageView(store: store, router: router)
            case .wallet: PaymentsAndPassportSheet(store: store, initialTab: .starsAndPayments)
            case .news: NewsPageView(store: store)
            case .calls: CallsPageView(store: store)
            case .contacts: ContactsPageView(store: store)
            case .chat, nil: Color.clear
            }
        }
        .environment(\.railPageClose, close)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GramgramPalette.windowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        }
        .id(router.activeRailPage)
        .transition(.opacity.combined(with: .scale(scale: 0.985)))
    }
}

/// Settings shown as a page: the existing settings tabs centered under a close bar.
struct SettingsPageView: View {
    @Bindable var store: GramgramStore
    @Bindable var router: WorkspaceSheetRouter
    @Environment(\.railPageClose) private var close

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.system(size: 22, weight: .bold))
                Spacer()
                Button("Done") { close?() }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(SubsystemTahoeStyle.messagesBlue)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 8)

            GramgramSettingsView(store: store, router: router)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension View {
    /// Shared Liquid Glass floating side panel used by every rail page (same material as the chat list).
    func railPageSidePanel() -> some View {
        self
            .messagesFloatingSidebarGlass(cornerRadius: 18)
            .padding(8)
    }
}
