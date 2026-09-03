import Foundation

/// Standard Unicode emoji category tabs inside `EmojiGifStickerPopoverView`.
public enum AppleEmojiCategory: String, CaseIterable, Identifiable, Sendable {
    case frequentlyUsed
    case smileys
    case people
    case nature
    case food
    case activity
    case travel
    case objects
    case symbols

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .frequentlyUsed: "Frequently Used"
        case .smileys: "Smileys & Emotion"
        case .people: "People & Gestures"
        case .nature: "Animals & Nature"
        case .food: "Food & Drink"
        case .activity: "Activity"
        case .travel: "Travel & Places"
        case .objects: "Objects"
        case .symbols: "Symbols"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .frequentlyUsed: "clock"
        case .smileys: "face.smiling"
        case .people: "hand.raised"
        case .nature: "leaf"
        case .food: "fork.knife"
        case .activity: "figure.run"
        case .travel: "airplane"
        case .objects: "lightbulb"
        case .symbols: "number"
        }
    }
}

/// Single Unicode Apple emoji descriptor with CLDR name and search keywords.
