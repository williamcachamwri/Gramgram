import Foundation
import SwiftUI

// MARK: - Zero-Parent-Thrash Per-File `FileTransferSlot` Convenience Initializers for `@desktop-shell`
//
// Every `init(store:...)` initializer retrieves `store.fileSlot(for:)` from `@ObservationIgnored` O(1) storage
// WITHOUT reading `slot.localURL` or `slot.state` during `init`. Those properties are read strictly inside each
// media leaf view's `body`, guaranteeing 0% observation fan-out on `MessageBubbleRowView` and 100% live updates
// even inside `Equatable` message rows!

extension NativeLoopingGifView {
    /// Creates a looping GIF/MP4 player from a TDLib `AnimationAttachment` and optional `TDFileTransferState`.
    public init(
        animation: AnimationAttachment,
        transferState: TDFileTransferState? = nil,
        thumbnailURL: URL? = nil,
        contentMode: ContentMode = .fill,
        showsGifBadge: Bool = true,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.init(
            localFileURL: transferState?.localURL,
            remoteStreamURL: nil,
            minithumbnailData: animation.minithumbnail?.jpegData,
            fallbackThumbnailURL: thumbnailURL,
            contentMode: contentMode,
            isTransparentSticker: false,
            isPaused: false,
            showsGifBadge: showsGifBadge,
            hasSpoiler: animation.hasSpoiler,
            intrinsicPixelSize: CGSize(width: animation.width, height: animation.height),
            maxBubbleWidth: 320,
            maxBubbleHeight: 280,
            cornerRadius: 18,
            onRequestDownload: onRequestDownload
        )
    }

    /// Creates a live looping GIF/MP4 bubble view bound to per-file `FileTransferSlot` with intrinsic `320pt` / `18pt` iMessage sizing.
    public init(
        store: GramgramStore,
        animation: AnimationAttachment,
        contentMode: ContentMode = .fill,
        showsGifBadge: Bool = true
    ) {
        let mainSlot = store.fileSlot(for: animation.fileId)
        let thumbSlot = animation.thumbnailFileId.map { store.fileSlot(for: $0) }
        self.init(
            localFileURL: nil,
            remoteStreamURL: nil,
            minithumbnailData: animation.minithumbnail?.jpegData,
            fallbackThumbnailURL: nil,
            contentMode: contentMode,
            isTransparentSticker: false,
            isPaused: false,
            showsGifBadge: showsGifBadge,
            hasSpoiler: animation.hasSpoiler,
            intrinsicPixelSize: CGSize(width: animation.width, height: animation.height),
            maxBubbleWidth: 320,
            maxBubbleHeight: 280,
            cornerRadius: 18,
            onRequestDownload: {
                store.downloadFile(fileId: animation.fileId, priority: 20)
                if let thumbId = animation.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 16)
                }
            }
        )
        self.primarySlot = mainSlot
        self.secondarySlot = thumbSlot
    }

    /// Creates a looping GIF/MP4 preview cell from a live `@gif` `InlineGifResult`.
    public init(
        inlineGif: InlineGifResult,
        localFileURL: URL? = nil,
        thumbnailURL: URL? = nil,
        contentMode: ContentMode = .fill,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.init(
            localFileURL: localFileURL,
            remoteStreamURL: inlineGif.previewUrl ?? inlineGif.contentUrl,
            minithumbnailData: inlineGif.animation?.minithumbnail?.jpegData,
            fallbackThumbnailURL: thumbnailURL,
            contentMode: contentMode,
            isTransparentSticker: false,
            isPaused: false,
            showsGifBadge: false,
            hasSpoiler: false,
            onRequestDownload: onRequestDownload
        )
    }
}

extension ProgressivePhotoMediaView {
    /// Creates a progressive photo bubble view directly from TDLib `PhotoAttachment` and `TDFileTransferState`.
    public init(
        messageID: Int64,
        photo: PhotoAttachment,
        transferState: TDFileTransferState? = nil,
        previewURL: URL? = nil,
        caption: String = "",
        senderName: String? = nil,
        timestamp: Date? = nil,
        maxBubbleWidth: CGFloat = 320,
        maxBubbleHeight: CGFloat = 280,
        onRequestDownload: (() -> Void)? = nil
    ) {
        let best = photo.bestDisplayVariant
        self.init(
            itemID: "msg-photo-\(messageID)-\(best?.fileId ?? 0)",
            fileID: best?.fileId,
            localFileURL: transferState?.localURL ?? previewURL,
            minithumbnailData: photo.minithumbnail?.jpegData,
            pixelWidth: best?.width ?? photo.minithumbnail?.width ?? 1280,
            pixelHeight: best?.height ?? photo.minithumbnail?.height ?? 960,
            downloadProgress: (transferState?.isDownloadingActive == true) ? transferState?.progress : nil,
            hasSpoiler: photo.hasSpoiler,
            caption: caption,
            senderName: senderName,
            timestamp: timestamp,
            maxBubbleWidth: maxBubbleWidth,
            maxBubbleHeight: maxBubbleHeight,
            cornerRadius: 18,
            onRequestDownload: onRequestDownload
        )
    }

    /// Creates a progressive photo bubble view bound to leaf-observed `FileTransferSlot` with optional selective corner rounding.
    public init(
        store: GramgramStore,
        message: ChatMessage,
        photo: PhotoAttachment,
        maxBubbleWidth: CGFloat = 348,
        maxBubbleHeight: CGFloat = 380,
        fillsMaxBubbleWidth: Bool = false,
        cornerRadius: CGFloat = 18,
        topCorners: CGFloat? = nil,
        bottomCorners: CGFloat? = nil
    ) {
        let bubbleBest = photo.bubbleDisplayVariant ?? photo.bestDisplayVariant
        let lightboxBest = photo.bestDisplayVariant ?? bubbleBest
        let preview = photo.previewVariant
        let bestSlot = bubbleBest.map { store.fileSlot(for: $0.fileId) }
        let previewSlot = (preview?.fileId != bubbleBest?.fileId)
            ? preview.map { store.fileSlot(for: $0.fileId) }
            : nil

        self.init(
            itemID: "msg-photo-\(message.id)-\(bubbleBest?.fileId ?? 0)",
            fileID: bubbleBest?.fileId,
            localFileURL: nil,
            minithumbnailData: photo.minithumbnail?.jpegData,
            pixelWidth: lightboxBest?.width ?? bubbleBest?.width ?? photo.minithumbnail?.width ?? 1280,
            pixelHeight: lightboxBest?.height ?? bubbleBest?.height ?? photo.minithumbnail?.height ?? 960,
            downloadProgress: nil,
            hasSpoiler: photo.hasSpoiler,
            caption: message.text,
            senderName: message.senderName,
            timestamp: message.timestamp,
            maxBubbleWidth: maxBubbleWidth,
            maxBubbleHeight: maxBubbleHeight,
            fillsMaxBubbleWidth: fillsMaxBubbleWidth,
            cornerRadius: cornerRadius,
            topCorners: topCorners,
            bottomCorners: bottomCorners,
            onRequestDownload: {
                if let bestSlot {
                    MediaLightboxController.shared.registerSlots([bestSlot])
                }
                if let bestId = bubbleBest?.fileId {
                    store.downloadFile(fileId: bestId, priority: 32)
                }
                if let previewId = preview?.fileId, previewId != bubbleBest?.fileId {
                    store.downloadFile(fileId: previewId, priority: 24)
                }
            },
            onCustomSelect: {
                if let fullId = lightboxBest?.fileId {
                    store.downloadFile(fileId: fullId, priority: 32)
                }
                MediaLightboxController.shared.present(message: message, store: store)
            }
        )
        self.primarySlot = bestSlot
        self.secondarySlot = previewSlot
        self.onMissingLocalFile = {
            if let bestId = bubbleBest?.fileId {
                store.invalidateAndRedownloadFile(fileId: bestId, priority: 32)
            }
            if let previewId = preview?.fileId, previewId != bubbleBest?.fileId {
                store.invalidateAndRedownloadFile(fileId: previewId, priority: 24)
            }
        }
    }
}

extension PhotoAlbumGridView {
    /// Creates a grouped Telegram album mosaic (`TDesktopGroupedMediaLayouter`) directly from `GramgramStore` and grouped `ChatMessage` items.
    public init(
        store: GramgramStore,
        messages: [ChatMessage],
        maxWidth: CGFloat = 368,
        fillsMaxWidth: Bool = true,
        cornerRadius: CGFloat = 18,
        topCorners: CGFloat? = nil,
        bottomCorners: CGFloat? = nil
    ) {
        var collectedSlots: [FileTransferSlot] = []
        var slotPairs: [String: PhotoAlbumGridView.CellSlotPair] = [:]

        let mapped: [MediaLightboxItem] = messages.compactMap { msg in
            let itemID = "album-\(msg.id)"
            switch msg.content {
            case .photo(let photo, let caption):
                let bubbleBest = photo.bubbleDisplayVariant ?? photo.bestDisplayVariant
                let lightboxBest = photo.bestDisplayVariant ?? bubbleBest
                let preview = photo.previewVariant
                let bestSlot = bubbleBest.map { store.fileSlot(for: $0.fileId) }
                let previewSlot = (preview?.fileId != bubbleBest?.fileId)
                    ? preview.map { store.fileSlot(for: $0.fileId) }
                    : nil
                if let bestSlot { collectedSlots.append(bestSlot) }
                slotPairs[itemID] = PhotoAlbumGridView.CellSlotPair(primary: bestSlot, secondary: previewSlot)
                return MediaLightboxItem(
                    id: itemID,
                    fileID: bubbleBest?.fileId,
                    thumbnailFileID: (preview?.fileId != bubbleBest?.fileId) ? preview?.fileId : nil,
                    kind: .photo,
                    localFileURL: nil,
                    minithumbnailData: photo.minithumbnail?.jpegData,
                    pixelWidth: lightboxBest?.width ?? bubbleBest?.width ?? photo.minithumbnail?.width ?? 1280,
                    pixelHeight: lightboxBest?.height ?? bubbleBest?.height ?? photo.minithumbnail?.height ?? 960,
                    hasSpoiler: photo.hasSpoiler,
                    caption: caption.text,
                    senderName: msg.senderName,
                    timestamp: msg.timestamp
                )
            case .animation(let anim, let caption):
                let slot = store.fileSlot(for: anim.fileId)
                let thumbSlot = anim.thumbnailFileId.map { store.fileSlot(for: $0) }
                collectedSlots.append(slot)
                slotPairs[itemID] = PhotoAlbumGridView.CellSlotPair(primary: slot, secondary: thumbSlot)
                return MediaLightboxItem(
                    id: itemID,
                    fileID: anim.fileId,
                    thumbnailFileID: anim.thumbnailFileId,
                    kind: .animation,
                    localFileURL: nil,
                    minithumbnailData: anim.minithumbnail?.jpegData,
                    pixelWidth: anim.width,
                    pixelHeight: anim.height,
                    durationSeconds: anim.durationSeconds,
                    hasSpoiler: anim.hasSpoiler,
                    caption: caption.text,
                    senderName: msg.senderName,
                    timestamp: msg.timestamp
                )
            case .video(let video, let caption):
                let slot = store.fileSlot(for: video.fileId)
                let thumbSlot = video.thumbnailFileId.map { store.fileSlot(for: $0) }
                collectedSlots.append(slot)
                slotPairs[itemID] = PhotoAlbumGridView.CellSlotPair(primary: slot, secondary: thumbSlot)
                return MediaLightboxItem(
                    id: itemID,
                    fileID: video.fileId,
                    thumbnailFileID: video.thumbnailFileId,
                    kind: .video,
                    localFileURL: nil,
                    minithumbnailData: video.minithumbnail?.jpegData,
                    pixelWidth: video.width,
                    pixelHeight: video.height,
                    durationSeconds: video.durationSeconds,
                    hasSpoiler: video.hasSpoiler,
                    caption: caption.text,
                    senderName: msg.senderName,
                    timestamp: msg.timestamp
                )
            default:
                return nil
            }
        }
        MediaLightboxController.shared.registerSlots(collectedSlots)
        self.init(
            items: mapped,
            maxWidth: maxWidth,
            fillsMaxWidth: fillsMaxWidth,
            cornerRadius: cornerRadius,
            topCorners: topCorners,
            bottomCorners: bottomCorners,
            onRequestDownload: { fileId in
                store.downloadFile(fileId: fileId, priority: 30)
            }
        )
        self.slotPairsByItemID = slotPairs
        self.onMissingLocalFile = { fileId in
            store.invalidateAndRedownloadFile(fileId: fileId, priority: 32)
        }
    }
}

extension StickerBubbleView {
    /// Creates a frameless sticker or oversized animated emoji view directly from TDLib `StickerItem`.
    public init(
        sticker: StickerItem,
        localStickerURL: URL?,
        thumbnailURL: URL? = nil,
        isAnimatedEmojiOverride: Bool? = nil,
        timestampText: String? = nil,
        onRequestDownload: (() -> Void)? = nil,
        onInspectStickerSet: (() -> Void)? = nil
    ) {
        let mappedFormat: TelegramStickerRenderFormat = switch sticker.format {
        case .webp: .webp
        case .webm: .webm
        case .tgs: .tgs
        }
        self.init(
            stickerFileID: sticker.fileId,
            stickerSetID: sticker.setId,
            localStickerURL: localStickerURL,
            thumbnailURL: thumbnailURL,
            minithumbnailData: sticker.minithumbnail?.jpegData,
            emoji: sticker.emoji,
            format: mappedFormat,
            isAnimatedEmoji: (isAnimatedEmojiOverride == true) || sticker.isAnimatedEmoji,
            timestampText: timestampText,
            onRequestDownload: onRequestDownload,
            onInspectStickerSet: onInspectStickerSet
        )
    }

    /// Creates a frameless sticker or oversized animated emoji view bound to leaf-observed `FileTransferSlot` and `store.presentStickerSetPreview`.
    public init(
        store: GramgramStore,
        sticker: StickerItem,
        isAnimatedEmojiOverride: Bool? = nil,
        timestampText: String? = nil,
        onInspectStickerSet: (() -> Void)? = nil
    ) {
        let mainSlot = store.fileSlot(for: sticker.fileId)
        let thumbSlot = sticker.thumbnailFileId.map { store.fileSlot(for: $0) }
        let resolvedInspect: (() -> Void)? = onInspectStickerSet ?? (sticker.setId != 0 ? {
            store.presentStickerSetPreview(setId: sticker.setId)
        } : nil)
        self.init(
            sticker: sticker,
            localStickerURL: nil,
            thumbnailURL: nil,
            isAnimatedEmojiOverride: isAnimatedEmojiOverride,
            timestampText: timestampText,
            onRequestDownload: {
                store.downloadFile(fileId: sticker.fileId, priority: 22)
                if let thumbId = sticker.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 20)
                }
            },
            onInspectStickerSet: resolvedInspect
        )
        self.primarySlot = mainSlot
        self.secondarySlot = thumbSlot
        self.onSendAgain = {
            Task {
                await store.sendSticker(sticker)
            }
        }
    }
}

extension ContactCardAttachmentView {
    /// Convenience initializer wiring `"Message"` directly to `store.openPrivateChat(userId:)`.
    public init(
        store: GramgramStore,
        phoneNumber: String,
        firstName: String,
        lastName: String,
        userId: Int64,
        isOutgoing: Bool
    ) {
        self.init(
            phoneNumber: phoneNumber,
            firstName: firstName,
            lastName: lastName,
            userId: userId,
            isOutgoing: isOutgoing,
            onOpenChat: userId != 0 ? {
                Task {
                    if let chatId = await store.openPrivateChat(userId: userId) {
                        store.selectedChatId = chatId
                    }
                }
            } : nil
        )
    }
}

extension SharedStoryAttachmentView {
    /// Convenience initializer resolving story sender title from `GramgramStore` and opening that chat on tap.
    public init(
        store: GramgramStore,
        storySenderChatId: Int64,
        storyId: Int32,
        caption: String,
        isOutgoing: Bool
    ) {
        let senderTitle = store.dialogsById[storySenderChatId]?.title
            ?? store.usersById[storySenderChatId]?.fullName
            ?? "Telegram Story"
        self.init(
            senderTitle: senderTitle,
            storyId: storyId,
            caption: caption,
            isOutgoing: isOutgoing,
            onOpenSenderChat: storySenderChatId != 0 ? {
                store.selectedChatId = storySenderChatId
            } : nil
        )
    }
}

extension VoiceNoteAttachmentView {
    /// Creates a scrubbable voice-note player directly from TDLib `VoiceNoteAttachment`.
    public init(
        messageID: Int64,
        voiceNote: VoiceNoteAttachment,
        transferState: TDFileTransferState? = nil,
        isOutgoing: Bool = false,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.init(
            itemID: "voice-\(messageID)-\(voiceNote.fileId)",
            fileID: voiceNote.fileId,
            localFileURL: transferState?.localURL,
            durationSeconds: voiceNote.durationSeconds,
            waveformSamples: voiceNote.waveform,
            downloadProgress: (transferState?.isDownloadingActive == true) ? transferState?.progress : nil,
            isOutgoing: isOutgoing,
            isUnlistened: !voiceNote.isListened,
            onRequestDownload: onRequestDownload
        )
    }

    /// Creates a scrubbable voice-note player bound to leaf-observed `FileTransferSlot`.
    public init(
        store: GramgramStore,
        message: ChatMessage,
        voiceNote: VoiceNoteAttachment
    ) {
        let slot = store.fileSlot(for: voiceNote.fileId)
        self.init(
            itemID: "voice-\(message.id)-\(voiceNote.fileId)",
            fileID: voiceNote.fileId,
            localFileURL: nil,
            durationSeconds: voiceNote.durationSeconds,
            waveformSamples: voiceNote.waveform,
            downloadProgress: nil,
            isOutgoing: message.isOutgoing,
            isUnlistened: !voiceNote.isListened,
            onRequestDownload: {
                store.downloadFile(fileId: voiceNote.fileId, priority: 28)
            }
        )
        self.primarySlot = slot
        self.chatId = message.chatId
        self.messageId = message.id
        self.speechTranscript = store.speechTranscriptByMessageId[message.id]
        self.isTranscribing = store.transcribingMessageIds.contains(message.id)
        let msgId = message.id
        self.liveTranscriptReader = {
            (store.speechTranscriptByMessageId[msgId], store.transcribingMessageIds.contains(msgId))
        }
        self.onToggleTranscribe = {
            Task { await store.transcribeVoiceOrVideoMessage(chatId: message.chatId, messageId: message.id) }
        }
    }

    /// Creates a scrubbable music/audio player bound to leaf-observed `FileTransferSlot`.
    public init(
        store: GramgramStore,
        message: ChatMessage,
        audio: AudioAttachment,
        fillsAvailableWidth: Bool = false
    ) {
        let slot = store.fileSlot(for: audio.fileId)
        self.init(
            itemID: "audio-\(message.id)-\(audio.fileId)",
            fileID: audio.fileId,
            localFileURL: nil,
            durationSeconds: audio.durationSeconds,
            waveformSamples: [],
            downloadProgress: nil,
            isOutgoing: message.isOutgoing,
            isUnlistened: false,
            audioTitle: audio.title.isEmpty ? audio.fileName : audio.title,
            audioPerformer: audio.performer,
            audioByteSize: audio.byteSize,
            onRequestDownload: {
                store.downloadFile(fileId: audio.fileId, priority: 28)
            }
        )
        self.audioMimeType = audio.mimeType
        self.fillsAvailableWidth = fillsAvailableWidth
        self.primarySlot = slot
        self.chatId = message.chatId
        self.messageId = message.id
    }
}

extension VideoAttachmentView {
    /// Creates an inline/expandable video attachment view bound to leaf-observed `FileTransferSlot`.
    public init(
        store: GramgramStore,
        message: ChatMessage,
        video: VideoAttachment,
        maxBubbleWidth: CGFloat = 348,
        maxBubbleHeight: CGFloat = 380,
        fillsMaxBubbleWidth: Bool = false,
        cornerRadius: CGFloat = 18,
        topCorners: CGFloat? = nil,
        bottomCorners: CGFloat? = nil
    ) {
        let videoSlot = store.fileSlot(for: video.fileId)
        let thumbSlot = video.thumbnailFileId.map { store.fileSlot(for: $0) }
        self.init(
            itemID: "video-\(message.id)-\(video.fileId)",
            fileID: video.fileId,
            localVideoURL: nil,
            thumbnailURL: nil,
            minithumbnailData: video.minithumbnail?.jpegData,
            pixelWidth: video.width,
            pixelHeight: video.height,
            durationSeconds: video.durationSeconds,
            fileSizeBytes: video.byteSize,
            downloadProgress: nil,
            supportsStreaming: video.supportsStreaming,
            hasSpoiler: video.hasSpoiler,
            caption: message.text,
            senderName: message.senderName,
            timestamp: message.timestamp,
            maxBubbleWidth: maxBubbleWidth,
            maxBubbleHeight: maxBubbleHeight,
            fillsMaxBubbleWidth: fillsMaxBubbleWidth,
            cornerRadius: cornerRadius,
            topCorners: topCorners,
            bottomCorners: bottomCorners,
            onRequestDownload: {
                MediaLightboxController.shared.registerSlots([videoSlot])
                if let thumbId = video.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 18)
                }
                store.downloadFile(fileId: video.fileId, priority: 26)
            }
        )
        self.onOpenInLightbox = {
            MediaLightboxController.shared.present(message: message, store: store)
        }
        self.primarySlot = videoSlot
        self.secondarySlot = thumbSlot
        self.onRequestThumbnailDownload = {
            if let thumbId = video.thumbnailFileId {
                store.downloadFile(fileId: thumbId, priority: 20)
            }
        }
    }
}

extension RoundVideoNoteView {
    /// Creates a frameless circular video-note player bound to leaf-observed `FileTransferSlot`.
    public init(
        store: GramgramStore,
        message: ChatMessage,
        videoNote: VideoNoteAttachment
    ) {
        let videoSlot = store.fileSlot(for: videoNote.fileId)
        let thumbSlot = videoNote.thumbnailFileId.map { store.fileSlot(for: $0) }
        self.init(
            itemID: "videonote-\(message.id)-\(videoNote.fileId)",
            fileID: videoNote.fileId,
            localVideoURL: nil,
            thumbnailURL: nil,
            minithumbnailData: videoNote.minithumbnail?.jpegData,
            durationSeconds: videoNote.durationSeconds,
            downloadProgress: nil,
            isUnviewed: !videoNote.isViewed,
            onRequestDownload: {
                if let thumbId = videoNote.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 18)
                }
                store.downloadFile(fileId: videoNote.fileId, priority: 24)
            }
        )
        self.primarySlot = videoSlot
        self.secondarySlot = thumbSlot
        let msgId = message.id
        let cId = message.chatId
        self.messageId = msgId
        self.liveTranscriptReader = {
            (store.speechTranscriptByMessageId[msgId], store.transcribingMessageIds.contains(msgId))
        }
        self.onToggleTranscribe = {
            Task { await store.transcribeVoiceOrVideoMessage(chatId: cId, messageId: msgId) }
        }
        self.onPlaybackEnded = {
            store.playNextSequentialVoiceOrVideoNote(afterMessageId: msgId, in: cId)
        }
        if let thumbId = videoNote.thumbnailFileId {
            store.downloadFile(fileId: thumbId, priority: 18)
        }
    }
}

extension DocumentAttachmentView {
    /// Creates a file document row with determinate download progress and Quick Look bound to leaf-observed `FileTransferSlot`.
    public init(
        store: GramgramStore,
        document: DocumentAttachment,
        isOutgoing: Bool = false,
        fillsAvailableWidth: Bool = false
    ) {
        let slot = store.fileSlot(for: document.fileId)
        let thumbSlot = document.thumbnailFileId.map { store.fileSlot(for: $0) }
        self.init(
            fileID: document.fileId,
            fileName: document.fileName,
            mimeType: document.mimeType,
            totalBytes: document.byteSize,
            downloadedBytes: 0,
            isDownloading: false,
            localFileURL: nil,
            minithumbnailData: document.minithumbnail?.jpegData,
            isOutgoing: isOutgoing,
            onRequestDownload: {
                if let thumbId = document.thumbnailFileId {
                    store.downloadFile(fileId: thumbId, priority: 18)
                }
                store.downloadFile(fileId: document.fileId, priority: 28)
            },
            onCancelDownload: {
                store.cancelDownloadFile(fileId: document.fileId)
            }
        )
        self.fillsAvailableWidth = fillsAvailableWidth
        self.primarySlot = slot
        self.secondarySlot = thumbSlot
    }
}

extension PollAttachmentView {
    /// Creates a live interactive Telegram poll bound directly to `GramgramStore.setPollAnswer`.
    public init(
        store: GramgramStore,
        chatId: Int64,
        messageId: Int64,
        poll: PollAttachment,
        isOutgoing: Bool = false
    ) {
        self.init(
            poll: poll,
            isOutgoing: isOutgoing,
            onSubmitVote: { optionIds in
                Task {
                    await store.setPollAnswer(chatId: chatId, messageId: messageId, optionIds: optionIds)
                }
            }
        )
    }
}

extension VoiceRecordingComposerBarView {
    /// Convenience initializer sending recorded `.m4a` voice notes directly via `store.sendVoiceNote`.
    public init(
        store: GramgramStore,
        recorder: VoiceRecorderController,
        onCancel: @escaping () -> Void
    ) {
        self.init(
            recorder: recorder,
            onSendVoice: { payload in
                Task {
                    await store.sendVoiceNote(
                        url: payload.fileURL,
                        duration: payload.durationSeconds,
                        waveform: payload.normalizedWaveform
                    )
                }
                onCancel()
            },
            onCancel: onCancel
        )
    }
}

extension MediaLightboxController {
    public static func makeLightboxItem(
        from message: ChatMessage,
        store: GramgramStore
    ) -> (item: MediaLightboxItem, slot: FileTransferSlot?)? {
        guard message.selfDestructSeconds == nil, message.isExpiredSelfDestruct != true else { return nil }
        switch message.content {
        case .photo(let photo, let caption):
            let best = photo.bestDisplayVariant
            let slot = best.map { store.fileSlot(for: $0.fileId) }
            let item = MediaLightboxItem(
                id: "msg-\(message.id)",
                fileID: best?.fileId,
                thumbnailFileID: photo.previewVariant?.fileId,
                kind: .photo,
                localFileURL: slot?.localURL ?? store.fileURL(for: photo.previewVariant?.fileId),
                minithumbnailData: photo.minithumbnail?.jpegData,
                pixelWidth: best?.width ?? 1280,
                pixelHeight: best?.height ?? 960,
                caption: caption.text,
                senderName: message.senderName,
                timestamp: message.timestamp
            )
            return (item, slot)

        case .video(let video, let caption):
            let slot = store.fileSlot(for: video.fileId)
            let item = MediaLightboxItem(
                id: "msg-\(message.id)",
                fileID: video.fileId,
                thumbnailFileID: video.thumbnailFileId,
                kind: .video,
                localFileURL: slot.localURL,
                minithumbnailData: video.minithumbnail?.jpegData,
                pixelWidth: video.width,
                pixelHeight: video.height,
                durationSeconds: video.durationSeconds,
                caption: caption.text,
                senderName: message.senderName,
                timestamp: message.timestamp
            )
            return (item, slot)

        case .animation(let anim, let caption):
            let slot = store.fileSlot(for: anim.fileId)
            let item = MediaLightboxItem(
                id: "msg-\(message.id)",
                fileID: anim.fileId,
                thumbnailFileID: anim.thumbnailFileId,
                kind: .animation,
                localFileURL: slot.localURL,
                minithumbnailData: anim.minithumbnail?.jpegData,
                pixelWidth: anim.width,
                pixelHeight: anim.height,
                durationSeconds: anim.durationSeconds,
                caption: caption.text,
                senderName: message.senderName,
                timestamp: message.timestamp
            )
            return (item, slot)

        default:
            return nil
        }
    }

    /// Presents a `ChatMessage` (photo, animation, or video) inside `MediaLightboxWindowView` with full-conversation
    /// `←` / `→` gallery navigation (`P0.4`: pre-populates surrounding chat media immediately + hydrates TDLib history).
    public func present(message: ChatMessage, store: GramgramStore, openStandaloneWindow: Bool = true) {
        let targetID = "msg-\(message.id)"

        switch message.content {
        case .photo(let photo, _):
            if let bestId = photo.bestDisplayVariant?.fileId {
                store.downloadFile(fileId: bestId, priority: 30)
            }
        case .animation(let anim, _):
            store.downloadFile(fileId: anim.fileId, priority: 28)
        case .video(let video, _):
            store.downloadFile(fileId: video.fileId, priority: 28)
        default:
            return
        }

        // Ephemeral / animation messages open solo; regular photos & videos open full-chat gallery (`←` / `→`)!
        let isAnimation: Bool = if case .animation = message.content { true } else { false }
        if message.selfDestructSeconds != nil || isAnimation {
            if let single = Self.makeLightboxItem(from: message, store: store) {
                present(
                    items: [single.item],
                    initialID: single.item.id,
                    slots: single.slot.map { [$0] } ?? [],
                    openStandaloneWindow: openStandaloneWindow
                )
            }
            return
        }

        // Seed gallery immediately with all loaded photos & videos in the conversation
        let seedSource = store.activeMessages.isEmpty ? [message] : store.activeMessages
        var initialItems: [MediaLightboxItem] = []
        var initialSlots: [FileTransferSlot] = []
        var hasTarget = false
        for m in seedSource {
            if case .animation = m.content { continue }
            if let built = Self.makeLightboxItem(from: m, store: store) {
                initialItems.append(built.item)
                if let s = built.slot { initialSlots.append(s) }
                if built.item.id == targetID { hasTarget = true }
            }
        }
        if !hasTarget, let fallback = Self.makeLightboxItem(from: message, store: store) {
            initialItems.append(fallback.item)
            if let s = fallback.slot { initialSlots.append(s) }
        }
        guard !initialItems.isEmpty else { return }

        present(
            items: initialItems,
            initialID: targetID,
            slots: initialSlots,
            openStandaloneWindow: openStandaloneWindow
        )

        // Hydrate full surrounding conversation photo/video history from TDLib (`searchMessagesFilterPhotoAndVideo`)
        let chatId = message.chatId
        let anchorId = message.id
        Task { @MainActor in
            let galleryMsgs = await store.fetchConversationMediaGalleryMessages(
                chatId: chatId,
                aroundMessageId: anchorId
            )
            guard MediaLightboxController.shared.isPresented else { return }
            var hydratedItems: [MediaLightboxItem] = []
            var hydratedSlots: [FileTransferSlot] = []
            for gm in galleryMsgs {
                if let built = Self.makeLightboxItem(from: gm, store: store) {
                    hydratedItems.append(built.item)
                    if let s = built.slot { hydratedSlots.append(s) }
                }
            }
            MediaLightboxController.shared.mergeGalleryItems(hydratedItems, slots: hydratedSlots)
        }
    }
}
