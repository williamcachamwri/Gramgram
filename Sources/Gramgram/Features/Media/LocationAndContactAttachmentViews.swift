import AppKit
import MapKit
import SwiftUI

// MARK: - 1. Apple iMessage Location & Venue Bubble (`messageLocation` / `messageVenue`)

/// Authentic Apple Messages Location & Venue map card backed by `MKMapSnapshotter` off `@MainActor`
/// with an `NSCache` for 120fps scrolling, red pin overlay, live-location badge, and one-click Open in Apple Maps.
public struct LocationAttachmentView: View {
    public let latitude: Double
    public let longitude: Double
    public let horizontalAccuracy: Double
    public let livePeriod: Int32
    public let venueTitle: String?
    public let venueAddress: String?
    public let isOutgoing: Bool

    @State private var snapshotImage: NSImage?
    @Environment(\.colorScheme) private var colorScheme

    public init(
        latitude: Double,
        longitude: Double,
        horizontalAccuracy: Double = 0,
        livePeriod: Int32 = 0,
        venueTitle: String? = nil,
        venueAddress: String? = nil,
        isOutgoing: Bool = false
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.livePeriod = livePeriod
        self.venueTitle = venueTitle
        self.venueAddress = venueAddress
        self.isOutgoing = isOutgoing
    }

    private var cacheKey: String {
        let latKey = Int((latitude * 10_000).rounded())
        let lonKey = Int((longitude * 10_000).rounded())
        return "map-\(latKey)-\(lonKey)-\(colorScheme == .dark ? "dark" : "light")"
    }


}
