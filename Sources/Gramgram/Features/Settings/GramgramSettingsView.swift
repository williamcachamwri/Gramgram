import SwiftUI

/// Native macOS Settings window (`⌘,`) with persistent fixed-toolbar tabs for Account & Privacy, Active &
/// Devices (`getActiveSessions`), Data Storage (`getStorageStatisticsFast` + `optimizeStorage`), Chat & Folders.
public struct GramgramSettingsView: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter

    @Environment(\.railPageClose) private var railClose
    @AppStorage("gramgram.settings.selectedPane") private var statusSelectedTab: String = SettingsPane.account.rawValue
    @State private var settingsSubsystemSheet: TelegramSubsystemSheet?
    @State private var isCreateStickerPackPresented = false
    @State private var isTestingCallAudio = false
    @State private var callAudioReport = ""
    @State private var isConfirmingLogOut = false
    @State private var isConfirmingTerminateOthers = false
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
        Group {
            if railClose != nil { embeddedBody } else { standardTabs }
        }
        .sheet(item: $settingsSubsystemSheet) { sheet in
            TelegramSubsystemSheetView(store: store, sheet: sheet)
        }
        .sheet(isPresented: $isCreateStickerPackPresented) {
            CreateStickerPackSheet(store: store)
        }
    }

    // MARK: - In-window page layout

    private func paneInfo(_ pane: SettingsPane) -> (title: String, symbol: String) {
        switch pane {
        case .account: ("Account", "person.crop.circle")
        case .devices: ("Devices", "laptopcomputer.and.iphone")
        case .storage: ("Data & Storage", "internaldrive")
        case .chatAndFolders: ("Chat & Folders", "folder")
        case .diagnostics: ("Diagnostics", "checkmark.shield")
        }
    }

    private var embeddedBody: some View {
        let current = SettingsPane(rawValue: statusSelectedTab) ?? .account
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Settings")
                    .font(.system(size: 22, weight: .bold))
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                ForEach(SettingsPane.allCases) { pane in
                    let info = paneInfo(pane)
                    Button {
                        withAnimation(.smooth(duration: 0.25)) { statusSelectedTab = pane.rawValue }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: info.symbol).frame(width: 20)
                            Text(info.title).font(.system(size: 13.5, weight: .medium))
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(current == pane ? Color.primary.opacity(0.14) : .clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(10)
            .frame(width: 240)
            .railPageSidePanel()

            Group {
                switch current {
                case .account: accountSettingsPane
                case .devices: devicesSettingsPane
                case .storage: storageSettingsPane
                case .chatAndFolders: chatAndFoldersPane
                case .diagnostics: backendDiagnosticsPane
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(current)
            .transition(.opacity)
        }
    }

    private var standardTabs: some View {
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
    }

    // MARK: - Account & Privacy Pane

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
                        .buttonStyle(GlassPillButtonStyle())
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
                        .buttonStyle(GlassPillButtonStyle())
                        .controlSize(.small)
                    }

                    AppLockSettingsRows()

                    HStack {
                        Text("Telegram Stars & Passport")
                        Spacer()
                        Button("Open…") {
                            settingsSubsystemSheet = .paymentsAndPassport()
                        }
                        .buttonStyle(GlassPillButtonStyle())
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

    // MARK: - Active Devices / Sessions Pane (`getActiveSessions`)

    private var devicesSettingsPane: some View {
        let currentSession = store.activeSessions.first(where: \.isCurrent)
        let otherSessions = store.activeSessions.filter { !$0.isCurrent }

        return Form {
            if !store.authState.isReady {
                Section {
                    Text("Sign in to inspect and manage your active Telegram devices.")
                        .font(GramgramTypography.bodyMessage)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            } else {
                if let current = currentSession {
                    Section("This Mac") {
                        VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                            HStack {
                                Label(
                                    "\(current.applicationName) \(current.applicationVersion)",
                                    systemImage: "laptopcomputer"
                                )
                                .font(GramgramTypography.rowTitle)
                                Spacer()
                                Text("Online")
                                    .font(GramgramTypography.sectionLabel)
                                    .foregroundStyle(GramgramPalette.onlineIndicator)
                            }

                            Text("\(current.deviceModel) · \(current.platform) \(current.systemVersion)")
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.secondaryLabel)

                            if !current.country.isEmpty || !current.ipAddress.isEmpty {
                                Text([current.ipAddress, current.region, current.country].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(GramgramTypography.tabularMeta)
                                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                            }
                        }

                        Toggle(
                            "Accept Incoming Calls on This Session",
                            isOn: Binding(
                                get: { current.canAcceptCalls },
                                set: { enabled in
                                    Task {
                                        try? await store.toggleSessionCanAcceptCalls(
                                            sessionId: current.id,
                                            canAcceptCalls: enabled
                                        )
                                        await store.refreshActiveSessions()
                                    }
                                }
                            )
                        )

                        if !otherSessions.isEmpty {
                            Button("Terminate All Other Sessions…", role: .destructive) {
                                isConfirmingTerminateOthers = true
                            }
                        }
                    }
                }

                Section("Active Sessions (\(otherSessions.count))") {
                    if otherSessions.isEmpty {
                        Text("No other devices are signed in to your Telegram account.")
                            .font(GramgramTypography.captionMeta)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    } else {
                        ForEach(otherSessions) { session in
                            HStack(spacing: GramgramSpacing.sm) {
                                Image(systemName: deviceSymbol(for: session.platform))
                                    .font(.system(size: 16))
                                    .foregroundStyle(GramgramPalette.accent)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(session.deviceModel) · \(session.applicationName)")
                                        .font(GramgramTypography.rowTitle)
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                    Text("\(session.platform) \(session.systemVersion) · \(session.country)")
                                        .font(GramgramTypography.captionMeta)
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                    Text("Last active \(session.lastActiveDate.formatted(.relative(presentation: .named)))")
                                        .font(GramgramTypography.tabularMeta)
                                        .foregroundStyle(GramgramPalette.tertiaryLabel)
                                }

                                Spacer()

                                Button("Terminate", role: .destructive) {
                                    Task { await store.terminateSession(session.id) }
                                }
                                .buttonStyle(GlassPillButtonStyle())
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task {
            if store.authState.isReady {
                await store.refreshActiveSessions()
            }
        }
        .confirmationDialog(
            "Terminate all other active Telegram sessions?",
            isPresented: $isConfirmingTerminateOthers,
            titleVisibility: .visible
        ) {
            Button("Terminate All Other Sessions", role: .destructive) {
                Task { await store.terminateAllOtherSessions() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Data & Storage Pane (`getStorageStatistics` + `optimizeStorage` `tdesktop` Analyzer)

    private var storageSettingsPane: some View {
        Form {
            Section("Local TDLib Storage & Media Cache") {
                TDesktopStorageAnalyzerView(store: store)
            }

            MediaAutomationSettingsSections(store: store)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task {
            await store.refreshStorageStatistics()
        }
    }

    // MARK: - Chat, Keyboard & Folders Pane

    private var chatAndFoldersPane: some View {
        Form {
            Section("Stickers & Emoji") {
                Button("Create Sticker or Emoji Pack…", systemImage: "face.smiling") {
                    isCreateStickerPackPresented = true
                }
            }

            Section("Messages & Keyboard") {
                Toggle(isOn: $store.sendWithReturnKey) {
                    Text("Send Message with Return (Shift+Return inserts New Line)")
                }

                Toggle(isOn: $store.showCompactTimestamps) {
                    Text("Show Tabular Timestamps Inside Message Bubbles")
                }

                Toggle(isOn: $store.soundEffectsEnabled) {
                    Text("Play Apple Messages Sound Effects When Sending & Receiving")
                }

                Text("Light Mode, Dark Mode, Reduce Transparency, Increase Contrast, and Reduce Motion automatically follow macOS System Settings.")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            Section("Chat Folders (\(store.chatFolders.count))") {
                if store.chatFolders.isEmpty {
                    Text("No custom chat folders configured yet.")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                } else {
                    ForEach(store.chatFolders) { folder in
                        HStack(spacing: GramgramSpacing.sm) {
                            Image(systemName: folder.sfSymbolName)
                                .foregroundStyle(GramgramPalette.accent)
                                .frame(width: 20)
                            Text(folder.title)
                                .font(GramgramTypography.rowTitle)
                            Spacer()
                            Button("Edit…") {
                                settingsSubsystemSheet = .chatFolderEditor(editingFolderId: folder.id)
                            }
                            .buttonStyle(GlassPillButtonStyle())
                            .controlSize(.small)

                            Button("Delete", role: .destructive) {
                                Task { try? await store.deleteChatFolder(folderId: folder.id) }
                            }
                            .buttonStyle(GlassPillButtonStyle())
                            .controlSize(.small)
                        }
                    }
                }

                HStack(spacing: GramgramSpacing.xs) {
                    TextField("Quick new folder name (e.g. Work)…", text: $newFolderTitle)
                    Button("Create Folder") {
                        let clean = newFolderTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else {
                            settingsSubsystemSheet = .chatFolderEditor(editingFolderId: nil)
                            return
                        }
                        newFolderTitle = ""
                        Task {
                            try? await store.createChatFolder(
                                ChatFolderDetail(
                                    title: clean,
                                    includeContacts: true,
                                    includeGroups: true
                                )
                            )
                        }
                    }
                    .buttonStyle(GlassPillButtonStyle())
                    .disabled(!store.authState.isReady)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Untouched `tdesktop` Backend Diagnostics Pane

    private var backendDiagnosticsPane: some View {
        let report = store.backendReport
        return Form {
            Section("Call Audio") {
                Button(isTestingCallAudio ? "Testing…" : "Test Call Audio") {
                    isTestingCallAudio = true
                    Task {
                        callAudioReport = await CallMediaController.runAudioSelfTest()
                        isTestingCallAudio = false
                    }
                }
                .disabled(isTestingCallAudio)
                if !callAudioReport.isEmpty {
                    Text(callAudioReport)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
                Text("Plays a short tone and listens to the microphone. playCalls and recordCalls above 0 and an inputPeak above 0 mean call audio works.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Live TDLib 1.8 Engine") {
                LabeledContent("Connection State", value: store.connectionState.title)
                LabeledContent("Authorization State", value: store.authState.isReady ? "Authorized & Ready" : "Awaiting Login")
                LabeledContent("Linked TDLib Binary", value: "Universal macOS Static XCFramework (arm64 + x86_64)")
            }

            Section("Untouched Upstream Checkout (telegramdesktop/tdesktop)") {
                LabeledContent(
                    "Git Working Tree",
                    value: report.isBackendIntact ? "100% Untouched (0 modifications)" : "Not Found"
                )
                LabeledContent(
                    "Verified C++/Obj-C++ Files",
                    value: "\(report.totalVerifiedFiles.formatted()) (\(report.backendHeaderCount.formatted()) .h / \(report.backendSourceCount.formatted()) .cpp+.mm)"
                )
                LabeledContent(
                    "macOS Platform Layer",
                    value: report.macPlatformPresent ? "Telegram/SourceFiles/platform/mac ✓" : "Missing"
                )
                LabeledContent("PBKDF2 Iterations", value: report.localEncryptIterCount.formatted())
                LabeledContent("Salt Size", value: "\(report.localEncryptSaltSize) B")
                LabeledContent("App GUID (config.h)", value: report.guidString)

                HStack {
                    Spacer()
                    Button {
                        store.refreshBackendInspection()
                    } label: {
                        Label("Verify Checkout Integrity", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(GlassPillButtonStyle())
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private func deviceSymbol(for platform: String) -> String {
        let lower = platform.lowercased()
        if lower.contains("ios") || lower.contains("iphone") { return "iphone" }
        if lower.contains("ipad") { return "ipad" }
        if lower.contains("android") { return "smartphone" }
        if lower.contains("mac") { return "laptopcomputer" }
        return "desktopcomputer"
    }
}
