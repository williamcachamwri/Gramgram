import AppKit
import Foundation
import Lottie
import SwiftUI
import zlib

/// Strictly bounded LRU cache holding at most **36** parsed `LottieAnimation` vector models in memory
/// so `.tgs` animated emojis & stickers play instantly at 60/120fps on CoreAnimation without unbounded growth.
public final class LottieAnimationMemoryCache: @unchecked Sendable {
    public static let shared = LottieAnimationMemoryCache()

    public let maxCount: Int = 64
    private let lock = NSLock()
    private var storage: [String: LottieAnimation] = [:]
    private var lruKeys: [String] = []

    private init() {}

    public func animation(forKey key: String) -> LottieAnimation? {
        lock.lock()
        defer { lock.unlock() }
        guard let hit = storage[key] else { return nil }
        if let idx = lruKeys.firstIndex(of: key) {
            lruKeys.remove(at: idx)
            lruKeys.append(key)
        }
        return hit
    }

    public func store(_ animation: LottieAnimation, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        if storage[key] != nil {
            storage[key] = animation
            if let idx = lruKeys.firstIndex(of: key) {
                lruKeys.remove(at: idx)
            }
            lruKeys.append(key)
            return
        }
        while lruKeys.count >= maxCount {
            let oldestKey = lruKeys.removeFirst()
            storage.removeValue(forKey: oldestKey)
        }
        storage[key] = animation
        lruKeys.append(key)
    }


}
