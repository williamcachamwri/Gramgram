import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. 1:1 `Contacts.app`-Styled Manage Owned Bot Sheet (Image 3 Content × Image 4 Design)

public struct ManageOwnedBotSheetView: View {
    @Bindable public var store: GramgramStore
    public let botUserId: Int64

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var draftName: String = ""
    @State private var botUsername: String = ""
    @State private var draftShortDescription: String = ""
    @State private var draftDescription: String = ""
    @State private var affiliateActive: Bool = false
    @State private var commands: [BotCommandSummary] = []
    @State private var editCommandsLink: String?
    @State private var editSettingsLink: String?

    @State private var isLoading: Bool = true
    @State private var isSaving: Bool = false
    @State private var isUpdatingPhoto: Bool = false
    @State private var isHoveringAvatar: Bool = false
    @State private var isCommandsExpanded: Bool = false
    @State private var isQRCodeVisible: Bool = false
    @State private var didSaveSuccess: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore, botUserId: Int64) {
        self.store = store
        self.botUserId = botUserId
    }

    private var botDialog: DialogSummary? {
        store.dialogsById.values.first { $0.peerId == botUserId && $0.kind == .bot }
    }

    private var botAvatarURL: URL? {
        if let d = botDialog {
            return d.avatarLocalURL ?? store.fileURL(for: d.avatarFileId)
        }
        return store.fileURL(for: store.usersById[botUserId]?.avatarFileId)
    }


}
