import AppKit
import SwiftUI

@MainActor
final class GramgramAppDelegate: NSObject, NSApplicationDelegate {
    weak var store: GramgramStore?
    weak var router: WorkspaceSheetRouter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = iconImage
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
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


}
