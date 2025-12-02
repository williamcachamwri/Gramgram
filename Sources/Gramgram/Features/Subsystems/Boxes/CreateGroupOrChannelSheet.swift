import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Creation mode for `CreateGroupOrChannelSheet`, mapping `tdesktop` group, supergroup/forum, and channel flows.
public enum GroupOrChannelCreationMode: String, CaseIterable, Identifiable, Sendable {
    case basicGroup
    case supergroup
    case channel

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .basicGroup: "Group"
        case .supergroup: "Supergroup"
        case .channel: "Channel"
        }
    }

    public var namePlaceholder: String {
        switch self {
        case .basicGroup: "Group Name"
        case .supergroup: "Supergroup Name"
        case .channel: "Channel Name"
        }
    }

    public var subtitle: String {
        switch self {
        case .basicGroup: "Private group chat for friends and small teams."
        case .supergroup: "Community group with admin roles, unified history, and optional Topics."
        case .channel: "Broadcast announcements to unlimited subscribers."
        }
    }

    public var symbolName: String {
        switch self {
        case .basicGroup: "person.2.fill"
        case .supergroup: "person.3.fill"
        case .channel: "megaphone.fill"
        }
    }
}

/// Sleek, minimalist 1:1 Apple `Messages.app` & `Contacts.app` macOS Tahoe Liquid Glass sheet
/// for creating **Groups**, **Supergroups (with Forum Topics)**, and **Channels**.
public struct CreateGroupOrChannelSheet: View {
    private struct CandidateMember: Identifiable, Hashable {
        let userId: Int64
        let title: String
        let subtitle: String
        let avatarFileId: Int32?
        let colorSlot: PeerColorSlot
        let isOnline: Bool

        var id: Int64 { userId }
    }

    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var modePillNamespace

    @State private var mode: GroupOrChannelCreationMode
    @State private var title: String = ""
    @State private var aboutDescription: String = ""
    @State private var enableForumTopics: Bool = false
    @State private var selectedAvatarURL: URL?
    @State private var selectedAvatarPreview: NSImage?
    @State private var memberSearchQuery: String = ""
    @State private var selectedUserIds: [Int64] = []
    @State private var isCreating: Bool = false
    @State private var errorMessage: String?

    @FocusState private var isTitleFieldFocused: Bool

    public init(store: GramgramStore, initialMode: GroupOrChannelCreationMode = .basicGroup) {
        self.store = store
        self._mode = State(initialValue: initialMode)
    }

    private var candidateMembers: [CandidateMember] {
        var seen = Set<Int64>()
        if let meId = store.currentUser?.id {
            seen.insert(meId)
        }

}
}
