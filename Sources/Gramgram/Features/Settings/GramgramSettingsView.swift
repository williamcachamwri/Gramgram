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

    // MARK: - 1. Account & Privacy Pane

    private var accountSettingsPane: some View {
        Form {
            if let me = store.currentUser, store.authState.isReady {
                Section("Signed-In Telegram Account") {
                    HStack(spacing: GramgramSpacing.md) {
                        PeerAvatarView(
                            peerID: me.id,
                            title: me.fullName,
                            avatarURL: store.fileURL(for: me.avatarFileId),
                            size: 56,
                            isOnline: true,
                            overridePalette: TelegramPeerColor(slot: me.colorSlot),
                            isDecorative: false
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: GramgramSpacing.xxs) {
                                Text(me.fullName)
                                    .font(GramgramTypography.headerTitle)
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                if me.isPremium {
                                    Image(systemName: "star.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(GramgramPalette.accent)
                                }
                            }

                            if !me.username.isEmpty {
                                Text("@\(me.username)")
                                    .font(GramgramTypography.controlLabel)
                                    .foregroundStyle(GramgramPalette.accent)
                            }

                            if !me.phoneNumber.isEmpty {
                                Text(me.phoneNumber.hasPrefix("+") ? me.phoneNumber : "+\(me.phoneNumber)")
                                    .font(GramgramTypography.tabularMeta)
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                        }

                        Spacer()

                        Button("Log Out…", role: .destructive) {
                            isConfirmingLogOut = true
                        }
                        .buttonStyle(.glass)
                    }

                    if !me.bio.isEmpty {
                        LabeledContent("Bio", value: me.bio)
                    }
                }

                Section("Privacy & Security") {
                    Picker("Last Seen & Online", selection: $privacyStatusRule) {
                        ForEach(PrivacyRuleMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .onChange(of: privacyStatusRule) { _, mode in
                        Task { try? await store.updatePrivacyRule(settingKey: "status", mode: mode) }
                    }

                    Picker("Voice & Video Calls", selection: $privacyCallsRule) {
                        ForEach(PrivacyRuleMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .onChange(of: privacyCallsRule) { _, mode in
                        Task { try? await store.updatePrivacyRule(settingKey: "calls", mode: mode) }
                    }

                    Picker("Forwarded Messages", selection: $privacyForwardsRule) {
                        ForEach(PrivacyRuleMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .onChange(of: privacyForwardsRule) { _, mode in
                        Task { try? await store.updatePrivacyRule(settingKey: "forwards", mode: mode) }
                    }

                    HStack {
                        Text("Blocked Users")
                        Spacer()
                        Text("\(store.blockedSenders.count)")
                            .font(GramgramTypography.tabularMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Button("Manage…") {
                            settingsSubsystemSheet = .blockAndPrivacy
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }

                    HStack {
                        Text("Telegram Stars & Passport")
                        Spacer()
                        Button("Open…") {
                            settingsSubsystemSheet = .paymentsAndPassport()
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                }
                .task {
                    await store.loadBlockedSenders()
                    privacyStatusRule = (await store.fetchPrivacyRule(settingKey: "status")).mode
                    privacyCallsRule = (await store.fetchPrivacyRule(settingKey: "calls")).mode
                    privacyForwardsRule = (await store.fetchPrivacyRule(settingKey: "forwards")).mode
                }
            } else {
                Section("Account Status") {
                    LabeledContent("Authorization State", value: store.connectionState.title)
                    Text("Sign in from the main Gramgram window via QR code or phone number to manage your Telegram account.")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }

            Section("Network & API Configuration") {
                LabeledContent(
                    "API Credentials",
                    value: store.apiCredentials.isCustom
                        ? "Custom Keychain (App ID \(store.apiCredentials.apiId))"
                        : "Open-Source Desktop Default (\(store.apiCredentials.apiId))"
                )
                LabeledContent(
                    "Proxy",
                    value: store.proxySettings.isEnabled
                        ? "\(store.proxySettings.server):\(store.proxySettings.port)"
                        : "Direct MTProto Connection"
                )
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .confirmationDialog(
            "Log out of Telegram on this Mac?",
            isPresented: $isConfirmingLogOut,
            titleVisibility: .visible
        ) {
            Button("Log Out", role: .destructive) {
                Task { await store.logOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your cloud chats remain safe on Telegram's servers, and local session keys on this Mac will be cleared.")
        }
    }


}
