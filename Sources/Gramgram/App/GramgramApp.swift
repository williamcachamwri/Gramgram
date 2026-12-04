import AppKit
import SwiftUI
#if canImport(CTgCallsBridge)
import CTgCallsBridge
#endif

@MainActor
final class GramgramAppDelegate: NSObject, NSApplicationDelegate {
    weak var store: GramgramStore?
    weak var router: WorkspaceSheetRouter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        MessagesSoundEffectsPlayer.shared.warmUpIfNeeded()
        if Bundle.main.url(forResource: "Assets", withExtension: "car") == nil,
           let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = iconImage
        }
        store?.refreshDockTileBadge()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationDidResignActive(_ notification: Notification) {
        store?.flushDiskCacheSynchronously()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.flushDiskCacheSynchronously()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu(title: "Gramgram")
        if store?.shouldPresentWorkspaceImmediately == true {
            let composeItem = NSMenuItem(
                title: "New Message…",
                action: #selector(openContactsFromDock),
                keyEquivalent: ""
            )
            composeItem.target = self
            menu.addItem(composeItem)

            let callsItem = NSMenuItem(
                title: "Calls History…",
                action: #selector(openCallsFromDock),
                keyEquivalent: ""
            )
            callsItem.target = self
            menu.addItem(callsItem)
        }
        return menu
    }

    @objc private func openContactsFromDock() {
        NSApp.activate(ignoringOtherApps: true)
        store?.beginComposingNewMessage()
    }

    @objc private func openCallsFromDock() {
        NSApp.activate(ignoringOtherApps: true)
        router?.present(.callsHistory)
    }
}

@main
struct GramgramApp: App {
    @NSApplicationDelegateAdaptor(GramgramAppDelegate.self) private var appDelegate
    @State private var accountManager = AccountSessionManager.shared
    @State private var router = WorkspaceSheetRouter()
    @State private var isSidebarVisible = true
    @AppStorage("gramgram.ui.sidebarCompact") private var isSidebarCompact = false

    init() {
        LottieRuntimeGuard.install()
        #if canImport(CTgCallsBridge)
        // `GRAMGRAM_AUDIO_SELFTEST=1 Gramgram.app/Contents/MacOS/Gramgram` prints an audio report and exits.
        if ProcessInfo.processInfo.environment["GRAMGRAM_AUDIO_SELFTEST"] != nil {
            var buffer = [CChar](repeating: 0, count: 8192)
            _ = gg_audio_selftest(2.0, &buffer, Int32(buffer.count))
            print("=== Gramgram audio self-test ===")
            print(String(cString: buffer))
            exit(0)
        }
        #endif
    }

    private var store: GramgramStore {
        accountManager.activeStore
    }

    private var isWorkspaceActive: Bool {
        store.shouldPresentWorkspaceImmediately
    }

    var body: some Scene {
        Window("Gramgram", id: "main-workspace") {
            MainWorkspaceWindowView(
                store: store,
                router: router,
                isSidebarVisible: $isSidebarVisible,
                isSidebarCompact: $isSidebarCompact
            )
            .id("account-slot-\(accountManager.activeSlot)")
            .onAppear {
                appDelegate.store = store
                appDelegate.router = router
                store.refreshDockTileBadge()
                MacNotificationManager.shared.configure(with: store)
            }
            .onChange(of: accountManager.activeSlot) { _, _ in
                appDelegate.store = store
                store.refreshDockTileBadge()
                MacNotificationManager.shared.configure(with: store)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Gramgram") {
                    AboutGramgramWindowController.shared.showWindow()
                }
                Button("Check for Updates…") {
                    SparkleUpdaterController.shared.checkForUpdates()
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("New Message") {
                    withAnimation(GramgramMotion.structural) {
                        if !isSidebarVisible { isSidebarVisible = true }
                        if isSidebarCompact { isSidebarCompact = false }
                        store.beginComposingNewMessage()
                    }
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!isWorkspaceActive)

                Button("New Group…") {
                    router.present(.createGroupOrChannel(mode: .basicGroup))
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!isWorkspaceActive)

                Button("New Channel…") {
                    router.present(.createGroupOrChannel(mode: .channel))
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(!isWorkspaceActive)

                Divider()

                Button("Quick Switcher…") {
                    store.isQuickSwitcherPresented = true
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!isWorkspaceActive)

                Button("Lock Gramgram") {
                    AppLockManager.shared.lock()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(!isWorkspaceActive || !AppLockManager.shared.isEnabled)

                if let activeChat = store.selectedDialog {
                    Divider()
                    Button("Export Chat History…") {
                        router.present(.exportChatHistory(chatId: activeChat.id))
                    }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                }
            }

            CommandGroup(after: .toolbar) {
                Button(isSidebarVisible ? "Hide Sidebar" : "Show Sidebar") {
                    withAnimation(GramgramMotion.structural) {
                        isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                .disabled(!isWorkspaceActive)

                Button(isSidebarCompact ? "Expand Avatar Sidebar" : "Collapse Sidebar to Avatars") {
                    withAnimation(GramgramMotion.structural) {
                        if !isSidebarVisible { isSidebarVisible = true }
                        isSidebarCompact.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .option, .control])
                .disabled(!isWorkspaceActive)

                Button(store.isInspectorVisible ? "Hide Conversation Inspector" : "Show Conversation Inspector") {
                    withAnimation(GramgramMotion.structural) {
                        store.isInspectorVisible.toggle()
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!isWorkspaceActive)

                Divider()

                Button("Show All Messages") {
                    store.selectedChatList = .main
                    store.sidebarQuickFilter = .all
                }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(!isWorkspaceActive)

                ForEach(Array(store.chatFolders.prefix(8).enumerated()), id: \.element.id) { index, folder in
                    Button("Show \(folder.title)") {
                        store.selectedChatList = .folder(id: folder.id)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 2)")), modifiers: .command)
                }

                Button("Show Archived Chats") {
                    store.selectedChatList = .archive
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(!isWorkspaceActive)
            }

            CommandMenu("Conversation") {
                Button("Find in Conversation…") {
                    withAnimation(GramgramMotion.structural) {
                        if !isSidebarVisible { isSidebarVisible = true }
                        if isSidebarCompact { isSidebarCompact = false }
                        if let activeId = store.selectedChatId {
                            store.activateScopedSearchInChat(activeId)
                        } else {
                            store.sidebarSearchFocusTrigger &+= 1
                        }
                    }
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!isWorkspaceActive)

                Button("Find Next Match") {
                    store.stepSidebarMessageSearchSelection(forward: true)
                }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(store.sidebarMessageSearchResults.isEmpty && store.inChatSearchResults.isEmpty)

                Button("Find Previous Match") {
                    store.stepSidebarMessageSearchSelection(forward: false)
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(store.sidebarMessageSearchResults.isEmpty && store.inChatSearchResults.isEmpty)

                Divider()

                Button("Edit Last Sent Message") {
                    store.beginEditing()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(store.selectedDialog == nil)

                if let active = store.selectedDialog {
                    Button("Create Poll…") {
                        router.present(.createPoll(chatId: active.id))
                    }
                    .keyboardShortcut("k", modifiers: [.command, .shift])

                    if active.kind.isGroupOrChannel {
                        Button("Channel & Group Statistics…") {
                            router.present(.channelStatistics(chatId: active.id))
                        }
                        .keyboardShortcut("s", modifiers: [.command, .option])
                    }

                    Divider()

                    let pinned = active.isPinned(in: store.selectedChatList)
                    Button(pinned ? "Unpin Conversation" : "Pin Conversation") {
                        Task { await store.togglePinDialog(active.id, in: store.selectedChatList) }
                    }
                    .keyboardShortcut("l", modifiers: [.command, .shift])

                    Button(active.isMuted ? "Unmute Notifications" : "Mute Notifications") {
                        Task { await store.toggleMuteDialog(active.id) }
                    }
                    .keyboardShortcut("m", modifiers: [.command, .shift])

                    if active.kind != .savedMessages {
                        Button(active.isArchived ? "Unarchive Conversation" : "Archive Conversation") {
                            Task { await store.toggleArchiveDialog(active.id) }
                        }
                        .keyboardShortcut("a", modifiers: [.command, .shift])
                    }
                }
            }

            CommandMenu("Telegram") {
                Button("My Profile…") {
                    store.isMyProfilePresented = true
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(!isWorkspaceActive)

                Divider()

                Button("Calls History…") {
                    router.present(.callsHistory)
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!isWorkspaceActive)

                if let active = store.selectedDialog, active.kind == .direct {
                    Button("Start Voice Call") {
                        Task { try? await store.startCall(userId: active.peerId, isVideo: false) }
                    }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                }

                Divider()

                Button("Manage Chat Folders…") {
                    router.present(.chatFolderEditor(folderId: nil))
                }
                .disabled(!isWorkspaceActive)

                Button("Blocked Users & Privacy…") {
                    router.present(.blockAndPrivacy)
                }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled(!isWorkspaceActive)

                Button("News…") {
                    router.present(.news)
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(!isWorkspaceActive)

                Button("Telegram Stars & Passport…") {
                    router.present(.paymentsAndPassport(initialTab: .starsAndPayments))
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(!isWorkspaceActive)
            }
        }

        Settings {
            GramgramSettingsView(store: store, router: router)
        }

        MenuBarExtra {
            GramgramMenuBarView(store: store, router: router)
        } label: {
            GramgramStatusBarLabelView(unreadCount: store.totalUnreadCount)
        }
        .menuBarExtraStyle(.window)
    }
}
