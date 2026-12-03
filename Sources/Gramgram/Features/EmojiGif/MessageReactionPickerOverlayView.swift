import SwiftUI

/// Quick-filter mood pills embedded inside the trailing side of `ExpandedReactionEmojiGridView`'s Search bar.
public enum ReactionQuickMoodFilter: String, CaseIterable, Identifiable, Sendable {
    case love
    case thumbsUp
    case thumbsDown
    case celebration
    case smileys

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .love: "heart"
        case .thumbsUp: "hand.thumbsup"
        case .thumbsDown: "hand.thumbsdown"
        case .celebration: "party.popper"
        case .smileys: "face.smiling"
        }
    }

    public var accessibilityTitle: String {
        switch self {
        case .love: "Love reactions"
        case .thumbsUp: "Positive reactions"
        case .thumbsDown: "Dislike and skeptical reactions"
        case .celebration: "Celebration reactions"
        case .smileys: "Smiley reactions"
        }
    }

    public var matchingEmojis: Set<String> {
        switch self {
        case .love:
            ["❤️", "🥰", "😍", "❤️‍🔥", "💔", "💋", "💘", "😘", "🤗", "🫶"]
        case .thumbsUp:
            ["👍", "👏", "🙏", "👌", "🤝", "🫡", "💯", "🏆", "✍️", "💅", "🆒"]
        case .thumbsDown:
            ["👎", "😒", "🤔", "🤨", "😐", "🤮", "💩", "🤬", "😡", "🖕", "😴", "🥱", "🤷‍♂️", "🤷", "🤷‍♀️"]
        case .celebration:
            ["🎉", "🔥", "🤩", "⚡️", "🍾", "🏆", "🎅", "🎄", "⛄️", "🎃", "🦄", "🐳", "🍓", "🌭", "🍌"]
        case .smileys:
            ["😁", "🤣", "😢", "😭", "😱", "🤯", "🤡", "🥴", "😇", "😨", "🤓", "👻", "😈", "🤪", "😎", "🙈", "🙉", "🙊"]
        }
    }
}

/// Top category tabs inside `ExpandedReactionEmojiGridView`.
public enum ReactionPackSectionTab: String, CaseIterable, Identifiable, Sendable {
    case allRecent
    case vipCustom
    case popular
    case cute
    case laughs
    case party
    case cool
    case spooky

    public var id: String { rawValue }

    public var badgeEmojiOrSymbol: (symbol: String?, emoji: String?) {
        switch self {
        case .allRecent: ("clock", nil)
        case .vipCustom: ("star.fill", nil)
        case .popular: (nil, "❤️")
        case .cute: (nil, "🐥")
        case .laughs: (nil, "😂")
        case .party: (nil, "🎉")
        case .cool: (nil, "😎")
        case .spooky: (nil, "👻")
        }
    }

    public var label: String {
        switch self {
        case .allRecent: "Recent & All"
        case .vipCustom: "Premium & Custom Emojis"
        case .popular: "Top Reactions"
        case .cute: "Cute & Animals"
        case .laughs: "Laughs"
        case .party: "Celebrations"
        case .cool: "Vibes & Gestures"
        case .spooky: "Playful"
        }
    }
}

/// Curated Telegram reaction emoji catalog ordered to match Telegram Desktop's reaction palette.
public enum TelegramReactionCatalog {
    /// Default 7 quick-reaction emojis displayed in the collapsed right-click capsule (`❤️ 😢 👍 👎 🔥 🥰 👏`).
    public static let defaultQuickStrip: [String] = [
        "❤️", "😢", "👍", "👎", "🔥", "🥰", "👏"
    ]

    /// Full ~84+ rich Telegram reaction grid ordered row-by-row for `ExpandedReactionEmojiGridView`.
    public static let allStandardReactions: [String] = [
        "❤️", "😒", "👍", "👎", "🔥", "🥰", "👏", "😁",
        "🤔", "🤯", "😱", "🤬", "🎉", "🤩", "🤮", "💩",
        "🙏", "👌", "🕊️", "🤡", "🥱", "🥴", "😍", "🐳",
        "❤️‍🔥", "🌚", "🌭", "💯", "🤣", "⚡️", "🍌", "🏆",
        "💔", "🤨", "😐", "🍓", "🍾", "💋", "🖕", "😈",
        "😴", "😭", "🤓", "👻", "👨‍💻", "👀", "🎃", "🙈",
        "😇", "😨", "🤝", "✍️", "🤗", "🫡", "🎅", "🎄",
        "⛄️", "💅", "🤪", "🗿", "🆒", "💘", "🙉", "🦄",
        "😘", "💊", "🙊", "😎", "👾", "🤷‍♂️", "🤷", "🤷‍♀️",
        "😡", "😢", "😂", "🥳", "🥺", "🫠", "🙌", "✨"
    ]

    /// Converts TDLib's bare text-default Unicode reaction strings (such as `"❤"` `U+2764` without `U+FE0F`)
    /// into full Apple Color Emoji presentation (`"❤️"` `U+2764 U+FE0F`) so macOS CoreText renders a vivid red heart
    /// instead of a white monochrome Dingbats glyph (`1:1 tdesktop` & Apple `Messages.app`).
    public static func colorPresentationEmoji(_ raw: String) -> String {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FE0E}", with: "")
        guard !trimmed.isEmpty else { return raw }

        let strippedFE0F = trimmed.replacingOccurrences(of: "\u{FE0F}", with: "")
        switch strippedFE0F {
        case "\u{2764}": return "❤️"
        case "\u{2764}\u{200D}\u{1F525}": return "❤️‍🔥"
        case "\u{26A1}": return "⚡️"
        case "\u{270D}": return "✍️"
        case "\u{1F54A}": return "🕊️"
        case "\u{26C4}": return "⛄️"
        case "\u{263A}": return "☺️"
        case "\u{203C}": return "‼️"
        case "\u{2049}": return "⁉️"
        default:
            return trimmed
        }
    }

    /// Canonical TDLib `reactionTypeEmoji` wire representation (`ReactionsManager.cpp` strips `U+FE0F` on single-codepoint emojis like `"❤"`).
    public static func tdlibWireReactionEmoji(_ raw: String) -> String {
        let stripped = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FE0E}", with: "")
            .replacingOccurrences(of: "\u{FE0F}", with: "")
        return stripped.isEmpty ? raw : stripped
    }

    public static func areEquivalentReactionEmojis(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        return tdlibWireReactionEmoji(a) == tdlibWireReactionEmoji(b)
    }

    public static func containsEquivalentReaction(in set: Set<String>, emoji: String) -> Bool {
        if set.contains(emoji) { return true }
        let target = tdlibWireReactionEmoji(emoji)
        return set.contains { tdlibWireReactionEmoji($0) == target }
    }

    public static func mergedQuickStrip(
        availableReactions: [String] = [],
        recentlyUsedEmojis: [String] = [],
        selectedReactions: Set<String> = [],
        maxCount: Int = 7
    ) -> [String] {
        let targetCount = max(1, maxCount)
        var ordered: [String] = []
        var seenWireKeys = Set<String>()

        func appendUnique(_ list: [String]) {
            for raw in list {
                let item = colorPresentationEmoji(raw)
                guard !item.isEmpty else { continue }
                let wireKey = tdlibWireReactionEmoji(item)
                if seenWireKeys.insert(wireKey).inserted {
                    ordered.append(item)
                    if ordered.count >= targetCount { return }
                }
            }
        }

        if !availableReactions.isEmpty {
            appendUnique(availableReactions)
        }
        if ordered.count < targetCount {
            appendUnique(defaultQuickStrip)
        }
        if ordered.count < targetCount {
            appendUnique(recentlyUsedEmojis)
        }
        for chosen in selectedReactions {
            let colorChosen = colorPresentationEmoji(chosen)
            let wireKey = tdlibWireReactionEmoji(colorChosen)
            if !seenWireKeys.contains(wireKey), !ordered.isEmpty {
                ordered[ordered.count - 1] = colorChosen
                seenWireKeys.insert(wireKey)
            }
        }
        return Array(ordered.prefix(targetCount))
    }

    public static func emojis(for tab: ReactionPackSectionTab, recents: [String]) -> [String] {
        switch tab {
        case .allRecent, .vipCustom:
            var seen = Set<String>()
            var out: [String] = []
            for item in recents + allStandardReactions {
                let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
                out.append(trimmed)
            }
            return out
        case .popular:
            return Array(allStandardReactions.prefix(24))
        case .cute:
            return ["🥰", "😍", "🕊️", "🐳", "🦄", "🙈", "🙉", "🙊", "🤗", "🥺", "🍓", "🍌", "⛄️", "🎄", "🎅", "🎃"]
        case .laughs:
            return ["😁", "🤣", "😂", "🤪", "🤡", "🥴", "🌚", "🤓", "🤩", "😎", "🙊", "👻", "💩", "🌭", "💯", "🗿"]
        case .party:
            return ["🎉", "🔥", "❤️‍🔥", "⚡️", "🍾", "🏆", "🥳", "✨", "🤩", "👏", "🙌", "💯", "💘", "💋", "🎄", "🎅"]
        case .cool:
            return ["👍", "👎", "👏", "🙏", "👌", "🤝", "🫡", "✍️", "💅", "👨‍💻", "👀", "😎", "🆒", "🗿", "🤷‍♂️", "🤷", "🤷‍♀️"]
        case .spooky:
            return ["👻", "🎃", "😈", "👾", "🤯", "😱", "😨", "🤬", "😡", "🤮", "💩", "💔", "💊", "🌚", "😴", "🥱"]
        }
    }
}

// MARK: - 1. Collapsed Floating Quick Reaction Strip (`❤️ 😢 👍 👎 🔥 🥰 👏 [⌄]`)

/// Sleek Apple Messages + Telegram Desktop floating Liquid Glass reaction capsule (`cornerRadius: 22`)
/// supporting both standard Unicode reactions and Custom/VIP Emoji reactions (`AvailableReactionItem`),
/// tactile hover magnification (`1.26×`), and a trailing circular `⌄` expand button.
public struct QuickReactionStripBarView: View {
    public let reactionItems: [AvailableReactionItem]
    public let selectedReactions: Set<String>
    public let selectedCustomEmojiIds: Set<Int64>
    public let store: GramgramStore?
    public let onSelectReaction: (String) -> Void
    public let onSelectCustomEmojiReaction: ((Int64) -> Void)?
    public let onExpand: () -> Void

    @State private var hoveredID: String?
    @State private var isExpandHovered = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        availableReactions: [String] = [],
        recentlyUsedEmojis: [String] = [],
        selectedReactions: Set<String> = [],
        maxReactionCount: Int = 7,
        onSelectReaction: @escaping (String) -> Void,
        onExpand: @escaping () -> Void
    ) {
        let strings = TelegramReactionCatalog.mergedQuickStrip(
            availableReactions: availableReactions,
            recentlyUsedEmojis: recentlyUsedEmojis,
            selectedReactions: selectedReactions,
            maxCount: maxReactionCount
        )
        self.reactionItems = strings.map { AvailableReactionItem(emoji: $0) }
        self.selectedReactions = selectedReactions
        self.selectedCustomEmojiIds = []
        self.store = nil
        self.onSelectReaction = onSelectReaction
        self.onSelectCustomEmojiReaction = nil
        self.onExpand = onExpand
    }

    public init(
        reactions: [String],
        selectedReactions: Set<String> = [],
        onSelectReaction: @escaping (String) -> Void,
        onExpand: @escaping () -> Void
    ) {
        let base = reactions.isEmpty ? TelegramReactionCatalog.defaultQuickStrip : reactions
        self.reactionItems = base.map { AvailableReactionItem(emoji: $0) }
        self.selectedReactions = selectedReactions
        self.selectedCustomEmojiIds = []
        self.store = nil
        self.onSelectReaction = onSelectReaction
        self.onSelectCustomEmojiReaction = nil
        self.onExpand = onExpand
    }

    public init(
        availableItems: [AvailableReactionItem],
        recentlyUsedEmojis: [String] = [],
        selectedReactions: Set<String> = [],
        selectedCustomEmojiIds: Set<Int64> = [],
        maxReactionCount: Int = 7,
        store: GramgramStore? = nil,
        onSelectReaction: @escaping (String) -> Void,
        onSelectCustomEmojiReaction: ((Int64) -> Void)? = nil,
        onExpand: @escaping () -> Void
    ) {
        if !availableItems.isEmpty {
            var deduped: [AvailableReactionItem] = []
            var seen = Set<String>()
            for rawItem in availableItems {
                let normalizedItem: AvailableReactionItem
                let dedupeKey: String
                if let cid = rawItem.customEmojiId, cid != 0 {
                    normalizedItem = rawItem
                    dedupeKey = "ce:\(cid)"
                } else {
                    let colored = TelegramReactionCatalog.colorPresentationEmoji(rawItem.emoji)
                    normalizedItem = AvailableReactionItem(
                        emoji: colored,
                        customEmojiId: nil,
                        needsPremium: rawItem.needsPremium
                    )
                    dedupeKey = "em:\(TelegramReactionCatalog.tdlibWireReactionEmoji(colored))"
                }
                if seen.insert(dedupeKey).inserted {
                    deduped.append(normalizedItem)
                    if deduped.count >= max(1, maxReactionCount) { break }
                }
            }
            self.reactionItems = deduped
        } else {
            let strings = TelegramReactionCatalog.mergedQuickStrip(
                availableReactions: [],
                recentlyUsedEmojis: recentlyUsedEmojis,
                selectedReactions: selectedReactions,
                maxCount: maxReactionCount
            )
            self.reactionItems = strings.map { AvailableReactionItem(emoji: $0) }
        }
        self.selectedReactions = selectedReactions
        self.selectedCustomEmojiIds = selectedCustomEmojiIds
        self.store = store
        self.onSelectReaction = onSelectReaction
        self.onSelectCustomEmojiReaction = onSelectCustomEmojiReaction
        self.onExpand = onExpand
    }

    public init(
        store: GramgramStore,
        message: ChatMessage,
        availableReactions: [String] = [],
        availableReactionItems: [AvailableReactionItem] = [],
        onSelectReaction: ((String) -> Void)? = nil,
        onSelectCustomEmojiReaction: ((Int64) -> Void)? = nil,
        onExpand: @escaping () -> Void
    ) {
        let chosenEmojis = Set(message.reactions.filter { $0.isSelectedByMe && ($0.customEmojiId == nil || $0.customEmojiId == 0) }.map(\.emoji))
        let chosenCustom = Set(message.reactions.compactMap { $0.isSelectedByMe ? $0.customEmojiId : nil }.filter { $0 != 0 })
        let items: [AvailableReactionItem] = if !availableReactionItems.isEmpty {
            availableReactionItems
        } else {
            availableReactions.map { AvailableReactionItem(emoji: $0) }
        }
        self.init(
            availableItems: items,
            recentlyUsedEmojis: store.recentlyUsedEmojis,
            selectedReactions: chosenEmojis,
            selectedCustomEmojiIds: chosenCustom,
            maxReactionCount: 7,
            store: store,
            onSelectReaction: { emoji in
                AppleEmojiCatalog.recordEmojiUse(emoji)
                store.recordEmojiUsage(emoji)
                if let onSelectReaction {
                    onSelectReaction(emoji)
                } else {
                    store.toggleReaction(emoji, on: message)
                }
            },
            onSelectCustomEmojiReaction: { customId in
                if let onSelectCustomEmojiReaction {
                    onSelectCustomEmojiReaction(customId)
                } else {
                    store.toggleCustomEmojiReaction(customId, on: message)
                }
            },
            onExpand: onExpand
        )
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(reactionItems) { item in
                let isSelected: Bool = if let cid = item.customEmojiId, cid != 0 {
                    selectedCustomEmojiIds.contains(cid)
                } else {
                    TelegramReactionCatalog.containsEquivalentReaction(in: selectedReactions, emoji: item.emoji)
                }
                let isHovered = (hoveredID == item.id)
                let displayEmoji = TelegramReactionCatalog.colorPresentationEmoji(item.emoji)

                Button {
                    if let cid = item.customEmojiId, cid != 0, let onSelectCustomEmojiReaction {
                        onSelectCustomEmojiReaction(cid)
                    } else {
                        AppleEmojiCatalog.recordEmojiUse(displayEmoji)
                        onSelectReaction(displayEmoji)
                    }
                } label: {
                    Group {
                        if let cid = item.customEmojiId, cid != 0, let store {
                            CustomEmojiInlineIconView(
                                store: store,
                                customEmojiId: cid,
                                size: 22,
                                allowsAnimation: true
                            )
                        } else {
                            Text(displayEmoji)
                                .font(.system(size: 22))
                        }
                    }
                    .scaleEffect(isHovered && !reduceMotion ? 1.26 : 1.0)
                    .frame(width: 32, height: 32)
                    .background {
                        if isSelected {
                            Circle()
                                .fill(GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.28 : 0.18))
                                .overlay {
                                    Circle()
                                        .strokeBorder(GramgramPalette.iMessageBlue.opacity(0.65), lineWidth: 1)
                                }
                        } else if isHovered {
                            Circle()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                        }
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(GramgramMotion.resolved(GramgramMotion.symbolPop, reduceMotion: reduceMotion)) {
                        if hovering {
                            hoveredID = item.id
                        } else if hoveredID == item.id {
                            hoveredID = nil
                        }
                    }
                }
                .accessibilityLabel("React with \(item.emoji.isEmpty ? "custom emoji" : item.emoji)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }

            Button {
                onExpand()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(GramgramPalette.primaryLabel.opacity(0.86))
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(
                                colorScheme == .dark
                                    ? Color.white.opacity(isExpandHovered ? 0.20 : 0.12)
                                    : Color.black.opacity(isExpandHovered ? 0.11 : 0.06)
                            )
                    )
                    .scaleEffect(isExpandHovered && !reduceMotion ? 1.06 : 1.0)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                    isExpandHovered = hovering
                }
            }
            .help("More Reactions")
            .accessibilityLabel("Show all reactions")
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .messagesFloatingSidebarGlass(cornerRadius: 22, showsElevationShadow: true)
    }
}

// MARK: - 2. Expanded 8-Column Standard + Custom/VIP Emoji Reaction Picker (Image 3)

/// Full 8-column Apple Messages Liquid Glass reaction & custom-emoji picker triggered when `⌄` is clicked on
/// `QuickReactionStripBarView`, supporting both standard Unicode reactions and Telegram Premium / Custom Emoji reactions.
public struct ExpandedReactionEmojiGridView: View {
    public let availableReactions: [String]
    public let availableReactionItems: [AvailableReactionItem]
    public let recentlyUsedEmojis: [String]
    public let selectedReactions: Set<String>
    public let selectedCustomEmojiIds: Set<Int64>
    public let store: GramgramStore?
    public let onSelectReaction: (String) -> Void
    public let onSelectCustomEmojiReaction: ((Int64) -> Void)?
    public let onCollapse: (() -> Void)?

    @State private var selectedTab: ReactionPackSectionTab = .allRecent
    @State private var selectedPackEmojiFilter: String?
    @State private var activeMoodFilter: ReactionQuickMoodFilter?
    @State private var searchQuery: String = ""
    @State private var remoteSearchMatches: [String] = []
    @State private var hoveredKey: String?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 8)

    public init(
        availableReactions: [String] = [],
        availableReactionItems: [AvailableReactionItem] = [],
        recentlyUsedEmojis: [String] = [],
        selectedReactions: Set<String> = [],
        selectedCustomEmojiIds: Set<Int64> = [],
        store: GramgramStore? = nil,
        onSelectReaction: @escaping (String) -> Void,
        onSelectCustomEmojiReaction: ((Int64) -> Void)? = nil,
        onCollapse: (() -> Void)? = nil
    ) {
        self.availableReactions = availableReactions
        self.availableReactionItems = availableReactionItems
        self.recentlyUsedEmojis = recentlyUsedEmojis
        self.selectedReactions = selectedReactions
        self.selectedCustomEmojiIds = selectedCustomEmojiIds
        self.store = store
        self.onSelectReaction = onSelectReaction
        self.onSelectCustomEmojiReaction = onSelectCustomEmojiReaction
        self.onCollapse = onCollapse
    }

    public init(
        store: GramgramStore,
        message: ChatMessage,
        availableReactions: [String] = [],
        availableReactionItems: [AvailableReactionItem] = [],
        onSelectReaction: ((String) -> Void)? = nil,
        onSelectCustomEmojiReaction: ((Int64) -> Void)? = nil,
        onCollapse: (() -> Void)? = nil
    ) {
        let chosenEmojis = Set(message.reactions.filter { $0.isSelectedByMe && ($0.customEmojiId == nil || $0.customEmojiId == 0) }.map(\.emoji))
        let chosenCustom = Set(message.reactions.compactMap { $0.isSelectedByMe ? $0.customEmojiId : nil }.filter { $0 != 0 })
        self.init(
            availableReactions: availableReactions,
            availableReactionItems: availableReactionItems,
            recentlyUsedEmojis: store.recentlyUsedEmojis,
            selectedReactions: chosenEmojis,
            selectedCustomEmojiIds: chosenCustom,
            store: store,
            onSelectReaction: { emoji in
                AppleEmojiCatalog.recordEmojiUse(emoji)
                store.recordEmojiUsage(emoji)
                if let onSelectReaction {
                    onSelectReaction(emoji)
                } else {
                    store.toggleReaction(emoji, on: message)
                }
            },
            onSelectCustomEmojiReaction: { customId in
                if let onSelectCustomEmojiReaction {
                    onSelectCustomEmojiReaction(customId)
                } else {
                    store.toggleCustomEmojiReaction(customId, on: message)
                }
            },
            onCollapse: onCollapse
        )
    }

    /// Collects available Custom / VIP Emoji IDs from `getMessageAvailableReactions`, loaded `customEmojiStickers`, and installed custom emoji packs.
    private var resolvedCustomEmojiIds: [Int64] {
        var ids: [Int64] = []
        var seen = Set<Int64>()
        for item in availableReactionItems {
            if let cid = item.customEmojiId, cid != 0, seen.insert(cid).inserted {
                ids.append(cid)
            }
        }
        if let store {
            for (cid, _) in store.customEmojiStickers.prefix(32) where cid != 0 && seen.insert(cid).inserted {
                ids.append(cid)
            }
            for pack in store.installedStickerSets.prefix(4) {
                for sticker in pack.stickers where sticker.isAnimatedEmoji && sticker.stickerId != 0 {
                    if seen.insert(sticker.stickerId).inserted {
                        ids.append(sticker.stickerId)
                        if ids.count >= 48 { break }
                    }
                }
            }
        }
        return ids
    }

    private var displayedReactions: [String] {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            let catalogHits = AppleEmojiCatalog.search(query: trimmedQuery, remoteMatches: remoteSearchMatches)
                .map(\.emoji)
            var seen = Set<String>()
            var combined: [String] = []
            for item in catalogHits where seen.insert(item).inserted {
                combined.append(item)
            }
            return combined
        }

        if let mood = activeMoodFilter {
            let allowed = mood.matchingEmojis
            let ordered = TelegramReactionCatalog.allStandardReactions.filter { allowed.contains($0) }
            let extra = AppleEmojiCatalog.allEntries.map(\.emoji).filter { allowed.contains($0) && !ordered.contains($0) }
            return ordered + extra
        }

        if let packFilter = selectedPackEmojiFilter {
            var seen = Set<String>()
            var packEmojis: [String] = []
            if let sets = store?.installedStickerSets,
               let matchingSet = sets.first(where: { $0.id.description == packFilter })
            {
                for sticker in matchingSet.stickers {
                    let e = sticker.emoji.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !e.isEmpty, seen.insert(e).inserted {
                        packEmojis.append(e)
                    }
                }
            }
            if !packEmojis.isEmpty {
                return packEmojis
            }
        }

        // If a Broadcast Channel restricts reactions to a small allowed list (< 28 items), prioritize that exact list!
        let allowedUnicode = availableReactionItems.filter { $0.customEmojiId == nil && !$0.emoji.isEmpty }.map(\.emoji)
        if !allowedUnicode.isEmpty && availableReactionItems.count < 28 && selectedTab == .allRecent {
            var seen = Set<String>()
            return allowedUnicode.filter { seen.insert($0).inserted }
        }

        let mergedRecents = Array((availableReactions + allowedUnicode + recentlyUsedEmojis + AppleEmojiCatalog.loadFrequentlyUsed(limit: 12)).prefix(16))
        if selectedTab == .allRecent {
            var seen = Set<String>()
            var ordered: [String] = []
            for emoji in TelegramReactionCatalog.allStandardReactions + mergedRecents + AppleEmojiCatalog.allEntries.map(\.emoji) {
                let clean = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
                ordered.append(clean)
            }
            return ordered
        }

        return TelegramReactionCatalog.emojis(for: selectedTab, recents: mergedRecents)
    }

    public var body: some View {
        let customIds = resolvedCustomEmojiIds
        let showsCustomSection = (store != nil && onSelectCustomEmojiReaction != nil && !customIds.isEmpty && searchQuery.isEmpty && activeMoodFilter == nil)

        VStack(spacing: 8) {
            topCategoryStrip
                .padding(.horizontal, 10)
                .padding(.top, 8)

            searchAndMoodFilterCapsule
                .padding(.horizontal, 10)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8) {
                    if showsCustomSection && (selectedTab == .vipCustom || selectedTab == .allRecent) {
                        let visibleCustom = selectedTab == .vipCustom ? customIds : Array(customIds.prefix(16))
                        if !visibleCustom.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.purple)
                                Text("CUSTOM & VIP REACTIONS")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                            .padding(.horizontal, 12)

                            LazyVGrid(columns: gridColumns, spacing: 6) {
                                ForEach(visibleCustom, id: \.self) { cid in
                                    customEmojiReactionCell(cid)
                                }
                            }
                            .padding(.horizontal, 10)
                        }
                    }

                    if selectedTab != .vipCustom || customIds.isEmpty {
                        LazyVGrid(columns: gridColumns, spacing: 6) {
                            ForEach(displayedReactions, id: \.self) { emoji in
                                reactionGridCell(emoji)
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                }
                .padding(.top, 2)
                .padding(.bottom, 10)
            }
        }
        .frame(width: 316, height: 356)
        .messagesFloatingSidebarGlass(cornerRadius: 18, showsElevationShadow: true)
        .task(id: searchQuery) {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let store else {
                remoteSearchMatches = []
                return
            }
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            remoteSearchMatches = await store.searchEmojis(text: trimmed)
        }
    }

    // MARK: - Top Horizontal Category & Pack Bar

    private var topCategoryStrip: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(ReactionPackSectionTab.allCases) { tab in
                        if tab == .vipCustom && (store == nil || resolvedCustomEmojiIds.isEmpty) {
                            EmptyView()
                        } else {
                            let isSelected = (selectedPackEmojiFilter == nil && activeMoodFilter == nil && selectedTab == tab)
                            Button {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                    selectedPackEmojiFilter = nil
                                    activeMoodFilter = nil
                                    searchQuery = ""
                                    selectedTab = tab
                                }
                            } label: {
                                Group {
                                    if let sym = tab.badgeEmojiOrSymbol.symbol {
                                        Image(systemName: sym)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(
                                                tab == .vipCustom
                                                    ? Color.purple
                                                    : (isSelected ? GramgramPalette.primaryLabel : GramgramPalette.secondaryLabel)
                                            )
                                    } else if let em = tab.badgeEmojiOrSymbol.emoji {
                                        Text(em)
                                            .font(.system(size: 17))
                                    }
                                }
                                .frame(width: 30, height: 30)
                                .background {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(tab.label)
                            .accessibilityLabel(tab.label)
                        }
                    }

                    if let sets = store?.installedStickerSets.prefix(5), !sets.isEmpty {
                        ForEach(Array(sets), id: \.id) { pack in
                            let packKey = pack.id.description
                            let isPackSelected = (selectedPackEmojiFilter == packKey)
                            let coverEmoji = pack.stickers.first?.emoji.isEmpty == false ? pack.stickers[0].emoji : "✨"

                            Button {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                    activeMoodFilter = nil
                                    searchQuery = ""
                                    selectedPackEmojiFilter = isPackSelected ? nil : packKey
                                }
                            } label: {
                                Text(coverEmoji)
                                    .font(.system(size: 17))
                                    .frame(width: 30, height: 30)
                                    .background {
                                        if isPackSelected {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(pack.title)
                        }
                    }
                }
            }

            if let onCollapse {
                Button {
                    onCollapse()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help("Collapse Reaction Grid")
                .accessibilityLabel("Collapse reaction grid")
            }
        }
    }

    // MARK: - Search Capsule + Inline Quick-Mood Filter Icons (Image 3)

    private var searchAndMoodFilterCapsule: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(GramgramPalette.secondaryLabel)

            TextField("Search", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(GramgramPalette.primaryLabel)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else {
                HStack(spacing: 5) {
                    ForEach(ReactionQuickMoodFilter.allCases) { filter in
                        let isActive = (activeMoodFilter == filter)
                        Button {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                activeMoodFilter = isActive ? nil : filter
                            }
                        } label: {
                            Image(systemName: isActive ? "\(filter.sfSymbol).fill" : filter.sfSymbol)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(
                                    isActive
                                        ? GramgramPalette.iMessageBlue
                                        : GramgramPalette.secondaryLabel.opacity(0.85)
                                )
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(filter.accessibilityTitle)
                        .accessibilityLabel(filter.accessibilityTitle)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(
            Capsule()
                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                .overlay {
                    Capsule()
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06),
                            lineWidth: 0.5
                        )
                }
        )
    }

    private func customEmojiReactionCell(_ customEmojiId: Int64) -> some View {
        let key = "ce-\(customEmojiId)"
        let isSelected = selectedCustomEmojiIds.contains(customEmojiId)
        let isHovered = (hoveredKey == key)

        return Button {
            onSelectCustomEmojiReaction?(customEmojiId)
        } label: {
            Group {
                if let store {
                    CustomEmojiInlineIconView(
                        store: store,
                        customEmojiId: customEmojiId,
                        size: 24,
                        allowsAnimation: isHovered
                    )
                }
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.20 : 1.0)
            .frame(width: 32, height: 32)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.28 : 0.18))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(GramgramPalette.iMessageBlue.opacity(0.65), lineWidth: 1)
                        }
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                if hovering {
                    hoveredKey = key
                } else if hoveredKey == key {
                    hoveredKey = nil
                }
            }
        }
        .accessibilityLabel("React with custom emoji")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func reactionGridCell(_ emoji: String) -> some View {
        let displayEmoji = TelegramReactionCatalog.colorPresentationEmoji(emoji)
        let isSelected = TelegramReactionCatalog.containsEquivalentReaction(in: selectedReactions, emoji: displayEmoji)
        let isHovered = (hoveredKey == emoji)

        return Button {
            AppleEmojiCatalog.recordEmojiUse(displayEmoji)
            onSelectReaction(displayEmoji)
        } label: {
            Text(displayEmoji)
                .font(.system(size: 22))
                .scaleEffect(isHovered && !reduceMotion ? 1.22 : 1.0)
                .frame(width: 32, height: 32)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.28 : 0.18))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(GramgramPalette.iMessageBlue.opacity(0.65), lineWidth: 1)
                            }
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                if hovering {
                    hoveredKey = emoji
                } else if hoveredKey == emoji {
                    hoveredKey = nil
                }
            }
        }
        .accessibilityLabel("React with \(emoji)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 3. Unified Morphing `GlassEffectContainer` Reaction Picker Overlay

/// Composable Liquid Glass container that smoothly morphs `QuickReactionStripBarView` (Image 2) into
/// `ExpandedReactionEmojiGridView` (Image 3) inside a macOS 26 `GlassEffectContainer` when `⌄` is clicked,
/// automatically fetching `store.fetchAvailableReactions(chatId:messageId:)` (both Unicode & Custom VIP Emojis!).
public struct MessageReactionPickerOverlayView: View {
    public let store: GramgramStore?
    public let message: ChatMessage?
    public let selectedReactions: Set<String>
    public let selectedCustomEmojiIds: Set<Int64>
    public let onSelectReaction: (String) -> Void
    public let onSelectCustomEmojiReaction: ((Int64) -> Void)?

    private var externalExpandedBinding: Binding<Bool>?
    @State private var internalExpanded = false
    @State private var fetchedAvailableReactions: [String] = []
    @State private var fetchedAvailableItems: [AvailableReactionItem] = []
    @Namespace private var morphNamespace

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isExpanded: Bool {
        externalExpandedBinding?.wrappedValue ?? internalExpanded
    }

    private func setExpanded(_ next: Bool) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.28, dampingFraction: 0.86)) {
            if let binding = externalExpandedBinding {
                binding.wrappedValue = next
            } else {
                internalExpanded = next
            }
        }
    }

    public init(
        store: GramgramStore,
        message: ChatMessage,
        isExpanded: Binding<Bool>? = nil,
        onAfterSelectReaction: ((String) -> Void)? = nil
    ) {
        self.store = store
        self.message = message
        self.selectedReactions = Set(message.reactions.filter { $0.isSelectedByMe && ($0.customEmojiId == nil || $0.customEmojiId == 0) }.map(\.emoji))
        self.selectedCustomEmojiIds = Set(message.reactions.compactMap { $0.isSelectedByMe ? $0.customEmojiId : nil }.filter { $0 != 0 })
        self.externalExpandedBinding = isExpanded
        self.onSelectReaction = { emoji in
            AppleEmojiCatalog.recordEmojiUse(emoji)
            store.recordEmojiUsage(emoji)
            store.toggleReaction(emoji, on: message)
            onAfterSelectReaction?(emoji)
        }
        self.onSelectCustomEmojiReaction = { customId in
            store.toggleCustomEmojiReaction(customId, on: message)
            onAfterSelectReaction?("custom-\(customId)")
        }
    }

    public init(
        availableReactions: [String] = [],
        availableReactionItems: [AvailableReactionItem] = [],
        selectedReactions: Set<String> = [],
        selectedCustomEmojiIds: Set<Int64> = [],
        isExpanded: Binding<Bool>? = nil,
        store: GramgramStore? = nil,
        onSelectReaction: @escaping (String) -> Void,
        onSelectCustomEmojiReaction: ((Int64) -> Void)? = nil
    ) {
        self.store = store
        self.message = nil
        self.selectedReactions = selectedReactions
        self.selectedCustomEmojiIds = selectedCustomEmojiIds
        self.externalExpandedBinding = isExpanded
        self._fetchedAvailableReactions = State(initialValue: availableReactions)
        self._fetchedAvailableItems = State(initialValue: availableReactionItems)
        self.onSelectReaction = onSelectReaction
        self.onSelectCustomEmojiReaction = onSelectCustomEmojiReaction
    }

    public var body: some View {
        GlassEffectContainer(spacing: 12) {
            if isExpanded {
                ExpandedReactionEmojiGridView(
                    availableReactions: fetchedAvailableReactions,
                    availableReactionItems: fetchedAvailableItems,
                    recentlyUsedEmojis: store?.recentlyUsedEmojis ?? [],
                    selectedReactions: selectedReactions,
                    selectedCustomEmojiIds: selectedCustomEmojiIds,
                    store: store,
                    onSelectReaction: onSelectReaction,
                    onSelectCustomEmojiReaction: onSelectCustomEmojiReaction,
                    onCollapse: {
                        setExpanded(false)
                    }
                )
                .glassEffectID("messageReactionSurface", in: morphNamespace)
            } else {
                QuickReactionStripBarView(
                    availableItems: fetchedAvailableItems.isEmpty
                        ? fetchedAvailableReactions.map { AvailableReactionItem(emoji: $0) }
                        : fetchedAvailableItems,
                    recentlyUsedEmojis: store?.recentlyUsedEmojis ?? [],
                    selectedReactions: selectedReactions,
                    selectedCustomEmojiIds: selectedCustomEmojiIds,
                    maxReactionCount: 7,
                    store: store,
                    onSelectReaction: onSelectReaction,
                    onSelectCustomEmojiReaction: onSelectCustomEmojiReaction,
                    onExpand: {
                        setExpanded(true)
                    }
                )
                .glassEffectID("messageReactionSurface", in: morphNamespace)
            }
        }
        .task(id: message?.id) {
            guard let store, let message, fetchedAvailableItems.isEmpty else { return }
            let richItems = await store.fetchAvailableReactions(chatId: message.chatId, messageId: message.id)
            guard !Task.isCancelled else { return }
            if !richItems.isEmpty {
                fetchedAvailableItems = richItems
                fetchedAvailableReactions = richItems.compactMap { $0.customEmojiId == nil ? $0.emoji : nil }
            }
        }
    }
}
