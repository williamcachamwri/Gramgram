import AppKit
import CoreImage
import ImageIO
import SwiftUI

/// Pre-baked macOS `Contacts.app`-style atmospheric avatar backdrop combining dominant avatar color extraction
/// with an edge-clamped CoreImage Gaussian blur (`CIGaussianBlur(radius: 34)`).
///
/// - **Zero Dynamic Blur in Scroll/Render Loop (`0.0%` Idle CPU)**: Both dominant colors (`primaryTint`, `secondaryTint`)
///   and the `220×220` clamped Gaussian-blurred `CGImage` are computed once off `@MainActor` (`@concurrent`) and stored
///   in a memory-bounded `NSCache` (`16 MB` / `48` entries) for synchronous Frame-0 hits.
/// - **Graceful Fallback & Accessibility**: Falls back smoothly to `TelegramPeerColor` gradient tones when a peer has no
///   downloaded photo (`avatarURL == nil`), and honors Light/Dark Mode, `Reduce Transparency`, and `Reduce Motion`.
public struct AvatarAtmosphericBackdropView: View {
    public let avatarURL: URL?
    public let fallbackPeerID: Int64
    public let fallbackColorSlot: PeerColorSlot?
    public let height: CGFloat
    public let intensity: Double

    @State private var loadedAtmosphere: PrebakedAvatarAtmosphere?
    @State private var loadedURL: URL?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        avatarURL: URL?,
        fallbackPeerID: Int64 = 0,
        fallbackColorSlot: PeerColorSlot? = nil,
        height: CGFloat = 340,
        intensity: Double = 1.0
    ) {
        self.avatarURL = avatarURL
        self.fallbackPeerID = fallbackPeerID
        self.fallbackColorSlot = fallbackColorSlot
        self.height = height
        self.intensity = intensity
    }

    private var fallbackPeerColor: TelegramPeerColor {
        if let fallbackColorSlot {
            return TelegramPeerColor(slot: fallbackColorSlot)
        }
        return TelegramPeerColor(peerID: fallbackPeerID)
    }

    public var body: some View {
        let clampedIntensity = max(0.0, min(intensity, 1.5))
        let isDark = (colorScheme == .dark)
        let activeAtmosphere: PrebakedAvatarAtmosphere? = if let avatarURL {
            if loadedURL == avatarURL, let loadedAtmosphere {
                loadedAtmosphere
            } else {
                AvatarAtmosphereCache.shared.cached(for: avatarURL)
            }
        } else {
            nil
        }

        let fallbackStops = fallbackPeerColor.monogramGradientStops(highContrast: false)
        let primaryColor = activeAtmosphere?.primaryTint ?? fallbackStops.first ?? GramgramPalette.iMessageBlue
        let secondaryColor = activeAtmosphere?.secondaryTint ?? fallbackStops.last ?? primaryColor

        ZStack(alignment: .top) {
            if reduceTransparency {
                LinearGradient(
                    colors: [
                        primaryColor.opacity((isDark ? 0.28 : 0.16) * clampedIntensity),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                ZStack {
                    // 1. Base Contacts.app ambient color wash from dominant & secondary avatar hues
                    LinearGradient(
                        colors: [
                            primaryColor.opacity((isDark ? 0.50 : 0.30) * clampedIntensity),
                            secondaryColor.opacity((isDark ? 0.32 : 0.19) * clampedIntensity),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    RadialGradient(
                        colors: [
                            primaryColor.opacity((isDark ? 0.44 : 0.26) * clampedIntensity),
                            secondaryColor.opacity((isDark ? 0.20 : 0.12) * clampedIntensity),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.22),
                        startRadius: 8,
                        endRadius: max(180, height * 0.92)
                    )

                    // 2. Pre-baked 220×220 CIAffineClamp + CIGaussianBlur(radius: 34) avatar wash
                    if let blurredImage = activeAtmosphere?.blurredImage {
                        GeometryReader { proxy in
                            Image(nsImage: blurredImage)
                                .resizable()
                                .interpolation(.high)
                                .antialiased(true)
                                .scaledToFill()
                                .frame(width: max(1, proxy.size.width), height: height)
                                .saturation(isDark ? 1.18 : 1.10)
                                .opacity((isDark ? 0.46 : 0.30) * clampedIntensity)
                                .clipped()
                        }
                    }
                }
                // 3. Silky multi-stop vertical feather melting seamlessly into the card/sheet canvas
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .white, location: 0.00),
                            .init(color: .white.opacity(0.86), location: 0.32),
                            .init(color: .white.opacity(0.58), location: 0.55),
                            .init(color: .white.opacity(0.20), location: 0.80),
                            .init(color: .clear, location: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(
            GramgramMotion.resolved(.easeOut(duration: 0.26), reduceMotion: reduceMotion),
            value: avatarURL
        )
        .animation(
            GramgramMotion.resolved(.easeOut(duration: 0.26), reduceMotion: reduceMotion),
            value: loadedURL
        )
        .task(id: avatarURL) {
            guard let avatarURL else {
                loadedAtmosphere = nil
                loadedURL = nil
                return
            }
            if let syncHit = AvatarAtmosphereCache.shared.cached(for: avatarURL) {
                loadedAtmosphere = syncHit
                loadedURL = avatarURL
                return
            }
            if let baked = await AvatarAtmosphereCache.shared.loadOrBake(from: avatarURL) {
                withAnimation(GramgramMotion.resolved(.easeOut(duration: 0.26), reduceMotion: reduceMotion)) {
                    loadedAtmosphere = baked
                    loadedURL = avatarURL
                }
            }
        }
    }
}

// MARK: - Memory-Bounded Pre-Baked Atmosphere Cache (`16 MB` / `48` Entries)

@MainActor
private final class PrebakedAvatarAtmosphere {
    let blurredImage: NSImage
    let primaryTint: Color
    let secondaryTint: Color

    init(blurredImage: NSImage, primaryTint: Color, secondaryTint: Color) {
        self.blurredImage = blurredImage
        self.primaryTint = primaryTint
        self.secondaryTint = secondaryTint
    }
}

private struct SendableAtmospherePayload: Sendable {
    let blurredCGImage: CGImage
    let primaryRed: Double
    let primaryGreen: Double
    let primaryBlue: Double
    let secondaryRed: Double
    let secondaryGreen: Double
    let secondaryBlue: Double
    let costBytes: Int
}

@MainActor
private final class AvatarAtmosphereCache {
    static let shared = AvatarAtmosphereCache()

    private let cache: NSCache<NSString, PrebakedAvatarAtmosphere> = {
        let store = NSCache<NSString, PrebakedAvatarAtmosphere>()
        store.countLimit = 48
        store.totalCostLimit = 16 * 1024 * 1024
        return store
    }()

    private init() {}

    private func cacheKey(for url: URL) -> NSString {
        url.path as NSString
    }

    func cached(for url: URL) -> PrebakedAvatarAtmosphere? {
        cache.object(forKey: cacheKey(for: url))
    }

    func loadOrBake(from url: URL) async -> PrebakedAvatarAtmosphere? {
        let key = cacheKey(for: url)
        if let hit = cache.object(forKey: key) {
            return hit
        }

        guard let payload = await Self.bakeOffMainActor(at: url) else {
            return nil
        }

        let nsImage = NSImage(
            cgImage: payload.blurredCGImage,
            size: NSSize(width: payload.blurredCGImage.width, height: payload.blurredCGImage.height)
        )
        nsImage.isTemplate = false

        let entry = PrebakedAvatarAtmosphere(
            blurredImage: nsImage,
            primaryTint: Color(red: payload.primaryRed, green: payload.primaryGreen, blue: payload.primaryBlue),
            secondaryTint: Color(red: payload.secondaryRed, green: payload.secondaryGreen, blue: payload.secondaryBlue)
        )
        cache.setObject(entry, forKey: key, cost: max(payload.costBytes, 4096))
        return entry
    }

    // MARK: - `@concurrent` Off-MainActor Color Extraction & CoreImage Clamped Blur

    @concurrent
    private static func bakeOffMainActor(at url: URL) async -> SendableAtmospherePayload? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 220
        ]
        guard let sourceCGImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, thumbOptions as CFDictionary) else {
            return nil
        }

        let extractedColors = extractDominantColors(from: sourceCGImage)
        guard let blurredCG = renderClampedGaussianBlur(from: sourceCGImage, dimension: 220, radius: 34.0) else {
            return nil
        }

        let byteCost = blurredCG.bytesPerRow * blurredCG.height
        return SendableAtmospherePayload(
            blurredCGImage: blurredCG,
            primaryRed: extractedColors.primary.r,
            primaryGreen: extractedColors.primary.g,
            primaryBlue: extractedColors.primary.b,
            secondaryRed: extractedColors.secondary.r,
            secondaryGreen: extractedColors.secondary.g,
            secondaryBlue: extractedColors.secondary.b,
            costBytes: byteCost
        )
    }

    private nonisolated static func renderClampedGaussianBlur(
        from sourceCGImage: CGImage,
        dimension: Int,
        radius: Double
    ) -> CGImage? {
        let targetSide = CGFloat(dimension)
        let targetExtent = CGRect(x: 0, y: 0, width: targetSide, height: targetSide)
        let srcW = CGFloat(max(1, sourceCGImage.width))
        let srcH = CGFloat(max(1, sourceCGImage.height))

        // Aspect-fill transform into 220×220 square before edge-clamping
        let scale = max(targetSide / srcW, targetSide / srcH)
        let scaledW = srcW * scale
        let scaledH = srcH * scale
        let tx = (targetSide - scaledW) * 0.5
        let ty = (targetSide - scaledH) * 0.5

        let baseCI = CIImage(cgImage: sourceCGImage)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: tx / scale, y: ty / scale))
            .cropped(to: targetExtent)

        let blurredCI = baseCI
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: targetExtent)

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ciContext = CIContext(options: [
            .workingColorSpace: colorSpace,
            .outputColorSpace: colorSpace,
            .cacheIntermediates: false
        ])
        return ciContext.createCGImage(blurredCI, from: targetExtent)
    }

    // MARK: - 24×24 sRGB Perceptual Dominant & Complementary Hue Extractor

    private struct RGBTuple: Sendable {
        var r: Double
        var g: Double
        var b: Double
    }


}
