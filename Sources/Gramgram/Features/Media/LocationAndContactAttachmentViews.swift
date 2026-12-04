import AppKit
import MapKit
import SwiftUI

// MARK: - Apple iMessage Location & Venue Bubble (`messageLocation` / `messageVenue`)

/// Apple Messages Location & Venue map card backed by `MKMapSnapshotter` off `@MainActor` with an for red
/// `NSCache` 120fps scrolling, pin overlay, live-location badge, and one-click Open in Apple Maps.
public struct LocationAttachmentView: View {
    public let latitude: Double
    public let longitude: Double
    public let horizontalAccuracy: Double
    public let livePeriod: Int32
    public let expiresIn: Int32
    public let venueTitle: String?
    public let venueAddress: String?
    public let isOutgoing: Bool
    public let onStopLiveLocation: (() -> Void)?

    @State private var snapshotImage: NSImage?
    @Environment(\.colorScheme) private var colorScheme

    public init(
        latitude: Double,
        longitude: Double,
        horizontalAccuracy: Double = 0,
        livePeriod: Int32 = 0,
        expiresIn: Int32 = 0,
        venueTitle: String? = nil,
        venueAddress: String? = nil,
        isOutgoing: Bool = false,
        onStopLiveLocation: (() -> Void)? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.livePeriod = livePeriod
        self.expiresIn = expiresIn
        self.venueTitle = venueTitle
        self.venueAddress = venueAddress
        self.isOutgoing = isOutgoing
        self.onStopLiveLocation = onStopLiveLocation
    }

    private var cacheKey: String {
        let latKey = Int((latitude * 10_000).rounded())
        let lonKey = Int((longitude * 10_000).rounded())
        return "map-\(latKey)-\(lonKey)-\(colorScheme == .dark ? "dark" : "light")"
    }

    private var displayTitle: String {
        if let venueTitle, !venueTitle.isEmpty {
            return venueTitle
        }
        return livePeriod > 0 ? "Live Location" : "Shared Location"
    }

    private var displaySubtitle: String {
        if let venueAddress, !venueAddress.isEmpty {
            return venueAddress
        }
        return String(format: "%.5f, %.5f", latitude, longitude)
    }

    private var primaryFg: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryFg: Color {
        isOutgoing ? .white.opacity(0.80) : GramgramPalette.secondaryLabel
    }

    public var body: some View {
        let warmMap = snapshotImage ?? MapSnapshotCache.cached(forKey: cacheKey)

        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let warmMap {
                    Image(nsImage: warmMap)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 256, height: 148)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 256, height: 148)
                        .overlay {
                            ProgressView().controlSize(.small)
                        }
                }

                // Apple Maps red pin at coordinate center
                ZStack {
                    if livePeriod > 0 {
                        Circle()
                            .fill(GramgramPalette.iMessageBlue.opacity(0.24))
                            .frame(width: 44, height: 44)
                    }
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white, Color(nsColor: .systemRed))
                        .shadow(color: .black.opacity(0.28), radius: 4, y: 2)
                }

                if livePeriod > 0 {
                    VStack {
                        HStack {
                            Label("LIVE", systemImage: "dot.radiowaves.left.and.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, GramgramSpacing.xs)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color(nsColor: .systemGreen)))
                            Spacer()
                        }
                        .padding(GramgramSpacing.xs)
                        Spacer()
                    }
                }
            }
            .frame(width: 256, height: 148)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: GramgramSpacing.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(primaryFg)
                        .lineLimit(1)

                    Text(displaySubtitle)
                        .font(GramgramTypography.tabularMeta)
                        .foregroundStyle(secondaryFg)
                        .lineLimit(1)
                }

                Spacer(minLength: GramgramSpacing.xxs)

                if livePeriod > 0, isOutgoing, let onStopLiveLocation {
                    Button {
                        onStopLiveLocation()
                    } label: {
                        Text("Stop")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.red.opacity(0.85)))
                    }
                    .buttonStyle(.plain)
                    .help("Stop Sharing Live Location")
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(secondaryFg)
                }
            }
            .padding(.top, GramgramSpacing.xs)
            .padding(.horizontal, 2)
        }
        .frame(width: 256)
        .contentShape(Rectangle())
        .onTapGesture {
            openInAppleMaps()
        }
        .task(id: cacheKey) {
            if MapSnapshotCache.cached(forKey: cacheKey) == nil {
                snapshotImage = await MapSnapshotCache.renderSnapshot(
                    latitude: latitude,
                    longitude: longitude,
                    isDark: colorScheme == .dark,
                    cacheKey: cacheKey
                )
            }
        }
        .contextMenu {
            Button("Open in Apple Maps", systemImage: "map") {
                openInAppleMaps()
            }
            Button("Copy Coordinates", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(String(format: "%.6f, %.6f", latitude, longitude), forType: .string)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(displayTitle), \(displaySubtitle). Click to open in Apple Maps.")
        .accessibilityAddTraits(.isButton)
    }

    private func openInAppleMaps() {
        let coord = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let location = CLLocation(latitude: latitude, longitude: longitude)
        let mapItem = MKMapItem(location: location, address: nil)
        mapItem.name = displayTitle
        mapItem.openInMaps(launchOptions: [
            MKLaunchOptionsMapCenterKey: NSValue(mkCoordinate: coord),
            MKLaunchOptionsMapSpanKey: NSValue(mkCoordinateSpan: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))
        ])
    }
}

private enum MapSnapshotCache {
    private nonisolated(unsafe) static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 24
        c.totalCostLimit = 6 * 1024 * 1024
        return c
    }()

    static func cached(forKey key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    @MainActor
    static func renderSnapshot(
        latitude: Double,
        longitude: Double,
        isDark: Bool,
        cacheKey: String
    ) async -> NSImage? {
        if let hit = cache.object(forKey: cacheKey as NSString) {
            return hit
        }
        let options = MKMapSnapshotter.Options()
        let coord = CLLocationCoordinate2D(
            latitude: min(max(latitude, -85.0), 85.0),
            longitude: min(max(longitude, -180.0), 180.0)
        )
        options.region = MKCoordinateRegion(
            center: coord,
            latitudinalMeters: 750,
            longitudinalMeters: 750
        )
        options.size = NSSize(width: 256, height: 148)
        options.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)

        let snapshotter = MKMapSnapshotter(options: options)
        guard let snapshot = try? await snapshotter.start() else {
            return nil
        }
        cache.setObject(snapshot.image, forKey: cacheKey as NSString, cost: 256 * 148 * 4)
        return snapshot.image
    }
}

// MARK: - Apple iMessage Contact Card (`messageContact`)

/// Shared contact vCard row (`messageContact`) styled like an Apple Messages Contact Card.
public struct ContactCardAttachmentView: View {
    public let phoneNumber: String
    public let firstName: String
    public let lastName: String
    public let userId: Int64
    public let isOutgoing: Bool
    public let onOpenChat: (() -> Void)?

    public init(
        phoneNumber: String,
        firstName: String,
        lastName: String,
        userId: Int64,
        isOutgoing: Bool = false,
        onOpenChat: (() -> Void)? = nil
    ) {
        self.phoneNumber = phoneNumber
        self.firstName = firstName
        self.lastName = lastName
        self.userId = userId
        self.isOutgoing = isOutgoing
        self.onOpenChat = onOpenChat
    }

    private var fullName: String {
        let joined = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? (phoneNumber.isEmpty ? "Contact" : phoneNumber) : joined
    }

    public var body: some View {
        HStack(spacing: GramgramSpacing.sm) {
            PeerAvatarView(
                peerID: userId != 0 ? userId : Int64(fullName.hashValue),
                title: fullName,
                size: 40
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(fullName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isOutgoing ? .white : GramgramPalette.primaryLabel)
                    .lineLimit(1)

                if !phoneNumber.isEmpty {
                    Text(phoneNumber)
                        .font(GramgramTypography.tabularMeta)
                        .foregroundStyle(isOutgoing ? .white.opacity(0.82) : GramgramPalette.secondaryLabel)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: GramgramSpacing.xs)

            if userId != 0, let onOpenChat {
                Button("Message", action: onOpenChat)
                    .font(GramgramTypography.sectionLabel)
                    .foregroundStyle(isOutgoing ? GramgramPalette.iMessageBlue : .white)
                    .padding(.horizontal, GramgramSpacing.sm)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(isOutgoing ? Color.white : GramgramPalette.iMessageBlue)
                    )
                    .buttonStyle(TactilePressButtonStyle())
            }
        }
        .padding(.vertical, 2)
        .frame(minWidth: 220, maxWidth: 284)
        .contextMenu {
            if !phoneNumber.isEmpty {
                Button("Copy Phone Number", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(phoneNumber, forType: .string)
                }
            }
            if userId != 0, let onOpenChat {
                Button("Send Message", systemImage: "message") {
                    onOpenChat()
                }
            }
        }
    }
}

// MARK: - Telegram Animated Dice / Slot / Sport Card (`messageDice`)

/// Frameless / tactile Telegram `messageDice` (`🎲`, `🎯`, `🏀`, `⚽`, `🎳`, `🎰`) result view.
public struct DiceAttachmentView: View {
    public let emoji: String
    public let value: Int32
    public let isOutgoing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(emoji: String, value: Int32, isOutgoing: Bool = false) {
        self.emoji = emoji.isEmpty ? "🎲" : emoji
        self.value = value
        self.isOutgoing = isOutgoing
    }

    private var outcomeLabel: String {
        guard value > 0 else { return "Rolling…" }
        switch emoji {
        case "🎯":
            return value == 6 ? "Bullseye! (6/6)" : "Score \(value)/6"
        case "🏀":
            return value >= 4 ? "Swish! (\(value))" : "Missed (\(value))"
        case "⚽", "⚽️":
            return value >= 3 ? "Goal! (\(value))" : "Shot (\(value))"
        case "🎳":
            return value == 6 ? "Strike! (6)" : "Pins: \(value)"
        case "🎰":
            return value == 64 ? "Jackpot 777!" : "Spin #\(value)"
        default:
            return "Rolled \(value)"
        }
    }

    public var body: some View {
        VStack(spacing: GramgramSpacing.xxs) {
            Text(emoji)
                .font(.system(size: 64))
                .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: value)

            Text(outcomeLabel)
                .font(GramgramTypography.sectionLabel)
                .foregroundStyle(isOutgoing ? .white.opacity(0.90) : GramgramPalette.secondaryLabel)
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(isOutgoing ? Color.white.opacity(0.18) : Color.primary.opacity(0.07))
                )
        }
        .padding(.vertical, GramgramSpacing.xxs)
    }
}

// MARK: - Shared Telegram Story Card (`messageStory`)

/// Compact iMessage-style card for forwarded/replied Telegram Stories (`messageStory`).
public struct SharedStoryAttachmentView: View {
    public let senderTitle: String
    public let storyId: Int32
    public let caption: String
    public let thumbnailURL: URL?
    public let isOutgoing: Bool
    public let onOpenSenderChat: (() -> Void)?

    public init(
        senderTitle: String,
        storyId: Int32,
        caption: String,
        thumbnailURL: URL? = nil,
        isOutgoing: Bool = false,
        onOpenSenderChat: (() -> Void)? = nil
    ) {
        self.senderTitle = senderTitle.isEmpty ? "Telegram Story" : senderTitle
        self.storyId = storyId
        self.caption = caption
        self.thumbnailURL = thumbnailURL
        self.isOutgoing = isOutgoing
        self.onOpenSenderChat = onOpenSenderChat
    }

    public var body: some View {
        HStack(spacing: GramgramSpacing.sm) {
            if let thumbnailURL,
               let img = MinithumbnailImageDecoder.cachedImage(at: thumbnailURL, maxPixelSize: 120) ?? NSImage(contentsOf: thumbnailURL)
            {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                    )
            } else {
                ZStack {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [GramgramPalette.iMessageBlue, Color(red: 0.22, green: 0.78, blue: 0.98)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2
                        )
                        .frame(width: 40, height: 40)

                    Image(systemName: "circle.dashed.inset.filled")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : GramgramPalette.iMessageBlue)
                }
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    Text(senderTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : GramgramPalette.primaryLabel)
                        .lineLimit(1)
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isOutgoing ? .white.opacity(0.85) : GramgramPalette.iMessageBlue)
                }

                Text(caption.isEmpty ? "Tap to view story" : caption)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(isOutgoing ? .white.opacity(0.82) : GramgramPalette.secondaryLabel)
                    .lineLimit(2)

                Text("View Story ›")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOutgoing ? .white : GramgramPalette.iMessageBlue)
            }

            Spacer(minLength: 4)
        }
        .padding(.vertical, 3)
        .frame(minWidth: 214, maxWidth: 284)
        .contentShape(Rectangle())
        .onTapGesture {
            onOpenSenderChat?()
        }
    }
}

// MARK: - Paid Media / Stars Invoice & Game Card (`messagePaidMedia`, `messageInvoice`, `messageGame`)

/// Renders Telegram Stars Paid Media / Invoices and HTML5 Bot Games cleanly inside iMessage bubbles.
public struct GameOrInvoiceAttachmentView: View {
    public enum Kind {
        case paidMedia(starCount: Int64, caption: FormattedTextContent)
        case game(title: String, description: String, photo: PhotoAttachment?)
    }

    public let kind: Kind
    public let isOutgoing: Bool
    public let store: GramgramStore?
    public let message: ChatMessage?

    public init(
        kind: Kind,
        isOutgoing: Bool = false,
        store: GramgramStore? = nil,
        message: ChatMessage? = nil
    ) {
        self.kind = kind
        self.isOutgoing = isOutgoing
        self.store = store
        self.message = message
    }

    public var body: some View {
        switch kind {
        case .paidMedia(let starCount, let caption):
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                HStack(spacing: GramgramSpacing.xs) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.yellow)

                    Text("\(max(starCount, 1).formatted()) Telegram Stars")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : GramgramPalette.primaryLabel)
                }
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.vertical, GramgramSpacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isOutgoing ? Color.white.opacity(0.16) : Color.primary.opacity(0.06))
                )

                if !caption.text.isEmpty {
                    FormattedTextView(
                        content: caption,
                        isOutgoingBubble: isOutgoing
                    )
                }

                if let store, let message, message.isInvoiceMessage == true {
                    Button {
                        store.pendingCheckout = InvoiceCheckoutRequest(
                            source: .message(chatId: message.chatId, messageId: message.id)
                        )
                    } label: {
                        Text("Pay ⭐ \(max(starCount, 1).formatted())")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(GramgramPalette.iMessageBlue)
                }
            }
            .frame(maxWidth: 280, alignment: .leading)

        case .game(let title, let description, let photo):
            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                if let photo, let store, let message {
                    ProgressivePhotoMediaView(
                        store: store,
                        message: message,
                        photo: photo,
                        maxBubbleWidth: 264,
                        maxBubbleHeight: 160
                    )
                }

                HStack(spacing: GramgramSpacing.xs) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(isOutgoing ? .white : GramgramPalette.iMessageBlue)
                    Text(title.isEmpty ? "Telegram Game" : title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : GramgramPalette.primaryLabel)
                        .lineLimit(1)
                }

                if !description.isEmpty {
                    Text(description)
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(isOutgoing ? .white.opacity(0.82) : GramgramPalette.secondaryLabel)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: 268, alignment: .leading)
        }
    }
}
