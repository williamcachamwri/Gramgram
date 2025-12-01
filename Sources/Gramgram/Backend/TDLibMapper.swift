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


}
