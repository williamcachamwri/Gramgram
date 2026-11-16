import AppKit
import Foundation
import UserNotifications

/// Native macOS `UNUserNotificationCenter` integration (`P1.5`) providing:
/// - Sender/chat avatar `UNNotificationAttachment` thumbnails
/// - Inline quick-reply (`UNTextInputNotificationAction`) directly from the macOS notification banner
/// - Click-to-open-conversation & jump-to-message
/// - Strict mute & active-window suppression (`0` duplicate banners while viewing the same chat in foreground)
@MainActor
public final class MacNotificationManager: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
    public static let shared = MacNotificationManager()

    private static let messageCategoryId = "GRAMGRAM_MESSAGE_CATEGORY"
    private static let inlineReplyActionId = "GRAMGRAM_INLINE_REPLY"
    private static let markReadActionId = "GRAMGRAM_MARK_READ"

    public weak var store: GramgramStore?
    private var isConfigured = false
    private var deliveredMessageKeys: Set<String> = []

    private override init() {
        super.init()
    }

    private var canUseUserNotifications: Bool {
        guard !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled else { return false }
        guard let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty else { return false }
        return Bundle.main.bundleURL.pathExtension == "app"
    }

    public func configure(with store: GramgramStore) {
        self.store = store
        guard canUseUserNotifications, !isConfigured else { return }
        isConfigured = true

        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let replyAction = UNTextInputNotificationAction(
            identifier: Self.inlineReplyActionId,
            title: "Reply",
            options: [],
            textInputButtonTitle: "Send",
            textInputPlaceholder: "Message…"
        )
        let markReadAction = UNNotificationAction(
            identifier: Self.markReadActionId,
            title: "Mark as Read",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.messageCategoryId,
            actions: [replyAction, markReadAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])

        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }


}
