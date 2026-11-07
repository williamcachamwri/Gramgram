import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Native macOS Tahoe Liquid Glass port of `tdesktop/Telegram/SourceFiles/export/` (`export_settings.h`, `export_output_html.cpp`, `export_output_json.cpp`).
///
/// Exports real chronological TDLib messages from the selected conversation (`store.fetchMessagesForExport(chatId:limit:)`)
/// to `.html`, `.json`, or `.md` archives via `NSSavePanel`.
public struct ChatHistoryExportSheet: View {
    private static let fetchLimitChoices: [Int] = [100, 250, 500, 1000]

    @Bindable public var store: GramgramStore
    public let chatId: Int64?

    @Environment(\.dismiss) private var dismiss

    @State private var options = ChatExportOptions()
    @State private var fetchLimit: Int = 250
    @State private var restrictDateRange: Bool = false
    @State private var startDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var endDate: Date = .now
    @State private var fetchedMessages: [ChatMessage] = []
    @State private var isFetchingHistory: Bool = false
    @State private var isWritingArchive: Bool = false
    @State private var exportedFileURL: URL?
    @State private var errorMessage: String?

    public init(store: GramgramStore, chatId: Int64? = nil) {
        self.store = store
        self.chatId = chatId
    }

    private var resolvedChatId: Int64? {
        chatId ?? store.selectedChatId
    }

    private var resolvedDialog: DialogSummary? {
        guard let id = resolvedChatId else { return nil }
        return store.dialogsById[id]
    }

    private var effectiveOptions: ChatExportOptions {

}
}
