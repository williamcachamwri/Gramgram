import AppKit
import CoreGraphics
import Foundation
@preconcurrency import Lottie
import QuartzCore
import SwiftUI

/// Pre-rasterized RGBA sprite ring (`56×56px` @2x Retina) shared across every visible instance of a
/// Telegram Premium Custom Emoji (`1:1 tdesktop` `Data::CustomEmojiManager` + `Ui::CustomEmoji::Internal`).
public struct CustomEmojiSpriteRing: Sendable {
    public let frames: [CGImage]
    public let frameDuration: Double

    public init(frames: [CGImage], frameDuration: Double) {
        self.frames = frames
        self.frameDuration = max(0.025, min(frameDuration, 0.12))
    }
}
