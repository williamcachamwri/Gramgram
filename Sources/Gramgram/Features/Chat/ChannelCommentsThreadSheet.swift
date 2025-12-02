import SwiftUI

/// Native Apple Messages-styled sheet displaying a Broadcast Channel post's linked discussion thread
/// (`getMessageThreadHistory`) with live comment replies (`sendCommentReply`).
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

}
