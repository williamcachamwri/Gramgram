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
public struct AppleEmojiEntry: Identifiable, Hashable, Sendable {
    public let emoji: String
    public let name: String
    public let category: AppleEmojiCategory
    public let keywords: [String]

    public var id: String { emoji }

    public init(
        emoji: String,
        name: String,
        category: AppleEmojiCategory,
        keywords: [String]
    ) {
        self.emoji = emoji
        self.name = name
        self.category = category
        self.keywords = keywords
    }
}

/// Native Unicode Apple Emoji catalog and `UserDefaults`-backed Frequently Used tracker.
public enum AppleEmojiCatalog {
    private static let recentDefaultsKey = "gramgram.emoji.frequentlyUsed.v1"

    /// Loads real user-clicked recent emojis from `UserDefaults` (empty until the user selects emojis).
    public static func loadFrequentlyUsed(limit: Int = 24) -> [String] {
        let saved = UserDefaults.standard.stringArray(forKey: recentDefaultsKey) ?? []
        return Array(saved.prefix(limit))
    }

    /// Records a user emoji selection at the front of the MRU list in `UserDefaults`.
    public static func recordEmojiUse(_ emoji: String) {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = UserDefaults.standard.stringArray(forKey: recentDefaultsKey) ?? []
        list.removeAll { $0 == trimmed }
        list.insert(trimmed, at: 0)
        if list.count > 32 {
            list = Array(list.prefix(32))
        }
        UserDefaults.standard.set(list, forKey: recentDefaultsKey)
    }

    /// Instant local Unicode name + keyword search, optionally merged with TDLib `searchEmojis` strings.
    public static func search(query: String, remoteMatches: [String] = []) -> [AppleEmojiEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return allEntries }

        var seen = Set<String>()
        var results: [AppleEmojiEntry] = []

        // Exact emoji character input first (e.g. pasting 😂 or 🔥)
        for entry in allEntries where entry.emoji == trimmed {
            if seen.insert(entry.emoji).inserted {
                results.append(entry)
            }
        }

        // Local Unicode CLDR name & keyword matches
        for entry in allEntries {
            let matchesName = entry.name.localizedCaseInsensitiveContains(trimmed)
            let matchesKeyword = entry.keywords.contains { $0.localizedCaseInsensitiveContains(trimmed) }
            if matchesName || matchesKeyword {
                if seen.insert(entry.emoji).inserted {
                    results.append(entry)
                }
            }
        }

        // Merge any additional TDLib localized `searchEmojis` results
        for remoteEmoji in remoteMatches where !remoteEmoji.isEmpty {
            if seen.insert(remoteEmoji).inserted {
                if let known = entryByEmoji[remoteEmoji] {
                    results.append(known)
                } else {
                    results.append(
                        AppleEmojiEntry(
                            emoji: remoteEmoji,
                            name: "Telegram emoji match",
                            category: .smileys,
                            keywords: [trimmed]
                        )
                    )
                }
            }
        }

        return results
    }

    public static func entries(for category: AppleEmojiCategory) -> [AppleEmojiEntry] {
        if category == .frequentlyUsed {
            return loadFrequentlyUsed().map { char in
                entryByEmoji[char] ?? AppleEmojiEntry(
                    emoji: char,
                    name: "Frequently used emoji",
                    category: .frequentlyUsed,
                    keywords: []
                )
            }
        }
        return entriesByCategory[category] ?? []
    }

    public static func metadata(for emoji: String) -> AppleEmojiEntry? {
        entryByEmoji[emoji]
    }

    private static let entryByEmoji: [String: AppleEmojiEntry] = {
        var map: [String: AppleEmojiEntry] = [:]
        for item in allEntries {
            map[item.emoji] = item
        }
        return map
    }()

    private static let entriesByCategory: [AppleEmojiCategory: [AppleEmojiEntry]] = {
        Dictionary(grouping: allEntries, by: \.category)
    }()

    // MARK: - Standard Unicode CLDR Categorized Catalog

    public static let allEntries: [AppleEmojiEntry] = [
        // Smileys & Emotion
        .init(emoji: "😀", name: "grinning face", category: .smileys, keywords: ["smile", "happy", "joy"]),
        .init(emoji: "😃", name: "grinning face with big eyes", category: .smileys, keywords: ["happy", "smile", "yay"]),
        .init(emoji: "😄", name: "grinning face with smiling eyes", category: .smileys, keywords: ["laugh", "happy", "glad"]),
        .init(emoji: "😁", name: "beaming face with smiling eyes", category: .smileys, keywords: ["grin", "happy", "cheese"]),
        .init(emoji: "😆", name: "grinning squinting face", category: .smileys, keywords: ["laugh", "haha", "xd"]),
        .init(emoji: "😅", name: "grinning face with sweat", category: .smileys, keywords: ["phew", "relief", "laugh"]),
        .init(emoji: "🤣", name: "rolling on the floor laughing", category: .smileys, keywords: ["rofl", "lmao", "lol", "laugh"]),
        .init(emoji: "😂", name: "face with tears of joy", category: .smileys, keywords: ["lol", "laugh", "cry", "funny", "haha"]),
        .init(emoji: "🙂", name: "slightly smiling face", category: .smileys, keywords: ["smile", "fine", "ok"]),
        .init(emoji: "🙃", name: "upside-down face", category: .smileys, keywords: ["sarcasm", "silly", "irony"]),
        .init(emoji: "😉", name: "winking face", category: .smileys, keywords: ["wink", "flirt"]),
        .init(emoji: "😊", name: "smiling face with smiling eyes", category: .smileys, keywords: ["blush", "warm", "happy"]),
        .init(emoji: "😇", name: "smiling face with halo", category: .smileys, keywords: ["angel", "innocent"]),
        .init(emoji: "🥰", name: "smiling face with hearts", category: .smileys, keywords: ["love", "adore", "crush"]),
        .init(emoji: "😍", name: "smiling face with heart-eyes", category: .smileys, keywords: ["love", "heart", "wow"]),
        .init(emoji: "🤩", name: "star-struck", category: .smileys, keywords: ["excited", "star", "amazing"]),
        .init(emoji: "😘", name: "face blowing a kiss", category: .smileys, keywords: ["kiss", "love"]),
        .init(emoji: "😋", name: "face savoring food", category: .smileys, keywords: ["yum", "delicious", "tasty"]),
        .init(emoji: "😜", name: "winking face with tongue", category: .smileys, keywords: ["playful", "joke", "tongue"]),
        .init(emoji: "🤪", name: "zany face", category: .smileys, keywords: ["wild", "goofy", "crazy"]),
        .init(emoji: "🤗", name: "smiling face with open hands", category: .smileys, keywords: ["hug", "welcome"]),
        .init(emoji: "🤭", name: "face with hand over mouth", category: .smileys, keywords: ["oops", "giggle"]),
        .init(emoji: "🤫", name: "shushing face", category: .smileys, keywords: ["quiet", "secret", "shh"]),
        .init(emoji: "🤔", name: "thinking face", category: .smileys, keywords: ["think", "hmm", "wonder"]),
        .init(emoji: "🫡", name: "saluting face", category: .smileys, keywords: ["salute", "respect", "aye"]),
        .init(emoji: "🤨", name: "face with raised eyebrow", category: .smileys, keywords: ["skeptical", "doubt"]),
        .init(emoji: "😐", name: "neutral face", category: .smileys, keywords: ["meh", "blank"]),
        .init(emoji: "😑", name: "expressionless face", category: .smileys, keywords: ["deadpan", "flat"]),
        .init(emoji: "🙄", name: "face with rolling eyes", category: .smileys, keywords: ["eyeroll", "whatever"]),
        .init(emoji: "😏", name: "smirking face", category: .smileys, keywords: ["smirk", "sly"]),
        .init(emoji: "😌", name: "relieved face", category: .smileys, keywords: ["calm", "peace", "relief"]),
        .init(emoji: "😔", name: "pensive face", category: .smileys, keywords: ["sad", "down"]),
        .init(emoji: "😪", name: "sleepy face", category: .smileys, keywords: ["tired", "sleep"]),
        .init(emoji: "😴", name: "sleeping face", category: .smileys, keywords: ["zzz", "asleep", "nap"]),
        .init(emoji: "🥳", name: "partying face", category: .smileys, keywords: ["party", "celebrate", "birthday"]),
        .init(emoji: "😎", name: "smiling face with sunglasses", category: .smileys, keywords: ["cool", "chill", "sunglasses"]),
        .init(emoji: "🤓", name: "nerd face", category: .smileys, keywords: ["geek", "glasses", "smart"]),
        .init(emoji: "🧐", name: "face with monocle", category: .smileys, keywords: ["inspect", "classy", "hmm"]),
        .init(emoji: "😕", name: "confused face", category: .smileys, keywords: ["confused", "unsure"]),
        .init(emoji: "😮", name: "face with open mouth", category: .smileys, keywords: ["surprised", "oh", "wow"]),
        .init(emoji: "😲", name: "astonished face", category: .smileys, keywords: ["shocked", "gasp"]),
        .init(emoji: "😳", name: "flushed face", category: .smileys, keywords: ["blush", "embarrassed"]),
        .init(emoji: "🥺", name: "pleading face", category: .smileys, keywords: ["please", "puppy", "cute"]),
        .init(emoji: "🥹", name: "face holding back tears", category: .smileys, keywords: ["touched", "grateful", "proud"]),
        .init(emoji: "😢", name: "crying face", category: .smileys, keywords: ["sad", "tear", "cry"]),
        .init(emoji: "😭", name: "loudly crying face", category: .smileys, keywords: ["sob", "cry", "tears", "bawl"]),
        .init(emoji: "😱", name: "face screaming in fear", category: .smileys, keywords: ["scream", "omg", "panic"]),
        .init(emoji: "😤", name: "face with steam from nose", category: .smileys, keywords: ["triumph", "huff", "mad"]),
        .init(emoji: "😡", name: "enraged face", category: .smileys, keywords: ["angry", "mad", "rage"]),
        .init(emoji: "🤯", name: "exploding head", category: .smileys, keywords: ["mindblown", "shock", "wow"]),
        .init(emoji: "🫠", name: "melting face", category: .smileys, keywords: ["melt", "awkward", "hot"]),
        .init(emoji: "💀", name: "skull", category: .smileys, keywords: ["dead", "laugh", "skull"]),
        .init(emoji: "👻", name: "ghost", category: .smileys, keywords: ["spooky", "boo"]),
        .init(emoji: "🤖", name: "robot", category: .smileys, keywords: ["bot", "ai", "tech"]),
        .init(emoji: "❤️", name: "red heart", category: .smileys, keywords: ["love", "heart", "like"]),
        .init(emoji: "🔥", name: "fire", category: .smileys, keywords: ["fire", "lit", "hot", "flame"]),

        // People & Gestures
        .init(emoji: "👍", name: "thumbs up", category: .people, keywords: ["yes", "ok", "approve", "good", "like"]),
        .init(emoji: "👎", name: "thumbs down", category: .people, keywords: ["no", "disapprove", "bad"]),
        .init(emoji: "👏", name: "clapping hands", category: .people, keywords: ["applause", "clap", "bravo", "congrats"]),
        .init(emoji: "🙌", name: "raising hands", category: .people, keywords: ["hooray", "praise", "celebrate"]),
        .init(emoji: "🤝", name: "handshake", category: .people, keywords: ["deal", "agree", "partner"]),
        .init(emoji: "🙏", name: "folded hands", category: .people, keywords: ["thanks", "please", "pray", "grateful"]),
        .init(emoji: "👋", name: "waving hand", category: .people, keywords: ["hello", "hi", "bye", "wave"]),
        .init(emoji: "👌", name: "OK hand", category: .people, keywords: ["ok", "perfect", "nice"]),
        .init(emoji: "✌️", name: "victory hand", category: .people, keywords: ["peace", "victory"]),
        .init(emoji: "🤞", name: "crossed fingers", category: .people, keywords: ["luck", "hope"]),
        .init(emoji: "🫶", name: "heart hands", category: .people, keywords: ["love", "heart", "support"]),
        .init(emoji: "💪", name: "flexed biceps", category: .people, keywords: ["strong", "muscle", "power"]),
        .init(emoji: "👀", name: "eyes", category: .people, keywords: ["look", "see", "watch", "peeking"]),
        .init(emoji: "🧠", name: "brain", category: .people, keywords: ["smart", "mind", "genius"]),
        .init(emoji: "🤦", name: "person facepalming", category: .people, keywords: ["facepalm", "sigh", "oops"]),
        .init(emoji: "🤷", name: "person shrugging", category: .people, keywords: ["shrug", "idk", "whatever"]),
        .init(emoji: "🕺", name: "man dancing", category: .people, keywords: ["dance", "party", "groove"]),
        .init(emoji: "💃", name: "woman dancing", category: .people, keywords: ["dance", "salsa", "party"]),
        .init(emoji: "🧑‍💻", name: "technologist", category: .people, keywords: ["coder", "developer", "mac", "work"]),
        .init(emoji: "🧑‍🎨", name: "artist", category: .people, keywords: ["design", "art", "creative"]),
        .init(emoji: "👆", name: "backhand index pointing up", category: .people, keywords: ["up", "this", "point"]),
        .init(emoji: "👇", name: "backhand index pointing down", category: .people, keywords: ["down", "below"]),
        .init(emoji: "👉", name: "backhand index pointing right", category: .people, keywords: ["right", "next"]),
        .init(emoji: "✍️", name: "writing hand", category: .people, keywords: ["write", "note", "edit"]),

        // Animals & Nature
        .init(emoji: "🐶", name: "dog face", category: .nature, keywords: ["dog", "puppy", "pet"]),
        .init(emoji: "🐱", name: "cat face", category: .nature, keywords: ["cat", "kitty", "meow"]),
        .init(emoji: "🦊", name: "fox", category: .nature, keywords: ["fox", "clever"]),
        .init(emoji: "🐻", name: "bear", category: .nature, keywords: ["bear", "cute"]),
        .init(emoji: "🐼", name: "panda", category: .nature, keywords: ["panda", "bear"]),
        .init(emoji: "🦁", name: "lion", category: .nature, keywords: ["lion", "king"]),
        .init(emoji: "🐸", name: "frog", category: .nature, keywords: ["frog", "toad"]),
        .init(emoji: "🐧", name: "penguin", category: .nature, keywords: ["penguin", "bird", "cold"]),
        .init(emoji: "🦆", name: "duck", category: .nature, keywords: ["duck", "telegram", "quack"]),
        .init(emoji: "🦅", name: "eagle", category: .nature, keywords: ["bird", "eagle"]),
        .init(emoji: "🦋", name: "butterfly", category: .nature, keywords: ["butterfly", "nature"]),
        .init(emoji: "🐝", name: "honeybee", category: .nature, keywords: ["bee", "busy"]),
        .init(emoji: "🐢", name: "turtle", category: .nature, keywords: ["slow", "turtle"]),
        .init(emoji: "🐙", name: "octopus", category: .nature, keywords: ["octopus", "sea"]),
        .init(emoji: "🌸", name: "cherry blossom", category: .nature, keywords: ["flower", "spring", "sakura"]),
        .init(emoji: "🌹", name: "rose", category: .nature, keywords: ["flower", "romance"]),
        .init(emoji: "🌻", name: "sunflower", category: .nature, keywords: ["sun", "flower"]),
        .init(emoji: "🌲", name: "evergreen tree", category: .nature, keywords: ["tree", "forest"]),
        .init(emoji: "🌈", name: "rainbow", category: .nature, keywords: ["rainbow", "colorful"]),
        .init(emoji: "☀️", name: "sun", category: .nature, keywords: ["sunny", "bright", "warm"]),
        .init(emoji: "🌙", name: "crescent moon", category: .nature, keywords: ["night", "moon"]),
        .init(emoji: "⭐️", name: "star", category: .nature, keywords: ["star", "favorite", "gold"]),
        .init(emoji: "✨", name: "sparkles", category: .nature, keywords: ["sparkle", "magic", "clean", "shine"]),
        .init(emoji: "⚡️", name: "high voltage", category: .nature, keywords: ["zap", "fast", "lightning", "energy"]),

        // Food & Drink
        .init(emoji: "☕️", name: "hot beverage", category: .food, keywords: ["coffee", "tea", "morning", "cafe"]),
        .init(emoji: "🍵", name: "teacup without handle", category: .food, keywords: ["tea", "matcha"]),
        .init(emoji: "🧋", name: "bubble tea", category: .food, keywords: ["boba", "tea", "drink"]),
        .init(emoji: "🍺", name: "beer mug", category: .food, keywords: ["beer", "cheers", "drink"]),
        .init(emoji: "🥂", name: "clinking glasses", category: .food, keywords: ["cheers", "toast", "celebrate"]),
        .init(emoji: "🍷", name: "wine glass", category: .food, keywords: ["wine", "dinner"]),
        .init(emoji: "🍕", name: "pizza", category: .food, keywords: ["pizza", "slice", "food"]),
        .init(emoji: "🍔", name: "hamburger", category: .food, keywords: ["burger", "lunch"]),
        .init(emoji: "🍟", name: "french fries", category: .food, keywords: ["fries", "snack"]),
        .init(emoji: "🌮", name: "taco", category: .food, keywords: ["taco", "mexican"]),
        .init(emoji: "🍣", name: "sushi", category: .food, keywords: ["sushi", "japanese"]),
        .init(emoji: "🍜", name: "steaming bowl", category: .food, keywords: ["ramen", "noodles", "soup"]),
        .init(emoji: "🥐", name: "croissant", category: .food, keywords: ["bakery", "breakfast"]),
        .init(emoji: "🍎", name: "red apple", category: .food, keywords: ["apple", "fruit"]),
        .init(emoji: "🍓", name: "strawberry", category: .food, keywords: ["berry", "sweet"]),
        .init(emoji: "🥑", name: "avocado", category: .food, keywords: ["avocado", "healthy"]),
        .init(emoji: "🍿", name: "popcorn", category: .food, keywords: ["popcorn", "movie", "drama", "watch"]),
        .init(emoji: "🎂", name: "birthday cake", category: .food, keywords: ["cake", "birthday", "party"]),
        .init(emoji: "🍩", name: "doughnut", category: .food, keywords: ["donut", "sweet"]),
        .init(emoji: "🍪", name: "cookie", category: .food, keywords: ["cookie", "treat"]),

        // Activity
        .init(emoji: "🎉", name: "party popper", category: .activity, keywords: ["party", "tada", "congrats", "celebrate"]),
        .init(emoji: "🎊", name: "confetti ball", category: .activity, keywords: ["confetti", "celebrate"]),
        .init(emoji: "🎈", name: "balloon", category: .activity, keywords: ["balloon", "birthday"]),
        .init(emoji: "🎁", name: "wrapped gift", category: .activity, keywords: ["gift", "present"]),
        .init(emoji: "🏆", name: "trophy", category: .activity, keywords: ["win", "winner", "champion", "award"]),
        .init(emoji: "🥇", name: "1st place medal", category: .activity, keywords: ["gold", "first", "medal"]),
        .init(emoji: "⚽️", name: "soccer ball", category: .activity, keywords: ["football", "soccer", "sport"]),
        .init(emoji: "🏀", name: "basketball", category: .activity, keywords: ["hoops", "sport"]),
        .init(emoji: "🎾", name: "tennis", category: .activity, keywords: ["tennis", "match"]),
        .init(emoji: "🎮", name: "video game", category: .activity, keywords: ["game", "gaming", "controller"]),
        .init(emoji: "🎲", name: "game die", category: .activity, keywords: ["dice", "random"]),
        .init(emoji: "🎯", name: "bullseye", category: .activity, keywords: ["target", "goal", "exact"]),
        .init(emoji: "🎨", name: "artist palette", category: .activity, keywords: ["art", "design", "color"]),
        .init(emoji: "🎬", name: "clapper board", category: .activity, keywords: ["movie", "film", "cinema"]),
        .init(emoji: "🎧", name: "headphone", category: .activity, keywords: ["music", "audio", "listen"]),
        .init(emoji: "🎸", name: "guitar", category: .activity, keywords: ["rock", "music"]),

        // Travel & Places
        .init(emoji: "🚀", name: "rocket", category: .travel, keywords: ["launch", "ship", "fast", "space"]),
        .init(emoji: "✈️", name: "airplane", category: .travel, keywords: ["flight", "travel", "plane"]),
        .init(emoji: "🚗", name: "automobile", category: .travel, keywords: ["car", "drive"]),
        .init(emoji: "🚕", name: "taxi", category: .travel, keywords: ["cab", "ride"]),
        .init(emoji: "🚆", name: "train", category: .travel, keywords: ["transit", "rail"]),
        .init(emoji: "⛵️", name: "sailboat", category: .travel, keywords: ["sail", "ocean"]),
        .init(emoji: "🏠", name: "house", category: .travel, keywords: ["home", "house"]),
        .init(emoji: "🏢", name: "office building", category: .travel, keywords: ["office", "work"]),
        .init(emoji: "🏖️", name: "beach with umbrella", category: .travel, keywords: ["vacation", "beach", "summer"]),
        .init(emoji: "🏔️", name: "snow-capped mountain", category: .travel, keywords: ["mountain", "hike"]),
        .init(emoji: "🌃", name: "night with stars", category: .travel, keywords: ["city", "night"]),
        .init(emoji: "🌅", name: "sunrise", category: .travel, keywords: ["morning", "dawn"]),
        .init(emoji: "🌍", name: "globe showing Europe-Africa", category: .travel, keywords: ["world", "earth", "global"]),
        .init(emoji: "🧭", name: "compass", category: .travel, keywords: ["navigate", "direction"]),

        // Objects
        .init(emoji: "💻", name: "laptop", category: .objects, keywords: ["macbook", "computer", "code", "work"]),
        .init(emoji: "📱", name: "mobile phone", category: .objects, keywords: ["iphone", "phone", "app"]),
        .init(emoji: "⌚️", name: "watch", category: .objects, keywords: ["time", "watch"]),
        .init(emoji: "📷", name: "camera", category: .objects, keywords: ["photo", "picture"]),
        .init(emoji: "🎥", name: "movie camera", category: .objects, keywords: ["video", "record"]),
        .init(emoji: "🎙️", name: "studio microphone", category: .objects, keywords: ["mic", "voice", "podcast"]),
        .init(emoji: "💡", name: "light bulb", category: .objects, keywords: ["idea", "bright", "tip"]),
        .init(emoji: "🔔", name: "bell", category: .objects, keywords: ["notify", "alert", "ring"]),
        .init(emoji: "📌", name: "pushpin", category: .objects, keywords: ["pin", "save", "important"]),
        .init(emoji: "📎", name: "paperclip", category: .objects, keywords: ["attach", "file"]),
        .init(emoji: "📁", name: "file folder", category: .objects, keywords: ["folder", "archive"]),
        .init(emoji: "🔒", name: "locked", category: .objects, keywords: ["security", "private", "lock"]),
        .init(emoji: "🔑", name: "key", category: .objects, keywords: ["access", "password", "auth"]),
        .init(emoji: "🛠️", name: "hammer and wrench", category: .objects, keywords: ["build", "tools", "fix"]),
        .init(emoji: "📦", name: "package", category: .objects, keywords: ["ship", "bundle", "box"]),
        .init(emoji: "💎", name: "gem stone", category: .objects, keywords: ["diamond", "gem", "craft"]),

        // Symbols
        .init(emoji: "💙", name: "blue heart", category: .symbols, keywords: ["heart", "blue", "telegram"]),
        .init(emoji: "💚", name: "green heart", category: .symbols, keywords: ["heart", "green"]),
        .init(emoji: "💛", name: "yellow heart", category: .symbols, keywords: ["heart", "yellow"]),
        .init(emoji: "💜", name: "purple heart", category: .symbols, keywords: ["heart", "purple"]),
        .init(emoji: "🖤", name: "black heart", category: .symbols, keywords: ["heart", "dark"]),
        .init(emoji: "🤍", name: "white heart", category: .symbols, keywords: ["heart", "pure"]),
        .init(emoji: "💔", name: "broken heart", category: .symbols, keywords: ["heartbreak", "sad"]),
        .init(emoji: "💯", name: "hundred points", category: .symbols, keywords: ["100", "perfect", "facts"]),
        .init(emoji: "💢", name: "anger symbol", category: .symbols, keywords: ["annoyed", "vein"]),
        .init(emoji: "💥", name: "collision", category: .symbols, keywords: ["boom", "bang", "impact"]),
        .init(emoji: "💫", name: "dizzy", category: .symbols, keywords: ["star", "orbit"]),
        .init(emoji: "✅", name: "check mark button", category: .symbols, keywords: ["done", "check", "yes", "pass"]),
        .init(emoji: "☑️", name: "check box with check", category: .symbols, keywords: ["checked", "complete"]),
        .init(emoji: "❌", name: "cross mark", category: .symbols, keywords: ["no", "wrong", "cancel", "fail"]),
        .init(emoji: "⚠️", name: "warning", category: .symbols, keywords: ["alert", "caution", "warn"]),
        .init(emoji: "❓", name: "red question mark", category: .symbols, keywords: ["question", "what", "help"]),
        .init(emoji: "❗️", name: "red exclamation mark", category: .symbols, keywords: ["important", "urgent"]),
        .init(emoji: "➕", name: "plus", category: .symbols, keywords: ["add", "new"]),
        .init(emoji: "➡️", name: "right arrow", category: .symbols, keywords: ["next", "arrow"]),
        .init(emoji: "🔄", name: "counterclockwise arrows button", category: .symbols, keywords: ["refresh", "sync", "reload"])
    ]
}
