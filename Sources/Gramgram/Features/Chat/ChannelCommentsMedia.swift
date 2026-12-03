import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Store: media, stickers and GIFs inside a channel discussion thread

extension GramgramStore {
    /// Resolves the discussion supergroup + root message the open comments thread posts into.
    internal func activeCommentsSendTarget() async -> (chatId: Int64, threadId: Int64)? {
        guard let post = activeCommentsChannelPost else { return nil }
        if let target = activeDiscussionThreadTarget, target.channelPostId == post.id {
            return (target.discussionChatId, target.threadId)
        }
        let key = "\(post.chatId):\(post.id)"
        if let cached = messageThreadTargets[key] {
            return (cached.discussionChatId, cached.threadId)
        }
        if let info = try? await engine.send([
            "@type": "getMessageThread",
            "chat_id": .int(post.chatId),
            "message_id": .int(post.id)
        ]),
           let chatId = info["chat_id"].int64Value,
           let threadId = info["message_thread_id"].int64Value,
           chatId != 0, threadId != 0 {
            messageThreadTargets[key] = (chatId, threadId)
            return (chatId, threadId)
        }
        return nil
    }

    private func commentRequestBase(chatId: Int64, threadId: Int64) -> [String: TDJSON] {
        let replyId = activeCommentsReplyTarget?.messageId ?? threadId
        return [
            "chat_id": .int(chatId),
            "topic_id": ["@type": "messageTopicThread", "message_thread_id": .int(threadId)],
            "reply_to": [
                "@type": "inputMessageReplyToMessage",
                "chat_id": .int(chatId),
                "message_id": .int(replyId)
            ]
        ]
    }

    /// Sends arbitrary `inputMessageContent` into the open thread; the live `updateNewMessage` stream shows it.
    private func sendCommentContent(_ content: TDJSON, silently: Bool = false) async {
        guard let target = await activeCommentsSendTarget() else {
            presentToast("Comments are not available for this post", kind: .error)
            return
        }
        var request = commentRequestBase(chatId: target.chatId, threadId: target.threadId)
        request["@type"] = "sendMessage"
        request["input_message_content"] = content
        request["options"] = [
            "@type": "messageSendOptions",
            "disable_notification": .bool(silently),
            "from_background": false,
            "update_order_of_installed_sticker_sets": false
        ]
        activeCommentsReplyTarget = nil
        do {
            _ = try await engine.send(request)
            outgoingSendScrollTrigger &+= 1
        } catch {
            presentToast((error as? TDLibError)?.message ?? error.localizedDescription, kind: .error)
        }
    }

    public func sendCommentSticker(_ sticker: StickerItem) async {
        MessagesSoundEffectsPlayer.shared.playTapback(enabled: soundEffectsEnabled)
        await sendCommentContent([
            "@type": "inputMessageSticker",
            "sticker": ["@type": "inputFileId", "id": .int(Int64(sticker.fileId))],
            "width": .int(Int64(sticker.width)),
            "height": .int(Int64(sticker.height)),
            "emoji": .string(sticker.emoji)
        ])
    }

    public func sendCommentAnimation(_ animation: AnimationAttachment) async {
        let file: TDJSON = if let remote = animation.remoteFileId, !remote.isEmpty {
            ["@type": "inputFileRemote", "id": .string(remote)]
        } else {
            ["@type": "inputFileId", "id": .int(Int64(animation.fileId))]
        }
        await sendCommentContent([
            "@type": "inputMessageAnimation",
            "animation": file,
            "duration": .int(Int64(animation.durationSeconds)),
            "width": .int(Int64(animation.width)),
            "height": .int(Int64(animation.height))
        ])
    }

    public func sendCommentInlineGif(_ result: InlineGifResult) async {
        if result.queryId != 0, !result.id.isEmpty, let target = await activeCommentsSendTarget() {
            var request = commentRequestBase(chatId: target.chatId, threadId: target.threadId)
            request["@type"] = "sendInlineQueryResultMessage"
            request["query_id"] = .int(result.queryId)
            request["result_id"] = .string(result.id)
            request["hide_via_bot"] = true
            activeCommentsReplyTarget = nil
            if (try? await engine.send(request)) != nil {
                outgoingSendScrollTrigger &+= 1
                return
            }
        }
        if let animation = result.animation {
            await sendCommentAnimation(animation)
        }
    }

    /// Sends picked or dropped files as photos, videos or documents with an optional caption on the first one.
    public func sendCommentFiles(_ urls: [URL], caption: String = "") async {
        var firstCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        for url in urls {
            let staged: URL
            do {
                staged = try Self.stageUploadFile(url)
            } catch {
                presentToast("Can't read \(url.lastPathComponent)", kind: .error)
                continue
            }
            let file: TDJSON = ["@type": "inputFileLocal", "path": .string(staged.path(percentEncoded: false))]
            let captionJSON: TDJSON = [
                "@type": "formattedText",
                "text": .string(firstCaption),
                "entities": .array([])
            ]
            firstCaption = ""

            let type = UTType(filenameExtension: staged.pathExtension.lowercased())
            let content: TDJSON
            if type?.conforms(to: .gif) == true {
                content = ["@type": "inputMessageAnimation", "animation": file, "caption": captionJSON]
            } else if type?.conforms(to: .image) == true {
                content = ["@type": "inputMessagePhoto", "photo": file, "caption": captionJSON]
            } else if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
                content = [
                    "@type": "inputMessageVideo",
                    "video": file,
                    "supports_streaming": true,
                    "caption": captionJSON
                ]
            } else {
                content = ["@type": "inputMessageDocument", "document": file, "caption": captionJSON]
            }
            await sendCommentContent(content)
        }
    }
}
