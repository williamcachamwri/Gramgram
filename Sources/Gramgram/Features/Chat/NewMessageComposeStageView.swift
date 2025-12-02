import AppKit
import SwiftUI

/// 1:1 Apple `Messages.app` macOS Tahoe inline "New Message" (`"To:"` / `"Đến:"`) stage:
/// - **Top**: Full-width `.adaptiveFunctionalGlass` capsule with `"To:"` prompt, live `@username / name / phone`
///   field, keyboard-navigable (`↑` / `↓` / `Return` / `Esc`) selection, and trailing circular `+` directory/group trigger.
/// - **Floating Dropdown Card**: Pure `.messagesFloatingSidebarGlass(cornerRadius: 16)` autocomplete card matching
///   `Messages.app` 1:1 (`#0A84FF` active row pill, `32pt` circular avatar, name + handle/phone, trailing `>` info button).
/// - **Bottom**: Identical Apple `Messages.app` Liquid Glass composer bar (`+` `[Message]` `😄`) so typing a message
///   and pressing `Return` immediately resolves the `"To:"` recipient, opens the chat, and sends with fly-up spring motion.
struct NewMessageComposeStageView: View {
    @Bindable var store: GramgramStore
    var router: WorkspaceSheetRouter
    @Binding var isSidebarVisible: Bool
    @Binding var composerFocusTick: Int

    @State private var highlightedIndex: Int = 0
    @State private var isPlusDirectoryPopoverPresented = false
    @State private var draftMessageText: String = ""
    @State private var isResolvingAndSending = false

    @FocusState private var isToFieldFocused: Bool
    @FocusState private var isDraftFieldFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var trimmedQuery: String {
        store.newMessageRecipientQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var candidates: [NewMessageRecipientCandidate] {
        store.resolvedNewMessageCandidates(for: store.newMessageRecipientQuery)
    }

    private var shouldShowDropdown: Bool {
        store.newMessageLockedRecipient == nil && !trimmedQuery.isEmpty && !candidates.isEmpty
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Subtle click-background to dismiss dropdown focus if needed
            Color.clear
                .contentShape(Rectangle())

            VStack(spacing: 0) {
                topToRecipientBar
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.top, 10)

                Spacer(minLength: 0)

                bottomDraftComposerBar
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.bottom, 10)
            }

            if shouldShowDropdown {
                recipientAutocompleteDropdown
                    .padding(.top, 54)
                    .padding(.leading, isSidebarVisible ? 26 : 96)
                    .transition(
                        .asymmetric(
                            insertion: .opacity
                                .combined(with: .scale(scale: 0.96, anchor: .topLeading))
                                .combined(with: .offset(y: -4)),
                            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .topLeading))
                        )
                    )
                    .zIndex(80)
            }
        }
        .animation(
            GramgramMotion.resolved(.spring(response: 0.28, dampingFraction: 0.86), reduceMotion: reduceMotion),
            value: shouldShowDropdown
        )
        .onAppear {
            highlightedIndex = 0
            DispatchQueue.main.async {
                isToFieldFocused = true
            }
        }
        .onChange(of: store.newMessageRecipientQuery) { _, _ in
            highlightedIndex = 0
        }
    }


}
