import SwiftUI

// MARK: - Items & persisted layout

/// Shortcuts that can live in the workspace rail.
enum WorkspaceRailItem: String, CaseIterable, Identifiable {
    case chat, profile, settings, wallet, news, calls, contacts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chat: "Chats"
        case .profile: "My Profile"
        case .settings: "Settings"
        case .wallet: "Stars & Passport"
        case .news: "News"
        case .calls: "Calls"
        case .contacts: "Contacts"
        }
    }

    var shortTitle: String {
        switch self {
        case .wallet: "Wallet"
        case .chat: "Chat"
        case .profile: "Profile"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .chat: "bubble.left.and.bubble.right"
        case .profile: "person.crop.circle"
        case .settings: "gearshape"
        case .wallet: "creditcard"
        case .news: "newspaper"
        case .calls: "phone"
        case .contacts: "person.2"
        }
    }
}

/// Keys and (de)serialization for the rail's customization.
enum WorkspaceRailPrefs {
    static let enabledKey = "gramgram.rail.enabled"
    static let sideKey = "gramgram.rail.side"
    static let labelsKey = "gramgram.rail.labels"
    static let orderKey = "gramgram.rail.order"
    static let hiddenKey = "gramgram.rail.hidden"

    static let defaultOrder = WorkspaceRailItem.allCases.map(\.rawValue).joined(separator: ",")

    /// Rail width; wider on the left so the traffic lights (54pt group) sit centered inside it.
    static func width(side: String, showsLabels: Bool) -> CGFloat {
        if side == "left" { return showsLabels ? 78 : 68 }
        return showsLabels ? 70 : 52
    }

    /// Close-button X that centers the traffic lights in a left rail inset `8pt` from the window edge.
    static func leftTrafficLightX(showsLabels: Bool) -> CGFloat {
        8 + (width(side: "left", showsLabels: showsLabels) - 54) / 2
    }

    static func parse(_ raw: String) -> [WorkspaceRailItem] {
        raw.split(separator: ",").compactMap { WorkspaceRailItem(rawValue: String($0)) }
    }

    /// All items in saved order, appending any item added in a later version.
    static func ordered(_ raw: String) -> [WorkspaceRailItem] {
        var items = parse(raw)
        if !items.contains(.chat) { items.insert(.chat, at: 0) }
        for item in WorkspaceRailItem.allCases where !items.contains(item) { items.append(item) }
        return items
    }

    static func serialize(_ items: [WorkspaceRailItem]) -> String {
        items.map(\.rawValue).joined(separator: ",")
    }
}

// MARK: - Rail

/// Slim vertical Liquid Glass rail of shortcuts (profile, settings, wallet, news, calls, contacts).
struct WorkspaceRailView: View {
    @Bindable var store: GramgramStore
    @Bindable var router: WorkspaceSheetRouter

    @AppStorage(WorkspaceRailPrefs.enabledKey) private var isEnabled = true
    @AppStorage(WorkspaceRailPrefs.sideKey) private var side = "right"
    @AppStorage(WorkspaceRailPrefs.labelsKey) private var showsLabels = false
    @AppStorage(WorkspaceRailPrefs.orderKey) private var orderRaw = WorkspaceRailPrefs.defaultOrder
    @AppStorage(WorkspaceRailPrefs.hiddenKey) private var hiddenRaw = ""

    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var colorScheme
    @State private var isCustomizing = false

    private var visibleItems: [WorkspaceRailItem] {
        let hidden = Set(WorkspaceRailPrefs.parse(hiddenRaw))
        return WorkspaceRailPrefs.ordered(orderRaw).filter { !hidden.contains($0) }
    }

    var body: some View {
        VStack(spacing: 6) {
            // Room for the traffic lights, which live inside the rail when it is on the left.
            if side == "left" { Color.clear.frame(height: 34) }
            ForEach(visibleItems) { item in
                railButton(item)
            }
            Spacer(minLength: 0)
            Button {
                isCustomizing = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Customize Sidebar")
            .popover(isPresented: $isCustomizing, arrowEdge: side == "right" ? .leading : .trailing) {
                WorkspaceRailCustomizer()
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .frame(width: WorkspaceRailPrefs.width(side: side, showsLabels: showsLabels))
        .frame(maxHeight: .infinity)
        .messagesFloatingSidebarGlass(cornerRadius: 22)
        .contextMenu {
            Button("Customize Sidebar…", systemImage: "slider.horizontal.3") { isCustomizing = true }
            Toggle("Show Labels", isOn: $showsLabels)
            Button(side == "right" ? "Move to Left" : "Move to Right",
                   systemImage: side == "right" ? "sidebar.left" : "sidebar.right") {
                side = side == "right" ? "left" : "right"
            }
            Divider()
            Button("Hide Sidebar", systemImage: "eye.slash") { isEnabled = false }
        }
        .animation(.snappy(duration: 0.25), value: showsLabels)
    }

    @ViewBuilder
    private func railButton(_ item: WorkspaceRailItem) -> some View {
        Button {
            perform(item)
        } label: {
            VStack(spacing: 3) {
                if item == .profile {
                    let me = store.currentUser
                    PeerAvatarView(
                        peerID: me?.id ?? 0,
                        title: me?.fullName ?? "Me",
                        avatarURL: store.currentUserAvatarURL,
                        size: 28,
                        overridePalette: me.map { TelegramPeerColor(slot: $0.colorSlot) },
                        isDecorative: true
                    )
                } else {
                    Image(systemName: item.symbol)
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                        .frame(width: 28, height: 28)
                }
                if showsLabels {
                    Text(item.shortTitle)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background {
                if (router.activeRailPage ?? .chat) == item {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.14))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(TactilePressButtonStyle())
        .focusEffectDisabled()
        .help(item.title)
        .accessibilityLabel(item.title)
        .contextMenu {
            if item == .profile {
                let mgr = AccountSessionManager.shared
                ForEach(mgr.knownAccounts) { acc in
                    Button {
                        mgr.switchToAccount(slot: acc.slot)
                    } label: {
                        HStack {
                            Text(acc.displayTitle)
                            if acc.slot == mgr.activeSlot { Image(systemName: "checkmark") }
                        }
                    }
                }
                if mgr.nextAvailableEmptySlot != nil {
                    Button("Add Account…", systemImage: "person.badge.plus") { mgr.addNewAccountSlot() }
                }
                Divider()
            }
            Button("Customize Sidebar…", systemImage: "slider.horizontal.3") { isCustomizing = true }
        }
    }

    private func perform(_ item: WorkspaceRailItem) {
        switch item {
        default: router.showRailPage(item)
        }
    }
}

// MARK: - Customizer

/// Popover to show/hide the rail, move it, toggle labels, and reorder or hide items.
struct WorkspaceRailCustomizer: View {
    @AppStorage(WorkspaceRailPrefs.enabledKey) private var isEnabled = true
    @AppStorage(WorkspaceRailPrefs.sideKey) private var side = "right"
    @AppStorage(WorkspaceRailPrefs.labelsKey) private var showsLabels = false
    @AppStorage(WorkspaceRailPrefs.orderKey) private var orderRaw = WorkspaceRailPrefs.defaultOrder
    @AppStorage(WorkspaceRailPrefs.hiddenKey) private var hiddenRaw = ""

    private var items: [WorkspaceRailItem] { WorkspaceRailPrefs.ordered(orderRaw) }

    private func isVisible(_ item: WorkspaceRailItem) -> Binding<Bool> {
        Binding(
            get: { !WorkspaceRailPrefs.parse(hiddenRaw).contains(item) },
            set: { visible in
                var hidden = WorkspaceRailPrefs.parse(hiddenRaw).filter { $0 != item }
                if !visible { hidden.append(item) }
                hiddenRaw = WorkspaceRailPrefs.serialize(hidden)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Customize Sidebar")
                .font(.system(size: 14, weight: .semibold))

            Toggle("Show Sidebar", isOn: $isEnabled)

            Picker("Position", selection: $side) {
                Text("Left").tag("left")
                Text("Right").tag("right")
            }
            .pickerStyle(.segmented)

            Toggle("Show Labels", isOn: $showsLabels)

            Divider()

            Text("Drag to reorder")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            List {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol)
                            .frame(width: 20)
                            .foregroundStyle(.secondary)
                        Toggle(item.title, isOn: isVisible(item))
                    }
                }
                .onMove { source, destination in
                    var list = items
                    list.move(fromOffsets: source, toOffset: destination)
                    orderRaw = WorkspaceRailPrefs.serialize(list)
                }
            }
            .listStyle(.plain)
            .frame(height: 230)

            Button("Reset to Default") {
                orderRaw = WorkspaceRailPrefs.defaultOrder
                hiddenRaw = ""
                side = "right"
                showsLabels = false
                isEnabled = true
            }
            .buttonStyle(.link)
            .font(.system(size: 12))
        }
        .padding(16)
        .frame(width: 270)
    }
}
