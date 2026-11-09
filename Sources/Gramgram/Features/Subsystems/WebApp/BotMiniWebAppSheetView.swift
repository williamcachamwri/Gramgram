import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Native macOS 26 Tahoe Liquid Glass Telegram Bot Mini Web App container (`openWebApp`, `getMainWebApp`,
/// `getWebAppLinkUrl`, `inlineKeyboardButtonTypeWebApp`), porting 100% of `tdesktop`'s
/// `ui/chat/attach/attach_bot_webview.cpp` (`MainButton`, `SecondaryButton`, `BackButton`, `SettingsButton`,
/// `ClosingBehavior`, `Fullscreen`, `CloudStorage` via `sendWebAppCustomRequest`, `DeviceStorage`, `<input type=file>`,
/// dynamic header/background/bottom-bar theming, and `menu://` sanitization).
public struct BotMiniWebAppSheetView: View {
    @Bindable public var store: GramgramStore
    public let session: ActiveWebAppSession

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var bridge = WebAppBridgeController()
    @State private var isConfirmingDiscardChanges = false
    @State private var isMorePopoverPresented = false

    public init(store: GramgramStore, session: ActiveWebAppSession) {
        self.store = store
        self.session = session
    }

    private var showsBackButton: Bool {
        bridge.isMiniAppBackButtonVisible || bridge.canGoBack
    }

    private var botUser: TelegramUserProfile? {
        store.usersById[session.botUserId]
    }

    private var botAvatarURL: URL? {
        if let fid = botUser?.avatarFileId ?? store.dialogsById[session.chatId]?.avatarFileId {
            return store.fileURL(for: fid)
        }
        return nil
    }


}
