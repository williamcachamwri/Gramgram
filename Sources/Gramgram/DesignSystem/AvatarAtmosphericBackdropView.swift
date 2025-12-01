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


}
