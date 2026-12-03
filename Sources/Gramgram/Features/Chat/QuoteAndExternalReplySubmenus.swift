import AppKit
import SwiftUI

/// Native AppKit `NSTextView` selection surface inside `MessageContextReactionOverlayView` so users can drag-highlight
/// any exact phrase of a message and quote-reply with 100% preserved `TextEntitySpan` formatting (`inputTextQuote`).
struct SelectableQuoteTextViewRepresentable: NSViewRepresentable {
    let sourceText: String
    @Binding var selectedQuote: String

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let tv = NSTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.isRichText = false
        tv.font = NSFont.systemFont(ofSize: 13)
        tv.textColor = NSColor.labelColor
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.string = sourceText
        tv.delegate = context.coordinator

        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if let tv = nsView.documentView as? NSTextView, tv.string != sourceText {
            tv.string = sourceText
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SelectableQuoteTextViewRepresentable

        init(parent: SelectableQuoteTextViewRepresentable) {
            self.parent = parent
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            let range = tv.selectedRange()
            if range.length > 0, let swiftRange = Range(range, in: tv.string) {
                let picked = String(tv.string[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                parent.selectedQuote = String(picked.prefix(1024))
            } else {
                parent.selectedQuote = ""
            }
        }
    }
}

/// Inline Quote-Selection Submenu (`1:1 tdesktop` `Reply with Quote`).
struct InlineQuoteSelectionSubmenuView: View {
    let message: ChatMessage
    let onBack: () -> Void
    let onConfirmQuote: (String) -> Void

    @State private var selectedSubstring: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("Select Text to Quote")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.top, 2)

            Text("Highlight the exact words or sentence below:")
                .font(.system(size: 11))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .padding(.horizontal, 6)

            SelectableQuoteTextViewRepresentable(
                sourceText: message.text,
                selectedQuote: $selectedSubstring
            )
            .frame(height: 118)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .padding(.horizontal, 4)

            HStack {
                Text(selectedSubstring.isEmpty ? "No selection yet" : "“\(selectedSubstring)”")
                    .font(.system(size: 11))
                    .foregroundStyle(selectedSubstring.isEmpty ? GramgramPalette.tertiaryLabel : GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Spacer()

                Button("Quote & Reply") {
                    let finalQuote = selectedSubstring.isEmpty
                        ? String(message.text.prefix(240))
                        : selectedSubstring
                    onConfirmQuote(finalQuote)
                }
                .buttonStyle(.glassProminent)
                .tint(GramgramPalette.iMessageBlue)
                .controlSize(.small)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
        }
    }
}

/// Inline External-Chat Destination Picker (`1:1 tdesktop` `Reply in Another Chat` -> `inputMessageReplyToExternalMessage`).
struct InlineExternalReplyChatPickerSubmenuView: View {
    @Bindable var store: GramgramStore
    let message: ChatMessage
    let quoteText: String?
    let onBack: () -> Void
    let onPickedChat: (Int64) -> Void

    @State private var filterQuery: String = ""

    private var candidateDialogs: [DialogSummary] {
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.dialogs.filter { d in
            guard d.id != message.chatId else { return false }
            guard d.kind == .savedMessages || store.effectivePermissions(for: d.id).canSendBasicMessages else {
                return false
            }
            guard !q.isEmpty else { return true }
            return d.title.localizedStandardContains(q) || d.handle.localizedStandardContains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("Reply in Another Chat")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.top, 2)

            TextField("Search chat…", text: $filterQuery)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .padding(.horizontal, 6)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 2) {
                    if let senderUid = message.senderUserId,
                       senderUid != 0,
                       senderUid != store.currentUser?.id,
                       store.dialogsById[message.chatId]?.kind.isGroupOrChannel == true
                    {
                        Button {
                            Task {
                                if let dmChatId = await store.openPrivateChat(userId: senderUid) {
                                    onPickedChat(dmChatId)
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "person.crop.circle.badge.plus")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 0.5) {
                                    Text("Reply Privately to \(message.senderName)")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(GramgramPalette.iMessageBlue)
                                        .lineLimit(1)
                                    Text("Direct Message")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(candidateDialogs.prefix(35)) { dialog in
                        Button {
                            onPickedChat(dialog.id)
                        } label: {
                            HStack(spacing: 8) {
                                PeerAvatarView(
                                    dialog: dialog,
                                    avatarURL: store.fileURL(for: dialog.avatarFileId),
                                    size: 24,
                                    isDecorative: true
                                )
                                Text(dialog.title)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 196)
        }
    }
}
