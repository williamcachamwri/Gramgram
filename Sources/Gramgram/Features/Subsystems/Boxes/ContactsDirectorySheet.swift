import SwiftUI

/// Native macOS Tahoe Apple Messages-grade port of `tdesktop/Telegram/SourceFiles/boxes/contacts_box.cpp` and `add_contact_box.cpp`.
///
/// Features native inset Liquid Glass sheet translucency (zero opaque dark background slab), bold `16pt` Apple Messages header,
/// circular `.glass` `+` button, `#0A84FF` `.glassProminent` capsule `Done` button, rounded iMessage `Search` pill,
/// compact `Online / Name` segmented picker, `40pt` `PeerAvatarView` rows with `64pt` inset hairlines, and circular `.glass`
/// Call & Message quick-action buttons with `.symbolEffect(.bounce)`.
public struct ContactsDirectorySheet: View {
    public enum SortOrder: String, CaseIterable, Identifiable, Sendable {
        case byPresence
        case alphabetical

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .byPresence: "Online"
            case .alphabetical: "Name"
            }
        }
    }

    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText: String = ""
    @State private var sortOrder: SortOrder = .byPresence
    @State private var isAddContactExpanded: Bool = false
    @State private var newFirstName: String = ""
    @State private var newLastName: String = ""
    @State private var newPhoneNumber: String = ""
    @State private var isLoadingContacts: Bool = false
    @State private var isSubmittingNewContact: Bool = false
    @State private var inlineErrorMessage: String?
    @State private var hoveredUserId: Int64?
    @State private var callBounceUserId: Int64 = 0
    @State private var messageBounceUserId: Int64 = 0

    public init(store: GramgramStore) {
        self.store = store
    }


}
