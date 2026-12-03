import SwiftUI

/// Native Apple Messages-styled sheet displaying a Broadcast Channel post's linked discussion thread with
/// (`getMessageThreadHistory`) live comment replies (`sendCommentReply`).
struct ChannelCommentsThreadSheet: View {
    @Bindable var store: GramgramStore
    let channelPost: ChatMessage

    @State private var comments: [ChatMessage] = []
    @State private var isLoading = true
    @State private var commentDraft = ""
    @State private var isSending = false
    @FocusState private var isCommentFocused: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            postExcerptBanner

            Divider()

            commentsScrollArea

            Divider()

            commentComposerBar
        }
        .frame(minWidth: 480, idealWidth: 520, minHeight: 460, idealHeight: 560)
        .background(GramgramPalette.conversationCanvas(colorScheme: colorScheme, highContrast: contrast == .increased))
        .task {
            await reloadComments()
            isCommentFocused = true
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Comments")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text(
                    comments.isEmpty && !isLoading
                        ? "Start the discussion"
                        : "\(GramgramStore.formatCompactCount(max(channelPost.replyCommentCount, comments.count))) comments"
                )
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            Spacer()

            Button("Done") {
                dismiss()
            }
            .buttonStyle(.glassProminent)
            .tint(GramgramPalette.iMessageBlue)
            .controlSize(.small)
            .focusEffectDisabled()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var postExcerptBanner: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(GramgramPalette.iMessageBlue)
                .frame(width: 3, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(channelPost.senderName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)
                    .lineLimit(1)

                Text(
                    channelPost.text.isEmpty
                        ? (channelPost.content.sidebarMediaBadge ?? "Channel Post")
                        : channelPost.text
                )
                .font(.system(size: 12))
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03))
    }

    @ViewBuilder
    private var commentsScrollArea: some View {
        if isLoading && comments.isEmpty {
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading comments…")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if comments.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                Text("No Comments Yet")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                Text("Be the first to reply to this post.")
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(comments) { comment in
                        commentRow(comment)
                    }
                }
                .padding(16)
            }
            .defaultScrollAnchor(.bottom)
        }
    }

    private func commentRow(_ comment: ChatMessage) -> some View {
        let avatarURL = comment.senderAvatarFileId.flatMap { store.fileURL(for: $0) }

        return HStack(alignment: .top, spacing: 10) {
            PeerAvatarView(
                peerID: comment.senderUserId ?? comment.senderChatId ?? comment.chatId,
                title: comment.senderName,
                avatarURL: avatarURL,
                size: 28,
                overridePalette: TelegramPeerColor(slot: comment.senderColorSlot),
                isDecorative: true
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(comment.senderName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(
                            GramgramPalette.senderTitleColor(
                                for: comment.senderColorSlot,
                                colorScheme: colorScheme,
                                highContrast: contrast == .increased
                            )
                        )
                        .lineLimit(1)

                    if !comment.formattedTimeShort.isEmpty {
                        Text(comment.formattedTimeShort)
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }
                }

                if !comment.formattedText.text.isEmpty {
                    FormattedTextView(
                        content: comment.formattedText,
                        isOutgoingBubble: false,
                        baseFont: GramgramTypography.bodyMessage,
                        baseFontSize: 13,
                        lineSpacing: 2,
                        cacheKey: "comment-\(comment.id)"
                    )
                } else if let badge = comment.content.sidebarMediaBadge {
                    Text(badge)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(GramgramPalette.incomingBubbleFill(colorScheme: colorScheme, highContrast: contrast == .increased))
            )

            Spacer(minLength: 24)
        }
    }

    private var commentComposerBar: some View {
        let trimmed = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        return HStack(spacing: 8) {
            TextField("", text: $commentDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(GramgramTypography.bodyMessage)
                .lineLimit(1...4)
                .focused($isCommentFocused)
                .overlay(alignment: .leading) {
                    if commentDraft.isEmpty {
                        Text("Add a comment…")
                            .font(GramgramTypography.bodyMessage)
                            .foregroundStyle(GramgramPalette.composerPlaceholder(for: colorScheme))
                            .allowsHitTesting(false)
                    }
                }
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) {
                        return .ignored
                    }
                    submitComment()
                    return .handled
                }

            Button {
                submitComment()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(
                        trimmed.isEmpty || isSending
                            ? GramgramPalette.secondaryLabel.opacity(0.45)
                            : GramgramPalette.iMessageBlue
                    )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .disabled(trimmed.isEmpty || isSending)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .adaptiveFunctionalGlass(
            in: RoundedRectangle(cornerRadius: 17, style: .continuous),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
        .padding(12)
    }

    private func reloadComments() async {
        isLoading = true
        let fetched = await store.fetchMessageComments(chatId: channelPost.chatId, messageId: channelPost.id)
        comments = fetched
        isLoading = false
    }

    private func submitComment() {
        let trimmed = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        commentDraft = ""
        isSending = true
        Task {
            await store.sendCommentReply(
                chatId: channelPost.chatId,
                threadMessageId: channelPost.id,
                text: trimmed
            )
            let updated = await store.fetchMessageComments(chatId: channelPost.chatId, messageId: channelPost.id)
            comments = updated
            isSending = false
            isCommentFocused = true
        }
    }
}
