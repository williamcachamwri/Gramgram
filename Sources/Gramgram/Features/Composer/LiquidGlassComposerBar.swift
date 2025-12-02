import AppKit
import AVFoundation
import CoreLocation
import MapKit
import SwiftUI
import UniformTypeIdentifiers

/// Armed send modifier selected from the composer's `+` **Send Later** menu.
private enum ArmedSendDeliveryOption: Equatable {
    case standard
    case silent
    case scheduled(Date)

    var badgeLabel: String? {
        switch self {
        case .standard:
            return nil
        case .silent:
            return "Send Without Sound"
        case .scheduled(let date):
            return "Send \(date.formatted(date: .abbreviated, time: .shortened))"
        }
    }
}

/// Sub-page inside the Apple Messages `+` Liquid Glass popover card (`#100` Item 5 — Image 5).
private enum PlusPopoverSubpage: Equatable {
    case root
    case music
    case location
    case contact
    case sendLater
    case messageEffects
}

/// Live `MKLocalSearch` place search item for sharing real venues/addresses (`0%` hardcoded city presets).
private struct MapSearchPlaceItem: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
}

/// Razor-sharp high-contrast Apple Messages + Telegram Desktop Liquid Glass composer bar wrapped in `GlassEffectContainer`.
///
/// Key guarantees:
/// - **Isolated `@FocusState` (`#100` Item 1.2)**: owns `@FocusState private var isTextFieldFocused: Bool` internally
///   (driven externally only via lightweight `focusRequestTick: Int`) so opening `+` or `🙂` popovers triggers `0`
///   body re-evaluations or scroll jumps in `ConversationDetailView`!
/// - **120Hz Local Keystroke Fast-Path (`@State private var draftInput`)**: `TextField` binds strictly to local `@State`.
/// - **Bot `Menu` Pill (`#100` Item 3)**: leading `.glassProminent` `Menu` capsule launching Bot Mini Web Apps or `/` commands.
/// - **Complete `+` Attachment Popover (`#100` Item 5)**: Photos & Videos, Document / File, Music / Audio, Poll,
///   Location (`MapKit` preview + Venue), Contact, Stickers, `#images`, Send Later, and Message Effects.
public struct LiquidGlassComposerBar: View {
    @Bindable public var store: GramgramStore
    public var router: WorkspaceSheetRouter
    public var focusRequestTick: Int

    @FocusState private var isTextFieldFocused: Bool
    @State private var draftInput: String = ""
    @State private var voiceRecorder = VoiceRecorderController()
    @State private var isPlusPopoverPresented = false
    @State private var plusPopoverPage: PlusPopoverSubpage = .root
    @State private var customScheduleDate: Date = Date().addingTimeInterval(3600)
    @State private var armedDeliveryOption: ArmedSendDeliveryOption = .standard
    @State private var isEmojiPopoverPresented = false
    @State private var initialEmojiTab: EmojiGifTabMode = .emoji
    @State private var isSlashCommandsPinnedOpen = false
    @State private var mentionResults: [ContactUserItem] = []
    @State private var sendPulseTrigger = 0
    @State private var emojiWinkTrigger = 0
    @State private var storeSyncDebounceTask: Task<Void, Never>?
    @State private var draftSaveTask: Task<Void, Never>?
    @State private var inlineGifDebounceTask: Task<Void, Never>?
    @State private var mentionSearchTask: Task<Void, Never>?
    @State private var lastTypingSentAt: Date = .distantPast

    // Location Subpage State
    @State private var locationSearchQuery: String = ""
    @State private var locationSearchResults: [MapSearchPlaceItem] = []
    @State private var locationSearchTask: Task<Void, Never>?
    @State private var locationLatitudeText: String = "10.7769"
    @State private var locationLongitudeText: String = "106.7009"
    @State private var locationVenueTitle: String = ""
    @State private var locationVenueAddress: String = ""
    @State private var locationCameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009),
            span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
        )
    )
    @State private var locationHelper = OneShotMacLocationFetcher()

    // Contact Subpage State
    @State private var contactSearchQuery: String = ""
    @State private var customContactFirstName: String = ""
    @State private var customContactLastName: String = ""
    @State private var customContactPhone: String = ""

    // Music Subpage State
    @State private var musicSearchQuery: String = ""
    @State private var musicTrackMessages: [ChatMessage] = []
    @State private var isLoadingMusicTracks = false
    @State private var musicSearchDebounceTask: Task<Void, Never>?
    @State private var previewingAudioFileId: Int32?
    @State private var musicPreviewPlayer: AVPlayer?
    @State private var pasteKeyMonitor: Any?
    @State private var slowModeShakeTrigger: Int = 0

    @Namespace private var composerGlassNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        store: GramgramStore,
        router: WorkspaceSheetRouter,
        focusRequestTick: Int = 0
    ) {
        self.store = store
        self.router = router
        self.focusRequestTick = focusRequestTick
    }

    private var hasTextToSend: Bool {
        !draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var composerPlaceholder: String {
        if let customPlaceholder = store.activeReplyKeyboard?.placeholder,
           !customPlaceholder.isEmpty {
            return customPlaceholder
        }
        if let dialog = store.selectedDialog {
            if dialog.kind == .channel {
                return "Broadcast"
            }
            if dialog.slowModeDelaySeconds > 0 && !store.effectivePermissions(for: dialog.id).isExemptFromSlowMode {
                return "Message · Slow mode (\(Self.formatSlowModeDurationLabel(dialog.slowModeDelaySeconds)))"
            }
        }
        return "Message"
    }

    private var activeInlineGifBotQuery: String? {
        let raw = draftInput
        let lowered = raw.lowercased()
        if lowered == "@gif" {
            return ""
        }
        if lowered.hasPrefix("@gif ") {
            return String(raw.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private var activeGroupMentionToken: String? {
        guard let dialog = store.selectedDialog,
              dialog.kind.isGroupOrChannel && dialog.kind != .channel,
              activeInlineGifBotQuery == nil else {
            return nil
        }
        let raw = draftInput
        guard !raw.isEmpty, let atIdx = raw.lastIndex(of: "@") else { return nil }
        if atIdx > raw.startIndex {
            let prevChar = raw[raw.index(before: atIdx)]
            if !prevChar.isWhitespace && prevChar != "\n" {
                return nil
            }
        }
        let afterAt = String(raw[raw.index(after: atIdx)...])
        if afterAt.contains(where: \.isWhitespace) || afterAt.count > 32 {
            return nil
        }
        return afterAt
    }

    private var matchingBotCommands: [BotCommandSummary] {
        let allCommands = store.activePeerFullInfo?.botCommands ?? []
        guard !allCommands.isEmpty else { return [] }

        let raw = draftInput
        if raw.hasPrefix("/") && !raw.contains(" ") && !raw.contains("\n") {
            let typed = String(raw.dropFirst()).lowercased()
            if typed.isEmpty {
                return allCommands
            }
            return allCommands.filter {
                $0.command.lowercased().hasPrefix(typed) || $0.summary.lowercased().contains(typed)
            }
        }
        return isSlashCommandsPinnedOpen ? allCommands : []
    }


}
