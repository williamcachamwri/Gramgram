import AppKit
import SwiftUI

/// Snapshot of a right-clicked (or double-clicked) message cluster and its anchor point inside coordinate
/// ConversationDetailView's `"conversation-stage"` space AND global AppKit screen space.
public struct MessageContextOverlayTarget: Identifiable, Equatable {
    public let id: Int64
    public let messages: [ChatMessage]
    public let anchorPoint: CGPoint
    public let anchorScreenPoint: CGPoint
    public let isForumChat: Bool
    public let preselectedQuoteText: String?

    public init(
        messages: [ChatMessage],
        anchorPoint: CGPoint,
        anchorScreenPoint: CGPoint = .zero,
        isForumChat: Bool,
        preselectedQuoteText: String? = nil
    ) {
        self.id = messages.first?.id ?? messages.last?.id ?? 0
        self.messages = messages
        self.anchorPoint = anchorPoint
        self.anchorScreenPoint = anchorScreenPoint
        self.isForumChat = isForumChat
        self.preselectedQuoteText = preselectedQuoteText
    }
}

/// Custom Apple Messages + Telegram Desktop floating Liquid Glass right-click overlay.
public struct MessageContextReactionOverlayView: View {
    public let target: MessageContextOverlayTarget
    @Bindable public var store: GramgramStore
    public let presentsInFloatingPanel: Bool
    public let onIntrinsicSizeChange: ((CGSize) -> Void)?
    public let onReply: (ChatMessage) -> Void
    public let onEdit: (ChatMessage) -> Void
    public let onDismiss: () -> Void

    @State private var isReactionGridExpanded = false
    @State private var isConfirmingDeleteSubmenu = false
    @State private var isShowingActorsSubmenu = false
    @State private var selectedActorReactionFilter: String = "__all__"
    @State private var isShowingQuotePickerSubmenu = false
    @State private var interactionActors: [MessageInteractionActorItem] = []
    @State private var isLoadingActors = false
    @State private var capturedSelectedQuote: String?
    @State private var hoveredActionID: String?
    @State private var hasAppeared = false
    @State private var measuredStackHeight: CGFloat = 0

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        target: MessageContextOverlayTarget,
        store: GramgramStore,
        presentsInFloatingPanel: Bool = false,
        onIntrinsicSizeChange: ((CGSize) -> Void)? = nil,
        onReply: @escaping (ChatMessage) -> Void,
        onEdit: @escaping (ChatMessage) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.target = target
        self.store = store
        self.presentsInFloatingPanel = presentsInFloatingPanel
        self.onIntrinsicSizeChange = onIntrinsicSizeChange
        self.onReply = onReply
        self.onEdit = onEdit
        self.onDismiss = onDismiss
    }

    private var primaryMessage: ChatMessage {
        target.messages[0]
    }

    private var tailMessage: ChatMessage {
        target.messages[target.messages.count - 1]
    }

    /// Root captioned/interactive message in multi-photo albums (`messages[0]`), where TDLib attaches comment
    /// reactions, threads, and views (`#103` Item 1).
    private var interactionMessage: ChatMessage {
        target.messages.first(where: {
            !$0.reactions.isEmpty || $0.replyCommentCount > 0 || $0.canGetMessageThread
        }) ?? primaryMessage
    }

    private var isOutgoing: Bool {
        primaryMessage.isOutgoing
    }

    private var combinedCopyText: String {
        target.messages
            .map(\.text)
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private var primaryLocalMediaURL: URL? {
        switch primaryMessage.content {
        case .photo(let photo, _):
            store.fileURL(for: photo.bestDisplayVariant?.fileId)
                ?? store.fileURL(for: photo.previewVariant?.fileId)
        case .animation(let anim, _):
            store.fileURL(for: anim.fileId)
        case .video(let video, _):
            store.fileURL(for: video.fileId)
        case .videoNote(let vn):
            store.fileURL(for: vn.fileId)
        case .voiceNote(let vn, _):
            store.fileURL(for: vn.fileId)
        case .audio(let audio, _):
            store.fileURL(for: audio.fileId)
        case .document(let doc, _):
            store.fileURL(for: doc.fileId)
        case .sticker(let sticker), .animatedEmoji(let sticker, _):
            store.fileURL(for: sticker.fileId)
        default:
            nil
        }
    }

    @ViewBuilder
    private var menuStackCore: some View {
        VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 8) {
            MessageReactionPickerOverlayView(
                store: store,
                message: interactionMessage,
                isExpanded: $isReactionGridExpanded,
                onAfterSelectReaction: { _ in
                    onDismiss()
                }
            )

            if !isReactionGridExpanded {
                actionMenuCard
                    .transition(
                        .opacity.combined(
                            with: .scale(scale: 0.95, anchor: isOutgoing ? .topTrailing : .topLeading)
                        )
                    )
            }
        }
    }

    public var body: some View {
        Group {
            if presentsInFloatingPanel {
                menuStackCore
                    .padding(24)
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { proxy in
                        proxy.size
                    } action: { measured in
                        onIntrinsicSizeChange?(measured)
                    }
            } else {
                GeometryReader { geo in
                    let layout = computeOverlayPlacement(in: geo.size)

                    ZStack(alignment: .topLeading) {
                        // Full-stage transparent click/right-click catcher to dismiss cleanly
                        Color.black.opacity(0.001)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onDismiss()
                            }
                            .overlay {
                                BackdropRightClickDismissCatcher(onRightClick: onDismiss)
                            }

                        menuStackCore
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.size.height
                            } action: { h in
                                if h > 40 && abs(measuredStackHeight - h) > 1 {
                                    measuredStackHeight = h
                                }
                            }
                            .frame(width: layout.width, alignment: isOutgoing ? .trailing : .leading)
                            .scaleEffect(
                                hasAppeared ? 1.0 : 0.90,
                                anchor: isOutgoing ? .topTrailing : .topLeading
                            )
                            .opacity(hasAppeared ? 1.0 : 0.0)
                            .offset(x: layout.origin.x, y: layout.origin.y)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .onAppear {
            if let pre = target.preselectedQuoteText, !pre.isEmpty {
                capturedSelectedQuote = pre
            } else if let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
                let selRange = textView.selectedRange()
                if selRange.length > 0, let swiftRange = Range(selRange, in: textView.string) {
                    let candidate = String(textView.string[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !candidate.isEmpty && combinedCopyText.contains(candidate) {
                        capturedSelectedQuote = String(candidate.prefix(1024))
                    }
                }
            }
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    hasAppeared = true
                }
            }
        }
        .task(id: interactionMessage.id) {
            let dialogKind = store.dialogsById[interactionMessage.chatId]?.kind
            let canQueryActors = !interactionMessage.reactions.isEmpty
                || (interactionMessage.isOutgoing && (dialogKind == .basicGroup || dialogKind == .supergroup))
            guard canQueryActors else { return }
            isLoadingActors = true
            interactionActors = await store.fetchMessageViewersAndReactors(
                chatId: interactionMessage.chatId,
                messageId: interactionMessage.id,
                isOutgoing: interactionMessage.isOutgoing
            )
            isLoadingActors = false
        }
        .onKeyPress(.escape) {
            if isReactionGridExpanded {
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    isReactionGridExpanded = false
                }
            } else {
                onDismiss()
            }
            return .handled
        }
    }

    // MARK: - Clamped Stage Placement

    private func computeOverlayPlacement(in stageSize: CGSize) -> (origin: CGPoint, width: CGFloat) {
        let containerWidth: CGFloat = isReactionGridExpanded ? 316 : 292
        let effectiveHeight: CGFloat = isReactionGridExpanded
            ? max(364, measuredStackHeight)
            : (measuredStackHeight > 40 ? measuredStackHeight : estimatedCollapsedHeight)
        let sideMargin: CGFloat = 14
        let topMargin: CGFloat = 56
        let bottomMargin: CGFloat = 14

        let rawX: CGFloat = isOutgoing
            ? (target.anchorPoint.x - containerWidth + 24)
            : (target.anchorPoint.x - 24)

        let rawY: CGFloat = target.anchorPoint.y - 46

        let maxX = max(sideMargin, stageSize.width - containerWidth - sideMargin)
        let maxY = max(topMargin, stageSize.height - effectiveHeight - bottomMargin)

        let clampedX = min(max(rawX, sideMargin), maxX)
        let clampedY = min(max(rawY, topMargin), maxY)
        return (CGPoint(x: clampedX, y: clampedY), containerWidth)
    }

    private var estimatedCollapsedHeight: CGFloat {
        if isConfirmingDeleteSubmenu {
            return 46 + 8 + 138
        }
        var rowCount = 5 // Reply, Pin, Copy Link, Select, Delete
        if !interactionActors.isEmpty { rowCount += 1 }
        if showsViewInTopicRow { rowCount += 1 }
        if interactionMessage.canBeEdited && target.messages.count == 1 { rowCount += 1 }
        if !combinedCopyText.isEmpty { rowCount += 3 }
        if primaryMessage.canBeForwarded { rowCount += 1 }
        if case .animation = primaryMessage.content { rowCount += 1 }
        if case .sticker(let st) = primaryMessage.content, st.setId != 0 { rowCount += 1 }
        if case .photo = primaryMessage.content, primaryLocalMediaURL != nil { rowCount += 2 }
        if primaryLocalMediaURL != nil { rowCount += 3 }
        if case .document = primaryMessage.content { rowCount += 1 }
        return 46 + 8 + CGFloat(rowCount) * 31 + 22
    }

    private var showsViewInTopicRow: Bool {
        target.isForumChat
            && store.selectedForumTopicId == nil
            && primaryMessage.forumTopicId != nil
    }

    // MARK: - Bottom Floating Apple Messages Liquid Glass Action Card (`width: 224pt`, `cornerRadius: 14`)

    private var actionMenuCard: some View {
        let usesWideSubmenu = isShowingActorsSubmenu || isShowingQuotePickerSubmenu
        return VStack(alignment: .leading, spacing: 2) {
            if isConfirmingDeleteSubmenu {
                deleteConfirmationRows
            } else if isShowingActorsSubmenu {
                interactionActorsSubmenuRows
            } else if isShowingQuotePickerSubmenu {
                InlineQuoteSelectionSubmenuView(
                    message: interactionMessage,
                    onBack: {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                            isShowingQuotePickerSubmenu = false
                        }
                    },
                    onConfirmQuote: { pickedQuote in
                        let msg = interactionMessage
                        onDismiss()
                        store.beginReply(to: msg, quoteText: pickedQuote)
                    }
                )
            } else {
                standardActionRows
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(width: usesWideSubmenu ? 276 : 224)
        .messagesFloatingSidebarGlass(cornerRadius: 14, showsElevationShadow: true)
    }

    private var actorsSummaryTitle: String {
        let reactCount = interactionActors.filter { $0.reactionEmoji != nil || $0.customEmojiId != nil }.count
        let viewOnlyCount = interactionActors.count - reactCount
        if viewOnlyCount > 0 && reactCount > 0 {
            return "\(interactionActors.count) Seen · \(reactCount) Reacted"
        } else if viewOnlyCount > 0 {
            return "Seen by \(viewOnlyCount)"
        } else {
            return "\(interactionActors.count) \(interactionActors.count == 1 ? "Reaction" : "Reactions")"
        }
    }

    @ViewBuilder
    private var standardActionRows: some View {
        let perms = store.effectivePermissions(for: interactionMessage.chatId)

        if !interactionActors.isEmpty {
            contextActionRow(
                id: "seen-actors",
                title: actorsSummaryTitle,
                systemImage: interactionMessage.isOutgoing ? "checkmark.circle" : "heart.circle"
            ) {
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    isShowingActorsSubmenu = true
                }
            }
            menuDivider
        }

        if perms.canSendBasicMessages {
            contextActionRow(id: "reply", title: "Reply", systemImage: "arrowshape.turn.up.left") {
                let msg = interactionMessage
                onDismiss()
                onReply(msg)
            }

            if let quote = capturedSelectedQuote, !quote.isEmpty {
                contextActionRow(id: "quote-reply", title: "Quote Selected", systemImage: "quote.opening") {
                    let msg = interactionMessage
                    onDismiss()
                    store.beginReply(to: msg, quoteText: quote)
                }
            } else if !combinedCopyText.isEmpty {
                contextActionRow(id: "quote-picker", title: "Quote & Reply…", systemImage: "quote.opening") {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        isShowingQuotePickerSubmenu = true
                    }
                }
            }
        }

        if showsViewInTopicRow, let topicId = primaryMessage.forumTopicId {
            contextActionRow(id: "topic", title: "View in Topic", systemImage: "bubble.left.and.text.bubble.right") {
                let targetMsgId = primaryMessage.id
                onDismiss()
                store.selectForumTopic(topicId, focusMessageId: targetMsgId)
            }
        }

        if interactionMessage.canBeEdited && target.messages.count == 1 {
            contextActionRow(id: "edit", title: "Edit", systemImage: "pencil") {
                let msg = interactionMessage
                onDismiss()
                onEdit(msg)
            }
        }

        if perms.canPinMessages {
            contextActionRow(
                id: "pin",
                title: interactionMessage.isPinned ? "Unpin" : "Pin",
                systemImage: interactionMessage.isPinned ? "pin.slash" : "pin"
            ) {
                let chatId = interactionMessage.chatId
                let msgId = interactionMessage.id
                let currentlyPinned = interactionMessage.isPinned
                onDismiss()
                Task {
                    await store.toggleMessagePin(chatId: chatId, messageId: msgId, isPinned: currentlyPinned)
                }
            }
        }

        if perms.canSendBasicMessages || showsViewInTopicRow || (interactionMessage.canBeEdited && target.messages.count == 1) || perms.canPinMessages {
            menuDivider
        }

        if case .photo = primaryMessage.content,
           let imgURL = primaryLocalMediaURL,
           primaryMessage.selfDestructSeconds == nil,
           !perms.hasProtectedContent
        {
            contextActionRow(id: "copy-image", title: "Copy Image", systemImage: "photo.on.rectangle") {
                store.copyImageFileToPasteboard(imgURL)
                onDismiss()
            }

            contextActionRow(id: "save-image", title: "Save Image…", systemImage: "arrow.down.circle") {
                onDismiss()
                let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
                let dest = downloads.appendingPathComponent(imgURL.lastPathComponent)
                try? FileManager.default.removeItem(at: dest)
                try? FileManager.default.copyItem(at: imgURL, to: dest)
            }
        }

        if !combinedCopyText.isEmpty {
            let textToCopy = combinedCopyText
            contextActionRow(id: "copy-text", title: "Copy Text", systemImage: "doc.on.doc") {
                if let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
                   textView.selectedRange().length > 0
                {
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                } else {
                    store.copyToPasteboard(textToCopy)
                }
                onDismiss()
            }

            let msgForTranslate = primaryMessage
            let hasTranslation = (store.translatedTextByMessageId[msgForTranslate.id] != nil)
            contextActionRow(
                id: "translate",
                title: hasTranslation ? "Hide Translation" : "Translate",
                systemImage: "character.bubble"
            ) {
                onDismiss()
                Task { await store.translateMessage(msgForTranslate) }
            }
        }

        contextActionRow(id: "copy-link", title: "Copy Message Link", systemImage: "link") {
            let chatId = interactionMessage.chatId
            let msgId = interactionMessage.id
            onDismiss()
            Task {
                await store.copyMessageLink(chatId: chatId, messageId: msgId)
            }
        }

        if case .animation(let anim, _) = primaryMessage.content {
            contextActionRow(id: "save-gif", title: "Save to GIFs", systemImage: "star") {
                let fileId = anim.fileId
                onDismiss()
                Task { await store.addSavedAnimation(fileId: fileId) }
            }
        }

        if case .sticker(let sticker) = primaryMessage.content, sticker.setId != 0 {
            contextActionRow(id: "sticker-pack", title: "View Sticker Pack", systemImage: "face.smiling") {
                let setId = sticker.setId
                onDismiss()
                store.presentStickerSetPreview(setId: setId)
            }
        }

        if let localURL = primaryLocalMediaURL,
           FileManager.default.fileExists(atPath: localURL.path(percentEncoded: false)),
           primaryMessage.selfDestructSeconds == nil,
           !perms.hasProtectedContent
        {
            let defaultSaveName: String = switch primaryMessage.content {
            case .document(let doc, _):
                doc.fileName.isEmpty ? localURL.lastPathComponent : doc.fileName
            case .video(let vid, _):
                vid.fileName.isEmpty ? localURL.lastPathComponent : vid.fileName
            case .audio(let aud, _):
                aud.fileName.isEmpty ? localURL.lastPathComponent : aud.fileName
            default:
                localURL.lastPathComponent
            }

            if case .document = primaryMessage.content {
                contextActionRow(id: "open-file", title: "Open File", systemImage: "arrow.up.forward.app") {
                    onDismiss()
                    NSWorkspace.shared.open(localURL)
                }
            }

            contextActionRow(id: "save-as", title: "Save As…", systemImage: "square.and.arrow.down") {
                onDismiss()
                DispatchQueue.main.async {
                    let savePanel = NSSavePanel()
                    savePanel.title = "Save File As"
                    savePanel.nameFieldStringValue = defaultSaveName
                    savePanel.canCreateDirectories = true
                    if savePanel.runModal() == .OK, let destURL = savePanel.url {
                        try? FileManager.default.removeItem(at: destURL)
                        try? FileManager.default.copyItem(at: localURL, to: destURL)
                    }
                }
            }

            contextActionRow(id: "reveal-in-finder", title: "Reveal in Finder", systemImage: "folder") {
                onDismiss()
                NSWorkspace.shared.activateFileViewerSelecting([localURL])
            }

            contextActionRow(id: "quick-look", title: "Quick Look", systemImage: "eye") {
                onDismiss()
                MediaQuickLookCoordinator.shared.presentQuickLook(for: [localURL])
            }
        } else if case .document(let doc, _) = primaryMessage.content, doc.fileId != 0 {
            let docFileId = doc.fileId
            let isDownloadingDoc = store.fileStates[docFileId]?.isDownloadingActive == true
            contextActionRow(
                id: isDownloadingDoc ? "cancel-download" : "download-file",
                title: isDownloadingDoc ? "Cancel Download" : "Download File",
                systemImage: isDownloadingDoc ? "xmark.circle" : "arrow.down.circle"
            ) {
                onDismiss()
                if isDownloadingDoc {
                    store.cancelDownloadFile(fileId: docFileId)
                } else {
                    store.downloadFile(fileId: docFileId, priority: 32)
                }
            }
        }

        if primaryMessage.isOutgoing, primaryMessage.deliveryStatus == .sending, !primaryMessage.content.isPlainTextContent {
            contextActionRow(id: "cancel-upload", title: "Cancel Upload", systemImage: "xmark.circle") {
                let msg = primaryMessage
                onDismiss()
                Task { await store.cancelOutgoingUpload(msg) }
            }
        }

        if case .poll(let voterPoll) = primaryMessage.content, GramgramStore.canInspectPollVoters(voterPoll) {
            contextActionRow(id: "poll-voters", title: "View Results", systemImage: "person.2") {
                let chatId = primaryMessage.chatId
                let msgId = primaryMessage.id
                onDismiss()
                store.pollVotersTarget = PollVotersTarget(
                    chatId: chatId,
                    messageId: msgId,
                    question: voterPoll.question.text,
                    options: voterPoll.options
                )
            }
        }

        if case .poll(let poll) = primaryMessage.content,
           (primaryMessage.isOutgoing || store.effectivePermissions(for: primaryMessage.chatId).isAdminOrCreator) && !poll.isClosed
        {
            contextActionRow(id: "stop-poll", title: "Stop Poll", systemImage: "stop.circle") {
                let chatId = primaryMessage.chatId
                let msgId = primaryMessage.id
                onDismiss()
                Task { await store.stopPoll(chatId: chatId, messageId: msgId) }
            }
        }

        if primaryMessage.canBeForwarded {
            contextActionRow(id: "forward", title: "Forward", systemImage: "arrowshape.turn.up.right") {
                let msgs = target.messages
                onDismiss()
                store.beginForwarding(msgs)
            }
        }

        contextActionRow(id: "select", title: "Select", systemImage: "checkmark.circle") {
            let startId = interactionMessage.id
            onDismiss()
            withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                store.beginSelectingMessages(startingWith: startId)
            }
        }

        if tailMessage.canBeDeletedForAllUsers || tailMessage.canBeDeletedOnlyForSelf {
            menuDivider

            contextActionRow(
                id: "delete",
                title: "Delete",
                systemImage: "trash",
                isDestructive: true
            ) {
                if tailMessage.canBeDeletedForAllUsers {
                    withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                        isConfirmingDeleteSubmenu = true
                    }
                } else {
                    let chatId = tailMessage.chatId
                    let ids = target.messages.map(\.id)
                    onDismiss()
                    Task {
                        await store.deleteMessages(chatId: chatId, messageIds: ids, revoke: false)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var deleteConfirmationRows: some View {
        let chatId = tailMessage.chatId
        let ids = target.messages.map(\.id)

        contextActionRow(
            id: "delete-everyone",
            title: isOutgoing ? "Unsend for Everyone" : "Delete for Everyone",
            systemImage: "arrow.uturn.backward.circle",
            isDestructive: true
        ) {
            onDismiss()
            Task {
                await store.deleteMessages(chatId: chatId, messageIds: ids, revoke: true)
            }
        }

        contextActionRow(
            id: "delete-self",
            title: "Delete Only for Me",
            systemImage: "trash",
            isDestructive: true
        ) {
            onDismiss()
            Task {
                await store.deleteMessages(chatId: chatId, messageIds: ids, revoke: false)
            }
        }

        menuDivider

        contextActionRow(
            id: "delete-cancel",
            title: "Back",
            systemImage: "chevron.left"
        ) {
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                isConfirmingDeleteSubmenu = false
            }
        }
    }

    private var actorFilterTabs: [(key: String, label: String, count: Int)] {
        var tabs: [(String, String, Int)] = [("__all__", "All", interactionActors.count)]
        let seenOnly = interactionActors.filter { $0.reactionEmoji == nil && ($0.customEmojiId ?? 0) == 0 }
        if !seenOnly.isEmpty && seenOnly.count < interactionActors.count {
            tabs.append(("__seen__", "👁 Seen", seenOnly.count))
        }
        var countsByEmoji: [String: Int] = [:]
        var orderedKeys: [String] = []
        for actor in interactionActors {
            if let emoji = actor.reactionEmoji, !emoji.isEmpty {
                if countsByEmoji[emoji] == nil { orderedKeys.append(emoji) }
                countsByEmoji[emoji, default: 0] += 1
            } else if let cid = actor.customEmojiId, cid != 0 {
                let k = "ce:\(cid)"
                if countsByEmoji[k] == nil { orderedKeys.append(k) }
                countsByEmoji[k, default: 0] += 1
            }
        }
        for key in orderedKeys {
            let label = key.hasPrefix("ce:") ? "⭐" : TelegramReactionCatalog.colorPresentationEmoji(key)
            tabs.append((key, label, countsByEmoji[key] ?? 0))
        }
        return tabs
    }

    private var filteredInteractionActors: [MessageInteractionActorItem] {
        switch selectedActorReactionFilter {
        case "__all__":
            return interactionActors
        case "__seen__":
            return interactionActors.filter { $0.reactionEmoji == nil && ($0.customEmojiId ?? 0) == 0 }
        default:
            if selectedActorReactionFilter.hasPrefix("ce:"),
               let cid = Int64(selectedActorReactionFilter.dropFirst(3))
            {
                return interactionActors.filter { $0.customEmojiId == cid }
            }
            return interactionActors.filter { $0.reactionEmoji == selectedActorReactionFilter }
        }
    }

    @ViewBuilder
    private var interactionActorsSubmenuRows: some View {
        contextActionRow(
            id: "actors-back",
            title: actorsSummaryTitle,
            systemImage: "chevron.left"
        ) {
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                isShowingActorsSubmenu = false
                selectedActorReactionFilter = "__all__"
            }
        }

        if actorFilterTabs.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(actorFilterTabs, id: \.key) { tab in
                        let active = (selectedActorReactionFilter == tab.key)
                        Button {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                selectedActorReactionFilter = tab.key
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(tab.label)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text("\(tab.count)")
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .opacity(0.82)
                            }
                            .foregroundStyle(active ? .white : GramgramPalette.primaryLabel)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule()
                                    .fill(active ? GramgramPalette.iMessageBlue : Color.primary.opacity(0.08))
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
            }
        }

        menuDivider

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(filteredInteractionActors) { actor in
                    Button {
                        onDismiss()
                        if actor.isUser {
                            Task { _ = await store.openPrivateChat(userId: actor.peerId) }
                        } else {
                            store.selectedChatId = actor.peerId
                        }
                    } label: {
                        HStack(spacing: 8) {
                            PeerAvatarView(
                                peerID: actor.peerId,
                                title: actor.displayName,
                                avatarURL: store.fileURL(for: actor.avatarFileId),
                                size: 24,
                                overridePalette: TelegramPeerColor(slot: actor.colorSlot),
                                isDecorative: true
                            )

                            VStack(alignment: .leading, spacing: 0.5) {
                                Text(actor.displayName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)
                                if let ts = actor.timestamp {
                                    Text(ts.formatted(date: .omitted, time: .shortened))
                                        .font(.system(size: 10))
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                            }

                            Spacer(minLength: 4)

                            if let customId = actor.customEmojiId, customId != 0 {
                                CustomEmojiInlineIconView(
                                    store: store,
                                    customEmojiId: customId,
                                    size: 16,
                                    allowsAnimation: true
                                )
                            } else if let emoji = actor.reactionEmoji {
                                Text(TelegramReactionCatalog.colorPresentationEmoji(emoji))
                                    .font(.system(size: 15))
                            } else {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxHeight: 220)
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(GramgramPalette.separator)
            .frame(height: 0.5)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
    }

    private func contextActionRow(
        id: String,
        title: String,
        systemImage: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = (hoveredActionID == id)
        let fgColor: Color = isDestructive
            ? GramgramPalette.destructive
            : GramgramPalette.primaryLabel

        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(fgColor)
                    .frame(width: 18, alignment: .center)

                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(fgColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 29)
            .background {
                if isHovered {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            isDestructive
                                ? GramgramPalette.destructive.opacity(colorScheme == .dark ? 0.20 : 0.13)
                                : (colorScheme == .dark ? Color.white.opacity(0.13) : Color.black.opacity(0.075))
                        )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredActionID = id
            } else if hoveredActionID == id {
                hoveredActionID = nil
            }
        }
    }
}

/// Catches secondary (right) clicks on the backdrop so right-clicking outside dismisses the active context
/// overlay cleanly.
private struct BackdropRightClickDismissCatcher: NSViewRepresentable {
    let onRightClick: () -> Void

    func makeNSView(context: Context) -> RightClickDismissNSView {
        let view = RightClickDismissNSView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: RightClickDismissNSView, context: Context) {
        nsView.onRightClick = onRightClick
    }

    final class RightClickDismissNSView: NSView {
        var onRightClick: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let local = convert(point, from: superview)
            guard bounds.contains(local) else { return nil }
            if event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
                return self
            }
            return nil
        }

        override func rightMouseDown(with event: NSEvent) {
            onRightClick?()
        }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {
                onRightClick?()
            } else {
                super.mouseDown(with: event)
            }
        }
    }
}
