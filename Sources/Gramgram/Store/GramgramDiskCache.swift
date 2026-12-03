import Foundation

/// Persisted reading position for a chat (`1:1 tdesktop` `_scrollTopState` — survives full app restarts even in `>10,000`-unread supergroups).
public struct PersistedChatReadingAnchor: Codable, Hashable, Sendable {
    public var anchorMessageId: Int64
    public var distFromBottom: Double
    public var updatedAt: Date

    public init(anchorMessageId: Int64, distFromBottom: Double, updatedAt: Date = .now) {
        self.anchorMessageId = anchorMessageId
        self.distFromBottom = distFromBottom
        self.updatedAt = updatedAt
    }
}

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
    public var readingAnchorsByChatId: [Int64: PersistedChatReadingAnchor]?

    public init(
        schemaVersion: Int = 1,
        savedAt: Date = .now,
        currentUser: TelegramUserProfile?,
        chatFolders: [ChatFolderItem],
        dialogs: [DialogSummary],
        forumTopicsByChatId: [Int64: [ForumTopicSummary]],
        selectedChatId: Int64?,
        recentMessagesByChatId: [Int64: [ChatMessage]],
        localFilePathsById: [Int32: String],
        readingAnchorsByChatId: [Int64: PersistedChatReadingAnchor]? = nil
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
        self.readingAnchorsByChatId = readingAnchorsByChatId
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

    public static var snapshotURL: URL {
        snapshotURL(forSlot: 0)
    }

    /// Loads the cached workspace snapshot synchronously on startup (`<10ms`) if available.
    public static func loadSynchronously(forSlot slot: Int = 0) -> WorkspaceCacheSnapshot? {
        let url = snapshotURL(forSlot: slot)
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              let decoded = try? JSONDecoder().decode(WorkspaceCacheSnapshot.self, from: data),
              decoded.schemaVersion == 1
        else {
            return nil
        }
        return decoded
    }

    /// Encodes and writes `snapshot` atomically on the concurrent thread pool completely off `@MainActor`.
    @concurrent
    public static func saveOffMainActor(_ snapshot: WorkspaceCacheSnapshot, slot: Int = 0) async {
        writeSynchronously(snapshot, slot: slot)
    }

    /// Flushes `snapshot` synchronously on `SIGTERM` or `NSApplication.willTerminateNotification`.
    public static func writeSynchronously(_ snapshot: WorkspaceCacheSnapshot, slot: Int = 0) {
        let url = snapshotURL(forSlot: slot)
        guard let encoded = try? JSONEncoder().encode(snapshot) else { return }
        try? encoded.write(to: url, options: [.atomic])
    }

    /// Removes the cached snapshot on explicit `logOut()` or invalidated session.
    public static func clear(slot: Int = 0) {
        try? FileManager.default.removeItem(at: snapshotURL(forSlot: slot))
    }
}
