import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

/// Global coordinator capping simultaneously animating stickers (`.webm` & `.tgs`) across chat and pickers
/// to **6** active slots in LRU order so CPU and memory remain ultra-low during 120fps scrolling.
@MainActor
public final class StickerAnimationBudget {
    public static let shared = StickerAnimationBudget()

    public let maxActiveAnimations: Int = 6

    private struct Entry {
        let tokenID: UUID
        let onEvict: @MainActor () -> Void
    }

    private var activeEntries: [Entry] = []

    private init() {}

    public func requestSlot(tokenID: UUID, onEvict: @escaping @MainActor () -> Void) {
        if let idx = activeEntries.firstIndex(where: { $0.tokenID == tokenID }) {
            let existing = activeEntries.remove(at: idx)
            activeEntries.append(existing)
            return
        }
        while activeEntries.count >= maxActiveAnimations {
            let oldest = activeEntries.removeFirst()
            oldest.onEvict()
        }
        activeEntries.append(Entry(tokenID: tokenID, onEvict: onEvict))
    }


}
