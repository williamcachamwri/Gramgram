import AppKit
import CoreImage
import SwiftUI
import UniformTypeIdentifiers

/// Native macOS Tahoe `Contacts.app`-styled My Profile sheet combining Telegram Desktop's My Profile capabilities
/// (`setName`, `setBio`, `setUsername`, `setProfilePhoto`, `postStory`, QR link sharing) with macOS `Contacts.app`
/// grouped cards over a pre-baked Gaussian-blurred avatar + dominant avatar color wash (`AvatarAtmosphericBackdropView`).
public struct MyProfileContactsSheetView: View {
    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isEditing: Bool = false
    @State private var draftFirstName: String = ""
    @State private var draftLastName: String = ""
    @State private var draftUsername: String = ""
    @State private var draftBio: String = ""

    @State private var isHoveringAvatar: Bool = false
    @State private var isSavingProfile: Bool = false
    @State private var isUpdatingPhoto: Bool = false
    @State private var isPostingStory: Bool = false
    @State private var pendingStoryURL: URL?
    @State private var pendingStoryCaption: String = ""

    @State private var isQRCodeExpanded: Bool = false
    @State private var isPrivacySheetPresented: Bool = false
    @State private var inlineErrorMessage: String?

    public init(store: GramgramStore) {
        self.store = store
    }

    private var user: TelegramUserProfile? {
        store.currentUser
    }

    private var profileShareLink: String {
        if let uname = user?.username.trimmingCharacters(in: .whitespacesAndNewlines),
           uname.isEmpty == false {
            return "https://t.me/\(uname)"
        }
        let fallbackId = user?.id ?? 0
        return fallbackId != 0 ? "tg://user?id=\(fallbackId)" : "https://telegram.org"
    }


}
