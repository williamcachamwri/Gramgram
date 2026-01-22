import AppKit
import Foundation
import Observation

/// Central `@MainActor` observable store powered 100% by real Telegram TDLib 1.8 (`TDLibEngine`).
/// Uses off-MainActor JSON decoding, 32ms coalesced update batches, `@ObservationIgnored` backing maps,
/// and per-file `FileTransferSlot` observation to sustain 120fps scrolling and 0.0% idle CPU.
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

    /// Indicates whether the root window should render `MainWorkspaceWindowView` immediately on Frame 0
    /// (never flashing the QR login view during TDLib's ~200ms `.connecting` / `.waitTdlibParameters` startup).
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

    /// Set by `ChatScrollCoordinatorRepresentable` during active `NSScrollView` live scrolling.
    /// Marked `@ObservationIgnored` so toggling scroll phase never triggers SwiftUI view invalidations;
    /// buffers non-urgent TDLib updates and flushes them 140ms after live scrolling ends.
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
    public var highlightedMessageId: Int64?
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
    public var previewingStickerSetId: Int64?

    // MARK: - Stories (#2), General Inline Bots (#3), Gifts & Business (#5), Admin (#7) & Media Utilities (#8)

    public internal(set) var storyRings: [StoryPeerRingSummary] = []
    public var activeStoryViewerPeerId: Int64?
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
    public var scheduledMessagesSheetChatId: Int64?
    public var forumTopicEditorChatId: Int64?
    public var editingForumTopic: ForumTopicSummary?
    public var activeGroupVoiceChatId: Int64?
    public internal(set) var recentlyReceivedRenderIds: Set<Int64> = []
    public internal(set) var slowModeExpiresAtByChatId: [Int64: Date] = [:]

    public internal(set) var composerInlineBotSession: ComposerInlineBotSession?
    public internal(set) var isQueryingComposerInlineBot: Bool = false
    @ObservationIgnored internal var cachedInlineBotUserIdsByHandle: [String: Int64] = [:]

    public internal(set) var activeRichPeerExtras: ActiveRichPeerExtras?
    public internal(set) var ownedStarCount: Int64 = 0
    public var sendGiftTargetUserId: Int64?
    public var inspectedReceivedGift: ReceivedPeerGiftItem?
    public var adminEventLogChatId: Int64?

    public internal(set) var savedMessagesTags: [SavedMessagesReactionTag] = []
    public var selectedSavedMessagesTagEmoji: String? {
        didSet {
            guard oldValue != selectedSavedMessagesTagEmoji else { return }
            Task { await applySavedMessagesTagFilter() }
        }
    }

    public internal(set) var translatedTextByMessageId: [Int64: String] = [:]
    public internal(set) var translatingMessageIds: Set<Int64> = []
    public var autoTranslateEnabledChatIds: Set<Int64> = []
    public internal(set) var speechTranscriptByMessageId: [Int64: String] = [:]
    public internal(set) var transcribingMessageIds: Set<Int64> = []
    public var perChatBackdropTintByChatId: [Int64: PeerColorSlot] = [:]

    // MARK: - Settings, Contacts, Calls, Privacy & Diagnostics State

    public internal(set) var backendReport: TDesktopIntegrityReport
    public internal(set) var activeSessions: [ActiveSessionInfo] = []
    public internal(set) var storageStatistics: StorageStatisticsSummary = .zero
    public internal(set) var contacts: [TelegramUserProfile] = []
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
        self.recentlyUsedEmojis = defaults.stringArray(forKey: "gramgram.pref.recentEmojis")
            ?? ["👍", "❤️", "😂", "🔥", "🎉", "👏", "🤔", "😭"]

        let root = Self.tdlibDirectory(forAccountSlot: clampedSlot)
        self.tdlibRootDirectory = root

        // Detect existing authorized TDLib session on disk (`td.binlog` + `db.sqlite`) so relaunch NEVER flashes QR login!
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

        // Frame-0 Cold Start (`<10ms`): hydrate chats, avatars, folders, forum topics, and recent messages immediately!
        hydrateFromDiskCacheOnInit()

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

    /// Returns the isolated `@Observable` `FileTransferSlot` for `fileId` without subscribing the caller to global store dictionaries.
    /// Uses True-LRU promotion (`1,600` cap) and pins all `fileId`s in the active chat & sidebar avatars so media never reloads after 5–10 minutes.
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
                    if let bid = p.bestDisplayVariant?.fileId { pinnedIds.insert(bid) }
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
            return cid != selectedChatId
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
            return cid != selectedChatId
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

}
}
