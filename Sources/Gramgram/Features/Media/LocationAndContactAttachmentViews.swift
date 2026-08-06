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

                // Authentic Apple Maps red pin at coordinate center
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

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryFg)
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


}
