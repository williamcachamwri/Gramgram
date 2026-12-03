import Foundation
import Observation

/// Per-file `@Observable` transfer slot isolating file download/upload progress to only the views rendering `fileId`.
/// Prevents global dictionary invalidation storms across unrelated chat and sidebar rows during heavy TDLib sync.
@MainActor
@Observable
public final class FileTransferSlot: Identifiable {
    public let fileId: Int32
    public internal(set) var localURL: URL?
    public internal(set) var state: TDFileTransferState

    public nonisolated var id: Int32 { fileId }

    public init(fileId: Int32, state: TDFileTransferState? = nil) {
        self.fileId = fileId
        let initial = state ?? TDFileTransferState(fileId: fileId)
        self.state = initial
        self.localURL = initial.localURL
    }

    internal func apply(_ next: TDFileTransferState) {
        let nextURL = next.localURL
        if localURL != nextURL {
            localURL = nextURL
        }
        let statusChanged = state.isDownloadingCompleted != next.isDownloadingCompleted
            || state.isDownloadingActive != next.isDownloadingActive
            || state.isUploadingCompleted != next.isUploadingCompleted
            || state.isUploadingActive != next.isUploadingActive
            || state.localPath != next.localPath
            || abs(state.downloadedPrefixSize - next.downloadedPrefixSize) >= 65_536
        let progressDelta = abs(state.progress - next.progress)
        if statusChanged || progressDelta >= 0.02 {
            state = next
        }
    }

    internal func resetLocalCache() {
        if localURL != nil {
            localURL = nil
        }
        if state.isDownloadingCompleted || state.isDownloadingActive || state.localPath != nil {
            var cleared = state
            cleared.localPath = nil
            cleared.downloadedSize = 0
            cleared.downloadedPrefixSize = 0
            cleared.isDownloadingActive = false
            cleared.isDownloadingCompleted = false
            state = cleared
        }
    }
}

/// Live download or upload progress state for a TDLib file (`updateFile`).
public struct TDFileTransferState: Identifiable, Hashable, Codable, Sendable {
    public var fileId: Int32
    public var expectedSize: Int64
    public var downloadedSize: Int64
    public var downloadedPrefixSize: Int64
    public var uploadedSize: Int64
    public var localPath: String?
    public var remoteId: String?
    public var isDownloadingActive: Bool
    public var isDownloadingCompleted: Bool
    public var isUploadingActive: Bool
    public var isUploadingCompleted: Bool

    public var id: Int32 { fileId }

    /// Local filesystem URL once TDLib has completed downloading or staging the file.
    public var localURL: URL? {
        guard isDownloadingCompleted,
              let localPath,
              localPath.isEmpty == false
        else {
            return nil
        }
        return URL(fileURLWithPath: localPath)
    }

    /// Partial or complete local file URL written by TDLib during progressive chunk streaming (`downloadFile(offset:limit:)`).
    public var partialLocalURL: URL? {
        guard let localPath, localPath.isEmpty == false else { return nil }
        return URL(fileURLWithPath: localPath)
    }

    /// Fractional download or upload progress in `0.0 ... 1.0`.
    public var progress: Double {
        if isDownloadingCompleted { return 1.0 }
        guard expectedSize > 0 else { return 0.0 }
        let activeBytes = isUploadingActive ? uploadedSize : downloadedSize
        return min(max(Double(activeBytes) / Double(expectedSize), 0.0), 1.0)
    }

    /// Creates a file transfer state value.
    public init(
        fileId: Int32,
        expectedSize: Int64 = 0,
        downloadedSize: Int64 = 0,
        downloadedPrefixSize: Int64 = 0,
        uploadedSize: Int64 = 0,
        localPath: String? = nil,
        remoteId: String? = nil,
        isDownloadingActive: Bool = false,
        isDownloadingCompleted: Bool = false,
        isUploadingActive: Bool = false,
        isUploadingCompleted: Bool = false
    ) {
        self.fileId = fileId
        self.expectedSize = expectedSize
        self.downloadedSize = downloadedSize
        self.downloadedPrefixSize = downloadedPrefixSize > 0 ? downloadedPrefixSize : downloadedSize
        self.uploadedSize = uploadedSize
        self.localPath = localPath
        self.remoteId = remoteId
        self.isDownloadingActive = isDownloadingActive
        self.isDownloadingCompleted = isDownloadingCompleted
        self.isUploadingActive = isUploadingActive
        self.isUploadingCompleted = isUploadingCompleted
    }
}

/// Ultra-compact blurred JPEG preview embedded inline in TDLib media objects (`minithumbnail`).
public struct MinithumbnailData: Hashable, Codable, Sendable {
    public var width: Int
    public var height: Int
    public var jpegData: Data

    /// Creates a minithumbnail preview value.
    public init(width: Int, height: Int, jpegData: Data) {
        self.width = width
        self.height = height
        self.jpegData = jpegData
    }
}

/// Single resolution variant inside a TDLib `photo`.
public struct PhotoSizeVariant: Hashable, Codable, Sendable {
    public var type: String
    public var fileId: Int32
    public var width: Int
    public var height: Int
    public var byteSize: Int64

    /// Creates a photo size variant.
    public init(type: String, fileId: Int32, width: Int, height: Int, byteSize: Int64) {
        self.type = type
        self.fileId = fileId
        self.width = width
        self.height = height
        self.byteSize = byteSize
    }
}

/// Photo attachment (`messagePhoto`) with progressive minithumbnail and multiple resolution variants.
public struct PhotoAttachment: Hashable, Codable, Sendable {
    public var sizes: [PhotoSizeVariant]
    public var minithumbnail: MinithumbnailData?
    public var hasSpoiler: Bool

    /// Highest-resolution variant suitable for full-size Lightbox inspection and original-resolution export (`'w'` `2560px`).
    public var bestDisplayVariant: PhotoSizeVariant? {
        sizes.max { ($0.width * $0.height) < ($1.width * $1.height) }
    }

    /// Optimal Retina chat-bubble & album variant (`1:1 tdesktop` `Data::PhotoSize::Large`: `'y'` `1280px` or `'x'` `800px`, ~80–140 KB).
    /// Streams up to 15x faster than `'w'` (`2560px`, ~2.5 MB) while delivering 2x+ Retina sharpness for `348pt` (`696px`) bubbles.
    public var bubbleDisplayVariant: PhotoSizeVariant? {
        if let yVariant = sizes.first(where: { $0.type == "y" }) {
            return yVariant
        }
        if let xVariant = sizes.first(where: { $0.type == "x" }) {
            return xVariant
        }
        let retinaBounded = sizes.filter { max($0.width, $0.height) <= 1440 && max($0.width, $0.height) >= 600 }
        if let bestBounded = retinaBounded.max(by: { ($0.width * $0.height) < ($1.width * $1.height) }) {
            return bestBounded
        }
        return bestDisplayVariant
    }

    /// Medium (`320px` `'m'`) or small (`100px` `'s'`) resolution variant suitable for instant progressive stage-1 preview.
    public var previewVariant: PhotoSizeVariant? {
        sizes.first { $0.type == "m" }
            ?? sizes.first { $0.type == "s" }
            ?? sizes.first { $0.type != bubbleDisplayVariant?.type }
    }

    /// Width-to-height aspect ratio clamped to sane desktop bounds.
    public var aspectRatio: Double {
        if let best = bestDisplayVariant, best.height > 0 {
            return min(max(Double(best.width) / Double(best.height), 0.35), 3.0)
        }
        if let mini = minithumbnail, mini.height > 0 {
            return min(max(Double(mini.width) / Double(mini.height), 0.35), 3.0)
        }
        return 1.33
    }

    /// Creates a photo attachment value.
    public init(sizes: [PhotoSizeVariant], minithumbnail: MinithumbnailData? = nil, hasSpoiler: Bool = false) {
        self.sizes = sizes
        self.minithumbnail = minithumbnail
        self.hasSpoiler = hasSpoiler
    }
}

/// Silent looping GIF or MPEG-4 animation (`messageAnimation` / saved animations).
public struct AnimationAttachment: Identifiable, Hashable, Codable, Sendable {
    public var fileId: Int32
    public var remoteFileId: String?
    public var fileName: String
    public var mimeType: String
    public var width: Int
    public var height: Int
    public var durationSeconds: Int
    public var byteSize: Int64
    public var thumbnailFileId: Int32?
    public var minithumbnail: MinithumbnailData?
    public var hasSpoiler: Bool

    public var id: Int32 { fileId }

    /// Indicates whether the animation uses MPEG-4 / QuickTime video frames suitable for `AVPlayerLooper`.
    public var isMPEG4Video: Bool {
        mimeType.localizedCaseInsensitiveContains("mp4")
            || fileName.lowercased().hasSuffix(".mp4")
    }

    /// Aspect ratio clamped to crisp chat display proportions.
    public var aspectRatio: Double {
        guard height > 0 else { return 1.33 }
        return min(max(Double(width) / Double(height), 0.4), 2.8)
    }

    /// Creates an animation attachment value.
    public init(
        fileId: Int32,
        remoteFileId: String? = nil,
        fileName: String,
        mimeType: String,
        width: Int,
        height: Int,
        durationSeconds: Int = 0,
        byteSize: Int64 = 0,
        thumbnailFileId: Int32? = nil,
        minithumbnail: MinithumbnailData? = nil,
        hasSpoiler: Bool = false
    ) {
        self.fileId = fileId
        self.remoteFileId = remoteFileId
        self.fileName = fileName
        self.mimeType = mimeType
        self.width = width
        self.height = height
        self.durationSeconds = durationSeconds
        self.byteSize = byteSize
        self.thumbnailFileId = thumbnailFileId
        self.minithumbnail = minithumbnail
        self.hasSpoiler = hasSpoiler
    }
}

/// Rendering format of a Telegram sticker (`StickerFormat`).
public enum StickerFormatKind: String, Hashable, Codable, Sendable {
    case webp
    case tgs
    case webm
}

/// Static, Lottie, or WebM video sticker item (`sticker` / `messageSticker` / `animatedEmoji`).
public struct StickerItem: Identifiable, Hashable, Codable, Sendable {
    public var stickerId: Int64
    public var setId: Int64
    public var fileId: Int32
    public var width: Int
    public var height: Int
    public var emoji: String
    public var format: StickerFormatKind
    public var thumbnailFileId: Int32?
    public var minithumbnail: MinithumbnailData?
    public var isAnimatedEmoji: Bool

    public var stickerFileId: Int32 { fileId }
    public var id: String { "\(setId)-\(fileId)-\(emoji)" }

    /// Creates a sticker item value.
    public init(
        stickerId: Int64 = 0,
        setId: Int64 = 0,
        fileId: Int32,
        width: Int,
        height: Int,
        emoji: String,
        format: StickerFormatKind = .webp,
        thumbnailFileId: Int32? = nil,
        minithumbnail: MinithumbnailData? = nil,
        isAnimatedEmoji: Bool = false
    ) {
        self.stickerId = stickerId
        self.setId = setId
        self.fileId = fileId
        self.width = width
        self.height = height
        self.emoji = emoji
        self.format = format
        self.thumbnailFileId = thumbnailFileId
        self.minithumbnail = minithumbnail
        self.isAnimatedEmoji = isAnimatedEmoji
    }
}

/// Metadata and stickers for an installed or trending Telegram sticker pack (`stickerSet` / `stickerSetInfo`).
public struct StickerSetSummary: Identifiable, Hashable, Codable, Sendable {
    public var id: Int64
    public var title: String
    public var name: String
    public var thumbnailFileId: Int32?
    public var isInstalled: Bool
    public var isOfficial: Bool
    public var count: Int
    public var stickers: [StickerItem]

    /// Creates a sticker set summary.
    public init(
        id: Int64,
        title: String,
        name: String,
        thumbnailFileId: Int32? = nil,
        isInstalled: Bool = false,
        isOfficial: Bool = false,
        count: Int = 0,
        stickers: [StickerItem] = []
    ) {
        self.id = id
        self.title = title
        self.name = name
        self.thumbnailFileId = thumbnailFileId
        self.isInstalled = isInstalled
        self.isOfficial = isOfficial
        self.count = count
        self.stickers = stickers
    }
}

/// Live `@gif` inline query animation result (`inlineQueryResultAnimation`) for Emoji-to-GIF and keyword GIF search.
public struct InlineGifResult: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var queryId: Int64
    public var title: String
    public var animation: AnimationAttachment?
    public var contentUrl: URL?
    public var previewUrl: URL?
    public var mimeType: String
    public var width: Int
    public var height: Int

    /// Creates an inline GIF result.
    public init(
        id: String,
        queryId: Int64,
        title: String = "",
        animation: AnimationAttachment? = nil,
        contentUrl: URL? = nil,
        previewUrl: URL? = nil,
        mimeType: String = "video/mp4",
        width: Int = 320,
        height: Int = 240
    ) {
        self.id = id
        self.queryId = queryId
        self.title = title
        self.animation = animation
        self.contentUrl = contentUrl
        self.previewUrl = previewUrl
        self.mimeType = mimeType
        self.width = width
        self.height = height
    }
}

/// Full video attachment (`messageVideo`).
public struct VideoAttachment: Hashable, Codable, Sendable {
    public var fileId: Int32
    public var fileName: String
    public var mimeType: String
    public var width: Int
    public var height: Int
    public var durationSeconds: Int
    public var byteSize: Int64
    public var supportsStreaming: Bool
    public var thumbnailFileId: Int32?
    public var minithumbnail: MinithumbnailData?
    public var hasSpoiler: Bool

    public var aspectRatio: Double {
        guard height > 0 else { return 16.0 / 9.0 }
        return min(max(Double(width) / Double(height), 0.4), 2.6)
    }

    public init(
        fileId: Int32,
        fileName: String,
        mimeType: String,
        width: Int,
        height: Int,
        durationSeconds: Int,
        byteSize: Int64,
        supportsStreaming: Bool = true,
        thumbnailFileId: Int32? = nil,
        minithumbnail: MinithumbnailData? = nil,
        hasSpoiler: Bool = false
    ) {
        self.fileId = fileId
        self.fileName = fileName
        self.mimeType = mimeType
        self.width = width
        self.height = height
        self.durationSeconds = durationSeconds
        self.byteSize = byteSize
        self.supportsStreaming = supportsStreaming
        self.thumbnailFileId = thumbnailFileId
        self.minithumbnail = minithumbnail
        self.hasSpoiler = hasSpoiler
    }
}

/// Circular instant video message (`messageVideoNote`).
public struct VideoNoteAttachment: Hashable, Codable, Sendable {
    public var fileId: Int32
    public var durationSeconds: Int
    public var length: Int
    public var byteSize: Int64
    public var thumbnailFileId: Int32?
    public var minithumbnail: MinithumbnailData?
    public var isViewed: Bool

    public init(
        fileId: Int32,
        durationSeconds: Int,
        length: Int = 240,
        byteSize: Int64 = 0,
        thumbnailFileId: Int32? = nil,
        minithumbnail: MinithumbnailData? = nil,
        isViewed: Bool = true
    ) {
        self.fileId = fileId
        self.durationSeconds = durationSeconds
        self.length = length
        self.byteSize = byteSize
        self.thumbnailFileId = thumbnailFileId
        self.minithumbnail = minithumbnail
        self.isViewed = isViewed
    }
}

/// Voice message (`messageVoiceNote`) with decoded 5-bit TDLib waveform samples (`0.0 ... 1.0`).
public struct VoiceNoteAttachment: Hashable, Codable, Sendable {
    public var fileId: Int32
    public var durationSeconds: Int
    public var waveform: [Double]
    public var mimeType: String
    public var byteSize: Int64
    public var isListened: Bool

    public init(
        fileId: Int32,
        durationSeconds: Int,
        waveform: [Double],
        mimeType: String = "audio/ogg",
        byteSize: Int64 = 0,
        isListened: Bool = true
    ) {
        self.fileId = fileId
        self.durationSeconds = durationSeconds
        self.waveform = waveform
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.isListened = isListened
    }
}

/// Music or audio file (`messageAudio`).
public struct AudioAttachment: Hashable, Codable, Sendable {
    public var fileId: Int32
    public var title: String
    public var performer: String
    public var fileName: String
    public var mimeType: String
    public var durationSeconds: Int
    public var byteSize: Int64
    public var albumCoverThumbnailFileId: Int32?

    public init(
        fileId: Int32,
        title: String,
        performer: String,
        fileName: String,
        mimeType: String,
        durationSeconds: Int,
        byteSize: Int64,
        albumCoverThumbnailFileId: Int32? = nil
    ) {
        self.fileId = fileId
        self.title = title
        self.performer = performer
        self.fileName = fileName
        self.mimeType = mimeType
        self.durationSeconds = durationSeconds
        self.byteSize = byteSize
        self.albumCoverThumbnailFileId = albumCoverThumbnailFileId
    }
}

/// Generic file document (`messageDocument`).
public struct DocumentAttachment: Hashable, Codable, Sendable {
    public var fileId: Int32
    public var fileName: String
    public var mimeType: String
    public var byteSize: Int64
    public var thumbnailFileId: Int32?
    public var minithumbnail: MinithumbnailData?

    /// Locale-formatted byte count string (e.g. `"2.4 MB"`).
    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: max(byteSize, 0), countStyle: .file)
    }

    /// Uppercased file extension badge (e.g. `"PDF"`, `"ZIP"`).
    public var extensionBadge: String {
        let ext = URL(fileURLWithPath: fileName).pathExtension.uppercased()
        return ext.isEmpty ? "FILE" : String(ext.prefix(5))
    }

    public init(
        fileId: Int32,
        fileName: String,
        mimeType: String,
        byteSize: Int64,
        thumbnailFileId: Int32? = nil,
        minithumbnail: MinithumbnailData? = nil
    ) {
        self.fileId = fileId
        self.fileName = fileName
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.thumbnailFileId = thumbnailFileId
        self.minithumbnail = minithumbnail
    }
}

/// Interactive option inside a Telegram poll (`pollOption`).
public struct PollOptionItem: Identifiable, Hashable, Codable, Sendable {
    public var index: Int
    public var text: FormattedTextContent
    public var voterCount: Int
    public var votePercentage: Int
    public var isChosen: Bool
    public var isBeingChosen: Bool

    public var id: Int { index }

    public init(
        index: Int,
        text: FormattedTextContent,
        voterCount: Int = 0,
        votePercentage: Int = 0,
        isChosen: Bool = false,
        isBeingChosen: Bool = false
    ) {
        self.index = index
        self.text = text
        self.voterCount = voterCount
        self.votePercentage = votePercentage
        self.isChosen = isChosen
        self.isBeingChosen = isBeingChosen
    }
}

/// Interactive Telegram poll (`messagePoll`).
public struct PollAttachment: Hashable, Codable, Sendable {
    public var pollId: Int64
    public var question: FormattedTextContent
    public var options: [PollOptionItem]
    public var totalVoterCount: Int
    public var isAnonymous: Bool
    public var allowsMultipleAnswers: Bool
    public var isQuiz: Bool
    public var correctOptionIndex: Int?
    public var explanation: FormattedTextContent?
    public var isClosed: Bool
    public var openPeriodSeconds: Int32
    public var closeDateUnix: Int64

    public init(
        pollId: Int64,
        question: FormattedTextContent,
        options: [PollOptionItem],
        totalVoterCount: Int = 0,
        isAnonymous: Bool = true,
        allowsMultipleAnswers: Bool = false,
        isQuiz: Bool = false,
        correctOptionIndex: Int? = nil,
        explanation: FormattedTextContent? = nil,
        isClosed: Bool = false,
        openPeriodSeconds: Int32 = 0,
        closeDateUnix: Int64 = 0
    ) {
        self.pollId = pollId
        self.question = question
        self.options = options
        self.totalVoterCount = totalVoterCount
        self.isAnonymous = isAnonymous
        self.allowsMultipleAnswers = allowsMultipleAnswers
        self.isQuiz = isQuiz
        self.correctOptionIndex = correctOptionIndex
        self.explanation = explanation
        self.isClosed = isClosed
        self.openPeriodSeconds = openPeriodSeconds
        self.closeDateUnix = closeDateUnix
    }
}

/// Rich link preview card (`linkPreview` / `webPage`).
public struct WebPagePreview: Hashable, Codable, Sendable {
    public var url: String
    public var displayUrl: String
    public var siteName: String
    public var author: String
    public var title: String
    public var summary: String
    public var photo: PhotoAttachment?
    public var hasLargeMedia: Bool
    public var instantViewVersion: Int

    public init(
        url: String,
        displayUrl: String,
        siteName: String,
        author: String = "",
        title: String,
        summary: String,
        photo: PhotoAttachment? = nil,
        hasLargeMedia: Bool = true,
        instantViewVersion: Int = 0
    ) {
        self.url = url
        self.displayUrl = displayUrl
        self.siteName = siteName
        self.author = author
        self.title = title
        self.summary = summary
        self.photo = photo
        self.hasLargeMedia = hasLargeMedia
        self.instantViewVersion = instantViewVersion
    }
}

/// Telegram Giveaway or Giveaway Winners card (`messageGiveaway` / `messageGiveawayWinners`, `history_view_giveaway.cpp`).
public struct GiveawayAttachment: Hashable, Codable, Sendable {
    public var prizeSummary: String
    public var winnerCount: Int
    public var monthCount: Int
    public var starCount: Int64
    public var boostedChatIds: [Int64]
    public var winnersSelectionDate: Date
    public var onlyNewSubscribers: Bool
    public var isCompletedWinnersCard: Bool
    public var winnerUserIds: [Int64]
    public var unclaimedPrizeCount: Int

    public init(
        prizeSummary: String,
        winnerCount: Int,
        monthCount: Int = 0,
        starCount: Int64 = 0,
        boostedChatIds: [Int64] = [],
        winnersSelectionDate: Date = .now,
        onlyNewSubscribers: Bool = false,
        isCompletedWinnersCard: Bool = false,
        winnerUserIds: [Int64] = [],
        unclaimedPrizeCount: Int = 0
    ) {
        self.prizeSummary = prizeSummary
        self.winnerCount = max(1, winnerCount)
        self.monthCount = monthCount
        self.starCount = starCount
        self.boostedChatIds = boostedChatIds
        self.winnersSelectionDate = winnersSelectionDate
        self.onlyNewSubscribers = onlyNewSubscribers
        self.isCompletedWinnersCard = isCompletedWinnersCard
        self.winnerUserIds = winnerUserIds
        self.unclaimedPrizeCount = unclaimedPrizeCount
    }
}

/// Telegram Star Gift, Collectible Upgraded Gift, Gifted Premium, or Gift Code card (`history_view_gift.cpp`).
public struct TelegramGiftAttachment: Hashable, Codable, Sendable {
    public var kindTitle: String
    public var subtitle: String
    public var caption: FormattedTextContent
    public var starCount: Int64
    public var monthCount: Int
    public var sticker: StickerItem?
    public var giftCodeSlug: String?
    public var isUpgradedCollectible: Bool

    public init(
        kindTitle: String,
        subtitle: String,
        caption: FormattedTextContent = .empty,
        starCount: Int64 = 0,
        monthCount: Int = 0,
        sticker: StickerItem? = nil,
        giftCodeSlug: String? = nil,
        isUpgradedCollectible: Bool = false
    ) {
        self.kindTitle = kindTitle
        self.subtitle = subtitle
        self.caption = caption
        self.starCount = starCount
        self.monthCount = monthCount
        self.sticker = sticker
        self.giftCodeSlug = giftCodeSlug
        self.isUpgradedCollectible = isUpgradedCollectible
    }
}

/// Single task inside a Telegram Checklist / Todo List (`checklistTask`, `history_view_todo_list.cpp`).
public struct ChecklistTodoItem: Identifiable, Hashable, Codable, Sendable {
    public var id: Int32
    public var text: FormattedTextContent
    public var isCompleted: Bool

    public init(id: Int32, text: FormattedTextContent, isCompleted: Bool = false) {
        self.id = id
        self.text = text
        self.isCompleted = isCompleted
    }
}

/// Interactive Telegram Checklist / Todo List (`messageChecklist`, `history_view_todo_list.cpp`).
public struct ChecklistAttachment: Hashable, Codable, Sendable {
    public var title: FormattedTextContent
    public var items: [ChecklistTodoItem]
    public var othersCanMarkTasksAsDone: Bool

    public init(
        title: FormattedTextContent,
        items: [ChecklistTodoItem],
        othersCanMarkTasksAsDone: Bool = true
    ) {
        self.title = title
        self.items = items
        self.othersCanMarkTasksAsDone = othersCanMarkTasksAsDone
    }
}
