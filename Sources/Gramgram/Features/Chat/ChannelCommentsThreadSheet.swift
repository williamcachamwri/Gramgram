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


}
