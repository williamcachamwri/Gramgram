import Accelerate
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import os

/// Deterministic `O(1)` thread-safe Doubly-Linked-List Cost-LRU cache immune to macOS background App-Nap
/// `NSCache` purges (eliminating the 5–10 minute blank-photo reload bug while enforcing strict byte & count caps).
private final class DeterministicBitmapLRU: @unchecked Sendable {
    private final class Node {
        let key: String
        var image: NSImage
        var cost: Int
        var prev: Node?
        var next: Node?

        init(key: String, image: NSImage, cost: Int) {
            self.key = key
            self.image = image
            self.cost = cost
        }
    }

    private struct Storage {
        var map: [String: Node] = [:]
        var head: Node?
        var tail: Node?
        var totalCost: Int = 0
    }

    private let maxCostBytes: Int
    private let maxCount: Int
    private let lock = OSAllocatedUnfairLock(uncheckedState: Storage())

    init(maxCostBytes: Int, maxCount: Int) {
        self.maxCostBytes = maxCostBytes
        self.maxCount = maxCount
    }

    func object(forKey key: String) -> NSImage? {
        lock.withLock { state in
            guard let node = state.map[key] else { return nil }
            if state.head !== node {
                detach(node, in: &state)
                insertAtHead(node, in: &state)
            }
            return node.image
        }
    }


}
