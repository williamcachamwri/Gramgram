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
        let rawEntities = json["entities"].arrayValue ?? []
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

    /// Unpacks TDLib's 5-bit packed waveform byte stream into normalized `0.08 ... 1.0` bars.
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

}
}
