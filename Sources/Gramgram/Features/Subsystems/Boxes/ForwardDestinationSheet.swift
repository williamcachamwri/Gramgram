import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of `tdesktop/Telegram/SourceFiles/boxes/peer_list_box.cpp` and `share_box.cpp`.
///
/// Forwards real TDLib messages (`forwardMessages`) over native translucent Liquid Glass sheet surfaces
/// with a rounded iMessage `Search` pill, `40pt` `PeerAvatarView` rows, `64pt` inset hairlines, and copy/caption options.
public struct ForwardDestinationSheet: View {
    @Bindable public var store: GramgramStore
    private let explicitMessages: [ChatMessage]?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText: String = ""
    @State private var selectedTargetChatIds: Set<Int64> = []
    @State private var optionalComment: String = ""
    @State private var hideSenderName: Bool = false
    @State private var removeCaptions: Bool = false
    @State private var isForwarding: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, messagesToForward: [ChatMessage]? = nil) {
        self.store = store
        self.explicitMessages = messagesToForward
    }

    private var messages: [ChatMessage] {
        let source = explicitMessages ?? store.forwardingMessages
        return source.filter(\.canBeForwarded)
    }

    private var destinationDialogs: [DialogSummary] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.dialogs
            .filter { dialog in
                // Exclude read-only channels & restricted groups where the user lacks send permission (`1:1 tdesktop` `ShareBox`)
                guard dialog.kind == .savedMessages || store.effectivePermissions(for: dialog.id).canSendBasicMessages else {
                    return false
                }
                guard trimmed.isEmpty == false else { return true }
                return dialog.title.localizedStandardContains(trimmed)
                    || dialog.handle.localizedStandardContains(trimmed)
            }
            .sorted { lhs, rhs in
                if (lhs.kind == .savedMessages) != (rhs.kind == .savedMessages) {
                    return lhs.kind == .savedMessages
                }
                return lhs.lastActivityAt > rhs.lastActivityAt
            }
    }


}
