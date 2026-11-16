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

    public func postIncomingMessageBannerIfNeeded(
        message: ChatMessage,
        dialog: DialogSummary?,
        avatarURL: URL?
    ) {
        guard canUseUserNotifications else { return }
        guard !message.isOutgoing else { return }
        if let dialog, dialog.isMuted { return }

        // Suppress banner if Gramgram is active and already displaying this exact conversation
        if NSApplication.shared.isActive && store?.selectedChatId == message.chatId {
            return
        }
        // Ignore historical messages older than 30 seconds during initial sync
        guard abs(message.timestamp.timeIntervalSinceNow) < 30 else { return }

        let dedupKey = "\(message.chatId):\(message.id)"
        guard !deliveredMessageKeys.contains(dedupKey) else { return }
        deliveredMessageKeys.insert(dedupKey)
        if deliveredMessageKeys.count > 400 {
            deliveredMessageKeys.removeAll(keepingCapacity: true)
        }

        let content = UNMutableNotificationContent()
        let chatTitle = dialog?.title ?? message.senderName
        content.title = chatTitle
        if let dialog, dialog.kind.isGroupOrChannel, dialog.kind != .channel, !message.senderName.isEmpty, message.senderName != chatTitle {
            content.subtitle = message.senderName
        }

        let previewBody: String = if message.selfDestructSeconds != nil {
            "🔥 Self-destructing media"
        } else if !message.text.isEmpty {
            message.text
        } else if let badge = message.content.sidebarMediaBadge {
            badge
        } else {
            "New message"
        }
        content.body = previewBody
        content.sound = .default
        content.threadIdentifier = "chat-\(message.chatId)"
        content.categoryIdentifier = Self.messageCategoryId
        content.userInfo = [
            "chatId": message.chatId,
            "messageId": message.id
        ]

        if let avatarURL, FileManager.default.fileExists(atPath: avatarURL.path) {
            let ext = avatarURL.pathExtension.isEmpty ? "jpg" : avatarURL.pathExtension
            let tempCopy = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("gramgram-notif-\(abs(message.chatId))-\(UUID().uuidString.prefix(6)).\(ext)")
            if (try? FileManager.default.copyItem(at: avatarURL, to: tempCopy)) != nil,
               let attachment = try? UNNotificationAttachment(identifier: "avatar", url: tempCopy)
            {
                content.attachments = [attachment]
            }
        }

        let req = UNNotificationRequest(
            identifier: "msg-\(message.chatId)-\(message.id)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let info = notification.request.content.userInfo
        let chatId = (info["chatId"] as? NSNumber)?.int64Value
        if NSApplication.shared.isActive && chatId != nil && store?.selectedChatId == chatId {
            return []
        }
        return [.banner, .list, .sound]
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let chatId = (info["chatId"] as? NSNumber)?.int64Value else { return }
        let messageId = (info["messageId"] as? NSNumber)?.int64Value ?? 0

        switch response.actionIdentifier {
        case Self.inlineReplyActionId:
            if let textResp = response as? UNTextInputNotificationResponse {
                let trimmed = textResp.userText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, let store {
                    await store.sendText(
                        trimmed,
                        chatId: chatId,
                        replyToMessageId: messageId != 0 ? messageId : nil
                    )
                }
            }

        case Self.markReadActionId:
            if messageId != 0, let store {
                await store.engine.sendFireAndForget([
                    "@type": "viewMessages",
                    "chat_id": .int(chatId),
                    "message_ids": .array([.int(messageId)]),
                    "force_read": true
                ])
            }

        case UNNotificationDefaultActionIdentifier:
            NSApplication.shared.activate(ignoringOtherApps: true)
            if let store {
                store.selectedChatId = chatId
                if messageId != 0 {
                    await store.jumpToMessage(messageId, in: chatId)
                }
            }

        default:
            break
        }
    }
}
