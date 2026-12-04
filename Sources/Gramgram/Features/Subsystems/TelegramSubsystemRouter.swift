import Foundation
import SwiftUI

/// Unified payload enum allowing `@desktop-shell` to present any ported `tdesktop` subsystem modal through
/// a single `.sheet(item:)` modifier without stacking competing boolean sheet modifiers.
public enum TelegramSubsystemSheet: Identifiable, Hashable, Sendable {
    case contactsDirectory
    case createGroupOrChannel(mode: GroupOrChannelCreationMode = .basicGroup)
    case chatFolderEditor(editingFolderId: Int32? = nil)
    case forwardDestination(messages: [ChatMessage]? = nil)
    case createPoll(chatId: Int64? = nil)
    case createChecklist(chatId: Int64? = nil)
    case blockAndPrivacy
    case callsHistory
    case preSendMediaEditor(payload: MediaEditPayload)
    case channelStatistics(chatId: Int64? = nil)
    case chatHistoryExport(chatId: Int64? = nil)
    case instantViewReader(url: String = "")
    case paymentsAndPassport(initialTab: PaymentsAndPassportSheet.Tab = .starsAndPayments)
    case news

    public var id: String {
        switch self {
        case .contactsDirectory:
            "contacts-directory"
        case .createGroupOrChannel(let mode):
            "create-peer-\(mode.rawValue)"
        case .chatFolderEditor(let folderId):
            "folder-editor-\(folderId.map(String.init) ?? "new")"
        case .forwardDestination:
            "forward-destination"
        case .createPoll(let chatId):
            "create-poll-\(chatId.map(String.init) ?? "active")"
        case .createChecklist(let chatId):
            "create-checklist-\(chatId.map(String.init) ?? "active")"
        case .blockAndPrivacy:
            "block-and-privacy"
        case .callsHistory:
            "calls-history"
        case .preSendMediaEditor(let payload):
            "media-editor-\(payload.id.uuidString)"
        case .channelStatistics(let chatId):
            "channel-statistics-\(chatId.map(String.init) ?? "active")"
        case .chatHistoryExport(let chatId):
            "chat-export-\(chatId.map(String.init) ?? "active")"
        case .instantViewReader(let url):
            "instant-view-\(url)"
        case .paymentsAndPassport(let tab):
            "payments-passport-\(tab.rawValue)"
        case .news:
            "news-hub"
        }
    }
}

/// Dispatcher view rendering the matching native macOS 26 subsystem sheet for `TelegramSubsystemSheet`.
public struct TelegramSubsystemSheetView: View {
    @Bindable public var store: GramgramStore
    public let sheet: TelegramSubsystemSheet

    public init(store: GramgramStore, sheet: TelegramSubsystemSheet) {
        self.store = store
        self.sheet = sheet
    }

    public var body: some View {
        switch sheet {
        case .contactsDirectory:
            ContactsDirectorySheet(store: store)
        case .createGroupOrChannel(let mode):
            CreateGroupOrChannelSheet(store: store, initialMode: mode)
        case .chatFolderEditor(let editingFolderId):
            ChatFolderEditorSheet(store: store, editingFolderId: editingFolderId)
        case .forwardDestination(let messages):
            ForwardDestinationSheet(store: store, messagesToForward: messages)
        case .createPoll(let chatId):
            CreatePollSheet(store: store, chatId: chatId)
        case .createChecklist(let chatId):
            CreateChecklistSheet(store: store, chatId: chatId)
        case .blockAndPrivacy:
            BlockAndPrivacyBoxSheet(store: store)
        case .callsHistory:
            CallsHistoryPanelView(store: store)
        case .preSendMediaEditor(let payload):
            PreSendMediaEditorSheet(store: store, payload: payload)
        case .channelStatistics(let chatId):
            ChannelStatisticsSheet(store: store, chatId: chatId)
        case .chatHistoryExport(let chatId):
            ChatHistoryExportSheet(store: store, chatId: chatId)
        case .instantViewReader(let url):
            InstantViewReaderSheet(store: store, url: url)
        case .paymentsAndPassport(let tab):
            PaymentsAndPassportSheet(store: store, initialTab: tab)
        case .news:
            NewsPageView(store: store).frame(minWidth: 860, minHeight: 600)
        }
    }
}
