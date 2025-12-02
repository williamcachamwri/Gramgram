import SwiftUI

/// Native macOS Settings window (`⌘,`) with persistent fixed-toolbar tabs for Account & Privacy,
/// Active Devices (`getActiveSessions`), Data & Storage (`getStorageStatisticsFast` + `optimizeStorage`),
/// Chat & Folders, and Untouched `tdesktop` Backend Diagnostics.
public struct GramgramSettingsView: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter

    @AppStorage("gramgram.settings.selectedPane") private var statusSelectedTab: String = SettingsPane.account.rawValue
    @State private var settingsSubsystemSheet: TelegramSubsystemSheet?
    @State private var isConfirmingLogOut = false
    @State private var isConfirmingTerminateOthers = false
    @State private var isClearingCache = false
    @State private var newFolderTitle = ""
    @State private var privacyStatusRule: PrivacyRuleMode = .allowContacts
    @State private var privacyCallsRule: PrivacyRuleMode = .allowContacts
    @State private var privacyForwardsRule: PrivacyRuleMode = .allowAll

    enum SettingsPane: String, CaseIterable, Identifiable {
        case account = "account"
        case devices = "devices"
        case storage = "storage"
        case chatAndFolders = "chat"
        case diagnostics = "diagnostics"

        var id: String { rawValue }
    }

    public init(store: GramgramStore, router: WorkspaceSheetRouter) {
        self.store = store
        self.router = router
    }

    public var body: some View {
        TabView(selection: $statusSelectedTab) {
            Tab("Account", systemImage: "person.crop.circle", value: SettingsPane.account.rawValue) {
                accountSettingsPane
            }

            Tab("Devices", systemImage: "laptopcomputer.and.iphone", value: SettingsPane.devices.rawValue) {
                devicesSettingsPane
            }

            Tab("Data & Storage", systemImage: "internaldrive", value: SettingsPane.storage.rawValue) {
                storageSettingsPane
            }

            Tab("Chat & Folders", systemImage: "folder", value: SettingsPane.chatAndFolders.rawValue) {
                chatAndFoldersPane
            }

            Tab("Diagnostics", systemImage: "checkmark.shield", value: SettingsPane.diagnostics.rawValue) {
                backendDiagnosticsPane
            }
        }
        .frame(width: 600, height: 440)
        .sheet(item: $settingsSubsystemSheet) { sheet in
            TelegramSubsystemSheetView(store: store, sheet: sheet)
        }
    }


}
