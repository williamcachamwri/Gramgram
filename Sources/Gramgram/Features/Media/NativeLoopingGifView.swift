import AppKit
import AVFoundation
import CryptoKit
import ImageIO
import SwiftUI

/// Global LRU pool capping active concurrent `AVQueuePlayer` + `AVPlayerLooper` instances across the entire
/// process to **4** (matching `tdesktop`'s `Media::Clip::Manager`), automatically suspending older visible
/// animations to their static Frame-0 poster so IOSurfaces and Mach ports never accumulate.
@MainActor
public final class MediaPlayerPool {
    public static let shared = MediaPlayerPool()

    public let maxConcurrentPlayers: Int = 4

    fileprivate struct Lease {
        let id: ObjectIdentifier
        weak var host: LoopingAnimationHostNSView?
    }

    private var activeLeases: [Lease] = []

    private init() {}

    public var activePlayerCount: Int {
        pruneDeallocated()
        return activeLeases.count
    }

    fileprivate func acquireLease(for host: LoopingAnimationHostNSView) {
        pruneDeallocated()
        let targetID = ObjectIdentifier(host)
        if let existingIdx = activeLeases.firstIndex(where: { $0.id == targetID }) {
            let entry = activeLeases.remove(at: existingIdx)
            activeLeases.append(entry)
            return
        }

        while activeLeases.count >= maxConcurrentPlayers {
            let oldest = activeLeases.removeFirst()
            oldest.host?.suspendFromPoolEviction()
        }

        activeLeases.append(Lease(id: targetID, host: host))
    }


}
