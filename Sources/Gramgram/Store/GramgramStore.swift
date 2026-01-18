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

}
