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

    public var body: some View {
        ZStack(alignment: .top) {
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .top) {
                    AvatarAtmosphericBackdropView(
                        avatarURL: store.currentUserAvatarURL,
                        fallbackPeerID: user?.id ?? 0,
                        fallbackColorSlot: user?.colorSlot,
                        height: 360,
                        intensity: 1.0
                    )
                    .allowsHitTesting(false)

                    VStack(spacing: GramgramSpacing.md) {
                        Spacer()
                            .frame(height: 44)

                        heroHeaderSection

                        if isQRCodeExpanded {
                            qrCodeShareCard
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        }

                        if let storyURL = pendingStoryURL {
                            storyComposerCard(for: storyURL)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if let inlineErrorMessage {
                            Text(inlineErrorMessage)
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.destructive)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, GramgramSpacing.lg)
                        }

                        profilePhotoAndStoryCard

                        contactDetailsAndBioCard

                        quickActionsCard
                    }
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.xl)
                }
            }

            floatingTopPillBar
        }
        .frame(minWidth: 460, idealWidth: 490, minHeight: 580, idealHeight: 640)
        .task {
            await store.refreshMyFullProfile()
            syncDraftsFromCurrentUser()
        }
        .sheet(isPresented: $isPrivacySheetPresented) {
            BlockAndPrivacyBoxSheet(store: store)
        }
    }


}
