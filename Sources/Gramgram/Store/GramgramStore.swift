import AppKit
import Foundation
import Observation

/// Central `@MainActor` observable store powered 100% by real Telegram TDLib 1.8 (`TDLibEngine`). Uses and
/// off-MainActor JSON decoding, 32ms coalesced update batches, `@ObservationIgnored` backing maps.
@MainActor
@Observable
public final class GramgramStore {
    // MARK: - Authentication & Network State

    public internal(set) var authState: AuthState = .connecting
    public internal(set) var connectionState: TDLibConnectionState = .connecting
    public internal(set) var hasAuthorizedSession: Bool = false
    public var authErrorMessage: String?
    public internal(set) var isAuthBusy: Bool = false
    public internal(set) var canResendAuthCode: Bool = false
    public internal(set) var nextAuthCodeTypeSummary: String?
    public var prefersQrLoginOnWaitPhone: Bool = true
    public internal(set) var apiCredentials: TelegramAPICredentials
    public internal(set) var proxySettings: TelegramProxySettings
    public internal(set) var countries: [CountryCallingCode] = CountryCallingCode.defaultCatalog

    /// Indicates whether the root window should render `MainWorkspaceWindowView` immediately on Frame 0 (never
    /// flashing the QR login view during TDLib's ~200ms `.connecting` / `.waitTdlibParameters` startup).
    public var shouldPresentWorkspaceImmediately: Bool {
        authState.isReady || (hasAuthorizedSession && !authState.isExplicitlyAwaitingLogin)
    }

    // MARK: - Identity, Peers & Folders

    public internal(set) var currentUser: TelegramUserProfile?
    @ObservationIgnored public internal(set) var usersById: [Int64: TelegramUserProfile] = [:]
    public internal(set) var chatFolders: [ChatFolderItem] = []
    public var selectedChatList: ChatListSelection = .main {
        didSet {
            guard oldValue != selectedChatList else { return }
            rebuildFilteredDialogs()
            Task { await loadChatsExhaustively(for: selectedChatList) }
        }
    }
    public var sidebarQuickFilter: SidebarQuickFilter = .all {
        didSet {
            guard oldValue != sidebarQuickFilter else { return }
            rebuildFilteredDialogs()
        }
    }

    // MARK: - Conversations, Stored Badge Counts & Selection State

    @ObservationIgnored public internal(set) var dialogsById: [Int64: DialogSummary] = [:]
    public internal(set) var dialogs: [DialogSummary] = []
    public internal(set) var filteredDialogs: [DialogSummary] = []
    public internal(set) var archivedDialogs: [DialogSummary] = []
    public internal(set) var publicSearchDialogs: [DialogSummary] = []
    public internal(set) var totalUnreadCount: Int = 0
    public internal(set) var archivedUnreadCount: Int = 0

    public var selectedChatId: Int64? {
        didSet {
            guard oldValue != selectedChatId else { return }
            handleChatSelectionChange(from: oldValue, to: selectedChatId)
        }
    }
    public var searchQuery: String = "" {
        didSet {
            guard oldValue != searchQuery else { return }
            rebuildFilteredDialogs()
            scheduleUnifiedSidebarSearch(for: searchQuery)
        }
    }

    // MARK: - Inline Apple Messages "New Message" ("To:") & C++ tdesktop Scoped Search State

    public var isComposingNewMessage: Bool = false
    public var newMessageRecipientQuery: String = "" {
        didSet {
            guard oldValue != newMessageRecipientQuery else { return }
            scheduleNewMessageRecipientLookup(for: newMessageRecipientQuery)
        }
    }
    public var newMessageLockedRecipient: NewMessageRecipientCandidate?
    public internal(set) var newMessageRemoteCandidates: [NewMessageRecipientCandidate] = []
    @ObservationIgnored internal var newMessageLookupTask: Task<Void, Never>?

    public var sidebarSearchScope: SidebarMessageSearchScope = .allConversations {
        didSet {
            guard oldValue != sidebarSearchScope else { return }
            handleSidebarSearchScopeChanged()
        }
    }
    public var sidebarSearchSenderFilter: MessageSearchSenderOption? {
        didSet {
            guard oldValue != sidebarSearchSenderFilter else { return }
            scheduleUnifiedSidebarSearch(for: searchQuery, immediate: true)
        }
    }
    public internal(set) var sidebarSearchAvailableSenders: [MessageSearchSenderOption] = []
    public internal(set) var sidebarMessageSearchResults: [SidebarSearchedMessageItem] = []
    public internal(set) var sidebarMessageSearchTotalCount: Int = 0
    public internal(set) var isSidebarSearchingMessages: Bool = false
    public internal(set) var isLoadingMoreSidebarSearchMessages: Bool = false
    public internal(set) var hasMoreSidebarSearchMessages: Bool = false
    public var selectedSidebarSearchResultID: String?
    public var sidebarSearchFocusTrigger: Int = 0
    @ObservationIgnored internal var sidebarMessageSearchTask: Task<Void, Never>?
    @ObservationIgnored internal var sidebarSearchGeneration: UInt64 = 0
    @ObservationIgnored internal var sidebarSearchNextFromMessageId: Int64 = 0
    @ObservationIgnored internal var sidebarSearchNextGlobalOffset: String = ""
    @ObservationIgnored internal var sidebarSearchStartCache: [String: CachedMessageSearchPage] = [:]
    @ObservationIgnored internal var sidebarSearchStartCacheOrder: [String] = []

    // MARK: - Active Conversation Messages, Search & Inspector State

    @ObservationIgnored internal var messagesByChatId: [Int64: [ChatMessage]] = [:]
    public internal(set) var activeMessages: [ChatMessage] = []
    public internal(set) var activeMessagesVersion: UInt64 = 0
    @ObservationIgnored internal var willPrependActiveChatHistory: (@MainActor () -> Void)?
    @ObservationIgnored internal var lastViewedMaxMessageIdByChatId: [Int64: Int64] = [:]
    public internal(set) var pinnedMessagesInActiveDialog: [ChatMessage] = []
    public internal(set) var isLoadingOlderMessages: Bool = false
    @ObservationIgnored public internal(set) var canLoadOlderMessagesByChatId: [Int64: Bool] = [:]
    public internal(set) var canLoadOlderMessages: Bool = true
    public internal(set) var activeChatScrollGeneration: Int = 0
    public internal(set) var outgoingSendScrollTrigger: Int = 0
    public internal(set) var historyPrependGeneration: Int = 0
    public internal(set) var activeChatOpenedLastReadInboxId: Int64 = 0
    public internal(set) var activeChatOpenedUnreadCount: Int = 0
    public internal(set) var isInitialHistorySettled: Bool = false
    public internal(set) var forumTopicsByChatId: [Int64: [ForumTopicSummary]] = [:]
    public internal(set) var activeForumTopics: [ForumTopicSummary] = []
    public internal(set) var selectedForumTopicId: Int64?
    @ObservationIgnored internal var forumTopicMessagesByKey: [String: [ChatMessage]] = [:]
    @ObservationIgnored internal var canLoadOlderForumTopicByKey: [String: Bool] = [:]
    @ObservationIgnored internal var activeForumTopicLoadTask: Task<Void, Never>?
    @ObservationIgnored internal var inFlightForumTopicChatIds: Set<Int64> = []
    @ObservationIgnored internal var loadedForumTopicChatIds: Set<Int64> = []
    @ObservationIgnored internal var recentlyOpenedChatOrder: [Int64] = []
    @ObservationIgnored internal var nextOptimisticMessageId: Int64 = -1_000
    @ObservationIgnored internal var diskCacheDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var sigtermSource: (any DispatchSourceSignal)?
    @ObservationIgnored internal var deferredScrollUpdates: [TDJSON] = []
    @ObservationIgnored internal var pendingDialogsRebuildAfterScroll: Bool = false
    @ObservationIgnored internal var postScrollFlushTask: Task<Void, Never>?
    @ObservationIgnored internal var isOutgoingSendQuietWindowActive: Bool = false
    @ObservationIgnored internal var outgoingSendQuietTask: Task<Void, Never>?

    internal func armOutgoingSendQuietWindow() {
        isOutgoingSendQuietWindowActive = true
        outgoingSendQuietTask?.cancel()
        outgoingSendQuietTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled, let self else { return }
            self.isOutgoingSendQuietWindowActive = false
            if self.pendingDialogsRebuildAfterScroll && !self.isUserLiveScrolling {
                self.pendingDialogsRebuildAfterScroll = false
                self.rebuildFilteredDialogs()
                self.scheduleDiskCacheSave()
            }
        }
    }

    /// Set by `ChatScrollCoordinatorRepresentable` during active `NSScrollView` live scrolling. Marked so view
    /// `@ObservationIgnored` toggling scroll phase never triggers SwiftUI invalidations.
    @ObservationIgnored public var isUserLiveScrolling: Bool = false {
        didSet {
            guard oldValue != isUserLiveScrolling else { return }
            handleLiveScrollingStateChange(isScrolling: isUserLiveScrolling)
        }
    }

    public var inChatSearchQuery: String = ""
    public var isInChatSearchVisible: Bool = false
    public internal(set) var inChatSearchResults: [ChatMessage] = []
    public var inChatSearchSelectedIndex: Int = 0
    public internal(set) var inChatSearchTotalCount: Int = 0
    public internal(set) var inChatSearchHasMore: Bool = false
    @ObservationIgnored internal var inChatSearchCacheByKey: [String: (items: [ChatMessage], total: Int, hasMore: Bool)] = [:]
    public var highlightedMessageId: Int64?
    public internal(set) var jumpScrollTrigger: Int = 0
    public internal(set) var isJumpTargetFarTeleport: Bool = false
    @ObservationIgnored internal var pendingInitialJumpMessageId: Int64? = nil
    public internal(set) var detachedSliceChatIds: Set<Int64> = []
    public internal(set) var replyReturnStackByChatId: [Int64: [Int64]] = [:]
    public var isInspectorVisible: Bool = false
    public var isQuickSwitcherPresented: Bool = false
    public var isNewMessageSheetPresented: Bool = false
    public var isMyProfilePresented: Bool = false {
        didSet {
            if isMyProfilePresented && oldValue == false {
                Task { await refreshMyFullProfile() }
            }
        }
    }

    /// Resolved local filesystem URL for `currentUser`'s avatar photo (`FileTransferSlot`-observed for live updates).
    public var currentUserAvatarURL: URL? {
        fileURL(for: currentUser?.avatarFileId)
    }
    public internal(set) var activePeerFullInfo: PeerFullInfo?
    public internal(set) var sharedMediaByFilter: [SharedMediaFilter: [ChatMessage]] = [:]
    public internal(set) var isLoadingSharedMedia: Bool = false
    public internal(set) var activeChatTypingSubtitle: String?
    public internal(set) var activeReplyKeyboard: ReplyKeyboardMarkup?
    public var isReplyKeyboardExpanded: Bool = false

    // MARK: - Composer, Reply, Edit & Forward State

    public var composerText: String = ""
    public var composerSendWithSpoiler: Bool = false
    public var activeReplyTarget: ReplyPreview?
    public var editingMessageId: Int64?
    public var forwardingMessages: [ChatMessage] = []
    public var isForwardSheetPresented: Bool = false
    public var isSelectingMessages: Bool = false
    public var selectedMessageIds: Set<Int64> = []
    public internal(set) var deletingMessageIds: Set<Int64> = []
    public internal(set) var recentlySentRenderIds: Set<Int64> = []
    public var activePinnedCycleOffset: Int = 0
    public var activeMediaLightboxMessage: ChatMessage?
    public var activeWebAppSession: ActiveWebAppSession?
    public var activeNativeAlert: TelegramNativeAlert?
    public var activeToast: GramgramToast?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    public var statusBannerMessage: String?
    public var lastErrorMessage: String?

    // MARK: - Decoupled Per-File Transfer Slots & Emoji / GIF / Sticker State

    @ObservationIgnored private var fileSlotsById: [Int32: FileTransferSlot] = [:]
    @ObservationIgnored private var fileSlotAccessOrder: [Int32] = []
    @ObservationIgnored public internal(set) var fileStates: [Int32: TDFileTransferState] = [:]
    @ObservationIgnored public internal(set) var localFileURLs: [Int32: URL] = [:]
    @ObservationIgnored internal var requestedDownloadFileIds: Set<Int32> = []
    @ObservationIgnored internal var avatarChatIdsByFileId: [Int32: Set<Int64>] = [:]

    public internal(set) var recentlyUsedEmojis: [String] = []
    public internal(set) var customEmojiStickers: [Int64: StickerItem] = [:]
    public internal(set) var customEmojiRenderVersion: Int = 0
    @ObservationIgnored internal var pendingCustomEmojiIds: Set<Int64> = []
    @ObservationIgnored internal var inFlightCustomEmojiIds: Set<Int64> = []
    @ObservationIgnored internal var customEmojiCoalesceTask: Task<Void, Never>?
    @ObservationIgnored internal var customEmojiVersionBumpTask: Task<Void, Never>?
    @ObservationIgnored internal var customEmojiFileIds: Set<Int32> = []
    public internal(set) var savedAnimations: [AnimationAttachment] = []
    public internal(set) var inlineGifResults: [InlineGifResult] = []
    public internal(set) var isSearchingInlineGifs: Bool = false
    @ObservationIgnored internal var cachedGifBotUserId: Int64?
    public internal(set) var installedStickerSets: [StickerSetSummary] = []
    public internal(set) var trendingStickerSets: [StickerSetSummary] = []
    public internal(set) var recentStickers: [StickerItem] = []
    public internal(set) var favoriteStickers: [StickerItem] = []
    public var previewingStickerSetId: Int64?

    // MARK: - Stories , General Inline Bots , Gifts & Business , Admin & Media Utilities

    public internal(set) var storyRings: [StoryPeerRingSummary] = []
    public internal(set) var greetingStickers: [StickerItem] = []
    public var activeStoryViewerPeerId: Int64?
    public var activeStoryViewerInitialStoryId: Int32?
    @ObservationIgnored internal var inFlightReplyHydrations: Set<String> = []
    @ObservationIgnored internal var cachedStoriesByCompositeKey: [String: TelegramStoryItem] = [:]
    public var isPostStorySheetPresented: Bool = false
    public internal(set) var storyPostCelebrationTick: Int = 0
    public internal(set) var activeStoryUploadFileId: Int32? = nil
    @ObservationIgnored internal var pendingStoryPostContinuations: [String: CheckedContinuation<TelegramStoryItem, Error>] = [:]

    // Bot, Group, Supergroup & Channel Management + Invite/Public Join Preview Sheets
    public var manageBotTargetUserId: Int64?
    public var addBotToGroupTargetUserId: Int64?
    public var shareBotLinkTarget: ShareBotLinkTarget?
    public var reportTargetChatId: Int64?
    public var activeJoinChatPreview: PendingJoinChatPreviewInfo?
    public var managePeerChatTarget: ManagePeerChatTarget?
    public var activeCommentsChannelPost: ChatMessage?
    public var pollVotersTarget: PollVotersTarget?
    public var pendingFolderInvite: FolderInvitePreview?
    public internal(set) var liveGroupCallInfoById: [Int32: LiveGroupCallInfo] = [:]
    public internal(set) var liveGroupCallParticipantsById: [Int32: [LiveGroupCallParticipant]] = [:]
    public internal(set) var sendAsOptionsByChatId: [Int64: [SendAsOption]] = [:]
    public internal(set) var selectedSendAsKeyByChatId: [Int64: String] = [:]
    /// Channels in "Silent Broadcast" mode: every post is delivered without notification.
    public internal(set) var silentSendChatIds: Set<Int64> = [] {
        didSet {
            guard oldValue != silentSendChatIds else { return }
            UserDefaults.standard.set(Array(silentSendChatIds), forKey: silentSendDefaultsKey)
            let ids = silentSendChatIds
            Task { await engine.setSilentChatIds(ids) }
        }
    }
    public internal(set) var silentOnceArmedChatId: Int64?
    public internal(set) var chatActionBarByChatId: [Int64: ChatActionBarKind] = [:]
    public internal(set) var activeCommentsThreadMessages: [ChatMessage] = []
    public internal(set) var activeCommentsMessagesVersion: UInt64 = 0
    public internal(set) var isCommentsThreadLoading: Bool = false
    public internal(set) var canLoadOlderCommentsThread: Bool = false
    public internal(set) var isLoadingOlderCommentsThread: Bool = false
    public var activeCommentsReplyTarget: ReplyPreview? = nil
    @ObservationIgnored internal var cachedThreadCommentsByKey: [String: [ChatMessage]] = [:]
    @ObservationIgnored internal var activeDiscussionThreadTarget: (channelChatId: Int64, channelPostId: Int64, discussionChatId: Int64, threadId: Int64)?
    public var scheduledMessagesSheetChatId: Int64?
    public var forumTopicEditorChatId: Int64?
    public var editingForumTopic: ForumTopicSummary?
    public var activeGroupVoiceChatId: Int64?
    @ObservationIgnored internal var secretChatsById: [Int32: TDJSON] = [:]
    @ObservationIgnored internal var pendingSecretChatOutboxByChatId: [Int64: [PendingSecretChatOutboxItem]] = [:]
    @ObservationIgnored internal var requestedSecretChatMaterializations: Set<Int32> = []
    public internal(set) var recentlyReceivedRenderIds: Set<Int64> = []
    public internal(set) var slowModeExpiresAtByChatId: [Int64: Date] = [:]

    public internal(set) var composerInlineBotSession: ComposerInlineBotSession?
    public internal(set) var isQueryingComposerInlineBot: Bool = false
    @ObservationIgnored internal var cachedInlineBotUserIdsByHandle: [String: Int64] = [:]

    public internal(set) var activeRichPeerExtras: ActiveRichPeerExtras?
    public internal(set) var ownedStarCount: Int64 = 0
    public var sendGiftTargetUserId: Int64?
    public var inspectedReceivedGift: ReceivedPeerGiftItem?
    /// Invoice waiting in the checkout sheet.
    public var pendingCheckout: InvoiceCheckoutRequest?
    public var adminEventLogChatId: Int64?
    public var inspectedPeerUserId: Int64?
    public internal(set) var recentSearchPeerChatIds: [Int64] = []
    public internal(set) var recentSearchQueries: [String] = []
    public internal(set) var pinnedDialogIdsInActiveList: [Int64] = []

    public internal(set) var savedMessagesTags: [SavedMessagesReactionTag] = []
    public var selectedSavedMessagesTagEmoji: String? {
        didSet {
            guard oldValue != selectedSavedMessagesTagEmoji else { return }
            Task { await applySavedMessagesTagFilter() }
        }
    }

    public internal(set) var savedMessagesTopics: [SavedMessagesTopicItem] = []
    public var selectedSavedMessagesTopicId: Int64? {
        didSet {
            guard oldValue != selectedSavedMessagesTopicId else { return }
            Task { await applySavedMessagesTagFilter() }
        }
    }

    public internal(set) var translatedTextByMessageId: [Int64: String] = [:]
    public internal(set) var translatingMessageIds: Set<Int64> = []
    public var autoTranslateEnabledChatIds: Set<Int64> = []
    public var dismissedTranslateBarChatIds: Set<Int64> = []
    public internal(set) var speechTranscriptByMessageId: [Int64: String] = [:]
    public internal(set) var transcribingMessageIds: Set<Int64> = []
    public var perChatBackdropTintByChatId: [Int64: PeerColorSlot] = [:]
    public var composerLinkPreview: ComposerLinkPreviewState? = nil
    public var composerRecordVideoNoteMode: Bool = false
    public var activeCelebrationEffectBurst: (id: UUID, emoji: String, date: Date)? = nil

    // MARK: - Settings, Contacts, Calls, Privacy & Diagnostics State

    public internal(set) var backendReport: TDesktopIntegrityReport
    public internal(set) var activeSessions: [ActiveSessionInfo] = []
    public internal(set) var storageStatistics: StorageStatisticsSummary = .zero
    public internal(set) var contacts: [TelegramUserProfile] = []
    /// Business quick-reply shortcuts (`/name`), fed by `updateQuickReplyShortcut` updates.
    public internal(set) var quickReplyShortcuts: [QuickReplyShortcut] = []
    public internal(set) var blockedSenders: [BlockedSenderEntry] = []
    public internal(set) var callHistory: [CallHistoryEntry] = []
    public internal(set) var activeCall: ActiveCallSession?

    // MARK: - Persisted Appearance & Desktop Preferences

    public var useAtmosphericCanvas: Bool {
        didSet { UserDefaults.standard.set(useAtmosphericCanvas, forKey: "gramgram.pref.atmosphericCanvas") }
    }
    public var sendWithReturnKey: Bool {
        didSet { UserDefaults.standard.set(sendWithReturnKey, forKey: "gramgram.pref.sendWithReturn") }
    }
    public var showCompactTimestamps: Bool {
        didSet { UserDefaults.standard.set(showCompactTimestamps, forKey: "gramgram.pref.compactTimestamps") }
    }
    public var soundEffectsEnabled: Bool {
        didSet { UserDefaults.standard.set(soundEffectsEnabled, forKey: "gramgram.pref.soundEffects") }
    }

    // MARK: - Engine & Internal Tasks

    public let accountSlot: Int
    public let engine: TDLibEngine
    internal let diagnosticsClient: TDesktopDiagnosticsClient
    internal let tdlibRootDirectory: URL
    internal var hasAuthorizedSessionKey: String {
        accountSlot <= 0 ? "gramgram.hasAuthorizedSession" : "gramgram.hasAuthorizedSession.slot.\(accountSlot)"
    }
    private var updateLoopTask: Task<Void, Never>?
    @ObservationIgnored internal var activeChatSelectionTask: Task<Void, Never>?
    @ObservationIgnored internal var searchDebounceTask: Task<Void, Never>?
    @ObservationIgnored internal var actionResetTasks: [Int64: Task<Void, Never>] = [:]
    @ObservationIgnored internal var supergroupsById: [Int64: TDJSON] = [:]
    @ObservationIgnored internal var basicGroupsById: [Int64: TDJSON] = [:]
    @ObservationIgnored internal var chatIdsByPeerUserId: [Int64: Set<Int64>] = [:]
    @ObservationIgnored internal var chatIdBySupergroupId: [Int64: Int64] = [:]
    @ObservationIgnored internal var chatIdByBasicGroupId: [Int64: Int64] = [:]
    @ObservationIgnored internal var storyRingByChatId: [Int64: StoryPeerRingSummary] = [:]
    @ObservationIgnored internal var pendingPositionsByChatId: [Int64: [ChatListPositionEntry]] = [:]
    @ObservationIgnored internal var hasLoadedAllChats: Set<ChatListSelection> = []
    @ObservationIgnored internal var inFlightChatLoads: Set<ChatListSelection> = []
    @ObservationIgnored internal var requestedGroupMaterializations: Set<String> = []
    @ObservationIgnored internal var inFlightMissingChatFetches: Set<Int64> = []
    @ObservationIgnored internal var replyKeyboardsByChatId: [Int64: ReplyKeyboardMarkup] = [:]
    @ObservationIgnored internal var replyMarkupMessageIdByChatId: [Int64: Int64] = [:]
    @ObservationIgnored internal var chatBaseCanSendByChatId: [Int64: Bool] = [:]
    @ObservationIgnored internal var chatPermissionsByChatId: [Int64: TDJSON] = [:]
    @ObservationIgnored internal var chatHasProtectedContentByChatId: [Int64: Bool] = [:]
    @ObservationIgnored internal var chatAdminsByChatId: [Int64: [Int64: (title: String, kind: SenderRoleBadgeKind)]] = [:]
    @ObservationIgnored internal var serverMainUnreadMessages: Int = 0
    @ObservationIgnored internal var serverMainUnmutedUnreadMessages: Int = 0
    @ObservationIgnored public var readingAnchorsByChatId: [Int64: PersistedChatReadingAnchor] = [:]
    public internal(set) var silentRestoreAnchorMessageId: Int64?
    public internal(set) var silentRestoreAnchorTrigger: Int = 0
    @ObservationIgnored internal var messageThreadTargets: [String: (discussionChatId: Int64, threadId: Int64)] = [:]
    @ObservationIgnored internal var callAutoDismissTask: Task<Void, Never>?
    @ObservationIgnored internal var dismissedCallIds: Set<Int32> = []
    public internal(set) var selectedDialog: DialogSummary?
    private var hasStartedEngine = false

    public init(
        accountSlot: Int = UserDefaults.standard.integer(forKey: "gramgram.activeAccountSlot"),
        engine: TDLibEngine = TDLibEngine(),
        diagnosticsClient: TDesktopDiagnosticsClient = TDesktopDiagnosticsClient(),
        autoStart: Bool = true
    ) {
        let clampedSlot = max(0, min(3, accountSlot))
        self.accountSlot = clampedSlot
        self.engine = engine
        TDLibMediaStreamLoader.shared.bind(engine: engine)
        self.diagnosticsClient = diagnosticsClient
        self.apiCredentials = TDLibConfigurationStore.loadCredentials()
        self.proxySettings = TDLibConfigurationStore.loadProxySettings()
        self.backendReport = diagnosticsClient.inspectBackend(workspaceHint: nil)

        let defaults = UserDefaults.standard
        self.useAtmosphericCanvas = defaults.object(forKey: "gramgram.pref.atmosphericCanvas") as? Bool ?? true
        self.sendWithReturnKey = defaults.object(forKey: "gramgram.pref.sendWithReturn") as? Bool ?? true
        self.showCompactTimestamps = defaults.object(forKey: "gramgram.pref.compactTimestamps") as? Bool ?? true
        self.soundEffectsEnabled = defaults.object(forKey: "gramgram.pref.soundEffects") as? Bool ?? true
        self.recentlyUsedEmojis = defaults.stringArray(forKey: "gramgram.pref.recentEmojis")
            ?? ["👍", "❤️", "😂", "🔥", "🎉", "👏", "🤔", "😭"]

        let root = Self.tdlibDirectory(forAccountSlot: clampedSlot)
        self.tdlibRootDirectory = root

        // Detect existing authorized TDLib session on disk (`td.binlog` + `db.sqlite`) so relaunch NEVER flashes QR login.
        let binlogPath = root.appendingPathComponent("database/td.binlog").path
        let sqlitePath = root.appendingPathComponent("database/db.sqlite").path
        let binlogSize = (try? FileManager.default.attributesOfItem(atPath: binlogPath)[.size] as? Int64) ?? 0
        let hasExistingTDLibSession = FileManager.default.fileExists(atPath: sqlitePath) && binlogSize > 8_192
        let sessionKey = clampedSlot <= 0 ? "gramgram.hasAuthorizedSession" : "gramgram.hasAuthorizedSession.slot.\(clampedSlot)"
        let savedSessionFlag = defaults.bool(forKey: sessionKey)
        self.hasAuthorizedSession = savedSessionFlag || hasExistingTDLibSession
        if self.hasAuthorizedSession && !savedSessionFlag {
            defaults.set(true, forKey: sessionKey)
        }

        // Frame-0 Cold Start (`<10ms`): hydrate chats, avatars, folders, forum topics, and recent messages immediately.
        hydrateFromDiskCacheOnInit()
        loadSilentSendPreference()
        installSendFailureHandler()

        if autoStart {
            startEngineIfNeeded()
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task.immediate { @MainActor in
                self.flushDiskCacheSynchronously()
                await self.shutdown()
            }
        }

        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.flushDiskCacheSynchronously()
                if let self {
                    Task.immediate { @MainActor in
                        await self.shutdown()
                        exit(0)
                    }
                } else {
                    exit(0)
                }
            }
        }
        termSource.resume()
        self.sigtermSource = termSource

        AudioPlaybackController.shared.onVoiceNoteFinished = { [weak self] finishedMsgId, finishedChatId in
            self?.playNextSequentialVoiceOrVideoNote(afterMessageId: finishedMsgId, in: finishedChatId)
        }
    }

    /// Gracefully flushes the workspace cache and closes the underlying TDLib engine session before process exit.
    public func shutdown() async {
        flushDiskCacheSynchronously()
        updateLoopTask?.cancel()
        updateLoopTask = nil
        activeChatSelectionTask?.cancel()
        activeChatSelectionTask = nil
        hasStartedEngine = false
        await engine.shutdown()
    }

    // MARK: - Derived Read Helpers

    /// Currently focused pinned message inside the active conversation (`tdesktop` multi-pin cycling bar).
    public var pinnedMessageInActiveDialog: ChatMessage? {
        guard !pinnedMessagesInActiveDialog.isEmpty else { return nil }
        let count = pinnedMessagesInActiveDialog.count
        let idx = max(0, min(count - 1 - (activePinnedCycleOffset % count), count - 1))
        return pinnedMessagesInActiveDialog[idx]
    }

    /// Returns the unread counter for a given chat list filter.
    public func unreadCount(for list: ChatListSelection) -> Int {
        switch list {
        case .main:
            return totalUnreadCount
        case .archive:
            return archivedUnreadCount
        case .folder(let id):
            return chatFolders.first { $0.id == id }?.unreadCount ?? 0
        }
    }

    // MARK: - Engine Startup & Authentication Lifecycle

    /// Starts the real TDLib 1.8 background engine and attaches the coalesced ~32ms batch listener.
    public func startEngineIfNeeded() {
        guard hasStartedEngine == false else { return }
        hasStartedEngine = true

        updateLoopTask = Task { [weak self] in
            guard let self else { return }
            await self.engine.startSession()
            for await batch in self.engine.updateBatches {
                if Task.isCancelled { break }
                await self.processTDLibUpdateBatch(batch)
            }
        }
    }

    /// Clears the current inline authentication error message.
    public func clearAuthError() {
        authErrorMessage = nil
    }

    /// Requests live QR-code login (`requestQrCodeAuthentication`) so TDLib emits `waitOtherDeviceConfirmation(link:)`.
    public func requestQrCodeLogin() async {
        prefersQrLoginOnWaitPhone = true
        authErrorMessage = nil
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            _ = try await engine.send([
                "@type": "requestQrCodeAuthentication",
                "other_user_ids": .array([])
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    /// Switches from QR mode to manual phone number entry without losing the live TDLib session.
    public func switchToPhoneLogin() async {
        prefersQrLoginOnWaitPhone = false
        authErrorMessage = nil
        if case .waitOtherDeviceConfirmation = authState {
            hasStartedEngine = false
            updateLoopTask?.cancel()
            authState = .connecting
            startEngineIfNeeded()
        }
    }

    /// Submits a phone number (`setAuthenticationPhoneNumber`) in international format.
    public func submitPhoneNumber(_ phoneNumber: String) async {
        let cleaned = phoneNumber.filter { $0.isNumber || $0 == "+" }
        guard cleaned.isEmpty == false else {
            authErrorMessage = "Enter your phone number in international format."
            return
        }
        prefersQrLoginOnWaitPhone = false
        authErrorMessage = nil
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            _ = try await engine.send([
                "@type": "setAuthenticationPhoneNumber",
                "phone_number": .string(cleaned),
                "settings": [
                    "@type": "phoneNumberAuthenticationSettings",
                    "allow_flash_call": false,
                    "allow_missed_call": false,
                    "is_current_phone_number": false,
                    "allow_sms_retriever_api": false
                ]
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    /// Submits the login verification code (`checkAuthenticationCode`).
    public func submitVerificationCode(_ code: String) async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            authErrorMessage = "Enter the verification code."
            return
        }
        authErrorMessage = nil
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            _ = try await engine.send([
                "@type": "checkAuthenticationCode",
                "code": .string(trimmed)
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    /// Requests TDLib to resend the authentication code via the next delivery channel (`resendAuthenticationCode`).
    public func resendVerificationCode() async {
        authErrorMessage = nil
        do {
            _ = try await engine.send([
                "@type": "resendAuthenticationCode",
                "reason": ["@type": "resendCodeReasonUserRequest"]
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    /// Completes new-account registration (`registerUser`) when TDLib enters `.waitRegistration`.
    public func submitRegistration(firstName: String, lastName: String) async {
        let cleanFirst = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanFirst.isEmpty == false else {
            authErrorMessage = "First name is required."
            return
        }
        authErrorMessage = nil
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            _ = try await engine.send([
                "@type": "registerUser",
                "first_name": .string(cleanFirst),
                "last_name": .string(lastName.trimmingCharacters(in: .whitespacesAndNewlines)),
                "disable_notification": false
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    /// Submits the Two-Step Verification cloud password (`checkAuthenticationPassword`).
    public func submitTwoFactorPassword(_ password: String) async {
        guard password.isEmpty == false else {
            authErrorMessage = "Enter your Two-Step Verification password."
            return
        }
        authErrorMessage = nil
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            _ = try await engine.send([
                "@type": "checkAuthenticationPassword",
                "password": .string(password)
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    /// Saves custom or default `api_id` / `api_hash` credentials and restarts TDLib if not yet authenticated.
    public func updateAPICredentials(apiId: Int32, apiHash: String, useDefault: Bool) async {
        let next: TelegramAPICredentials = if useDefault {
            .openSourceDesktopDefault
        } else {
            TelegramAPICredentials(
                apiId: apiId,
                apiHash: apiHash.trimmingCharacters(in: .whitespacesAndNewlines),
                isCustom: true
            )
        }
        apiCredentials = next
        TDLibConfigurationStore.saveCredentials(next)

        if authState.isReady == false {
            hasStartedEngine = false
            updateLoopTask?.cancel()
            authState = .connecting
            startEngineIfNeeded()
        }
    }

    /// Persists and applies SOCKS5, MTProto, or HTTP proxy settings in TDLib (`addProxy` / `disableProxy`).
    public func applyProxySettings(_ settings: TelegramProxySettings) async {
        proxySettings = settings
        TDLibConfigurationStore.saveProxySettings(settings)
        await syncProxyToTDLib()
    }

    /// Logs out of the active Telegram account (`logOut`) and clears in-memory and disk-cached session state.
    public func logOut() async {
        hasAuthorizedSession = false
        UserDefaults.standard.set(false, forKey: "gramgram.hasAuthorizedSession")
        GramgramDiskCache.clear()
        do {
            _ = try await engine.send(["@type": "logOut"])
        } catch {
            lastErrorMessage = error.message
        }
    }

    // MARK: - Per-File `FileTransferSlot` & Download Pipeline (Zero Global Invalidation)

    /// Returns the isolated `@Observable` `FileTransferSlot` for `fileId` without subscribing the caller to in
    /// global store dictionaries. Uses True-LRU promotion (`1.
    public func fileSlot(for fileId: Int32) -> FileTransferSlot {
        if let existing = fileSlotsById[fileId] {
            if fileSlotAccessOrder.last != fileId {
                if let idx = fileSlotAccessOrder.firstIndex(of: fileId) {
                    fileSlotAccessOrder.remove(at: idx)
                }
                fileSlotAccessOrder.append(fileId)
            }
            return existing
        }
        if fileSlotsById.count >= 1_600 {
            evictInactiveFileSlots(targetCount: 1_250)
        }
        var initialState = fileStates[fileId]
        if initialState == nil, let cachedURL = localFileURLs[fileId] {
            initialState = TDFileTransferState(
                fileId: fileId,
                localPath: cachedURL.path,
                isDownloadingActive: false,
                isDownloadingCompleted: true
            )
        }
        let slot = FileTransferSlot(fileId: fileId, state: initialState)
        if slot.localURL == nil, let cachedURL = localFileURLs[fileId] {
            slot.localURL = cachedURL
        }
        fileSlotsById[fileId] = slot
        fileSlotAccessOrder.append(fileId)
        return slot
    }

    private func evictInactiveFileSlots(targetCount: Int) {
        guard fileSlotsById.count > targetCount else { return }
        var pinnedIds = Set<Int32>()
        for d in dialogs.prefix(80) {
            if let aid = d.avatarFileId { pinnedIds.insert(aid) }
        }
        if let activeChatId = selectedChatId, let activeMsgs = messagesByChatId[activeChatId] {
            for m in activeMsgs {
                if let aid = m.senderAvatarFileId { pinnedIds.insert(aid) }
                switch m.content {
                case .photo(let p, _):
                    if let bid = (p.bubbleDisplayVariant ?? p.bestDisplayVariant)?.fileId { pinnedIds.insert(bid) }
                    if let fid = p.bestDisplayVariant?.fileId { pinnedIds.insert(fid) }
                    if let pid = p.previewVariant?.fileId { pinnedIds.insert(pid) }
                case .video(let v, _):
                    pinnedIds.insert(v.fileId)
                    if let tid = v.thumbnailFileId { pinnedIds.insert(tid) }
                case .animation(let a, _):
                    pinnedIds.insert(a.fileId)
                    if let tid = a.thumbnailFileId { pinnedIds.insert(tid) }
                case .sticker(let s), .animatedEmoji(let s, _):
                    pinnedIds.insert(s.fileId)
                    if let tid = s.thumbnailFileId { pinnedIds.insert(tid) }
                case .videoNote(let vn):
                    pinnedIds.insert(vn.fileId)
                    if let tid = vn.thumbnailFileId { pinnedIds.insert(tid) }
                case .voiceNote(let vn, _):
                    pinnedIds.insert(vn.fileId)
                case .audio(let au, _):
                    pinnedIds.insert(au.fileId)
                    if let tid = au.albumCoverThumbnailFileId { pinnedIds.insert(tid) }
                case .document(let doc, _):
                    pinnedIds.insert(doc.fileId)
                    if let tid = doc.thumbnailFileId { pinnedIds.insert(tid) }
                default:
                    break
                }
            }
        }

        var keptOrder: [Int32] = []
        keptOrder.reserveCapacity(fileSlotAccessOrder.count)
        for fid in fileSlotAccessOrder {
            guard fileSlotsById.count > targetCount else {
                keptOrder.append(fid)
                continue
            }
            if !pinnedIds.contains(fid),
               let slot = fileSlotsById[fid],
               slot.state.isDownloadingActive == false,
               slot.state.isUploadingActive == false {
                fileSlotsById.removeValue(forKey: fid)
            } else {
                keptOrder.append(fid)
            }
        }
        fileSlotAccessOrder = keptOrder

        if fileStates.count > 4_000 {
            for (fid, st) in fileStates where !pinnedIds.contains(fid) && st.isDownloadingActive == false && st.isUploadingActive == false {
                fileStates.removeValue(forKey: fid)
                if fileStates.count <= 3_000 { break }
            }
        }
    }

    /// Returns the local `URL` for a downloaded TDLib `fileId`, scoped strictly to that file's `FileTransferSlot`.
    public func fileURL(for fileId: Int32?) -> URL? {
        guard let fileId, fileId > 0 else { return nil }
        return fileSlot(for: fileId).localURL
    }

    /// Returns the live download/upload transfer state for `fileId`, scoped strictly to that file's `FileTransferSlot`.
    public func fileTransferState(for fileId: Int32) -> TDFileTransferState? {
        guard fileId > 0 else { return nil }
        return fileSlot(for: fileId).state
    }

    /// Triggers an asynchronous TDLib `downloadFile` if not already downloaded or actively downloading.
    public func downloadFile(fileId: Int32, priority: Int32 = 16) {
        guard fileId > 0 else { return }
        if localFileURLs[fileId] != nil { return }
        if let state = fileStates[fileId], state.isDownloadingActive { return }
        if requestedDownloadFileIds.contains(fileId) { return }
        requestedDownloadFileIds.insert(fileId)

        Task {
            _ = await downloadFileAsync(fileId: fileId, priority: priority)
        }
    }

    /// Evicts any stale local path/slot for `fileId` (e.g. after `optimizeStorage` cache clear) and it.
    /// immediately re-downloads
    public func invalidateAndRedownloadFile(fileId: Int32, priority: Int32 = 32) {
        guard fileId > 0 else { return }
        localFileURLs.removeValue(forKey: fileId)
        requestedDownloadFileIds.remove(fileId)
        if var st = fileStates[fileId] {
            st.localPath = nil
            st.downloadedSize = 0
            st.downloadedPrefixSize = 0
            st.isDownloadingActive = false
            st.isDownloadingCompleted = false
            fileStates[fileId] = st
        }
        fileSlotsById[fileId]?.resetLocalCache()
        downloadFile(fileId: fileId, priority: priority)
    }

    /// Synchronizes in-memory file URLs, slots, and bitmap caches after TDLib `optimizeStorage` deletes cached
    /// files on disk, then immediately prefetches visible active-chat & sidebar media at `priority: 32` (`tdesktop` instant.
    internal func reconcileFileCachesAfterStorageClear() {
        MinithumbnailImageDecoder.purgeAllCaches()
        let fm = FileManager.default
        var missingIds: [Int32] = []
        for (fid, url) in localFileURLs {
            if !fm.fileExists(atPath: url.path) {
                missingIds.append(fid)
            }
        }
        for (fid, slot) in fileSlotsById {
            if let path = slot.localURL?.path ?? slot.state.localPath, !path.isEmpty, !fm.fileExists(atPath: path) {
                missingIds.append(fid)
            }
        }
        for fid in Set(missingIds) {
            localFileURLs.removeValue(forKey: fid)
            requestedDownloadFileIds.remove(fid)
            if var st = fileStates[fid] {
                st.localPath = nil
                st.downloadedSize = 0
                st.downloadedPrefixSize = 0
                st.isDownloadingActive = false
                st.isDownloadingCompleted = false
                fileStates[fid] = st
            }
            fileSlotsById[fid]?.resetLocalCache()
        }
        // Also clear non-downloading `requestedDownloadFileIds` so fresh requests are never ignored
        requestedDownloadFileIds = requestedDownloadFileIds.filter { fid in
            fileStates[fid]?.isDownloadingActive == true
        }
        activeMessagesVersion &+= 1

        // Immediately re-stream visible sidebar avatars & active chat's latest 24 media items at max priority.
        for dialog in dialogs.prefix(30) {
            if let aid = dialog.avatarFileId, aid > 0 {
                downloadFile(fileId: aid, priority: 26)
            }
        }
        if let activeChatId = selectedChatId, let activeMsgs = messagesByChatId[activeChatId] {
            for msg in activeMsgs.suffix(28).reversed() {
                if let aid = msg.senderAvatarFileId, aid > 0 {
                    downloadFile(fileId: aid, priority: 24)
                }
                switch msg.content {
                case .photo(let photo, _):
                    if let bestId = (photo.bubbleDisplayVariant ?? photo.bestDisplayVariant)?.fileId {
                        downloadFile(fileId: bestId, priority: 32)
                    }
                    if let prevId = photo.previewVariant?.fileId {
                        downloadFile(fileId: prevId, priority: 28)
                    }
                case .sticker(let s), .animatedEmoji(let s, _):
                    downloadFile(fileId: s.fileId, priority: 30)
                case .animation(let anim, _):
                    if let tid = anim.thumbnailFileId { downloadFile(fileId: tid, priority: 26) }
                    downloadFile(fileId: anim.fileId, priority: 24)
                case .video(let v, _):
                    if let tid = v.thumbnailFileId { downloadFile(fileId: tid, priority: 28) }
                case .videoNote(let vn):
                    if let tid = vn.thumbnailFileId { downloadFile(fileId: tid, priority: 28) }
                default:
                    break
                }
            }
        }
    }

    /// Downloads `fileId` through TDLib (`synchronous: true` up to completion) and returns its local `URL`.
    @discardableResult
    public func downloadFileAsync(fileId: Int32, priority: Int32 = 16) async -> URL? {
        guard fileId > 0 else { return nil }
        if let existing = localFileURLs[fileId] {
            return existing
        }
        do {
            let response = try await engine.send([
                "@type": "downloadFile",
                "file_id": .int(Int64(fileId)),
                "priority": .int(Int64(min(max(priority, 1), 32))),
                "offset": 0,
                "limit": 0,
                "synchronous": true
            ])
            if let state = TDLibMapper.parseFile(response) {
                if ingestFileState(state) {
                    rebuildFilteredDialogs()
                }
                return state.localURL
            }
        } catch {
            requestedDownloadFileIds.remove(fileId)
        }
        return localFileURLs[fileId]
    }

    /// Cancels an active TDLib file download (`cancelDownloadFile`).
    public func cancelDownloadFile(fileId: Int32) {
        requestedDownloadFileIds.remove(fileId)
        Task {
            await engine.sendFireAndForget([
                "@type": "cancelDownloadFile",
                "file_id": .int(Int64(fileId)),
                "only_if_pending": false
            ])
        }
    }

    /// Refreshes the read-only C++ `tdesktop` repository integrity report.
    public func refreshBackendInspection() {
        backendReport = diagnosticsClient.inspectBackend(workspaceHint: nil)
    }

    /// Copies text to the macOS system pasteboard and displays a semantic Liquid Glass confirmation toast.
    public func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        presentToast("Copied to Clipboard", kind: .copied)
    }

    // MARK: - Coalesced ~32ms TDLib Batch Update Processor

    internal func handleLiveScrollingStateChange(isScrolling: Bool) {
        postScrollFlushTask?.cancel()
        postScrollFlushTask = nil
        guard isScrolling == false else { return }

        guard deferredScrollUpdates.isEmpty == false || pendingDialogsRebuildAfterScroll else { return }
        postScrollFlushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard Task.isCancelled == false, let self, self.isUserLiveScrolling == false else { return }
            self.postScrollFlushTask = nil
            let queued = self.deferredScrollUpdates
            self.deferredScrollUpdates.removeAll(keepingCapacity: true)
            let forceDialogRebuild = self.pendingDialogsRebuildAfterScroll
            self.pendingDialogsRebuildAfterScroll = false

            if queued.isEmpty == false {
                await self.processTDLibUpdateBatch(queued)
            }
            if forceDialogRebuild {
                self.rebuildFilteredDialogs()
                self.scheduleDiskCacheSave()
            }
        }
    }

    internal func shouldDeferDuringLiveScroll(_ update: TDJSON) -> Bool {
        guard isUserLiveScrolling else { return false }
        let type = update.typeName ?? ""
        switch type {
        case "updateUserStatus",
             "updateSupergroup",
             "updateBasicGroup",
             "updateChatFolders",
             "updateMessageInteractionInfo",
             "updateChatReadOutbox",
             "updateUser":
            return true
        case "updateNewMessage":
            let cid = update["message"]["chat_id"].int64Value ?? 0
            return cid != selectedChatId && cid != activeDiscussionThreadTarget?.discussionChatId
        case "updateMessageContent",
             "updateMessageEdited",
             "updateMessageIsPinned",
             "updateChatPosition",
             "updateChatLastMessage",
             "updateChatReadInbox",
             "updateChatUnreadMentionCount",
             "updateChatUnreadReactionCount",
             "updateChatIsMarkedAsUnread",
             "updateChatNotificationSettings",
             "updateChatDraftMessage",
             "updateChatAction":
            let cid = update["chat_id"].int64Value ?? 0
            return cid != selectedChatId && cid != activeDiscussionThreadTarget?.discussionChatId
        case "updateFile":
            let completed = update["file"]["local"]["is_downloading_completed"].boolValue ?? false
            return completed == false
        default:
            return false
        }
    }

    internal func processTDLibUpdateBatch(_ batch: [TDJSON]) async {
        var dialogsDirty = false
        var activeChatDirty = false
        var pendingAuthStates: [AuthState] = []
        var missingChatsToFetch: Set<Int64> = []
        var supergroupsToMaterialize: Set<Int64> = []
        var basicGroupsToMaterialize: Set<Int64> = []
        var refreshSavedGifs = false
        var refreshStickers = false
        var pendingActiveChatIncomingItems: [(renderIdentity: Int64, messageId: Int64)] = []

        for update in batch {
            if shouldDeferDuringLiveScroll(update) {
                if deferredScrollUpdates.count < 800 {
                    deferredScrollUpdates.append(update)
                }
                continue
            }
            switch update.typeName {
            case "updateAuthorizationState":
                let parsed = TDLibMapper.parseAuthState(update)
                if canResendAuthCode != parsed.canResend { canResendAuthCode = parsed.canResend }
                if nextAuthCodeTypeSummary != parsed.nextCodeSummary { nextAuthCodeTypeSummary = parsed.nextCodeSummary }
                if authState != parsed.state {
                    authState = parsed.state
                    pendingAuthStates.append(parsed.state)
                }

            case "updateConnectionState":
                let prevConn = connectionState
                let nextConn = TDLibMapper.parseConnectionState(update)
                if connectionState != nextConn {
                    connectionState = nextConn
                    // P0.3 Network Gap Recovery: when reconnecting to `.ready`, refresh active conversation history & chat list.
                    if nextConn == .ready && prevConn != .ready && authState.isReady {
                        let openId = selectedChatId
                        Task { [weak self] in
                            guard let self else { return }
                            if let openId {
                                await self.loadInitialHistory(for: openId)
                            }
                            await self.loadChatsExhaustively(for: self.selectedChatList)
                        }
                    }
                }

            case "updateSavedMessagesTopic":
                applySavedMessagesTopicUpdate(update["topic"])

            case "updateChatMessageSender":
                if let chatId = update["chat_id"].int64Value {
                    applyChatMessageSender(update["message_sender_id"], chatId: chatId)
                }

            case "updateChatActionBar":
                if let chatId = update["chat_id"].int64Value {
                    applyChatActionBar(update["action_bar"], chatId: chatId)
                }

            case "updateChatHasScheduledMessages":
                if let chatId = update["chat_id"].int64Value {
                    let hasSched = update["has_scheduled_messages"].boolValue ?? false
                    if var dialog = dialogsById[chatId], dialog.hasScheduledMessages != hasSched {
                        dialog.hasScheduledMessages = hasSched
                        dialogsById[chatId] = dialog
                        if selectedChatId == chatId { selectedDialog = dialog }
                        dialogsDirty = true
                    }
                }

            case "updateUser":
                if let profile = TDLibMapper.parseUser(update["user"]) {
                    usersById[profile.id] = profile
                    if currentUser?.id == profile.id && currentUser != profile {
                        currentUser = profile
                    }
                    if let avatarId = profile.avatarFileId {
                        downloadFile(fileId: avatarId, priority: 8)
                    }
                    if let emojiStatusId = profile.emojiStatusCustomEmojiId {
                        ensureCustomEmojisLoaded([emojiStatusId])
                    }
                    if applyUserUpdateToDialogs(profile) {
                        dialogsDirty = true
                    }
                }

            case "updateUserStatus":
                if let userId = update["user_id"].int64Value {
                    let status = TDLibMapper.parseUserStatus(update["status"])
                    usersById[userId]?.presence = status
                    if let candidateChatIds = chatIdsByPeerUserId[userId] {
                        for chatId in candidateChatIds {
                            guard var dialog = dialogsById[chatId], dialog.kind == .direct else { continue }
                            if dialog.presence.isActiveChatAction == false && dialog.presence != status {
                                dialog.presence = status
                                dialogsById[chatId] = dialog
                                if selectedChatId == chatId { selectedDialog = dialog }
                                dialogsDirty = true
                            }
                        }
                    }
                }

            case "updateBasicGroup":
                let bg = update["basic_group"]
                if let groupId = bg["id"].int64Value {
                    basicGroupsById[groupId] = bg
                    let memberCount = bg["member_count"].intValue ?? 0
                    if let chatId = chatIdByBasicGroupId[groupId], var dialog = dialogsById[chatId] {
                        let nextPresence = PresenceState.members(total: memberCount, online: 0)
                        let rights = computeMembershipAndSendRights(
                            chatId: chatId,
                            kind: dialog.kind,
                            supergroupId: nil,
                            basicGroupId: groupId
                        )
                        if dialog.presence != nextPresence
                            || dialog.isMember != rights.isMember
                            || dialog.canSendMessages != rights.canSendMessages {
                            dialog.presence = nextPresence
                            dialog.isMember = rights.isMember
                            dialog.canSendMessages = rights.canSendMessages
                            dialogsById[chatId] = dialog
                            if selectedChatId == chatId { selectedDialog = dialog }
                            dialogsDirty = true
                        }
                    } else if isActiveMemberStatus(bg["status"]) {
                        let key = "bg-\(groupId)"
                        if requestedGroupMaterializations.contains(key) == false {
                            requestedGroupMaterializations.insert(key)
                            basicGroupsToMaterialize.insert(groupId)
                        }
                    }
                }

            case "updateSupergroup":
                let sg = update["supergroup"]
                if let sgId = sg["id"].int64Value {
                    supergroupsById[sgId] = sg
                    let count = sg["member_count"].intValue ?? 0
                    let isChannel = sg["is_channel"].boolValue ?? false
                    let isForum = sg["is_forum"].boolValue ?? false
                    let username = sg["usernames"]["editable_username"].stringValue
                        ?? sg["usernames"]["active_usernames"].arrayValue?.first?.stringValue
                        ?? ""
                    if let chatId = chatIdBySupergroupId[sgId], var dialog = dialogsById[chatId] {
                        let prevSnapshot = dialog
                        let nextKind: PeerKind = isChannel ? .channel : .supergroup
                        dialog.kind = nextKind
                        dialog.isForum = isForum
                        if username.isEmpty == false {
                            dialog.handle = "@\(username)"
                        }
                        dialog.isVerified = sg["verification_status"]["is_verified"].boolValue ?? dialog.isVerified
                        dialog.hasLinkedDiscussion = sg["has_linked_chat"].boolValue ?? dialog.hasLinkedDiscussion
                        if let sgEmojiId = TDLibMapper.parseEmojiStatusCustomEmojiId(sg["emoji_status"]) {
                            dialog.emojiStatusCustomEmojiId = sgEmojiId
                            ensureCustomEmojisLoaded([sgEmojiId])
                        }
                        dialog.presence = isChannel ? .subscribers(count) : .members(total: count, online: 0)
                        let sgStoryState = TDLibMapper.parseActiveStoryState(sg["active_story_state"])
                        if let hydratedRing = storyRingByChatId[chatId] ?? storyRings.first(where: { $0.peerChatId == chatId }) {
                            dialog.activeStoryState = hydratedRing.ringDisplayState
                            dialog.storySegmentTotal = hydratedRing.stories.count
                            dialog.storySegmentUnread = hydratedRing.stories.filter { $0.id > hydratedRing.maxReadStoryId }.count
                        } else {
                            dialog.activeStoryState = sgStoryState
                        }
                        let rights = computeMembershipAndSendRights(
                            chatId: chatId,
                            kind: nextKind,
                            supergroupId: sgId,
                            basicGroupId: nil
                        )
                        dialog.isMember = rights.isMember
                        dialog.canSendMessages = rights.canSendMessages
                        if dialog != prevSnapshot {
                            dialogsById[chatId] = dialog
                            if selectedChatId == chatId { selectedDialog = dialog }
                            dialogsDirty = true
                        }
                        if isForum, chatId == selectedChatId,
                           loadedForumTopicChatIds.contains(chatId) == false,
                           inFlightForumTopicChatIds.contains(chatId) == false {
                            Task { await loadForumTopics(for: chatId) }
                        }
                    } else if isActiveMemberStatus(sg["status"]) {
                        let key = "sg-\(sgId)"
                        if requestedGroupMaterializations.contains(key) == false {
                            requestedGroupMaterializations.insert(key)
                            supergroupsToMaterialize.insert(sgId)
                        }
                    }
                }

            case "updateSecretChat":
                let sc = update["secret_chat"]
                if let scId = sc["id"].int32Value, scId != 0 {
                    secretChatsById[scId] = sc
                    let nextState = Self.parseSecretChatLifecycleState(sc["state"])
                    var foundDialog = false
                    for (chatId, var dialog) in dialogsById where dialog.secretChatId == scId {
                        foundDialog = true
                        let nextCanSend = (nextState != .closed)
                        if dialog.secretChatState != nextState || dialog.canSendMessages != nextCanSend {
                            dialog.secretChatState = nextState
                            dialog.canSendMessages = nextCanSend
                            dialogsById[chatId] = dialog
                            if selectedChatId == chatId { selectedDialog = dialog }
                            dialogsDirty = true
                        }
                        if nextState == .ready, !(pendingSecretChatOutboxByChatId[chatId] ?? []).isEmpty {
                            Task { await flushPendingSecretChatOutbox(for: chatId) }
                        } else if nextState == .closed {
                            pendingSecretChatOutboxByChatId.removeValue(forKey: chatId)
                        }
                    }
                    if !foundDialog && nextState != .closed && !requestedSecretChatMaterializations.contains(scId) {
                        requestedSecretChatMaterializations.insert(scId)
                        Task { await materializeSecretChatIfNeeded(secretChatId: scId) }
                    }
                }

            case "updateChatPermissions":
                if let chatId = update["chat_id"].int64Value {
                    let permsNode = update["permissions"]
                    chatPermissionsByChatId[chatId] = permsNode
                    let canSendBasic = permsNode["can_send_basic_messages"].boolValue ?? true
                    chatBaseCanSendByChatId[chatId] = canSendBasic
                    if var dialog = dialogsById[chatId] {
                        let rights = computeMembershipAndSendRights(
                            chatId: chatId,
                            kind: dialog.kind,
                            supergroupId: dialog.supergroupId,
                            basicGroupId: dialog.basicGroupId
                        )
                        if dialog.canSendMessages != rights.canSendMessages || dialog.isMember != rights.isMember {
                            dialog.canSendMessages = rights.canSendMessages
                            dialog.isMember = rights.isMember
                            dialogsById[chatId] = dialog
                            if selectedChatId == chatId { selectedDialog = dialog }
                            dialogsDirty = true
                        }
                    }
                }

            case "updateChatHasProtectedContent":
                if let chatId = update["chat_id"].int64Value {
                    chatHasProtectedContentByChatId[chatId] = update["has_protected_content"].boolValue ?? false
                }

            case "updateChatVideoChat":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    let callId = update["video_chat"]["group_call_id"].int32Value ?? 0
                    let nextCallId: Int32? = callId != 0 ? callId : nil
                    if dialog.activeGroupCallId != nextCallId {
                        dialog.activeGroupCallId = nextCallId
                        dialogsById[chatId] = dialog
                        if selectedChatId == chatId { selectedDialog = dialog }
                        dialogsDirty = true
                    }
                }

            case "updateSupergroupFullInfo":
                if let sgId = update["supergroup_id"].int64Value,
                   let chatId = chatIdBySupergroupId[sgId],
                   var dialog = dialogsById[chatId] {
                    let full = update["supergroup_full_info"]
                    let slowDelay = full["slow_mode_delay"].intValue ?? 0
                    let slowExpires = full["slow_mode_delay_expires_in"].doubleValue ?? 0
                    let linkedCid = full["linked_chat_id"].int64Value
                    if dialog.slowModeDelaySeconds != slowDelay
                        || (linkedCid != nil && linkedCid != 0 && dialog.linkedDiscussionChatId != linkedCid) {
                        dialog.slowModeDelaySeconds = slowDelay
                        if let linkedCid, linkedCid != 0 {
                            dialog.linkedDiscussionChatId = linkedCid
                            dialog.hasLinkedDiscussion = true
                        }
                        dialogsById[chatId] = dialog
                        if selectedChatId == chatId { selectedDialog = dialog }
                        dialogsDirty = true
                    }
                    if slowDelay > 0 && slowExpires > 0.35 && !effectivePermissions(for: chatId).isExemptFromSlowMode {
                        slowModeExpiresAtByChatId[chatId] = Date().addingTimeInterval(slowExpires)
                    } else if slowDelay == 0 || slowExpires <= 0.1 {
                        slowModeExpiresAtByChatId.removeValue(forKey: chatId)
                    }
                }

            case "updateChatReplyMarkup":
                if let chatId = update["chat_id"].int64Value {
                    let markupMsgId = update["reply_markup_message_id"].int64Value ?? 0
                    replyMarkupMessageIdByChatId[chatId] = markupMsgId
                    if markupMsgId == 0 {
                        replyKeyboardsByChatId.removeValue(forKey: chatId)
                        if selectedChatId == chatId {
                            activeReplyKeyboard = nil
                            isReplyKeyboardExpanded = false
                        }
                    } else if selectedChatId == chatId {
                        Task { await hydrateReplyKeyboardIfNeeded(for: chatId) }
                    }
                }

            case "updateForumTopicInfo", "updateForumTopic":
                applyIncrementalForumTopicUpdate(update)

            case "updateChatFolders":
                let rawList = update["chat_folders"].arrayValue ?? []
                let nextFolders: [ChatFolderItem] = rawList.compactMap { item in
                    guard let id = item["id"].int32Value else { return nil }
                    let title = item["name"]["text"]["text"].stringValue
                        ?? item["title"].stringValue
                        ?? "Folder"
                    let icon = item["icon"]["name"].stringValue ?? "Custom"
                    let colorId = item["color_id"].int32Value ?? -1
                    return ChatFolderItem(
                        id: id,
                        title: title,
                        iconName: icon,
                        colorId: colorId,
                        unreadCount: computeUnreadCount(for: .folder(id: id))
                    )
                }
                if chatFolders != nextFolders {
                    chatFolders = nextFolders
                    dialogsDirty = true
                    for folder in nextFolders {
                        Task { await loadChatsExhaustively(for: .folder(id: folder.id)) }
                    }
                }

            case "updateQuickReplyShortcut":
                applyQuickReplyShortcutUpdate(update["shortcut"])

            case "updateQuickReplyShortcutDeleted":
                if let id = update["shortcut_id"].int32Value {
                    quickReplyShortcuts.removeAll { $0.id == id }
                }

            case "updateNewChat":
                ingestChatWithoutRebuild(update["chat"])
                dialogsDirty = true

            case "updateChatTitle":
                if let chatId = update["chat_id"].int64Value {
                    if var dialog = dialogsById[chatId] {
                        dialog.title = update["title"].stringValue ?? dialog.title
                        dialogsById[chatId] = dialog
                        dialogsDirty = true
                    } else {
                        missingChatsToFetch.insert(chatId)
                    }
                }

            case "updateChatPhoto":
                if let chatId = update["chat_id"].int64Value {
                    if var dialog = dialogsById[chatId] {
                        let photo = update["photo"]
                        let newAvatarId = photo["small"]["id"].int32Value
                        registerAvatarAssociation(chatId: chatId, oldFileId: dialog.avatarFileId, newFileId: newAvatarId)
                        dialog.avatarFileId = newAvatarId
                        dialog.avatarLocalURL = newAvatarId.flatMap { localFileURLs[$0] }
                        dialog.avatarMinithumbnail = TDLibMapper.parseMinithumbnail(photo["minithumbnail"])
                        dialog.hasAnimatedAvatar = photo["has_animation"].boolValue ?? false
                        dialog.animatedAvatarFileId = nil
                        dialogsById[chatId] = dialog
                        if let fileId = newAvatarId {
                            downloadFile(fileId: fileId, priority: 12)
                        }
                        dialogsDirty = true
                    } else {
                        missingChatsToFetch.insert(chatId)
                    }
                }

            case "updateChatPosition":
                if let chatId = update["chat_id"].int64Value,
                   let pos = TDLibMapper.parseChatPosition(update["position"]) {
                    if var dialog = dialogsById[chatId] {
                        applySinglePosition(pos, to: &dialog.positions)
                        dialogsById[chatId] = dialog
                        dialogsDirty = true
                    } else {
                        var pending = pendingPositionsByChatId[chatId] ?? []
                        applySinglePosition(pos, to: &pending)
                        pendingPositionsByChatId[chatId] = pending
                        missingChatsToFetch.insert(chatId)
                    }
                }

            case "updateChatLastMessage":
                if let chatId = update["chat_id"].int64Value {
                    let parsedPositions = (update["positions"].arrayValue ?? []).compactMap(TDLibMapper.parseChatPosition)
                    if var dialog = dialogsById[chatId] {
                        for pos in parsedPositions {
                            applySinglePosition(pos, to: &dialog.positions)
                        }
                        applyLastMessage(update["last_message"], to: &dialog)
                        dialogsById[chatId] = dialog
                        dialogsDirty = true
                    } else {
                        if parsedPositions.isEmpty == false {
                            var pending = pendingPositionsByChatId[chatId] ?? []
                            for pos in parsedPositions { applySinglePosition(pos, to: &pending) }
                            pendingPositionsByChatId[chatId] = pending
                        }
                        missingChatsToFetch.insert(chatId)
                    }
                }

            case "updateChatReadInbox":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    let unread = update["unread_count"].intValue ?? 0
                    dialog.unreadCount = unread
                    dialog.formattedUnreadCount = DialogSummary.formatCompactCount(unread)
                    dialog.lastReadInboxMessageId = update["last_read_inbox_message_id"].int64Value ?? dialog.lastReadInboxMessageId
                    dialogsById[chatId] = dialog
                    dialogsDirty = true
                }

            case "updateChatReadOutbox":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    let readUpTo = update["last_read_outbox_message_id"].int64Value ?? 0
                    dialog.lastReadOutboxMessageId = readUpTo
                    if dialog.lastMessageIsOutgoing, let lastId = dialog.lastMessageId, lastId <= readUpTo {
                        dialog.lastMessageDeliveryStatus = .read
                    }
                    dialogsById[chatId] = dialog
                    dialogsDirty = true

                    if var list = messagesByChatId[chatId] {
                        var changedMsg = false
                        for idx in list.indices where list[idx].isOutgoing && list[idx].id <= readUpTo && list[idx].deliveryStatus != .read {
                            list[idx].deliveryStatus = .read
                            changedMsg = true
                        }
                        if changedMsg {
                            messagesByChatId[chatId] = list
                            if chatId == selectedChatId { activeChatDirty = true }
                        }
                    }
                }

            case "updateChatUnreadMentionCount":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    dialog.unreadMentionCount = update["unread_mention_count"].intValue ?? 0
                    dialogsById[chatId] = dialog
                    dialogsDirty = true
                }

            case "updateChatUnreadReactionCount":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    dialog.unreadReactionCount = update["unread_reaction_count"].intValue ?? 0
                    dialogsById[chatId] = dialog
                    dialogsDirty = true
                }

            case "updateChatIsMarkedAsUnread":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    dialog.isMarkedAsUnread = update["is_marked_as_unread"].boolValue ?? false
                    dialogsById[chatId] = dialog
                    dialogsDirty = true
                }

            case "updateChatNotificationSettings":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    let muteFor = update["notification_settings"]["mute_for"].intValue ?? 0
                    dialog.isMuted = muteFor > 0
                    dialogsById[chatId] = dialog
                    dialogsDirty = true
                }

            case "updateChatDraftMessage":
                if let chatId = update["chat_id"].int64Value {
                    let parsedPositions = (update["positions"].arrayValue ?? []).compactMap(TDLibMapper.parseChatPosition)
                    if var dialog = dialogsById[chatId] {
                        let draft = update["draft_message"]
                        dialog.draftText = draft["input_message_text"]["text"]["text"].stringValue ?? ""
                        dialog.draftReplyToMessageId = draft["reply_to"]["message_id"].int64Value
                        for pos in parsedPositions {
                            applySinglePosition(pos, to: &dialog.positions)
                        }
                        dialogsById[chatId] = dialog
                        dialogsDirty = true
                    } else {
                        if parsedPositions.isEmpty == false {
                            var pending = pendingPositionsByChatId[chatId] ?? []
                            for pos in parsedPositions { applySinglePosition(pos, to: &pending) }
                            pendingPositionsByChatId[chatId] = pending
                        }
                        missingChatsToFetch.insert(chatId)
                    }
                }

            case "updateChatAction":
                if let chatId = update["chat_id"].int64Value, var dialog = dialogsById[chatId] {
                    let senderId = update["sender_id"]["user_id"].int64Value
                    let actorName: String? = if dialog.kind.isGroupOrChannel, let senderId {
                        usersById[senderId]?.firstName
                    } else {
                        nil
                    }
                    if let actionPresence = TDLibMapper.parseChatAction(update["action"], actorName: actorName) {
                        dialog.presence = actionPresence
                        dialogsById[chatId] = dialog
                        dialogsDirty = true
                        if chatId == selectedChatId {
                            let nextSubtitle = actionPresence.subtitle
                            if activeChatTypingSubtitle != nextSubtitle {
                                activeChatTypingSubtitle = nextSubtitle
                            }
                        }

                        actionResetTasks[chatId]?.cancel()
                        actionResetTasks[chatId] = Task { [weak self] in
                            try? await Task.sleep(for: .seconds(5))
                            guard Task.isCancelled == false, let self else { return }
                            self.restoreBaselinePresence(for: chatId)
                        }
                    } else {
                        restoreBaselinePresenceWithoutRebuild(for: chatId)
                        dialogsDirty = true
                    }
                }

            case "updateAnimatedEmojiMessageClicked":
                let clickedChatId = update["chat_id"].int64Value ?? 0
                let clickedMsgId = update["message_id"].int64Value ?? 0
                if clickedChatId == selectedChatId {
                    let emoji = messagesByChatId[clickedChatId]?
                        .first(where: { $0.id == clickedMsgId })?
                        .text ?? "🎉"
                    triggerAnimatedEmojiOrEffectClick(
                        chatId: clickedChatId,
                        messageId: clickedMsgId,
                        emoji: emoji,
                        sendTDLibClick: false
                    )
                }

            case "updateNewMessage":
                let msgJson = update["message"]
                let msgChatId = msgJson["chat_id"].int64Value ?? 0
                let isOutMsg = msgJson["is_outgoing"].boolValue ?? false
                if !isOutMsg,
                   (!NSApplication.shared.isActive || selectedChatId != msgChatId),
                   dialogsById[msgChatId]?.isMuted != true,
                   let bannerMsg = parseMessage(msgJson)
                {
                    let bannerDialog = dialogsById[msgChatId]
                    let bannerAvatar = fileURL(for: bannerMsg.senderAvatarFileId)
                        ?? bannerDialog?.avatarLocalURL
                        ?? fileURL(for: bannerDialog?.avatarFileId)
                    MacNotificationManager.shared.postIncomingMessageBannerIfNeeded(
                        message: bannerMsg,
                        dialog: bannerDialog,
                        avatarURL: bannerAvatar
                    )
                }
                // Live inline Channel Comments thread update (real-time incoming/outgoing replies in linked discussion group)
                if let threadTarget = activeDiscussionThreadTarget,
                   msgChatId == threadTarget.discussionChatId,
                   let liveComment = parseMessage(msgJson) {
                    ingestLiveMessageIntoActiveCommentsThread(liveComment, rawMessageJson: msgJson, threadTarget: threadTarget)
                }
                // Only retain message arrays in RAM for the active chat or the <= 15 LRU recently opened chats.
                let shouldRetainInRAM = (msgChatId == selectedChatId) || (messagesByChatId[msgChatId] != nil)
                if shouldRetainInRAM, var parsed = parseMessage(msgJson) {
                    var matchedOptimisticClient = false
                    if parsed.isOutgoing, var existingList = messagesByChatId[msgChatId] {
                        if let optIdx = existingList.firstIndex(where: {
                            $0.id < 0 && $0.isOutgoing && ($0.text == parsed.text || $0.text.isEmpty)
                        }) {
                            let matchedOpt = existingList[optIdx]
                            parsed.stableClientId = matchedOpt.stableClientId ?? matchedOpt.id
                            matchedOptimisticClient = true
                            existingList.remove(at: optIdx)
                            messagesByChatId[msgChatId] = existingList
                        } else if let sameIdx = existingList.firstIndex(where: { $0.id == parsed.id }),
                                  let prevStable = existingList[sameIdx].stableClientId
                        {
                            parsed.stableClientId = prevStable
                            matchedOptimisticClient = true
                        }
                    }
                    if parsed.isOutgoing,
                       !matchedOptimisticClient,
                       selectedChatId == parsed.chatId,
                       (parsed.deliveryStatus == .sending || abs(parsed.timestamp.timeIntervalSinceNow) < 4.0)
                    {
                        recordOutgoingSendEntrance(renderId: parsed.stableRenderIdentity, aliasId: parsed.id)
                    }
                    upsertMessageWithoutSync(parsed)
                    if selectedChatId == parsed.chatId {
                        activeChatDirty = true
                        if let effEmoji = Self.builtInEffectEmoji(for: parsed.effectId),
                           abs(parsed.timestamp.timeIntervalSinceNow) < 8.0
                        {
                            triggerAnimatedEmojiOrEffectClick(
                                chatId: parsed.chatId,
                                messageId: parsed.id,
                                emoji: effEmoji,
                                sendTDLibClick: false
                            )
                        }
                        if parsed.isOutgoing == false {
                            if autoTranslateEnabledChatIds.contains(parsed.chatId), !parsed.text.isEmpty {
                                let incomingToTranslate = parsed
                                Task { [weak self] in
                                    await self?.translateMessage(incomingToTranslate)
                                }
                            }
                            if abs(parsed.timestamp.timeIntervalSinceNow) < 6.0 {
                                let matchesSelectedTopic: Bool
                                if let activeTid = selectedForumTopicId,
                                   dialogsById[parsed.chatId]?.isForum == true
                                {
                                    let genId = forumTopicsByChatId[parsed.chatId]?.first(where: \.isGeneral)?.id ?? 1
                                    let msgTid = (parsed.forumTopicId ?? 0) != 0 ? parsed.forumTopicId! : genId
                                    matchesSelectedTopic = (msgTid == activeTid)
                                } else {
                                    matchesSelectedTopic = true
                                }
                                if matchesSelectedTopic {
                                    pendingActiveChatIncomingItems.append(
                                        (renderIdentity: parsed.stableRenderIdentity, messageId: parsed.id)
                                    )
                                }
                            }
                            if activeChatTypingSubtitle != nil {
                                activeChatTypingSubtitle = nil
                            }
                            if dialogsById[parsed.chatId]?.presence.isActiveChatAction == true {
                                restoreBaselinePresenceWithoutRebuild(for: parsed.chatId)
                                dialogsDirty = true
                            }
                            markActiveChatMessagesViewed([parsed.id])
                        }
                    }
                }

            case "updateMessageSendSucceeded":
                let msgJson = update["message"]
                let oldId = update["old_message_id"].int64Value ?? 0
                if var parsed = parseMessage(msgJson) {
                    var list = messagesByChatId[parsed.chatId] ?? []
                    let matchedOptimistic = list.first { item in
                        item.id == oldId || (item.id < 0 && item.isOutgoing && item.text == parsed.text)
                    }
                    // Preserve exact `stableRenderIdentity` across `tempId -> tdlibLocalOldId -> serverId` so SwiftUI NEVER destroys.
                    if let stable = matchedOptimistic?.stableClientId ?? matchedOptimistic?.id ?? (oldId != 0 ? oldId : nil) {
                        parsed.stableClientId = stable
                    }
                    if parsed.selfDestructSeconds == nil, let prevTTL = matchedOptimistic?.selfDestructSeconds {
                        parsed.selfDestructSeconds = prevTTL
                    }
                    list.removeAll { item in
                        item.id == oldId
                            || item.id == parsed.id
                            || (matchedOptimistic != nil && item.id == matchedOptimistic?.id)
                    }
                    let alreadyOrdered = list.last.map { !Self.isMessageOrderedBefore(parsed, $0) } ?? true
                    list.append(parsed)
                    if !alreadyOrdered {
                        list.sort(by: Self.isMessageOrderedBefore)
                    }
                    recomputeMessageClusters(&list)
                    messagesByChatId[parsed.chatId] = list
                    if dialogsById[parsed.chatId]?.isForum == true {
                        let generalId = forumTopicsByChatId[parsed.chatId]?.first(where: \.isGeneral)?.id ?? 1
                        let resolvedTid = (parsed.forumTopicId ?? 0) != 0 ? parsed.forumTopicId! : generalId
                        let tKey = "\(parsed.chatId):\(resolvedTid)"
                        if var tSlice = forumTopicMessagesByKey[tKey] {
                            tSlice.removeAll { $0.id == oldId || $0.id == parsed.id || (matchedOptimistic != nil && $0.id == matchedOptimistic?.id) }
                            tSlice.append(parsed)
                            tSlice.sort(by: Self.isMessageOrderedBefore)
                            recomputeMessageClusters(&tSlice)
                            forumTopicMessagesByKey[tKey] = tSlice
                        }
                    }
                    if let threadTarget = activeDiscussionThreadTarget,
                       parsed.chatId == threadTarget.discussionChatId {
                        ingestConfirmedSendIntoActiveCommentsThread(parsed, oldId: oldId, threadTarget: threadTarget)
                    }
                    if parsed.chatId == selectedChatId { activeChatDirty = true }
                }

            case "updateMessageSendFailed":
                let msgJson = update["message"]
                let oldId = update["old_message_id"].int64Value ?? 0
                if var parsed = parseMessage(msgJson) {
                    parsed.deliveryStatus = .failed
                    var list = messagesByChatId[parsed.chatId] ?? []
                    if let matched = list.first(where: { $0.id == oldId }) {
                        parsed.stableClientId = matched.stableClientId ?? matched.id
                    } else if oldId != 0 {
                        parsed.stableClientId = oldId
                    }
                    list.removeAll { $0.id == oldId || $0.id == parsed.id }
                    let alreadyOrdered = list.last.map { !Self.isMessageOrderedBefore(parsed, $0) } ?? true
                    list.append(parsed)
                    if !alreadyOrdered {
                        list.sort(by: Self.isMessageOrderedBefore)
                    }
                    recomputeMessageClusters(&list)
                    messagesByChatId[parsed.chatId] = list
                    if let threadTarget = activeDiscussionThreadTarget,
                       parsed.chatId == threadTarget.discussionChatId {
                        ingestConfirmedSendIntoActiveCommentsThread(parsed, oldId: oldId, threadTarget: threadTarget)
                    }
                    if parsed.chatId == selectedChatId { activeChatDirty = true }
                }

            case "updateMessageContent":
                if let chatId = update["chat_id"].int64Value,
                   let msgId = update["message_id"].int64Value,
                   var list = messagesByChatId[chatId],
                   let idx = list.lastIndex(where: { $0.id == msgId }) {
                    let newContent = update["new_content"]
                    let (payload, text) = TDLibMapper.parseMessageContent(newContent)
                    list[idx].content = payload
                    list[idx].formattedText = text
                    let newType = newContent.typeName
                    if newType == "messageExpiredPhoto"
                        || newType == "messageExpiredVideo"
                        || newType == "messageExpiredVideoNote"
                        || newType == "messageExpiredVoiceNote"
                    {
                        list[idx].isExpiredSelfDestruct = true
                        list[idx].selfDestructSeconds = nil
                        list[idx].selfDestructIn = nil
                    }
                    recomputeMessageClusters(&list)
                    messagesByChatId[chatId] = list
                    if chatId == selectedChatId { activeChatDirty = true }
                }

            case "updateMessageContentOpened":
                if let chatId = update["chat_id"].int64Value,
                   let msgId = update["message_id"].int64Value,
                   var list = messagesByChatId[chatId],
                   let idx = list.lastIndex(where: { $0.id == msgId }) {
                    if let ttl = list[idx].selfDestructSeconds {
                        if ttl == 0 {
                            list[idx].selfDestructIn = 1.0
                        } else if list[idx].selfDestructIn == nil {
                            list[idx].selfDestructIn = Double(ttl)
                        }
                    }
                    messagesByChatId[chatId] = list
                    if chatId == selectedChatId { activeChatDirty = true }
                }

            case "updateChatMessageAutoDeleteTime":
                if let chatId = update["chat_id"].int64Value {
                    let secs = update["message_auto_delete_time"].intValue ?? 0
                    if activeRichPeerExtras?.chatId == chatId {
                        activeRichPeerExtras?.autoDeleteTimeSeconds = secs
                    }
                }

            case "updateMessageEdited":
                if let chatId = update["chat_id"].int64Value,
                   let msgId = update["message_id"].int64Value,
                   var list = messagesByChatId[chatId],
                   let idx = list.lastIndex(where: { $0.id == msgId }) {
                    let editUnix = update["edit_date"].int64Value ?? 0
                    if editUnix > 0 {
                        list[idx].editedAt = Date(timeIntervalSince1970: TimeInterval(editUnix))
                    }
                    switch TDLibMapper.parseReplyMarkup(update["reply_markup"]) {
                    case .inlineKeyboard(let rows):
                        list[idx].inlineKeyboardRows = rows
                    case .none where update["reply_markup"] == .null:
                        list[idx].inlineKeyboardRows = []
                    default:
                        break
                    }
                    messagesByChatId[chatId] = list
                    if chatId == selectedChatId { activeChatDirty = true }
                }

            case "updateMessageIsPinned":
                if let chatId = update["chat_id"].int64Value,
                   let msgId = update["message_id"].int64Value,
                   var list = messagesByChatId[chatId],
                   let idx = list.lastIndex(where: { $0.id == msgId }) {
                    list[idx].isPinned = update["is_pinned"].boolValue ?? false
                    messagesByChatId[chatId] = list
                    if chatId == selectedChatId { activeChatDirty = true }
                }

            case "updateMessageInteractionInfo":
                if let chatId = update["chat_id"].int64Value,
                   let msgId = update["message_id"].int64Value {
                    let info = TDLibMapper.parseInteractionInfo(update["interaction_info"])
                    let reactionCustomIds = info.reactions.compactMap(\.customEmojiId).filter { $0 != 0 }
                    if reactionCustomIds.isEmpty == false {
                        ensureCustomEmojisLoaded(reactionCustomIds)
                    }
                    if var list = messagesByChatId[chatId],
                       let idx = list.lastIndex(where: { $0.id == msgId }) {
                        list[idx].reactions = info.reactions
                        list[idx].viewsCount = info.views
                        list[idx].replyThreadCount = info.replies
                        list[idx].replyCommentCount = info.replies ?? 0
                        list[idx].recentReplierPeerIds = info.recentReplierPeerIds
                        if info.hasReplyInfo {
                            list[idx].canGetMessageThread = true
                        }
                        messagesByChatId[chatId] = list
                        if chatId == selectedChatId { activeChatDirty = true }
                    }
                    if activeCommentsChannelPost?.chatId == chatId,
                       activeCommentsChannelPost?.id == msgId,
                       let replies = info.replies {
                        activeCommentsChannelPost?.replyCommentCount = replies
                    }
                    mutateActiveCommentsThreadMessageIfPresent(chatId: chatId, messageId: msgId) { targetMsg in
                        targetMsg.reactions = info.reactions
                        targetMsg.viewsCount = info.views
                    }
                }

            case "updateDeleteMessages":
                let isPermanent = update["is_permanent"].boolValue ?? false
                let fromCache = update["from_cache"].boolValue ?? false
                if isPermanent, fromCache == false,
                   let chatId = update["chat_id"].int64Value,
                   let ids = update["message_ids"].arrayValue?.compactMap(\.int64Value) {
                    let idSet = Set(ids)
                    if chatId == activeDiscussionThreadTarget?.discussionChatId {
                        removeActiveCommentsThreadMessagesIfPresent(chatId: chatId, ids: idSet)
                    }
                    if let list = messagesByChatId[chatId] {
                    let presentIds = idSet.filter { targetId in list.contains { $0.id == targetId } }
                    if !presentIds.isEmpty {
                        if chatId == selectedChatId
                            && !isUserLiveScrolling
                            && presentIds.count <= 24
                            && deletingMessageIds.count < 32
                            && NSApplication.shared.isActive
                        {
                            let newlyDisintegrating = presentIds.subtracting(deletingMessageIds)
                            if !newlyDisintegrating.isEmpty {
                                animateRemoteMessageDisintegration(chatId: chatId, ids: newlyDisintegrating)
                            }
                            // Never immediately remove IDs already in `deletingMessageIds`.
                        } else {
                            let immediateRemovalIds = idSet.subtracting(deletingMessageIds)
                            if !immediateRemovalIds.isEmpty {
                                var updatedList = list
                                updatedList.removeAll { immediateRemovalIds.contains($0.id) }
                                recomputeMessageClusters(&updatedList)
                                messagesByChatId[chatId] = updatedList
                                if chatId == selectedChatId { activeChatDirty = true }
                            }
                        }
                    }
                    }
                }

            case "updateFile":
                if let state = TDLibMapper.parseFile(update["file"]) {
                    if ingestFileState(state) {
                        dialogsDirty = true
                    }
                }

            case "updateSavedAnimations":
                refreshSavedGifs = true

            case "updateInstalledStickerSets":
                refreshStickers = true

            case "updateRecentStickers":
                if !(update["is_attached"].boolValue ?? false) {
                    Task { _ = await getRecentStickersList() }
                }

            case "updateFavoriteStickers":
                Task { _ = await getFavoriteStickersList() }

            case "updateChatOnlineMemberCount":
                if let chatId = update["chat_id"].int64Value,
                   var dialog = dialogsById[chatId],
                   case .members(let total, _) = dialog.presence
                {
                    let online = max(0, update["online_member_count"].intValue ?? 0)
                    let nextPresence = PresenceState.members(total: total, online: online)
                    if dialog.presence != nextPresence {
                        dialog.presence = nextPresence
                        dialogsById[chatId] = dialog
                        if selectedChatId == chatId { selectedDialog = dialog }
                        dialogsDirty = true
                    }
                }

            case "updateCall":
                handleCallUpdate(update["call"])

            case "updateNewCallSignalingData":
                if let callId = update["call_id"].int32Value,
                   let b64 = update["data"].stringValue,
                   let raw = Data(base64Encoded: b64)
                {
                    CallMediaController.shared.receiveSignalingData(callId: callId, data: raw)
                }

            case "updateGroupCall":
                applyLiveGroupCall(update["group_call"])

            case "updateGroupCallParticipant":
                if let callId = update["group_call_id"].int32Value {
                    applyLiveGroupCallParticipant(groupCallId: callId, update["participant"])
                }

            case "updateChatActiveStories":
                ingestChatActiveStoriesUpdate(update["active_stories"])

            case "updateStory":
                ingestLiveStoryUpdate(update["story"])

            case "updateStoryDeleted":
                if let posterChatId = update["story_poster_chat_id"].int64Value,
                   let storyId = update["story_id"].int32Value
                {
                    handleStoryDeletedUpdate(posterChatId: posterChatId, storyId: storyId)
                }

            case "updateStoryPostSucceeded":
                handleStoryPostSucceededUpdate(
                    storyJson: update["story"],
                    oldStoryId: update["old_story_id"].int32Value ?? 0
                )

            case "updateStoryPostFailed":
                handleStoryPostFailedUpdate(
                    storyJson: update["story"],
                    errorJson: update["error"],
                    errorTypeJson: update["error_type"]
                )

            case "updateOwnedStarCount":
                if let stars = update["star_amount"]["star_count"].int64Value ?? update["star_count"].int64Value {
                    ownedStarCount = stars
                }

            case "updateUnreadMessageCount":
                if update["chat_list"].typeName == "chatListMain" {
                    serverMainUnreadMessages = max(0, update["unread_count"].intValue ?? 0)
                    serverMainUnmutedUnreadMessages = max(0, update["unread_unmuted_count"].intValue ?? 0)
                    dialogsDirty = true
                }

            default:
                break
            }
        }

        // Single coalesced rebuild at the end of the ~32ms batch (deferred if user is actively live-scrolling).
        if dialogsDirty {
            if isUserLiveScrolling || isOutgoingSendQuietWindowActive {
                pendingDialogsRebuildAfterScroll = true
            } else {
                rebuildFilteredDialogs()
            }
        }
        if activeChatDirty {
            if !pendingActiveChatIncomingItems.isEmpty, let cid = selectedChatId {
                let nearBottom = !detachedSliceChatIds.contains(cid)
                    && ((readingAnchorsByChatId[cid]?.distFromBottom ?? 0) <= 140)
                MessageEntranceCoordinator.shared.registerIncomingBatch(
                    items: pendingActiveChatIncomingItems,
                    soundEnabled: soundEffectsEnabled,
                    isNearBottom: nearBottom,
                    isLiveScrolling: isUserLiveScrolling
                )
            }
            syncActiveChatDerivedMessages()
        }
        if (dialogsDirty || activeChatDirty) && !isUserLiveScrolling {
            scheduleDiskCacheSave()
        }

        // Handle rare out-of-order chats or joined groups/channels asynchronously
        if missingChatsToFetch.isEmpty == false {
            fetchMissingChatsInBackground(missingChatsToFetch)
        }
        if supergroupsToMaterialize.isEmpty == false || basicGroupsToMaterialize.isEmpty == false {
            materializeJoinedGroupsInBackground(supergroups: supergroupsToMaterialize, basicGroups: basicGroupsToMaterialize)
        }
        if refreshSavedGifs {
            Task { _ = await getSavedAnimations() }
        }
        if refreshStickers {
            Task { _ = await getInstalledStickerSets() }
        }
        for state in pendingAuthStates {
            await handleAuthStateTransition(state)
        }
    }

    // MARK: - Internal Auth & State Helpers

    internal func isActiveMemberStatus(_ status: TDJSON) -> Bool {
        switch status.typeName {
        case "chatMemberStatusCreator", "chatMemberStatusAdministrator", "chatMemberStatusMember":
            return true
        case "chatMemberStatusRestricted":
            return status["is_member"].boolValue ?? false
        default:
            return false
        }
    }

    internal func applySinglePosition(_ pos: ChatListPositionEntry, to positions: inout [ChatListPositionEntry]) {
        positions.removeAll { $0.list == pos.list }
        if pos.order != 0 {
            positions.append(pos)
        }
    }

    internal func registerAvatarAssociation(chatId: Int64, oldFileId: Int32?, newFileId: Int32?) {
        if let oldFileId, oldFileId != newFileId {
            avatarChatIdsByFileId[oldFileId]?.remove(chatId)
        }
        if let newFileId, newFileId > 0 {
            avatarChatIdsByFileId[newFileId, default: []].insert(chatId)
        }
    }

    private func handleAuthStateTransition(_ state: AuthState) async {
        switch state {
        case .waitTdlibParameters:
            await sendTdlibParameters()
            await syncProxyToTDLib()
            await loadCountriesCatalog()

        case .waitPhoneNumber:
            hasAuthorizedSession = false
            UserDefaults.standard.set(false, forKey: hasAuthorizedSessionKey)
            GramgramDiskCache.clear(slot: accountSlot)
            await loadCountriesCatalog()
            if prefersQrLoginOnWaitPhone {
                await requestQrCodeLogin()
            }

        case .waitOtherDeviceConfirmation:
            hasAuthorizedSession = false
            UserDefaults.standard.set(false, forKey: hasAuthorizedSessionKey)
            GramgramDiskCache.clear(slot: accountSlot)

        case .ready:
            hasAuthorizedSession = true
            UserDefaults.standard.set(true, forKey: hasAuthorizedSessionKey)
            authErrorMessage = nil
            await bootstrapAuthenticatedWorkspace()
            AccountSessionManager.shared.syncCurrentUserIntoRegistry(from: self)

        case .closed:
            dialogsById.removeAll()
            chatIdsByPeerUserId.removeAll()
            chatIdBySupergroupId.removeAll()
            chatIdByBasicGroupId.removeAll()
            storyRingByChatId.removeAll()
            cachedThreadCommentsByKey.removeAll()
            activeDiscussionThreadTarget = nil
            activeCommentsChannelPost = nil
            activeCommentsThreadMessages = []
            activeCommentsReplyTarget = nil
            avatarChatIdsByFileId.removeAll()
            pendingPositionsByChatId.removeAll()
            hasLoadedAllChats.removeAll()
            inFlightChatLoads.removeAll()
            requestedGroupMaterializations.removeAll()
            replyKeyboardsByChatId.removeAll()
            replyMarkupMessageIdByChatId.removeAll()
            chatBaseCanSendByChatId.removeAll()
            messageThreadTargets.removeAll()
            callAutoDismissTask?.cancel()
            callAutoDismissTask = nil
            dismissedCallIds.removeAll()
            activeCall = nil
            activeChatTypingSubtitle = nil
            activeReplyKeyboard = nil
            isReplyKeyboardExpanded = false
            activeChatOpenedLastReadInboxId = 0
            activeChatOpenedUnreadCount = 0
            activeWebAppSession = nil
            isMyProfilePresented = false
            pendingCustomEmojiIds.removeAll()
            inFlightCustomEmojiIds.removeAll()
            customEmojiCoalesceTask?.cancel()
            customEmojiCoalesceTask = nil
            customEmojiVersionBumpTask?.cancel()
            customEmojiVersionBumpTask = nil
            dismissToast()
            forumTopicsByChatId.removeAll()
            activeForumTopics = []
            selectedForumTopicId = nil
            dialogs = []
            filteredDialogs = []
            archivedDialogs = []
            messagesByChatId.removeAll()
            activeMessages = []
            pinnedMessagesInActiveDialog = []
            selectedDialog = nil
            currentUser = nil
            updateUnreadTotalsAndDockBadge(mainTotal: 0, archiveTotal: 0)
            hasStartedEngine = false
            startEngineIfNeeded()

        default:
            break
        }
    }

    private func sendTdlibParameters() async {
        let dbDir = tdlibRootDirectory.appendingPathComponent("database", isDirectory: true).path
        let filesDir = tdlibRootDirectory.appendingPathComponent("files", isDirectory: true).path
        try? FileManager.default.createDirectory(atPath: dbDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(atPath: filesDir, withIntermediateDirectories: true)

        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let creds = apiCredentials

        do {
            _ = try await engine.send([
                "@type": "setTdlibParameters",
                "use_test_dc": false,
                "database_directory": .string(dbDir),
                "files_directory": .string(filesDir),
                "database_encryption_key": "",
                "use_file_database": true,
                "use_chat_info_database": true,
                "use_message_database": true,
                "use_secret_chats": true,
                "api_id": .int(Int64(creds.apiId)),
                "api_hash": .string(creds.apiHash),
                "system_language_code": .string(Locale.current.language.languageCode?.identifier ?? "en"),
                "device_model": "Mac",
                "system_version": .string(osVersion),
                "application_version": "1.0.0"
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    internal func syncProxyToTDLib() async {
        let settings = proxySettings
        guard settings.isEnabled,
              settings.server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
              settings.port > 0
        else {
            await engine.sendFireAndForget(["@type": "disableProxy"])
            return
        }

        let proxyType: TDJSON
        switch settings.kind {
        case .none:
            await engine.sendFireAndForget(["@type": "disableProxy"])
            return
        case .socks5(let username, let password):
            proxyType = [
                "@type": "proxyTypeSocks5",
                "username": .string(username),
                "password": .string(password)
            ]
        case .mtproto(let secret):
            proxyType = [
                "@type": "proxyTypeMtproto",
                "secret": .string(secret)
            ]
        case .http(let username, let password, let httpOnly):
            proxyType = [
                "@type": "proxyTypeHttp",
                "username": .string(username),
                "password": .string(password),
                "http_only": .bool(httpOnly)
            ]
        }

        do {
            _ = try await engine.send([
                "@type": "addProxy",
                "server": .string(settings.server.trimmingCharacters(in: .whitespacesAndNewlines)),
                "port": .int(Int64(settings.port)),
                "enable": true,
                "type": proxyType
            ])
        } catch {
            authErrorMessage = error.message
        }
    }

    private func loadCountriesCatalog() async {
        guard let response = try? await engine.send(["@type": "getCountries"]),
              let rawCountries = response["countries"].arrayValue
        else {
            return
        }
        var parsed: [CountryCallingCode] = []
        for country in rawCountries where (country["is_hidden"].boolValue ?? false) == false {
            let iso = country["country_code"].stringValue ?? ""
            let name = country["english_name"].stringValue ?? country["name"].stringValue ?? ""
            let codes = country["calling_codes"].arrayValue?.compactMap(\.stringValue) ?? []
            if let primaryCode = codes.first, iso.isEmpty == false, name.isEmpty == false {
                parsed.append(CountryCallingCode(countryCode: iso, name: name, callingCode: primaryCode))
            }
        }
        if parsed.isEmpty == false {
            countries = parsed.sorted { $0.name < $1.name }
        }
    }

    private func bootstrapAuthenticatedWorkspace() async {
        loadPersistedRecentSearchesIfNeeded()
        await refreshMyFullProfile()

        // Kick off exhaustive main & archive loading concurrently so ALL joined groups, channels, bots, and DMs populate.
        Task { await loadChatsExhaustively(for: .main) }
        Task { await loadChatsExhaustively(for: .archive) }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            await loadActiveStoryRings()
        }
        if let activeChatId = selectedChatId {
            Task {
                await engine.sendFireAndForget(["@type": "openChat", "chat_id": .int(activeChatId)])
                await loadInitialHistory(for: activeChatId)
                if dialogsById[activeChatId]?.isForum == true {
                    await loadForumTopics(for: activeChatId)
                }
                await loadActivePeerFullInfo(for: activeChatId)
            }
        }
        Task {
            _ = await getSavedAnimations()
            _ = await getInstalledStickerSets()
            await loadGreetingStickersIfNeeded()
            await refreshStorageStatistics()
        }
    }

    /// Updates the per-file `FileTransferSlot` and returns `true` if any sidebar dialog's `avatarLocalURL` on
    /// newly resolved. Zero synchronous `FileManager.fileExists` syscalls `@MainActor` (`TDFileTransferState.localURL` already.
    @discardableResult
    internal func ingestFileState(_ state: TDFileTransferState) -> Bool {
        fileStates[state.fileId] = state
        TDLibMediaStreamLoader.shared.updateFileSnapshot(state)
        if let slot = fileSlotsById[state.fileId] {
            slot.apply(state)
        }
        guard let url = state.localURL else {
            return false
        }

        let wasNewURL = (localFileURLs[state.fileId] != url)
        localFileURLs[state.fileId] = url
        if let slot = fileSlotsById[state.fileId], slot.localURL != url {
            slot.localURL = url
        }
        requestedDownloadFileIds.remove(state.fileId)
        if wasNewURL && customEmojiFileIds.contains(state.fileId) {
            scheduleCustomEmojiRenderVersionBump()
        }

        guard wasNewURL, let linkedChatIds = avatarChatIdsByFileId[state.fileId], linkedChatIds.isEmpty == false else {
            return false
        }
        var didMutateDialogAvatar = false
        for chatId in linkedChatIds {
            if var dialog = dialogsById[chatId], dialog.avatarLocalURL != url {
                dialog.avatarLocalURL = url
                dialog.avatarMinithumbnail = nil
                dialogsById[chatId] = dialog
                didMutateDialogAvatar = true
            }
        }
        if !publicSearchDialogs.isEmpty {
            var updatedPublic = publicSearchDialogs
            var didMutatePublic = false
            for idx in updatedPublic.indices {
                if updatedPublic[idx].avatarFileId == state.fileId && updatedPublic[idx].avatarLocalURL != url {
                    updatedPublic[idx].avatarLocalURL = url
                    updatedPublic[idx].avatarMinithumbnail = nil
                    didMutatePublic = true
                }
            }
            if didMutatePublic {
                publicSearchDialogs = updatedPublic
            }
        }
        return didMutateDialogAvatar
    }

    // MARK: - Persisted Sidebar Recent Searches (`Messages.app` & `tdesktop`)

    private var recentSearchPeersDefaultsKey: String {
        "gramgram.recentSearchPeers.\(tdlibRootDirectory.lastPathComponent)"
    }

    private var recentSearchQueriesDefaultsKey: String {
        "gramgram.recentSearchQueries.\(tdlibRootDirectory.lastPathComponent)"
    }

    public func loadPersistedRecentSearchesIfNeeded() {
        let ud = UserDefaults.standard
        if let rawIds = ud.array(forKey: recentSearchPeersDefaultsKey) as? [NSNumber] {
            recentSearchPeerChatIds = rawIds.map(\.int64Value)
        }
        if let rawQueries = ud.stringArray(forKey: recentSearchQueriesDefaultsKey) {
            recentSearchQueries = rawQueries
        }
    }

    public func recordRecentSearchSelection(chatId: Int64?, query: String? = nil) {
        let ud = UserDefaults.standard
        if let chatId, chatId != 0 {
            var nextPeers = recentSearchPeerChatIds.filter { $0 != chatId }
            nextPeers.insert(chatId, at: 0)
            if nextPeers.count > 12 {
                nextPeers = Array(nextPeers.prefix(12))
            }
            if recentSearchPeerChatIds != nextPeers {
                recentSearchPeerChatIds = nextPeers
                ud.set(nextPeers.map { NSNumber(value: $0) }, forKey: recentSearchPeersDefaultsKey)
            }
        }
        if let rawQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines),
           rawQuery.count >= 2
        {
            var nextQueries = recentSearchQueries.filter { $0.caseInsensitiveCompare(rawQuery) != .orderedSame }
            nextQueries.insert(rawQuery, at: 0)
            if nextQueries.count > 8 {
                nextQueries = Array(nextQueries.prefix(8))
            }
            if recentSearchQueries != nextQueries {
                recentSearchQueries = nextQueries
                ud.set(nextQueries, forKey: recentSearchQueriesDefaultsKey)
            }
        }
    }

    public func removeRecentSearchQuery(_ query: String) {
        let next = recentSearchQueries.filter { $0 != query }
        if recentSearchQueries != next {
            recentSearchQueries = next
            UserDefaults.standard.set(next, forKey: recentSearchQueriesDefaultsKey)
        }
    }

    public func clearRecentSearches() {
        recentSearchPeerChatIds = []
        recentSearchQueries = []
        let ud = UserDefaults.standard
        ud.set([NSNumber](), forKey: recentSearchPeersDefaultsKey)
        ud.set([String](), forKey: recentSearchQueriesDefaultsKey)
    }

    /// Returns up to `8` recent peers for the `4`-column Apple `Messages.app` Search Focus Grid: Prioritizes /
    /// explicit `recentSearchPeerChatIds`, and seamlessly backfills with `recentlyOpenedChatOrder` top active peers on first.
    public var resolvedRecentSearchDialogs: [DialogSummary] {
        var ordered: [DialogSummary] = []
        var seen = Set<Int64>()

        for cid in recentSearchPeerChatIds {
            if let d = dialogsById[cid], seen.insert(d.id).inserted {
                ordered.append(d)
                if ordered.count >= 8 { return ordered }
            }
        }

        if UserDefaults.standard.object(forKey: recentSearchPeersDefaultsKey) == nil {
            for cid in recentlyOpenedChatOrder {
                if let d = dialogsById[cid], d.kind != .savedMessages, seen.insert(d.id).inserted {
                    ordered.append(d)
                    if ordered.count >= 8 { return ordered }
                }
            }
            for d in filteredDialogs where d.kind != .savedMessages {
                if seen.insert(d.id).inserted {
                    ordered.append(d)
                    if ordered.count >= 8 { return ordered }
                }
            }
        }
        return ordered
    }

    /// Coalesces `customEmojiRenderVersion` bumps into ~80ms batches so bursts of `.webp` thumbnail never
    /// completions churn SwiftUI.
    internal func scheduleCustomEmojiRenderVersionBump() {
        guard customEmojiVersionBumpTask == nil else { return }
        customEmojiVersionBumpTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard Task.isCancelled == false, let self else { return }
            self.customEmojiVersionBumpTask = nil
            self.customEmojiRenderVersion &+= 1
        }
    }

    /// Presents a 100% native macOS HIG alert dialog (matching Apple `Messages.app` & Telegram Desktop boxes).
    /// `show_alert`
    public func presentNativeAlert(title: String = "Gramgram", message: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMessage.isEmpty else { return }
        activeToast = nil
        activeNativeAlert = TelegramNativeAlert(
            title: cleanTitle.isEmpty ? "Gramgram" : cleanTitle,
            message: cleanMessage
        )
    }

    /// Suppresses obtrusive floating toasts for routine inline actions; routes bot callback messages and to
    /// errors native macOS HIG alerts.
    public func presentToast(
        _ title: String,
        subtitle: String? = nil,
        kind: GramgramToastKind = .info,
        duration: Double = 2.6
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return }
        let cleanSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        activeToast = nil
        toastDismissTask?.cancel()
        toastDismissTask = nil

        switch kind {
        case .botResponse:
            presentNativeAlert(
                title: (cleanSubtitle?.isEmpty == false) ? cleanSubtitle! : (selectedDialog?.title ?? "Telegram"),
                message: trimmed
            )
        case .error:
            let fullMessage = if let cleanSubtitle, !cleanSubtitle.isEmpty {
                "\(trimmed)\n\(cleanSubtitle)"
            } else {
                trimmed
            }
            presentNativeAlert(title: "Cannot Complete Action", message: fullMessage)
        case .success, .info, .copied, .muted, .warning:
            statusBannerMessage = trimmed
        }
    }

    /// Immediately dismisses any visible Liquid Glass toast banner.
    public func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        activeToast = nil
        statusBannerMessage = nil
    }

    internal func showTransientStatus(_ text: String) {
        let lower = text.lowercased()
        let inferredKind: GramgramToastKind = if lower.contains("copied") {
            .copied
        } else if lower.contains("unmute") {
            .muted(false)
        } else if lower.contains("mute") {
            .muted(true)
        } else if lower.contains("fail") || lower.contains("error") || lower.contains("invalid") || lower.contains("denied") {
            .error
        } else if lower.contains("available in") || lower.contains("no ") || lower.contains("not found") {
            .info
        } else {
            .success
        }
        presentToast(text, kind: inferredKind)
    }

    internal func updateUnreadTotalsAndDockBadge(mainTotal: Int, archiveTotal: Int) {
        if totalUnreadCount != mainTotal {
            totalUnreadCount = mainTotal
        }
        if archivedUnreadCount != archiveTotal {
            archivedUnreadCount = archiveTotal
        }
        refreshDockTileBadge()
    }

    /// Synchronizes the native macOS red Dock badge (`NSDockTile.contentView` + `badgeLabel`) immediately, so
    /// bypassing ad-hoc bundle `usernoted` suppression the Apple-Red unread counter always renders on the Dock icon.
    public func refreshDockTileBadge() {
        MacDockBadgeRenderer.applyUnreadCount(totalUnreadCount)
    }
}
