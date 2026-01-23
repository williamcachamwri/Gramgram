import Foundation

/// Multi-tier `tdesktop`-inspired local workspace snapshot (`~/Library/Application Support/Gramgram/cache/workspace-snapshot-v1.json`).
/// Stores ONLY real TDLib-sourced state (never mockups) so cold launches hydrate the full chat list, avatars, folders,
/// forum topics, and recent messages synchronously on Frame 0 (`<10ms`) while TDLib opens `td.binlog` in the background.
public struct WorkspaceCacheSnapshot: Codable, Sendable {
    public var schemaVersion: Int
    public var savedAt: Date
    public var currentUser: TelegramUserProfile?
    public var chatFolders: [ChatFolderItem]
    public var dialogs: [DialogSummary]
    public var forumTopicsByChatId: [Int64: [ForumTopicSummary]]
    public var selectedChatId: Int64?
    public var recentMessagesByChatId: [Int64: [ChatMessage]]
    public var localFilePathsById: [Int32: String]

    public init(
        schemaVersion: Int = 1,
        savedAt: Date = .now,
        currentUser: TelegramUserProfile?,
        chatFolders: [ChatFolderItem],
        dialogs: [DialogSummary],
        forumTopicsByChatId: [Int64: [ForumTopicSummary]],
        selectedChatId: Int64?,
        recentMessagesByChatId: [Int64: [ChatMessage]],
        localFilePathsById: [Int32: String]
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.currentUser = currentUser
        self.chatFolders = chatFolders
        self.dialogs = dialogs
        self.forumTopicsByChatId = forumTopicsByChatId
        self.selectedChatId = selectedChatId
        self.recentMessagesByChatId = recentMessagesByChatId
        self.localFilePathsById = localFilePathsById
    }
}

/// Manages Frame-0 synchronous workspace hydration and debounced off-`@MainActor` atomic snapshot persistence.
public enum GramgramDiskCache {
    public static func snapshotURL(forSlot slot: Int = 0) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport.appendingPathComponent("Gramgram/cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileName = (slot <= 0) ? "workspace-snapshot-v1.json" : "workspace-snapshot-slot-\(slot)-v1.json"
        return dir.appendingPathComponent(fileName)
    }


}
