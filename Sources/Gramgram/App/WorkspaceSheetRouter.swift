import Foundation
import Observation

/// Coordinates payload-driven modal sheets and subsystem panels across the macOS workspace.
@MainActor
@Observable
public final class WorkspaceSheetRouter {
    /// Strongly-typed modal destination presented from payload state (never scattered booleans).
    public enum ActiveModal: Identifiable, Hashable, Sendable {
        case contacts
        case createGroupOrChannel(mode: GroupOrChannelCreationMode)
        case chatFolderEditor(folderId: Int32?)
        case createPoll(chatId: Int64)
        case createChecklist(chatId: Int64)
        case blockAndPrivacy
        case callsHistory
        case channelStatistics(chatId: Int64)
        case exportChatHistory(chatId: Int64)
        case instantView(url: String)
        case paymentsAndPassport(initialTab: PaymentsAndPassportSheet.Tab)
        case news

        public var id: String {
            switch self {
            case .contacts:
                "contacts"
            case .createGroupOrChannel(let mode):
                "create-peer-\(mode.rawValue)"
            case .chatFolderEditor(let folderId):
                "folder-editor-\(folderId.map(String.init) ?? "new")"
            case .createPoll(let chatId):
                "create-poll-\(chatId)"
            case .createChecklist(let chatId):
                "create-checklist-\(chatId)"
            case .blockAndPrivacy:
                "block-and-privacy"
            case .callsHistory:
                "calls-history"
            case .channelStatistics(let chatId):
                "channel-stats-\(chatId)"
            case .exportChatHistory(let chatId):
                "export-history-\(chatId)"
            case .instantView(let url):
                "instant-view-\(url)"
            case .paymentsAndPassport(let tab):
                "payments-\(tab.rawValue)"
            case .news:
                "news-hub"
            }
        }

        public var subsystemSheet: TelegramSubsystemSheet {
            switch self {
            case .contacts:
                .contactsDirectory
            case .createGroupOrChannel(let mode):
                .createGroupOrChannel(mode: mode)
            case .chatFolderEditor(let folderId):
                .chatFolderEditor(editingFolderId: folderId)
            case .createPoll(let chatId):
                .createPoll(chatId: chatId)
            case .createChecklist(let chatId):
                .createChecklist(chatId: chatId)
            case .blockAndPrivacy:
                .blockAndPrivacy
            case .callsHistory:
                .callsHistory
            case .channelStatistics(let chatId):
                .channelStatistics(chatId: chatId)
            case .exportChatHistory(let chatId):
                .chatHistoryExport(chatId: chatId)
            case .instantView(let url):
                .instantViewReader(url: url)
            case .paymentsAndPassport(let tab):
                .paymentsAndPassport(initialTab: tab)
            case .news:
                .news
            }
        }
    }

    public var activeModal: ActiveModal?
    public var pendingMediaEdit: MediaEditPayload?

    public init() {}

    public func present(_ modal: ActiveModal) {
        activeModal = modal
    }

    public func presentMediaEditor(
        chatId: Int64,
        urls: [URL],
        initialCaption: String = "",
        replyToMessageId: Int64? = nil
    ) {
        guard !urls.isEmpty else { return }
        pendingMediaEdit = MediaEditPayload(
            chatId: chatId,
            fileURLs: urls,
            initialCaption: initialCaption,
            replyToMessageId: replyToMessageId
        )
    }

    public func dismissModal() {
        activeModal = nil
    }
}
