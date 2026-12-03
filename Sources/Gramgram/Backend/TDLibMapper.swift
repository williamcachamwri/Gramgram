import Foundation

/// Pure `Sendable` decoder translating TDLib 1.8 JSON objects into Gramgram's Swift 6 domain models.
public enum TDLibMapper {
    // MARK: - Authorization & Connection States

    public static func parseAuthState(_ json: TDJSON) -> (state: AuthState, canResend: Bool, nextCodeSummary: String?) {
        let stateObj = json["authorization_state"].typeName != nil ? json["authorization_state"] : json
        switch stateObj.typeName {
        case "authorizationStateWaitTdlibParameters":
            return (.waitTdlibParameters, false, nil)
        case "authorizationStateWaitPhoneNumber":
            return (.waitPhoneNumber(qrCodeLink: nil), false, nil)
        case "authorizationStateWaitOtherDeviceConfirmation":
            let link = stateObj["link"].stringValue ?? ""
            return (.waitOtherDeviceConfirmation(link: link), false, nil)
        case "authorizationStateWaitCode":
            let codeInfo = stateObj["code_info"]
            let summary = describeCodeDelivery(codeInfo)
            let nextType = codeInfo["next_type"].typeName
            let canResend = nextType != nil
            return (.waitCode(codeInfo: summary), canResend, describeNextCodeType(nextType))
        case "authorizationStateWaitRegistration":
            return (.waitRegistration, false, nil)
        case "authorizationStateWaitPassword":
            let hint = stateObj["password_hint"].stringValue ?? ""
            return (.waitPassword(hint: hint), false, nil)
        case "authorizationStateReady":
            return (.ready, false, nil)
        case "authorizationStateLoggingOut":
            return (.loggingOut, false, nil)
        case "authorizationStateClosing", "authorizationStateClosed":
            return (.closed, false, nil)
        default:
            return (.connecting, false, nil)
        }
    }

    private static func describeCodeDelivery(_ codeInfo: TDJSON) -> String {
        let phone = codeInfo["phone_number"].stringValue ?? ""
        let deliveryType = codeInfo["type"]["@type"].stringValue ?? ""
        switch deliveryType {
        case "authenticationCodeTypeTelegramMessage":
            return "We sent the code to the Telegram app on your other device."
        case "authenticationCodeTypeSms", "authenticationCodeTypeSmsWord", "authenticationCodeTypeSmsPhrase":
            return phone.isEmpty ? "We sent an SMS with a verification code." : "We sent an SMS code to +\(phone)."
        case "authenticationCodeTypeCall":
            return "Telegram is calling your phone to dictate the verification code."
        case "authenticationCodeTypeFlashCall", "authenticationCodeTypeMissedCall":
            return "Enter the last digits of the incoming phone call."
        case "authenticationCodeTypeFragment":
            return "Enter the verification code delivered via Fragment."
        case "authenticationCodeTypeFirebaseAndroid", "authenticationCodeTypeFirebaseIos":
            return "Enter the verification code sent to your mobile device."
        default:
            return phone.isEmpty ? "Enter the verification code sent by Telegram." : "Enter the code sent for +\(phone)."
        }
    }

    private static func describeNextCodeType(_ nextType: String?) -> String? {
        guard let nextType else { return nil }
        switch nextType {
        case "authenticationCodeTypeSms": return "Resend code via SMS"
        case "authenticationCodeTypeCall": return "Request phone call"
        default: return "Resend verification code"
        }
    }

    public static func parseConnectionState(_ json: TDJSON) -> TDLibConnectionState {
        let stateObj = json["state"].typeName != nil ? json["state"] : json
        switch stateObj.typeName {
        case "connectionStateWaitingForNetwork": return .waitingForNetwork
        case "connectionStateConnectingToProxy": return .connectingToProxy
        case "connectionStateConnecting": return .connecting
        case "connectionStateUpdating": return .updating
        case "connectionStateReady": return .ready
        default: return .connecting
        }
    }

    // MARK: - Formatted Text & Entities

    public static func parseFormattedText(_ json: TDJSON) -> FormattedTextContent {
        guard json != .null else { return .empty }
        let text = json["text"].stringValue ?? ""
        if text.isEmpty { return .empty }
        guard let rawEntities = json["entities"].arrayValue, rawEntities.isEmpty == false else {
            return FormattedTextContent(text: text, entities: [])
        }
        var spans: [TextEntitySpan] = []
        spans.reserveCapacity(rawEntities.count)

        for entity in rawEntities {
            guard let offset = entity["offset"].intValue,
                  let length = entity["length"].intValue,
                  length > 0,
                  let kind = parseEntityKind(entity["type"])
            else {
                continue
            }
            spans.append(TextEntitySpan(offset: offset, length: length, kind: kind))
        }
        return FormattedTextContent(text: text, entities: spans)
    }

    private static func parseEntityKind(_ typeObj: TDJSON) -> TextEntityKind? {
        switch typeObj.typeName {
        case "textEntityTypeBold":
            .bold
        case "textEntityTypeItalic":
            .italic
        case "textEntityTypeUnderline":
            .underline
        case "textEntityTypeStrikethrough":
            .strikethrough
        case "textEntityTypeSpoiler":
            .spoiler
        case "textEntityTypeCode":
            .code
        case "textEntityTypePre":
            .pre
        case "textEntityTypePreCode":
            .preCode(language: typeObj["language"].stringValue ?? "")
        case "textEntityTypeTextUrl":
            .textUrl(url: typeObj["url"].stringValue ?? "")
        case "textEntityTypeUrl":
            .url
        case "textEntityTypeEmailAddress":
            .emailAddress
        case "textEntityTypePhoneNumber":
            .phoneNumber
        case "textEntityTypeMention":
            .mention
        case "textEntityTypeMentionName":
            .mentionName(userId: typeObj["user_id"].int64Value ?? 0)
        case "textEntityTypeHashtag":
            .hashtag
        case "textEntityTypeCashtag":
            .cashtag
        case "textEntityTypeBotCommand":
            .botCommand
        case "textEntityTypeBlockQuote":
            .blockquote
        case "textEntityTypeExpandableBlockQuote":
            .expandableBlockquote
        case "textEntityTypeCustomEmoji":
            .customEmoji(customEmojiId: typeObj["custom_emoji_id"].int64Value ?? 0)
        default:
            nil
        }
    }

    // MARK: - Files & Media

    public static func parseFile(_ json: TDJSON) -> TDFileTransferState? {
        let fileObj = json["file"].typeName == "file" ? json["file"] : json
        guard let fileId = fileObj["id"].int32Value, fileId > 0 else { return nil }
        let expected = max(fileObj["expected_size"].int64Value ?? 0, fileObj["size"].int64Value ?? 0)
        let local = fileObj["local"]
        let remote = fileObj["remote"]
        let rawPath = local["path"].stringValue ?? ""
        return TDFileTransferState(
            fileId: fileId,
            expectedSize: expected,
            downloadedSize: local["downloaded_size"].int64Value ?? 0,
            downloadedPrefixSize: local["downloaded_prefix_size"].int64Value ?? (local["downloaded_size"].int64Value ?? 0),
            uploadedSize: remote["uploaded_size"].int64Value ?? 0,
            localPath: rawPath.isEmpty ? nil : rawPath,
            remoteId: remote["id"].stringValue,
            isDownloadingActive: local["is_downloading_active"].boolValue ?? false,
            isDownloadingCompleted: local["is_downloading_completed"].boolValue ?? false,
            isUploadingActive: remote["is_uploading_active"].boolValue ?? false,
            isUploadingCompleted: remote["is_uploading_completed"].boolValue ?? false
        )
    }

    public static func parseMinithumbnail(_ json: TDJSON) -> MinithumbnailData? {
        guard json != .null,
              let base64 = json["data"].stringValue,
              let data = Data(base64Encoded: base64),
              data.isEmpty == false
        else {
            return nil
        }
        return MinithumbnailData(
            width: json["width"].intValue ?? 32,
            height: json["height"].intValue ?? 32,
            jpegData: data
        )
    }

    public static func parsePhoto(_ json: TDJSON, hasSpoiler: Bool = false) -> PhotoAttachment? {
        guard json != .null else { return nil }
        let rawSizes = json["sizes"].arrayValue ?? []
        let variants: [PhotoSizeVariant] = rawSizes.compactMap { item in
            let photoFile = item["photo"]
            guard let fileId = photoFile["id"].int32Value, fileId > 0 else { return nil }
            return PhotoSizeVariant(
                type: item["type"].stringValue ?? "m",
                fileId: fileId,
                width: item["width"].intValue ?? 320,
                height: item["height"].intValue ?? 320,
                byteSize: max(photoFile["size"].int64Value ?? 0, photoFile["expected_size"].int64Value ?? 0)
            )
        }
        guard variants.isEmpty == false else { return nil }
        return PhotoAttachment(
            sizes: variants,
            minithumbnail: parseMinithumbnail(json["minithumbnail"]),
            hasSpoiler: hasSpoiler || (json["has_spoiler"].boolValue ?? false)
        )
    }

    public static func parseAnimation(_ json: TDJSON, hasSpoiler: Bool = false) -> AnimationAttachment? {
        guard json != .null else { return nil }
        let animFile = json["animation"]
        guard let fileId = animFile["id"].int32Value, fileId > 0 else { return nil }
        let thumbFileId = json["thumbnail"]["file"]["id"].int32Value
        return AnimationAttachment(
            fileId: fileId,
            remoteFileId: animFile["remote"]["id"].stringValue,
            fileName: json["file_name"].stringValue ?? "animation.mp4",
            mimeType: json["mime_type"].stringValue ?? "video/mp4",
            width: json["width"].intValue ?? 320,
            height: json["height"].intValue ?? 240,
            durationSeconds: json["duration"].intValue ?? 0,
            byteSize: max(animFile["size"].int64Value ?? 0, animFile["expected_size"].int64Value ?? 0),
            thumbnailFileId: thumbFileId,
            minithumbnail: parseMinithumbnail(json["minithumbnail"]),
            hasSpoiler: hasSpoiler
        )
    }

    public static func parseSticker(_ json: TDJSON, isAnimatedEmoji: Bool = false) -> StickerItem? {
        guard json != .null else { return nil }
        let stickerFile = json["sticker"]
        guard let fileId = stickerFile["id"].int32Value, fileId > 0 else { return nil }
        let formatType = json["format"]["@type"].stringValue ?? ""
        let format: StickerFormatKind = switch formatType {
        case "stickerFormatTgs": .tgs
        case "stickerFormatWebm": .webm
        default: .webp
        }
        return StickerItem(
            stickerId: json["id"].int64Value ?? Int64(fileId),
            setId: json["set_id"].int64Value ?? 0,
            fileId: fileId,
            width: json["width"].intValue ?? 512,
            height: json["height"].intValue ?? 512,
            emoji: json["emoji"].stringValue ?? "",
            format: format,
            thumbnailFileId: json["thumbnail"]["file"]["id"].int32Value,
            minithumbnail: parseMinithumbnail(json["minithumbnail"]),
            isAnimatedEmoji: isAnimatedEmoji
        )
    }

    public static func parseStickerSet(_ json: TDJSON) -> StickerSetSummary? {
        guard let setId = json["id"].int64Value else { return nil }
        let rawStickers = json["stickers"].arrayValue ?? json["covers"].arrayValue ?? []
        let stickers = rawStickers.compactMap { parseSticker($0) }
        let thumbId = json["thumbnail"]["file"]["id"].int32Value ?? stickers.first?.fileId
        return StickerSetSummary(
            id: setId,
            title: json["title"].stringValue ?? "Stickers",
            name: json["name"].stringValue ?? "",
            thumbnailFileId: thumbId,
            isInstalled: json["is_installed"].boolValue ?? false,
            isOfficial: json["is_official"].boolValue ?? false,
            count: json["size"].intValue ?? stickers.count,
            stickers: stickers
        )
    }

    /// Unpacks TDLib's 5-bit packed waveform byte stream into normalized `0.08 . 1.0` bars.
    public static func decodeWaveformBars(base64String: String?, targetCount: Int = 36) -> [Double] {
        guard let base64String,
              let data = Data(base64Encoded: base64String),
              data.isEmpty == false
        else {
            return Array(repeating: 0.25, count: targetCount)
        }

        let bytes = [UInt8](data)
        let totalSamples = (bytes.count * 8) / 5
        guard totalSamples > 0 else {
            return Array(repeating: 0.25, count: targetCount)
        }

        var rawSamples: [Double] = []
        rawSamples.reserveCapacity(totalSamples)
        for sampleIndex in 0..<totalSamples {
            let bitOffset = sampleIndex * 5
            let byteIndex = bitOffset / 8
            let bitShift = bitOffset % 8
            var word = UInt16(bytes[byteIndex])
            if byteIndex + 1 < bytes.count {
                word |= UInt16(bytes[byteIndex + 1]) << 8
            }
            let fiveBit = (word >> bitShift) & 0x1F
            let normalized = max(Double(fiveBit) / 31.0, 0.08)
            rawSamples.append(normalized)
        }

        guard rawSamples.count != targetCount else { return rawSamples }
        var resampled: [Double] = []
        resampled.reserveCapacity(targetCount)
        for idx in 0..<targetCount {
            let mapped = Int((Double(idx) / Double(max(targetCount - 1, 1))) * Double(rawSamples.count - 1))
            resampled.append(rawSamples[min(max(mapped, 0), rawSamples.count - 1)])
        }
        return resampled
    }

    /// Packs normalized `0.0 . 1.0` waveform samples into TDLib's 5-bit base64 `bytes` format for
    /// `inputMessageVoiceNote`.
    public static func encodeWaveformBase64(_ samples: [Double]) -> String {
        let clamped = (samples.isEmpty ? Array(repeating: 0.3, count: 48) : samples).prefix(64).map {
            UInt8(min(max(Int(($0 * 31.0).rounded()), 0), 31))
        }
        let totalBits = clamped.count * 5
        let byteCount = (totalBits + 7) / 8
        var buffer = [UInt8](repeating: 0, count: max(byteCount, 1))
        for (idx, value) in clamped.enumerated() {
            let bitOffset = idx * 5
            let byteIndex = bitOffset / 8
            let shift = bitOffset % 8
            buffer[byteIndex] |= (value << shift)
            if shift > 3, byteIndex + 1 < buffer.count {
                buffer[byteIndex + 1] |= (value >> (8 - shift))
            }
        }
        return Data(buffer).base64EncodedString()
    }

    // MARK: - Message Content & Reactions

    public static func parseMessageContent(_ content: TDJSON) -> (payload: MessageContentPayload, text: FormattedTextContent) {
        switch content.typeName {
        case "messageText":
            let text = parseFormattedText(content["text"])
            let webPage = parseWebPage(content["link_preview"] != .null ? content["link_preview"] : content["web_page"])
            return (.text(text, webPage: webPage), text)

        case "messagePhoto":
            let caption = parseFormattedText(content["caption"])
            let hasSpoiler = content["has_spoiler"].boolValue ?? false
            if let photo = parsePhoto(content["photo"], hasSpoiler: hasSpoiler) {
                return (.photo(photo, caption: caption), caption)
            }
            return (.text(caption, webPage: nil), caption)

        case "messageAnimation":
            let caption = parseFormattedText(content["caption"])
            let hasSpoiler = content["has_spoiler"].boolValue ?? false
            if let anim = parseAnimation(content["animation"], hasSpoiler: hasSpoiler) {
                return (.animation(anim, caption: caption), caption)
            }
            return (.text(caption, webPage: nil), caption)

        case "messageSticker":
            if let sticker = parseSticker(content["sticker"]) {
                return (.sticker(sticker), FormattedTextContent(text: sticker.emoji))
            }
            return (.unsupported(typeName: "messageSticker"), .empty)

        case "messageAnimatedEmoji":
            let emoji = content["emoji"].stringValue ?? "✨"
            let stickerNode = content["animated_emoji"]["sticker"]
            if let sticker = parseSticker(stickerNode, isAnimatedEmoji: true) {
                return (.animatedEmoji(sticker, emoji: emoji), FormattedTextContent(text: emoji))
            }
            let fallbackText = FormattedTextContent(text: emoji)
            return (.text(fallbackText, webPage: nil), fallbackText)

        case "messageVideo":
            let caption = parseFormattedText(content["caption"])
            let v = content["video"]
            if let fileId = v["video"]["id"].int32Value, fileId > 0 {
                let video = VideoAttachment(
                    fileId: fileId,
                    fileName: v["file_name"].stringValue ?? "video.mp4",
                    mimeType: v["mime_type"].stringValue ?? "video/mp4",
                    width: v["width"].intValue ?? 640,
                    height: v["height"].intValue ?? 360,
                    durationSeconds: v["duration"].intValue ?? 0,
                    byteSize: max(v["video"]["size"].int64Value ?? 0, v["video"]["expected_size"].int64Value ?? 0),
                    supportsStreaming: v["supports_streaming"].boolValue ?? true,
                    thumbnailFileId: v["thumbnail"]["file"]["id"].int32Value,
                    minithumbnail: parseMinithumbnail(v["minithumbnail"]),
                    hasSpoiler: content["has_spoiler"].boolValue ?? false
                )
                return (.video(video, caption: caption), caption)
            }
            return (.text(caption, webPage: nil), caption)

        case "messageVideoNote":
            let vn = content["video_note"]
            if let fileId = vn["video"]["id"].int32Value, fileId > 0 {
                let note = VideoNoteAttachment(
                    fileId: fileId,
                    durationSeconds: vn["duration"].intValue ?? 0,
                    length: vn["length"].intValue ?? 240,
                    byteSize: max(vn["video"]["size"].int64Value ?? 0, vn["video"]["expected_size"].int64Value ?? 0),
                    thumbnailFileId: vn["thumbnail"]["file"]["id"].int32Value,
                    minithumbnail: parseMinithumbnail(vn["minithumbnail"]),
                    isViewed: content["is_viewed"].boolValue ?? true
                )
                return (.videoNote(note), .empty)
            }
            return (.unsupported(typeName: "messageVideoNote"), .empty)

        case "messageVoiceNote":
            let caption = parseFormattedText(content["caption"])
            let vn = content["voice_note"]
            if let fileId = vn["voice"]["id"].int32Value, fileId > 0 {
                let voice = VoiceNoteAttachment(
                    fileId: fileId,
                    durationSeconds: vn["duration"].intValue ?? 0,
                    waveform: decodeWaveformBars(base64String: vn["waveform"].stringValue),
                    mimeType: vn["mime_type"].stringValue ?? "audio/ogg",
                    byteSize: max(vn["voice"]["size"].int64Value ?? 0, vn["voice"]["expected_size"].int64Value ?? 0),
                    isListened: content["is_listened"].boolValue ?? true
                )
                return (.voiceNote(voice, caption: caption), caption)
            }
            return (.text(caption, webPage: nil), caption)

        case "messageAudio":
            let caption = parseFormattedText(content["caption"])
            let a = content["audio"]
            if let fileId = a["audio"]["id"].int32Value, fileId > 0 {
                let audio = AudioAttachment(
                    fileId: fileId,
                    title: a["title"].stringValue ?? "",
                    performer: a["performer"].stringValue ?? "",
                    fileName: a["file_name"].stringValue ?? "audio.mp3",
                    mimeType: a["mime_type"].stringValue ?? "audio/mpeg",
                    durationSeconds: a["duration"].intValue ?? 0,
                    byteSize: max(a["audio"]["size"].int64Value ?? 0, a["audio"]["expected_size"].int64Value ?? 0),
                    albumCoverThumbnailFileId: a["album_cover_thumbnail"]["file"]["id"].int32Value
                )
                return (.audio(audio, caption: caption), caption)
            }
            return (.text(caption, webPage: nil), caption)

        case "messageDocument":
            let caption = parseFormattedText(content["caption"])
            let d = content["document"]
            if let fileId = d["document"]["id"].int32Value, fileId > 0 {
                let doc = DocumentAttachment(
                    fileId: fileId,
                    fileName: d["file_name"].stringValue ?? "Document",
                    mimeType: d["mime_type"].stringValue ?? "application/octet-stream",
                    byteSize: max(d["document"]["size"].int64Value ?? 0, d["document"]["expected_size"].int64Value ?? 0),
                    thumbnailFileId: d["thumbnail"]["file"]["id"].int32Value,
                    minithumbnail: parseMinithumbnail(d["minithumbnail"])
                )
                return (.document(doc, caption: caption), caption)
            }
            return (.text(caption, webPage: nil), caption)

        case "messagePoll":
            if let poll = parsePoll(content["poll"]) {
                return (.poll(poll), poll.question)
            }
            return (.serviceEvent("Poll"), FormattedTextContent(text: "Poll"))

        case "messageLocation":
            let loc = content["location"]
            let lat = loc["latitude"].doubleValue ?? 0
            let lon = loc["longitude"].doubleValue ?? 0
            let acc = loc["horizontal_accuracy"].doubleValue ?? 0
            let live = content["live_period"].int32Value ?? 0
            let expiresIn = content["expires_in"].int32Value ?? 0
            let summary = live > 0 ? "Live Location" : String(format: "%.5f, %.5f", lat, lon)
            return (
                .location(latitude: lat, longitude: lon, horizontalAccuracy: acc, livePeriod: live, expiresIn: expiresIn),
                FormattedTextContent(text: summary)
            )

        case "messageVenue":
            let v = content["venue"]
            let loc = v["location"]
            let title = v["title"].stringValue ?? "Location"
            let address = v["address"].stringValue ?? ""
            let provider = v["provider"].stringValue ?? ""
            let lat = loc["latitude"].doubleValue ?? 0
            let lon = loc["longitude"].doubleValue ?? 0
            let summary = address.isEmpty ? title : "\(title) · \(address)"
            return (
                .venue(title: title, address: address, provider: provider, latitude: lat, longitude: lon),
                FormattedTextContent(text: summary)
            )

        case "messageContact":
            let c = content["contact"]
            let phone = c["phone_number"].stringValue ?? ""
            let first = c["first_name"].stringValue ?? ""
            let last = c["last_name"].stringValue ?? ""
            let uid = c["user_id"].int64Value ?? 0
            let vcard = c["vcard"].stringValue ?? ""
            let full = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
            return (
                .contact(phoneNumber: phone, firstName: first, lastName: last, userId: uid, vcard: vcard),
                FormattedTextContent(text: full.isEmpty ? phone : full)
            )

        case "messageDice":
            let emoji = content["emoji"].stringValue ?? "🎲"
            let val = content["value"].int32Value ?? 0
            return (.dice(emoji: emoji, value: val), FormattedTextContent(text: emoji))

        case "messageStory":
            let senderChatId = content["story_poster_chat_id"].int64Value
                ?? content["story_sender_chat_id"].int64Value
                ?? 0
            let storyId = content["story_id"].int32Value ?? 0
            let viaMention = content["via_mention"].boolValue ?? false
            let caption = viaMention ? "Mentioned you in a story" : "Shared a story"
            return (
                .story(storySenderChatId: senderChatId, storyId: storyId, caption: caption),
                FormattedTextContent(text: caption)
            )

        case "messagePaidMedia":
            let stars = content["star_count"].int64Value ?? 0
            let caption = parseFormattedText(content["caption"])
            return (.paidMedia(starCount: stars, caption: caption), caption)

        case "messageInvoice":
            let title = content["product_info"]["title"].stringValue ?? content["title"].stringValue ?? "Invoice"
            let desc = parseFormattedText(content["product_info"]["description"])
            let amount = content["total_amount"].int64Value ?? 0
            let currency = content["currency"].stringValue ?? "XTR"
            let starCount = currency == "XTR" ? amount : max(amount / 100, 1)
            let captionText = desc.text.isEmpty ? title : "\(title) — \(desc.text)"
            return (.paidMedia(starCount: starCount, caption: FormattedTextContent(text: captionText)), FormattedTextContent(text: title))

        case "messageGame":
            let g = content["game"]
            let title = g["title"].stringValue ?? "Game"
            let desc = g["description"].stringValue ?? g["text"]["text"].stringValue ?? ""
            let photo = parsePhoto(g["photo"])
            return (.game(title: title, description: desc, photo: photo), FormattedTextContent(text: title))

        case "messageCall":
            let isVideo = content["is_video"].boolValue ?? false
            let duration = content["duration"].intValue ?? 0
            let reason = describeCallDiscardReason(content["discard_reason"]["@type"].stringValue)
            let summary = isVideo ? "Video call · \(reason)" : "Voice call · \(reason)"
            return (.call(isVideo: isVideo, discardReason: reason, durationSeconds: duration), FormattedTextContent(text: summary))

        case "messagePinMessage":
            let label = "Pinned a message"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatAddMembers":
            let label = "Added members to the group"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatJoinByLink":
            let label = "Joined the group via invite link"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatJoinByRequest":
            let label = "Was accepted into the group"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatDeleteMember":
            let label = "Left the group"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatChangeTitle":
            let title = content["title"].stringValue ?? ""
            let label = title.isEmpty ? "Updated conversation title" : "Changed title to “\(title)”"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatChangePhoto":
            let label = "Updated conversation photo"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatDeletePhoto":
            let label = "Removed conversation photo"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageBasicGroupChatCreate", "messageSupergroupChatCreate":
            let title = content["title"].stringValue ?? "Conversation"
            let label = "Created “\(title)”"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageScreenshotTaken":
            let label = "Took a screenshot"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageForumTopicCreated":
            let name = content["name"].stringValue ?? "Topic"
            let label = "Created topic “\(name)”"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageForumTopicEdited":
            let name = content["name"].stringValue ?? ""
            let label = name.isEmpty ? "Updated topic" : "Renamed topic to “\(name)”"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageForumTopicIsClosedToggled":
            let closed = content["is_closed"].boolValue ?? false
            let label = closed ? "Closed the topic" : "Reopened the topic"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageForumTopicIsHiddenToggled":
            let hidden = content["is_hidden"].boolValue ?? false
            let label = hidden ? "Hid the General topic" : "Unhid the General topic"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageGiftedPremium":
            let months = content["month_count"].intValue ?? 3
            let sticker = parseSticker(content["sticker"])
            let caption = parseFormattedText(content["text"])
            let gift = TelegramGiftAttachment(
                kindTitle: "Telegram Premium",
                subtitle: "\(months)-month gift subscription",
                caption: caption,
                monthCount: months,
                sticker: sticker
            )
            return (.gift(gift), FormattedTextContent(text: "Telegram Premium (\(months) months)"))

        case "messageGift":
            let giftNode = content["gift"]
            let stars = giftNode["star_count"].int64Value ?? content["sell_star_count"].int64Value ?? 0
            let sticker = parseSticker(giftNode["sticker"])
            let caption = parseFormattedText(content["text"])
            let subtitle = stars > 0 ? "\(stars.formatted()) Telegram Stars" : "Limited Edition Gift"
            let gift = TelegramGiftAttachment(
                kindTitle: "Telegram Gift",
                subtitle: subtitle,
                caption: caption,
                starCount: stars,
                sticker: sticker
            )
            return (.gift(gift), caption.text.isEmpty ? FormattedTextContent(text: "Telegram Gift") : caption)

        case "messageUpgradedGift":
            let giftNode = content["gift"]
            let title = giftNode["title"].stringValue ?? "Collectible Gift"
            let number = giftNode["number"].intValue ?? 0
            let sticker = parseSticker(giftNode["model"]["sticker"] != .null ? giftNode["model"]["sticker"] : giftNode["symbol"]["sticker"])
            let subtitle = number > 0 ? "Collectible #\(number.formatted())" : "Unique Collectible"
            let gift = TelegramGiftAttachment(
                kindTitle: title,
                subtitle: subtitle,
                sticker: sticker,
                isUpgradedCollectible: true
            )
            return (.gift(gift), FormattedTextContent(text: "\(title) \(subtitle)"))

        case "messageGiftedStars":
            let stars = content["star_count"].int64Value ?? 0
            let sticker = parseSticker(content["sticker"])
            let gift = TelegramGiftAttachment(
                kindTitle: "Telegram Stars",
                subtitle: stars > 0 ? "\(stars.formatted()) Stars gifted" : "Telegram Stars gift",
                starCount: stars,
                sticker: sticker
            )
            return (.gift(gift), FormattedTextContent(text: gift.subtitle))

        case "messagePremiumGiftCode":
            let months = content["month_count"].intValue ?? 3
            let code = content["code"].stringValue
            let sticker = parseSticker(content["sticker"])
            let caption = parseFormattedText(content["text"])
            let gift = TelegramGiftAttachment(
                kindTitle: "Telegram Premium Code",
                subtitle: "\(months) \(months == 1 ? "month" : "months") of Telegram Premium",
                caption: caption,
                monthCount: months,
                sticker: sticker,
                giftCodeSlug: code
            )
            return (.gift(gift), FormattedTextContent(text: "Telegram Premium Gift Code"))

        case "messageGiveaway":
            let params = content["parameters"]
            let winnerCount = max(1, content["winner_count"].intValue ?? 1)
            let prize = content["prize"]
            let months = prize["month_count"].intValue ?? 0
            let stars = prize["star_count"].int64Value ?? 0
            let prizeSummary: String = if stars > 0 {
                "\(stars.formatted()) Telegram Stars · \(winnerCount) \(winnerCount == 1 ? "winner" : "winners")"
            } else if months > 0 {
                "\(winnerCount) × Telegram Premium (\(months) mo)"
            } else {
                "\(winnerCount) Giveaway \(winnerCount == 1 ? "Prize" : "Prizes")"
            }
            var chatIds: [Int64] = []
            if let primaryChat = params["boosted_chat_id"].int64Value, primaryChat != 0 {
                chatIds.append(primaryChat)
            }
            for extra in params["additional_chat_ids"].arrayValue ?? [] {
                if let cid = extra.int64Value, cid != 0, !chatIds.contains(cid) {
                    chatIds.append(cid)
                }
            }
            let drawUnix = params["winners_selection_date"].int64Value ?? Int64(Date.now.timeIntervalSince1970)
            let ga = GiveawayAttachment(
                prizeSummary: prizeSummary,
                winnerCount: winnerCount,
                monthCount: months,
                starCount: stars,
                boostedChatIds: chatIds,
                winnersSelectionDate: Date(timeIntervalSince1970: TimeInterval(drawUnix)),
                onlyNewSubscribers: params["only_new_members"].boolValue ?? false,
                isCompletedWinnersCard: false
            )
            return (.giveaway(ga), FormattedTextContent(text: prizeSummary))

        case "messageGiveawayWinners":
            let winnerCount = max(1, content["winner_count"].intValue ?? 1)
            let prize = content["prize"]
            let months = prize["month_count"].intValue ?? 0
            let stars = prize["star_count"].int64Value ?? 0
            let customDesc = content["prize_description"].stringValue ?? ""
            let prizeSummary: String = if !customDesc.isEmpty {
                customDesc
            } else if stars > 0 {
                "\(stars.formatted()) Telegram Stars shared among \(winnerCount) \(winnerCount == 1 ? "winner" : "winners")"
            } else if months > 0 {
                "Telegram Premium (\(months) mo) for \(winnerCount) \(winnerCount == 1 ? "winner" : "winners")"
            } else {
                "\(winnerCount) \(winnerCount == 1 ? "winner" : "winners") selected"
            }
            let boostedId = content["boosted_chat_id"].int64Value ?? 0
            let winnerIds = (content["winner_user_ids"].arrayValue ?? []).compactMap(\.int64Value)
            let drawUnix = content["actual_winners_selection_date"].int64Value ?? Int64(Date.now.timeIntervalSince1970)
            let ga = GiveawayAttachment(
                prizeSummary: prizeSummary,
                winnerCount: winnerCount,
                monthCount: months,
                starCount: stars,
                boostedChatIds: boostedId != 0 ? [boostedId] : [],
                winnersSelectionDate: Date(timeIntervalSince1970: TimeInterval(drawUnix)),
                isCompletedWinnersCard: true,
                winnerUserIds: winnerIds,
                unclaimedPrizeCount: content["unclaimed_prize_count"].intValue ?? 0
            )
            return (.giveaway(ga), FormattedTextContent(text: prizeSummary))

        case "messageChecklist":
            let listNode = content["list"]
            let title = parseFormattedText(listNode["title"])
            let rawTasks = listNode["tasks"].arrayValue ?? []
            let items: [ChecklistTodoItem] = rawTasks.enumerated().map { idx, task in
                let tid = task["id"].int32Value ?? Int32(idx + 1)
                let taskText = parseFormattedText(task["text"])
                let done = (task["completion_date"].int64Value ?? 0) > 0 || task["completed_by"] != .null
                return ChecklistTodoItem(id: tid, text: taskText, isCompleted: done)
            }
            let checklist = ChecklistAttachment(
                title: title.text.isEmpty ? FormattedTextContent(text: "Checklist") : title,
                items: items,
                othersCanMarkTasksAsDone: listNode["others_can_mark_tasks_as_done"].boolValue ?? true
            )
            return (.checklist(checklist), checklist.title)

        case "messageRichMessage":
            let parsed = parseRichMessagePayload(content)
            return (
                .richMessage(blocks: parsed.blocks, isRTL: parsed.isRTL, isFull: parsed.isFull),
                parsed.summary
            )

        case "messageGiveawayCreated":
            let label = "Started a giveaway"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageGiveawayCompleted":
            let label = "Giveaway results finalized"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageCustomServiceAction":
            let label = content["text"].stringValue ?? "Service notification"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageContactRegistered":
            let label = "Joined Telegram"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatSetMessageAutoDeleteTime":
            let seconds = content["message_auto_delete_time"].intValue ?? 0
            let label = seconds > 0 ? "Enabled auto-delete timer" : "Disabled auto-delete timer"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatSetTheme", "messageChatSetBackground":
            let label = "Updated chat appearance"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageChatBoost":
            let count = content["boost_count"].intValue ?? 1
            let label = count > 1 ? "Boosted the chat \(count) times" : "Boosted the chat"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageVideoChatScheduled":
            let label = "Scheduled a video chat"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageVideoChatStarted":
            let label = "Started a video chat"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageVideoChatEnded":
            let label = "Video chat ended"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageInviteVideoChatParticipants":
            let label = "Invited members to the video chat"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageExpiredPhoto":
            let label = "Self-destructing photo expired"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageExpiredVideo", "messageExpiredVideoNote", "messageExpiredVoiceNote":
            let label = "Self-destructing media expired"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messagePaymentSuccessful":
            let label = "Payment completed"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        case "messageSuggestProfilePhoto":
            let label = "Suggested a profile photo"
            return (.serviceEvent(label), FormattedTextContent(text: label))
        default:
            let rawType = content.typeName ?? "messageService"
            let cleanName = rawType
                .replacingOccurrences(of: "message", with: "")
                .replacing(/([a-z])([A-Z])/, with: { "\($0.1) \($0.2)" })
                .trimmingCharacters(in: .whitespaces)
            let label = cleanName.isEmpty ? "Telegram update" : cleanName
            return (.serviceEvent(label), FormattedTextContent(text: label))
        }
    }

    public static func describeCallDiscardReason(_ reasonType: String?) -> String {
        switch reasonType {
        case "callDiscardReasonMissed": "Missed"
        case "callDiscardReasonDeclined": "Declined"
        case "callDiscardReasonDisconnected": "Disconnected"
        case "callDiscardReasonHungUp": "Completed"
        default: "Ended"
        }
    }

    public static func parsePoll(_ json: TDJSON) -> PollAttachment? {
        guard json != .null, let pollId = json["id"].int64Value else { return nil }
        let question = if json["question"].typeName == "formattedText" {
            parseFormattedText(json["question"])
        } else {
            FormattedTextContent(text: json["question"].stringValue ?? "")
        }
        let rawOptions = json["options"].arrayValue ?? []
        let options: [PollOptionItem] = rawOptions.enumerated().map { index, opt in
            let optText = if opt["text"].typeName == "formattedText" {
                parseFormattedText(opt["text"])
            } else {
                FormattedTextContent(text: opt["text"].stringValue ?? "")
            }
            return PollOptionItem(
                index: index,
                text: optText,
                voterCount: opt["voter_count"].intValue ?? 0,
                votePercentage: opt["vote_percentage"].intValue ?? 0,
                isChosen: opt["is_chosen"].boolValue ?? false,
                isBeingChosen: opt["is_being_chosen"].boolValue ?? false
            )
        }
        let pollType = json["type"]
        let isQuiz = pollType.typeName == "pollTypeQuiz"
        let explanation = isQuiz ? parseFormattedText(pollType["explanation"]) : nil
        let allowMultiple = (json["allows_multiple_answers"].boolValue)
            ?? (pollType["allow_multiple_answers"].boolValue)
            ?? false
        let correctIdx = isQuiz
            ? (pollType["correct_option_ids"].arrayValue?.first?.intValue ?? pollType["correct_option_id"].intValue)
            : nil
        return PollAttachment(
            pollId: pollId,
            question: question,
            options: options,
            totalVoterCount: json["total_voter_count"].intValue ?? 0,
            isAnonymous: json["is_anonymous"].boolValue ?? true,
            allowsMultipleAnswers: allowMultiple,
            isQuiz: isQuiz,
            correctOptionIndex: correctIdx,
            explanation: (explanation?.text.isEmpty == false) ? explanation : nil,
            isClosed: json["is_closed"].boolValue ?? false,
            openPeriodSeconds: json["open_period"].int32Value ?? 0,
            closeDateUnix: json["close_date"].int64Value ?? 0
        )
    }

    public static func parseWebPage(_ json: TDJSON) -> WebPagePreview? {
        guard json != .null, let url = json["url"].stringValue, url.isEmpty == false else {
            return nil
        }
        let descriptionText: String
        if json["description"].typeName == "formattedText" {
            descriptionText = json["description"]["text"].stringValue ?? ""
        } else {
            descriptionText = json["description"].stringValue ?? ""
        }
        let photo = parsePhoto(json["photo"] != .null ? json["photo"] : json["type"]["photo"])
        let bestW = photo?.bestDisplayVariant?.width ?? 0
        let bestH = photo?.bestDisplayVariant?.height ?? 0
        let defaultLarge = (bestW >= 360 && bestW > bestH)
        let showLarge: Bool = if let explicitShow = json["show_large_media"].boolValue {
            explicitShow
        } else if let hasLarge = json["has_large_media"].boolValue {
            hasLarge && defaultLarge
        } else {
            defaultLarge
        }
        return WebPagePreview(
            url: url,
            displayUrl: json["display_url"].stringValue ?? url,
            siteName: json["site_name"].stringValue ?? "",
            author: json["author"].stringValue ?? "",
            title: json["title"].stringValue ?? "",
            summary: descriptionText,
            photo: photo,
            hasLargeMedia: showLarge,
            instantViewVersion: json["instant_view_version"].intValue ?? 0
        )
    }

    public static func parseEmojiStatusCustomEmojiId(_ status: TDJSON) -> Int64? {
        guard status != .null else { return nil }
        let rawId = status["type"]["custom_emoji_id"].int64Value
            ?? status["type"]["model_custom_emoji_id"].int64Value
            ?? status["custom_emoji_id"].int64Value
        guard let rawId, rawId != 0 else { return nil }
        return rawId
    }

    public static func parseInteractionInfo(_ info: TDJSON) -> (
        reactions: [MessageReaction],
        views: Int?,
        replies: Int?,
        hasReplyInfo: Bool,
        recentReplierPeerIds: [Int64]
    ) {
        guard info != .null else { return ([], nil, nil, false, []) }
        let views = info["view_count"].intValue
        let replyInfo = info["reply_info"]
        let hasReplyInfo = (replyInfo != .null)
        let replies = replyInfo["reply_count"].intValue
        let rawRepliers = replyInfo["recent_replier_ids"].arrayValue ?? []
        var replierIds: [Int64] = []
        for sender in rawRepliers {
            let pid = sender["user_id"].int64Value ?? sender["chat_id"].int64Value ?? 0
            if pid != 0 && replierIds.contains(pid) == false {
                replierIds.append(pid)
                if replierIds.count >= 3 { break }
            }
        }
        let rawList = info["reactions"]["reactions"].arrayValue ?? []
        let reactions: [MessageReaction] = rawList.compactMap { item in
            let rType = item["type"]
            let count = item["total_count"].intValue ?? 0
            guard count > 0 else { return nil }
            let chosen = item["is_chosen"].boolValue ?? false
            switch rType.typeName {
            case "reactionTypeEmoji":
                let rawEmoji = rType["emoji"].stringValue ?? "👍"
                let emoji = TelegramReactionCatalog.colorPresentationEmoji(rawEmoji)
                return MessageReaction(emoji: emoji, count: count, isSelectedByMe: chosen)
            case "reactionTypeCustomEmoji":
                let customId = rType["custom_emoji_id"].int64Value ?? 0
                return MessageReaction(emoji: "✨", customEmojiId: customId, count: count, isSelectedByMe: chosen)
            case "reactionTypePaid":
                return MessageReaction(emoji: "⭐️", count: count, isSelectedByMe: chosen)
            default:
                return nil
            }
        }
        return (reactions, views, replies, hasReplyInfo, replierIds)
    }

    public enum ParsedReplyMarkup: Hashable, Sendable {
        case none
        case inlineKeyboard([[InlineKeyboardButtonItem]])
        case showKeyboard(ReplyKeyboardMarkup)
        case removeKeyboard
    }

    public static func parseReplyMarkup(_ json: TDJSON) -> ParsedReplyMarkup {
        guard json != .null else { return .none }
        switch json.typeName {
        case "replyMarkupInlineKeyboard":
            let rawRows = json["rows"].arrayValue ?? []
            var rows: [[InlineKeyboardButtonItem]] = []
            rows.reserveCapacity(rawRows.count)
            for (rIdx, rawRow) in rawRows.enumerated() {
                let rawButtons = rawRow.arrayValue ?? []
                var mappedRow: [InlineKeyboardButtonItem] = []
                mappedRow.reserveCapacity(rawButtons.count)
                for (cIdx, btn) in rawButtons.enumerated() {
                    let text = btn["text"].stringValue ?? ""
                    guard text.isEmpty == false else { continue }
                    let iconEmojiId = btn["icon_custom_emoji_id"].int64Value
                    let btnType = btn["type"]
                    let action: InlineButtonAction? = switch btnType.typeName {
                    case "inlineKeyboardButtonTypeCallback", "inlineKeyboardButtonTypeCallbackWithPassword":
                        .callback(dataBase64: btnType["data"].stringValue ?? "")
                    case "inlineKeyboardButtonTypeUrl", "inlineKeyboardButtonTypeLoginUrl":
                        .url(btnType["url"].stringValue ?? "")
                    case "inlineKeyboardButtonTypeWebApp":
                        .webApp(url: btnType["url"].stringValue ?? "")
                    case "inlineKeyboardButtonTypeSwitchInline":
                        .switchInline(
                            query: btnType["query"].stringValue ?? "",
                            inCurrentChat: btnType["target_chat"].typeName == "targetChatCurrent"
                        )
                    case "inlineKeyboardButtonTypeCopyText":
                        .copyText(btnType["text"].stringValue ?? text)
                    case "inlineKeyboardButtonTypeUser":
                        btnType["user_id"].int64Value.map { .url("tg://user?id=\($0)") }
                    default:
                        nil
                    }
                    if let action {
                        mappedRow.append(
                            InlineKeyboardButtonItem(
                                id: "ikb-\(rIdx)-\(cIdx)-\(text)",
                                text: text,
                                action: action,
                                iconCustomEmojiId: (iconEmojiId ?? 0) != 0 ? iconEmojiId : nil
                            )
                        )
                    }
                }
                if mappedRow.isEmpty == false {
                    rows.append(mappedRow)
                }
            }
            return rows.isEmpty ? .none : .inlineKeyboard(rows)

        case "replyMarkupShowKeyboard":
            let rawRows = json["rows"].arrayValue ?? []
            let rows: [[String]] = rawRows.compactMap { rawRow in
                let labels = (rawRow.arrayValue ?? []).compactMap { $0["text"].stringValue }.filter { $0.isEmpty == false }
                return labels.isEmpty ? nil : labels
            }
            guard rows.isEmpty == false else { return .none }
            let placeholder = json["input_field_placeholder"].stringValue.flatMap { $0.isEmpty ? nil : $0 }
            return .showKeyboard(
                ReplyKeyboardMarkup(
                    rows: rows,
                    isOneTime: json["one_time"].boolValue ?? false,
                    placeholder: placeholder
                )
            )

        case "replyMarkupRemoveKeyboard":
            return .removeKeyboard

        default:
            return .none
        }
    }

    // MARK: - Users, Statuses & Chat Positions

    public static func parseUser(_ json: TDJSON) -> TelegramUserProfile? {
        guard let userId = json["id"].int64Value, userId != 0 else { return nil }
        let firstName = json["first_name"].stringValue ?? ""
        let lastName = json["last_name"].stringValue ?? ""
        let username = json["usernames"]["editable_username"].stringValue
            ?? json["usernames"]["active_usernames"].arrayValue?.first?.stringValue
            ?? json["username"].stringValue
            ?? ""
        let isBot = json["type"].typeName == "userTypeBot"
        let hasMainWebApp = isBot ? (json["type"]["has_main_web_app"].boolValue ?? false) : false
        let botActiveUsers = isBot ? (json["type"]["active_user_count"].intValue ?? 0) : 0
        let emojiStatusId = parseEmojiStatusCustomEmojiId(json["emoji_status"])
        let avatarId = json["profile_photo"]["small"]["id"].int32Value
        let hasAnimAvatar = json["profile_photo"]["has_animation"].boolValue ?? false
        let status = isBot ? PresenceState.bot : parseUserStatus(json["status"])
        let verifyStatus = json["verification_status"]
        var profile = TelegramUserProfile(
            id: userId,
            firstName: firstName,
            lastName: lastName,
            username: username,
            phoneNumber: json["phone_number"].stringValue ?? "",
            bio: "",
            avatarFileId: avatarId,
            colorSlot: .from(peerId: userId),
            presence: status,
            isVerified: (verifyStatus["is_verified"].boolValue ?? json["is_verified"].boolValue) ?? false,
            isPremium: json["is_premium"].boolValue ?? false,
            isBot: isBot,
            isContact: json["is_contact"].boolValue ?? false,
            isMutualContact: json["is_mutual_contact"].boolValue ?? false,
            isScam: (verifyStatus["is_scam"].boolValue ?? json["is_scam"].boolValue) ?? false,
            isFake: (verifyStatus["is_fake"].boolValue ?? json["is_fake"].boolValue) ?? false,
            emojiStatusCustomEmojiId: emojiStatusId,
            hasMainWebApp: hasMainWebApp,
            botActiveUserCount: botActiveUsers
        )
        profile.hasAnimatedAvatar = hasAnimAvatar
        let isCloseFriend = json["is_close_friend"].boolValue ?? false
        profile.isCloseFriend = isCloseFriend
        profile.activeStoryState = parseActiveStoryState(json["active_story_state"], isCloseFriend: isCloseFriend)
        return profile
    }

    /// Maps TDLib `ActiveStoryState` (`user.active_story_state` / `supergroup.active_story_state`) to 1231`).
    /// `ActiveStoryRingState` (`data_session.cpp:817,
    public static func parseActiveStoryState(_ node: TDJSON, isCloseFriend: Bool = false) -> ActiveStoryRingState {
        guard node != .null else { return .none }
        switch node.typeName {
        case "activeStoryStateLive":
            return .live
        case "activeStoryStateUnread":
            return isCloseFriend ? .closeFriends : .unread
        case "activeStoryStateRead":
            return .read
        default:
            return .none
        }
    }

    public static func parseUserStatus(_ status: TDJSON) -> PresenceState {
        switch status.typeName {
        case "userStatusOnline":
            return .online
        case "userStatusOffline":
            if let wasOnline = status["was_online"].int64Value, wasOnline > 0 {
                return .lastSeenAt(Date(timeIntervalSince1970: TimeInterval(wasOnline)))
            }
            return .offline
        case "userStatusRecently":
            return .recently("recently")
        case "userStatusLastWeek":
            return .recently("within a week")
        case "userStatusLastMonth":
            return .recently("within a month")
        default:
            return .offline
        }
    }

    public static func parseChatAction(_ action: TDJSON, actorName: String?) -> PresenceState? {
        let prefix = actorName.map { "\($0) is " } ?? ""
        switch action.typeName {
        case "chatActionTyping":
            return .action("\(prefix)typing…")
        case "chatActionRecordingVoiceNote":
            return .action("\(prefix)recording a voice message…")
        case "chatActionUploadingVoiceNote":
            return .action("\(prefix)sending a voice message…")
        case "chatActionRecordingVideo", "chatActionRecordingVideoNote":
            return .action("\(prefix)recording video…")
        case "chatActionUploadingPhoto":
            return .action("\(prefix)sending a photo…")
        case "chatActionUploadingVideo", "chatActionUploadingVideoNote":
            return .action("\(prefix)sending a video…")
        case "chatActionUploadingDocument":
            return .action("\(prefix)sending a file…")
        case "chatActionChoosingSticker":
            return .action("\(prefix)choosing a sticker…")
        default:
            return nil
        }
    }

    public static func parseChatList(_ listJson: TDJSON) -> ChatListSelection? {
        switch listJson.typeName {
        case "chatListMain":
            return .main
        case "chatListArchive":
            return .archive
        case "chatListFolder":
            guard let id = listJson["chat_folder_id"].int32Value else { return nil }
            return .folder(id: id)
        default:
            return nil
        }
    }

    public static func serializeChatList(_ selection: ChatListSelection) -> TDJSON {
        switch selection {
        case .main:
            ["@type": "chatListMain"]
        case .archive:
            ["@type": "chatListArchive"]
        case .folder(let id):
            ["@type": "chatListFolder", "chat_folder_id": .int(Int64(id))]
        }
    }

    public static func parseChatPosition(_ posJson: TDJSON) -> ChatListPositionEntry? {
        guard let list = parseChatList(posJson["list"]),
              let order = posJson["order"].int64Value
        else {
            return nil
        }
        return ChatListPositionEntry(
            list: list,
            order: order,
            isPinned: posJson["is_pinned"].boolValue ?? false
        )
    }

    // MARK: - Sessions, Calls, Statistics & Instant View

    public static func parseSession(_ json: TDJSON) -> ActiveSessionInfo? {
        guard let id = json["id"].int64Value else { return nil }
        return ActiveSessionInfo(
            id: id,
            isCurrent: json["is_current"].boolValue ?? false,
            isPasswordPending: json["is_password_pending"].boolValue ?? false,
            isOfficialApplication: json["is_official_application"].boolValue ?? false,
            canAcceptCalls: json["can_accept_calls"].boolValue ?? true,
            canAcceptSecretChats: json["can_accept_secret_chats"].boolValue ?? true,
            applicationName: json["application_name"].stringValue ?? "Telegram",
            applicationVersion: json["application_version"].stringValue ?? "",
            deviceModel: json["device_model"].stringValue ?? "Device",
            platform: json["platform"].stringValue ?? "",
            systemVersion: json["system_version"].stringValue ?? "",
            ipAddress: json["ip"].stringValue ?? json["ip_address"].stringValue ?? "",
            country: json["country"].stringValue ?? "",
            region: json["region"].stringValue ?? "",
            logInDate: Date(timeIntervalSince1970: TimeInterval(json["log_in_date"].int64Value ?? 0)),
            lastActiveDate: Date(timeIntervalSince1970: TimeInterval(json["last_active_date"].int64Value ?? 0))
        )
    }

    public static func parseStatisticalValue(_ json: TDJSON) -> StatisticalMetricValue? {
        guard json != .null else { return nil }
        return StatisticalMetricValue(
            value: json["value"].doubleValue ?? 0,
            previousValue: json["previous_value"].doubleValue ?? 0,
            growthRatePercentage: json["growth_rate_percentage"].doubleValue ?? 0
        )
    }

    public static func parseStatisticalGraph(id: String, title: String, _ json: TDJSON) -> StatisticalChartSeries? {
        guard json != .null else { return nil }
        if json.typeName == "statisticalGraphError" {
            return StatisticalChartSeries(id: id, title: title, points: [], errorMessage: json["error_message"].stringValue)
        }
        guard let rawJsonToken = json["json_data"].stringValue,
              let parsed = TDJSON.parse(utf8String: rawJsonToken)
        else {
            return nil
        }

        let columns = parsed["columns"].arrayValue ?? []
        let namesObj = parsed["names"]
        var xTimestamps: [Date] = []
        var points: [StatisticalSeriesPoint] = []

        for col in columns {
            guard let items = col.arrayValue, let key = items.first?.stringValue else { continue }
            if key == "x" {
                xTimestamps = items.dropFirst().compactMap { val in
                    guard let ms = val.int64Value else { return nil }
                    return Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
                }
            }
        }

        for col in columns {
            guard let items = col.arrayValue, let key = items.first?.stringValue, key != "x" else { continue }
            let seriesLabel = namesObj[key].stringValue ?? key
            for (idx, val) in items.dropFirst().enumerated() where idx < xTimestamps.count {
                if let number = val.doubleValue {
                    points.append(StatisticalSeriesPoint(timestamp: xTimestamps[idx], seriesName: seriesLabel, value: number))
                }
            }
        }
        return StatisticalChartSeries(id: id, title: title, points: points)
    }

    public static func parseChatStatistics(_ json: TDJSON) -> ChatStatisticsData {
        let isChannel = json.typeName == "chatStatisticsChannel"
        let periodStart = Date(timeIntervalSince1970: TimeInterval(json["period"]["start_date"].int64Value ?? 0))
        let periodEnd = Date(timeIntervalSince1970: TimeInterval(json["period"]["end_date"].int64Value ?? 0))
        let members = parseStatisticalValue(json["member_count"]) ?? StatisticalMetricValue()

        var charts: [StatisticalChartSeries] = []
        if let g = parseStatisticalGraph(id: "growth", title: "Growth", json["member_count_graph"]) { charts.append(g) }
        if let g = parseStatisticalGraph(id: "join", title: "Followers & Joins", json["join_graph"]) { charts.append(g) }
        if let g = parseStatisticalGraph(id: "interactions", title: "Interactions", json["view_count_by_hour_graph"]) { charts.append(g) }
        if let g = parseStatisticalGraph(id: "messages", title: "Messages", json["message_content_graph"]) { charts.append(g) }

        return ChatStatisticsData(
            isChannel: isChannel,
            periodStart: periodStart,
            periodEnd: periodEnd,
            memberCount: members,
            meanViewCount: parseStatisticalValue(json["mean_message_view_count"]),
            meanShareCount: parseStatisticalValue(json["mean_message_share_count"]),
            messageCount: parseStatisticalValue(json["message_count"]),
            viewerCount: parseStatisticalValue(json["viewer_count"]),
            senderCount: parseStatisticalValue(json["sender_count"]),
            enabledNotificationsPercentage: json["enabled_notifications_percentage"].doubleValue ?? 0,
            charts: charts
        )
    }

    public static func parseInstantView(url: String, _ json: TDJSON) -> InstantViewDocument {
        let rawBlocks = json["page_blocks"].arrayValue ?? json["blocks"].arrayValue ?? []
        let blocks = parsePageBlocks(rawBlocks)
        return InstantViewDocument(
            url: url,
            viewCount: json["view_count"].intValue ?? 0,
            isRTL: json["is_rtl"].boolValue ?? false,
            isFull: json["is_full"].boolValue ?? true,
            blocks: blocks
        )
    }

    public static func parseRichMessagePayload(_ content: TDJSON) -> (
        blocks: [InstantViewBlock],
        isRTL: Bool,
        isFull: Bool,
        summary: FormattedTextContent
    ) {
        var richNode: TDJSON = .null
        if content["message"].typeName == "richMessage" || content["message"]["blocks"].arrayValue != nil {
            richNode = content["message"]
        } else if content["rich_message"].typeName == "richMessage" || content["rich_message"]["blocks"].arrayValue != nil {
            richNode = content["rich_message"]
        } else if content["blocks"].arrayValue != nil {
            richNode = content
        } else if case .object(let dict) = content {
            for (_, v) in dict where v.typeName == "richMessage" || v["blocks"].arrayValue != nil {
                richNode = v
                break
            }
        }

        let rawBlocks = richNode["blocks"].arrayValue ?? richNode["page_blocks"].arrayValue ?? []
        var blocks = parsePageBlocks(rawBlocks)
        let fallbackCaption = parseFormattedText(content["text"] != .null ? content["text"] : content["caption"])
        if blocks.isEmpty && !fallbackCaption.text.isEmpty {
            blocks.append(.paragraph(id: 0, text: fallbackCaption))
        }
        let isRTL = richNode["is_rtl"].boolValue ?? false
        let isFull = richNode["is_full"].boolValue ?? !blocks.isEmpty

        let firstTextLine: String = {
            for b in blocks {
                switch b {
                case .title(_, let t), .subtitle(_, let t), .kicker(_, let t), .header(_, let t, _), .paragraph(_, let t):
                    let clean = t.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                case .blockquote(_, let t, _):
                    let clean = t.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                case .list(_, let items, _):
                    let clean = items.map(\.text).joined(separator: " • ").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                case .preformatted(_, let code, _):
                    let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                case .table(_, let headers, let rows):
                    let clean = (headers + (rows.first?.map(\.text) ?? [])).joined(separator: " · ").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                case .button(_, let text, _):
                    if !text.isEmpty { return text }
                default:
                    continue
                }
            }
            return fallbackCaption.text.isEmpty ? "Formatted Message" : fallbackCaption.text
        }()

        return (blocks, isRTL, isFull, FormattedTextContent(text: firstTextLine))
    }

    public static func parsePageBlocks(_ rawBlocks: [TDJSON], startID: Int = 0) -> [InstantViewBlock] {
        var blocks: [InstantViewBlock] = []
        var nextId = startID
        for block in rawBlocks {
            let curId = nextId
            nextId += 1
            switch block.typeName {
            case "pageBlockTitle":
                blocks.append(.title(id: curId, text: parseRichText(block["title"])))
            case "pageBlockSubtitle":
                blocks.append(.subtitle(id: curId, text: parseRichText(block["subtitle"])))
            case "pageBlockKicker":
                blocks.append(.kicker(id: curId, text: parseRichText(block["kicker"])))
            case "pageBlockAuthorDate":
                let author = parseRichText(block["author"]).text
                let pub = block["publish_date"].int64Value.flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil }
                blocks.append(.authorDate(id: curId, author: author, publishDate: pub))
            case "pageBlockHeader", "pageBlockSectionHeader":
                let hdr = block["header"] != .null ? block["header"] : block["title"]
                let level = block["level"].intValue ?? 1
                blocks.append(.header(id: curId, text: parseRichText(hdr), level: level))
            case "pageBlockSubheader":
                blocks.append(.header(id: curId, text: parseRichText(block["subheader"]), level: 2))
            case "pageBlockParagraph":
                let text = parseRichText(block["text"])
                if !text.text.isEmpty {
                    blocks.append(.paragraph(id: curId, text: text))
                }
            case "pageBlockBlockQuote", "pageBlockPullQuote":
                blocks.append(.blockquote(id: curId, text: parseRichText(block["text"]), credit: parseRichText(block["credit"])))
            case "pageBlockPreformatted":
                blocks.append(.preformatted(id: curId, code: parseRichText(block["text"]).text, language: block["language"].stringValue ?? ""))
            case "pageBlockPhoto":
                if let photo = parsePhoto(block["photo"]) {
                    blocks.append(.photo(id: curId, photo: photo, caption: parseRichText(block["caption"]["text"])))
                }
            case "pageBlockList", "pageBlockOrderedList":
                let isOrdered = block.typeName == "pageBlockOrderedList" || (block["is_ordered"].boolValue ?? false)
                let items = (block["items"].arrayValue ?? []).compactMap { item -> FormattedTextContent? in
                    if item["text"] != .null {
                        let t = parseRichText(item["text"])
                        return t.text.isEmpty ? nil : t
                    }
                    let subBlocks = item["page_blocks"].arrayValue ?? item["blocks"].arrayValue ?? []
                    var parts: [FormattedTextContent] = []
                    for sb in subBlocks {
                        if sb["text"] != .null {
                            parts.append(parseRichText(sb["text"]))
                        }
                    }
                    let joined = joinFormattedSegments(parts, separator: "\n")
                    return joined.text.isEmpty ? nil : joined
                }
                if !items.isEmpty {
                    blocks.append(.list(id: curId, items: items, isOrdered: isOrdered))
                }
            case "pageBlockTable":
                let rawRows = block["cells"].arrayValue ?? block["rows"].arrayValue ?? []
                var headers: [String] = []
                var bodyRows: [[FormattedTextContent]] = []
                for (rIdx, rNode) in rawRows.enumerated() {
                    let cellArray = rNode.arrayValue ?? rNode["cells"].arrayValue ?? []
                    let parsedCells = cellArray.map { c -> FormattedTextContent in
                        parseRichText(c["text"] != .null ? c["text"] : c)
                    }
                    let allHeader = cellArray.allSatisfy { $0["is_header"].boolValue == true }
                    if rIdx == 0 && allHeader && !parsedCells.isEmpty {
                        headers = parsedCells.map(\.text)
                    } else if !parsedCells.isEmpty {
                        bodyRows.append(parsedCells)
                    }
                }
                if !headers.isEmpty || !bodyRows.isEmpty {
                    blocks.append(.table(id: curId, headers: headers, rows: bodyRows))
                }
            case "pageBlockDetails":
                let headerText = parseRichText(block["header"])
                if !headerText.text.isEmpty {
                    blocks.append(.header(id: curId, text: headerText, level: 3))
                }
                let nested = parsePageBlocks(block["page_blocks"].arrayValue ?? block["blocks"].arrayValue ?? [], startID: nextId)
                nextId += nested.count
                blocks.append(contentsOf: nested)
            case "pageBlockDivider":
                blocks.append(.divider(id: curId))
            default:
                if block["text"] != .null {
                    let t = parseRichText(block["text"])
                    if !t.text.isEmpty {
                        blocks.append(.paragraph(id: curId, text: t))
                    }
                } else if let nestedArr = block["page_blocks"].arrayValue ?? block["blocks"].arrayValue, !nestedArr.isEmpty {
                    let nested = parsePageBlocks(nestedArr, startID: nextId)
                    nextId += nested.count
                    blocks.append(contentsOf: nested)
                }
            }
        }
        return blocks
    }

    private static func joinFormattedSegments(_ segments: [FormattedTextContent], separator: String = "") -> FormattedTextContent {
        guard !segments.isEmpty else { return .empty }
        var combined = ""
        var spans: [TextEntitySpan] = []
        var utf16Cursor = 0
        let sepUTF16 = separator.utf16.count
        for (idx, seg) in segments.enumerated() {
            if idx > 0 && !separator.isEmpty {
                combined.append(separator)
                utf16Cursor += sepUTF16
            }
            combined.append(seg.text)
            for sp in seg.entities {
                spans.append(TextEntitySpan(offset: utf16Cursor + sp.offset, length: sp.length, kind: sp.kind))
            }
            utf16Cursor += seg.text.utf16.count
        }
        return FormattedTextContent(text: combined, entities: spans)
    }

    private static func wrapRichText(_ inner: FormattedTextContent, adding kind: TextEntityKind) -> FormattedTextContent {
        let len = inner.text.utf16.count
        guard len > 0 else { return inner }
        var spans = inner.entities
        spans.append(TextEntitySpan(offset: 0, length: len, kind: kind))
        return FormattedTextContent(text: inner.text, entities: spans)
    }

    private static func parseRichText(_ json: TDJSON) -> FormattedTextContent {
        guard json != .null else { return .empty }
        if json.typeName == "formattedText" {
            return parseFormattedText(json)
        }
        switch json.typeName {
        case "richTextPlain":
            return FormattedTextContent(text: json["text"].stringValue ?? "")
        case "richTextBold":
            return wrapRichText(parseRichText(json["text"]), adding: .bold)
        case "richTextItalic":
            return wrapRichText(parseRichText(json["text"]), adding: .italic)
        case "richTextUnderline":
            return wrapRichText(parseRichText(json["text"]), adding: .underline)
        case "richTextStrikethrough":
            return wrapRichText(parseRichText(json["text"]), adding: .strikethrough)
        case "richTextFixed", "richTextMathematicalExpression":
            return wrapRichText(parseRichText(json["text"].typeName != nil ? json["text"] : .object(["@type": "richTextPlain", "text": json["expression"]])), adding: .code)
        case "richTextSpoiler":
            return wrapRichText(parseRichText(json["text"]), adding: .spoiler)
        case "richTextMarked":
            return wrapRichText(parseRichText(json["text"]), adding: .bold)
        case "richTextUrl":
            return wrapRichText(parseRichText(json["text"]), adding: .textUrl(url: json["url"].stringValue ?? ""))
        case "richTextEmailAddress":
            return wrapRichText(parseRichText(json["text"]), adding: .emailAddress)
        case "richTextPhoneNumber":
            return wrapRichText(parseRichText(json["text"]), adding: .phoneNumber)
        case "richTextMention":
            return wrapRichText(parseRichText(json["text"]), adding: .mention)
        case "richTextMentionName":
            return wrapRichText(parseRichText(json["text"]), adding: .mentionName(userId: json["user_id"].int64Value ?? 0))
        case "richTextHashtag":
            return wrapRichText(parseRichText(json["text"]), adding: .hashtag)
        case "richTextCashtag":
            return wrapRichText(parseRichText(json["text"]), adding: .cashtag)
        case "richTextBotCommand":
            return wrapRichText(parseRichText(json["text"]), adding: .botCommand)
        case "richTextButton":
            let label = parseRichText(json["text"])
            let url = json["url"].stringValue ?? ""
            return url.isEmpty ? wrapRichText(label, adding: .bold) : wrapRichText(label, adding: .textUrl(url: url))
        case "richTextCustomEmoji":
            let emojiId = json["custom_emoji_id"].int64Value
                ?? json["custom_emoji_id"].stringValue.flatMap(Int64.init)
                ?? 0
            let alt = json["text"].stringValue ?? "⭐"
            let safeAlt = alt.isEmpty ? "⭐" : alt
            return emojiId != 0
                ? FormattedTextContent(
                    text: safeAlt,
                    entities: [TextEntitySpan(offset: 0, length: safeAlt.utf16.count, kind: .customEmoji(customEmojiId: emojiId))]
                )
                : FormattedTextContent(text: safeAlt)
        case "richTextSubscript", "richTextSuperscript", "richTextReference", "richTextAnchorLink":
            return parseRichText(json["text"])
        case "richTexts":
            let parts = (json["texts"].arrayValue ?? []).map { parseRichText($0) }
            return joinFormattedSegments(parts)
        default:
            if let s = json["text"].stringValue {
                return FormattedTextContent(text: s)
            }
            return .empty
        }
    }
}
