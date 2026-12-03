import AppKit
import AVFoundation
import QuartzCore
import SwiftUI

/// Pre-warmed native macOS `Messages.app` sound effects engine (`SentMessage.caf`, `ReceivedMessage.caf`,
/// `acknowledgment_sent.caf`) loaded from `/System/Applications/Messages.app` + CoreAudio/ToneLibrary system bundles.
@MainActor
public final class MessagesSoundEffectsPlayer {
    public static let shared = MessagesSoundEffectsPlayer()

    private static let sentURL = URL(
        fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/SentMessage.caf"
    )
    private static let receivedURL = URL(
        fileURLWithPath: "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/AlertTones/ReceivedMessage.caf"
    )
    private static let tapbackURL = URL(
        fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/acknowledgment_sent.caf"
    )

    private var sentData: Data?
    private var receivedData: Data?
    private var tapbackData: Data?
    private var sentPlayers: [AVAudioPlayer] = []
    private var sentPoolCursor: Int = 0
    private var receivedPlayer: AVAudioPlayer?
    private var tapbackPlayer: AVAudioPlayer?
    private var didWarmUp = false

    private var lastSentPlayTime: CFTimeInterval = 0
    private var lastReceivedPlayTime: CFTimeInterval = 0
    private var lastTapbackPlayTime: CFTimeInterval = 0

    private init() {
        warmUpIfNeeded()
    }

    public func warmUpIfNeeded() {
        guard !didWarmUp else { return }
        didWarmUp = true

        // Load once (~290 KB total from /System/Library) so even the very first send at 0.0s after launch plays cleanly.
        let sData = try? Data(contentsOf: Self.sentURL)
        let rData = try? Data(contentsOf: Self.receivedURL)
        let tData = try? Data(contentsOf: Self.tapbackURL)
        self.sentData = sData
        self.receivedData = rData
        self.tapbackData = tData

        if let sData {
            // 6-voice polyphonic pool so rapid-fire spam sends overlap cleanly and NEVER stall CoreAudio output.
            for _ in 0..<6 {
                if let p = try? AVAudioPlayer(data: sData) {
                    p.volume = 0.58
                    p.prepareToPlay()
                    sentPlayers.append(p)
                }
            }
        }
        if let rData, let rp = try? AVAudioPlayer(data: rData) {
            rp.volume = 0.38
            rp.prepareToPlay()
            receivedPlayer = rp
        }
        if let tData, let tp = try? AVAudioPlayer(data: tData) {
            tp.volume = 0.45
            tp.prepareToPlay()
            tapbackPlayer = tp
        }
    }

    public func playSent(enabled: Bool) {
        guard enabled,
              !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled
        else { return }
        warmUpIfNeeded()
        let now = CACurrentMediaTime()
        guard now - lastSentPlayTime >= 0.14 else { return }
        lastSentPlayTime = now

        if !sentPlayers.isEmpty {
            let idx = sentPoolCursor % sentPlayers.count
            sentPoolCursor &+= 1
            let player = sentPlayers[idx]
            if player.isPlaying {
                player.stop()
            }
            player.currentTime = 0
            if player.play() {
                return
            }
            // Recover automatically if CoreAudio invalidated the voice after sleep/device switch
            if let sData = sentData, let fresh = try? AVAudioPlayer(data: sData) {
                fresh.volume = 0.58
                fresh.prepareToPlay()
                sentPlayers[idx] = fresh
                _ = fresh.play()
                return
            }
        }
        NSSound(contentsOf: Self.sentURL, byReference: true)?.play()
    }

    public func playReceived(enabled: Bool) {
        guard enabled,
              NSApplication.shared.isActive,
              !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled
        else { return }
        warmUpIfNeeded()
        let now = CACurrentMediaTime()
        guard now - lastReceivedPlayTime >= 0.65 else { return }
        lastReceivedPlayTime = now
        if let receivedPlayer {
            if receivedPlayer.isPlaying {
                receivedPlayer.stop()
            }
            receivedPlayer.currentTime = 0
            if receivedPlayer.play() {
                return
            }
        }
        NSSound(contentsOf: Self.receivedURL, byReference: true)?.play()
    }

    public func playTapback(enabled: Bool) {
        guard enabled,
              !AppWindowScreenshotExporter.isCaptureEnvironmentEnabled
        else { return }
        warmUpIfNeeded()
        let now = CACurrentMediaTime()
        guard now - lastTapbackPlayTime >= 0.18 else { return }
        lastTapbackPlayTime = now
        if let tapbackPlayer {
            if tapbackPlayer.isPlaying {
                tapbackPlayer.stop()
            }
            tapbackPlayer.currentTime = 0
            if tapbackPlayer.play() {
                return
            }
        }
        NSSound(contentsOf: Self.tapbackURL, byReference: true)?.play()
    }
}

/// Zero-`@Observable`-churn 120Hz entrance choreography coordinator combining.
@MainActor
public final class MessageEntranceCoordinator {
    public enum EntranceProfile: Equatable, Sendable {
        /// Single outgoing send: full diagonal composer throw (`offset(-16, 28)`, `scale(0.80, 0.74)`, `rot(1.4°)`).
        case outgoingThrow(staggerDelay: Double)
        /// Rapid-fire consecutive outgoing sends (`<= 0.36s` apart): crisp high-velocity 120Hz snap (`offset(-8,
        /// 16)`, `scale(0.88, 0.85)`).
        case outgoingRapidBurst(staggerDelay: Double)
        /// Incoming 1.3 message arrival while pinned at bottom: organic sender-lane bloom (`offset(-9, 20)`,
        /// `scale(0.83, 0.79)`).
        case incomingBloom(staggerDelay: Double, isBurst: Bool)
    }

    private struct Ticket {
        let profile: EntranceProfile
        let issuedAt: CFTimeInterval
    }

    public static let shared = MessageEntranceCoordinator()

    private var ticketsByKey: [Int64: Ticket] = [:]
    private var ticketInsertionOrder: [Int64] = []
    private var consumedIdentities: Set<Int64> = []
    private var consumedInsertionOrder: [Int64] = []
    private var recentOutgoingTimes: [CFTimeInterval] = []
    private var recentIncomingTimes: [CFTimeInterval] = []

    private init() {}

    /// Issues an outgoing entrance ticket keyed by `renderIdentity` (and optional `aliasId`). Idempotent: if
    /// `renderIdentity` has already animated (e.g. optimistic `-1000` confirmed by TDLib), it is NEVER re-armed.
    public func registerOutgoingSend(
        renderIdentity: Int64,
        aliasId: Int64? = nil,
        staggerIndex: Int = 0,
        batchSize: Int = 1,
        soundEnabled: Bool
    ) {
        guard renderIdentity != 0 else { return }
        if consumedIdentities.contains(renderIdentity) || ticketsByKey[renderIdentity] != nil {
            if let aliasId, aliasId != 0, aliasId != renderIdentity {
                markConsumed(aliasId)
            }
            return
        }

        // In large multi-message outgoing batches (e.g.
        if batchSize > 3 && staggerIndex < (batchSize - 3) {
            markConsumed(renderIdentity)
            if let aliasId, aliasId != 0 { markConsumed(aliasId) }
            return
        }

        let now = CACurrentMediaTime()
        let deltaSinceLast = recentOutgoingTimes.last.map { now - $0 } ?? .infinity
        recentOutgoingTimes.removeAll { now - $0 > 0.28 }
        // Switch to rapid-burst mode ONLY while actively spamming (< 0.25s between sends); the instant the user pauses >=.
        let isRapidFire = (deltaSinceLast < 0.25) || batchSize > 1
        recentOutgoingTimes.append(now)

        let effectiveIdx = batchSize > 3 ? (staggerIndex - (batchSize - 3)) : staggerIndex
        let delay = min(0.06, Double(max(0, effectiveIdx)) * 0.022)
        let profile: EntranceProfile = isRapidFire
            ? .outgoingRapidBurst(staggerDelay: delay)
            : .outgoingThrow(staggerDelay: delay)

        storeTicket(Ticket(profile: profile, issuedAt: now), for: renderIdentity)
        if let aliasId, aliasId != 0, aliasId != renderIdentity {
            storeTicket(Ticket(profile: profile, issuedAt: now), for: aliasId)
        }

        if staggerIndex == 0 {
            MessagesSoundEffectsPlayer.shared.playSent(enabled: soundEnabled)
        }
    }

    /// Registers a coalesced batch of newly received messages in the active conversation. Automatically during
    /// disables per-row animations supergroup floods (`>= 4` messages in batch or `> 5` within `300ms`) so 100+ simultaneous me.
    public func registerIncomingBatch(
        items: [(renderIdentity: Int64, messageId: Int64)],
        soundEnabled: Bool,
        isNearBottom: Bool,
        isLiveScrolling: Bool
    ) {
        guard !items.isEmpty else { return }
        let now = CACurrentMediaTime()
        recentIncomingTimes.removeAll { now - $0 > 0.30 }
        let rollingCount = recentIncomingTimes.count + items.count
        for _ in items {
            recentIncomingTimes.append(now)
        }
        if recentIncomingTimes.count > 32 {
            recentIncomingTimes.removeFirst(recentIncomingTimes.count - 32)
        }

        // Flood / offscreen / live-scroll guard: zero per-bubble animations during heavy supergroup bursts.
        guard !isLiveScrolling,
              isNearBottom,
              items.count <= 3,
              rollingCount <= 5
        else {
            for entry in items {
                markConsumed(entry.renderIdentity)
                markConsumed(entry.messageId)
            }
            return
        }

        let isBurst = items.count > 1 || rollingCount > 1
        for (idx, entry) in items.enumerated() {
            guard !consumedIdentities.contains(entry.renderIdentity) else { continue }
            let delay = min(0.056, Double(idx) * 0.026)
            let ticket = Ticket(profile: .incomingBloom(staggerDelay: delay, isBurst: isBurst), issuedAt: now)
            storeTicket(ticket, for: entry.renderIdentity)
            if entry.messageId != entry.renderIdentity {
                storeTicket(ticket, for: entry.messageId)
            }
        }

        MessagesSoundEffectsPlayer.shared.playReceived(enabled: soundEnabled)
    }

    /// Non-destructively peeks at a fresh entrance ticket (`age <= 0.45s`) so SwiftUI struct initializations
    /// before `LazyVStack` mount never prematurely consume the ticket.
    public func peekTicketIfFresh(renderIdentity: Int64, fallbackMessageId: Int64) -> EntranceProfile? {
        if consumedIdentities.contains(renderIdentity) || consumedIdentities.contains(fallbackMessageId) {
            return nil
        }
        let now = CACurrentMediaTime()
        guard let hit = ticketsByKey[renderIdentity] ?? ticketsByKey[fallbackMessageId],
              now - hit.issuedAt <= 0.45
        else {
            return nil
        }
        return hit.profile
    }

    /// Atomically consumes a fresh entrance ticket (`age <= 0.45s`) once `MessageBubbleRowView` actually in
    /// mounts `.onAppear`.
    public func consumeTicketIfFresh(renderIdentity: Int64, fallbackMessageId: Int64) -> EntranceProfile? {
        if consumedIdentities.contains(renderIdentity) || consumedIdentities.contains(fallbackMessageId) {
            ticketsByKey.removeValue(forKey: renderIdentity)
            ticketsByKey.removeValue(forKey: fallbackMessageId)
            return nil
        }
        let now = CACurrentMediaTime()
        let hit = ticketsByKey[renderIdentity] ?? ticketsByKey[fallbackMessageId]
        ticketsByKey.removeValue(forKey: renderIdentity)
        ticketsByKey.removeValue(forKey: fallbackMessageId)
        markConsumed(renderIdentity)
        if fallbackMessageId != renderIdentity {
            markConsumed(fallbackMessageId)
        }
        guard let hit, now - hit.issuedAt <= 0.45 else {
            return nil
        }
        return hit.profile
    }

    private func storeTicket(_ ticket: Ticket, for key: Int64) {
        guard key != 0 else { return }
        if ticketsByKey[key] == nil {
            ticketInsertionOrder.append(key)
            if ticketInsertionOrder.count > 256 {
                let oldest = ticketInsertionOrder.removeFirst()
                ticketsByKey.removeValue(forKey: oldest)
            }
        }
        ticketsByKey[key] = ticket
    }

    private func markConsumed(_ id: Int64) {
        guard id != 0 else { return }
        if consumedIdentities.insert(id).inserted {
            consumedInsertionOrder.append(id)
            if consumedInsertionOrder.count > 512 {
                let evicted = consumedInsertionOrder.removeFirst()
                consumedIdentities.remove(evicted)
            }
        }
    }
}

/// Apple Messages + `GetStream/SwiftUIMessagesUIClone` + Telegram Desktop 120fps message entrance and GPU
/// slow-drifting dust-particle disintegration ("Thu hồi / Xoá tin nhắn") effects.
public enum TelegramMessageEffects {
    public static let disintegrationDuration: TimeInterval = 0.80
}

// MARK: - Apple `Messages.app` (`CKThrowAnimationManager`) 120Hz Fluid Bubble Flight Modifier

struct TelegramOutgoingSendEntranceModifier: ViewModifier {
    let renderIdentity: Int64
    let fallbackMessageId: Int64
    let isOutgoing: Bool

    @State private var activeProfile: MessageEntranceCoordinator.EntranceProfile?
    @State private var xSettled: Bool
    @State private var yAndScaleSettled: Bool
    @State private var opacitySettled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @MainActor
    init(renderIdentity: Int64, fallbackMessageId: Int64, isOutgoing: Bool) {
        self.renderIdentity = renderIdentity
        self.fallbackMessageId = fallbackMessageId
        self.isOutgoing = isOutgoing
        let peeked = MessageEntranceCoordinator.shared.peekTicketIfFresh(
            renderIdentity: renderIdentity,
            fallbackMessageId: fallbackMessageId
        )
        self._activeProfile = State(initialValue: peeked)
        let startsSettled = (peeked == nil)
        self._xSettled = State(initialValue: startsSettled)
        self._yAndScaleSettled = State(initialValue: startsSettled)
        self._opacitySettled = State(initialValue: startsSettled)
    }

    func body(content: Content) -> some View {
        // CRITICAL SWIFTUI ANIMATION INVARIANT: NEVER branch `if settled { content } else { content.scaleEffect(.)
        let geom = initialGeometry(for: activeProfile)
        let bypassMotion = reduceMotion

        content
            .scaleEffect(
                x: (yAndScaleSettled || bypassMotion) ? 1.0 : geom.scaleX,
                y: (yAndScaleSettled || bypassMotion) ? 1.0 : geom.scaleY,
                anchor: isOutgoing ? .bottomTrailing : .bottomLeading
            )
            .offset(
                x: (xSettled || bypassMotion) ? 0.0 : geom.offsetX,
                y: (yAndScaleSettled || bypassMotion) ? 0.0 : geom.offsetY
            )
            .opacity((opacitySettled || bypassMotion) ? 1.0 : geom.initialOpacity)
            .onAppear {
                guard !yAndScaleSettled else { return }
                let consumed = MessageEntranceCoordinator.shared.consumeTicketIfFresh(
                    renderIdentity: renderIdentity,
                    fallbackMessageId: fallbackMessageId
                )
                if activeProfile == nil, let consumed {
                    activeProfile = consumed
                }
                if reduceMotion {
                    xSettled = true
                    yAndScaleSettled = true
                    opacitySettled = true
                    return
                }
                let profile = activeProfile ?? consumed
                let delay = staggerDelay(for: profile)
                // Apple `Messages.app` (`CKThrowAnimationManager`): Full diagonal composer-to-bubble curved flight on normal sends.
                withAnimation(.easeOut(duration: 0.065).delay(delay)) {
                    opacitySettled = true
                }
                withAnimation(horizontalSpring(for: profile).delay(delay)) {
                    xSettled = true
                }
                withAnimation(verticalAndMorphSpring(for: profile).delay(delay)) {
                    yAndScaleSettled = true
                }
            }
    }

    private func staggerDelay(for profile: MessageEntranceCoordinator.EntranceProfile?) -> Double {
        switch profile {
        case .outgoingThrow(let d), .outgoingRapidBurst(let d), .incomingBloom(let d, _):
            d
        case nil:
            0
        }
    }

    private func horizontalSpring(for profile: MessageEntranceCoordinator.EntranceProfile?) -> Animation {
        switch profile {
        case .outgoingThrow:
            .spring(duration: 0.34, bounce: 0.0)
        case .outgoingRapidBurst:
            .spring(duration: 0.22, bounce: 0.0)
        case .incomingBloom(_, let isBurst):
            .spring(duration: isBurst ? 0.22 : 0.30, bounce: 0.0)
        case nil:
            .spring(duration: 0.22, bounce: 0.0)
        }
    }

    private func verticalAndMorphSpring(for profile: MessageEntranceCoordinator.EntranceProfile?) -> Animation {
        switch profile {
        case .outgoingThrow:
            .spring(response: 0.40, dampingFraction: 0.86, blendDuration: 0.10)
        case .outgoingRapidBurst:
            .spring(duration: 0.25, bounce: 0.0)
        case .incomingBloom(_, let isBurst):
            isBurst
                ? .spring(duration: 0.24, bounce: 0.0)
                : .spring(response: 0.36, dampingFraction: 0.86, blendDuration: 0.10)
        case nil:
            .spring(duration: 0.22, bounce: 0.0)
        }
    }

    private func initialGeometry(for profile: MessageEntranceCoordinator.EntranceProfile?) -> (
        scaleX: CGFloat,
        scaleY: CGFloat,
        offsetX: CGFloat,
        offsetY: CGFloat,
        initialOpacity: Double
    ) {
        switch profile {
        case .outgoingThrow:
            // Full Apple `Messages.app` (`CKThrowAnimationManager`) curved throw from the Composer Input Field into the right lane.
            return (0.85, 0.73, -58, 36, 0.20)
        case .outgoingRapidBurst:
            // High-cadence spam mode (< 0.25s apart): compact, ultra-crisp 120Hz snap
            return (0.92, 0.85, -18, 18, 0.35)
        case .incomingBloom(_, let isBurst):
            return isBurst
                ? (0.92, 0.87, -8, 14, 0.28)
                : (0.85, 0.78, -14, 24, 0.18)
        case nil:
            return (1.0, 1.0, 0, 0, 1.0)
        }
    }
}

// MARK: - Telegram Particle Disintegration (Vaporize) Delete / Unsend Effect

/// Custom layout that smoothly shrinks a disintegrating row's layout height (`heightFactor: 1.0 -> 0.0`)
/// at 120fps while placing the subview at its full natural height so floating dust particles never squish vertically.
private struct DisintegratingRowCollapseLayout: Layout {
    var heightFactor: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let natural = first.sizeThatFits(proposal)
        let clamped = min(1.0, max(0.0, heightFactor))
        let collapsedH = (natural.height * clamped * 2.0).rounded() / 2.0
        return CGSize(width: natural.width, height: collapsedH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let natural = first.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        first.place(
            at: CGPoint(x: bounds.minX, y: bounds.maxY - natural.height),
            anchor: .topLeading,
            proposal: ProposedViewSize(natural)
        )
    }
}

struct TelegramParticleDisintegrationModifier: ViewModifier {
    let isDisintegrating: Bool
    let isOutgoing: Bool
    let seedId: Int64

    @State private var startedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if !isDisintegrating {
            content
        } else if reduceMotion {
            content
                .opacity(0.0)
                .animation(.easeOut(duration: 0.18), value: isDisintegrating)
        } else {
            TimelineView(.animation) { timeline in
                let origin = startedAt ?? timeline.date
                let elapsed = max(0, timeline.date.timeIntervalSince(origin))
                let rawProgress = min(1.0, elapsed / TelegramMessageEffects.disintegrationDuration)
                // Phase 1 (`0.00 . 0.44`): erosion wave dissolves the bubble into drifting dust particles
                let waveRaw = min(1.0, rawProgress / 0.44)
                let waveProgress = waveRaw * waveRaw * (3.0 - 2.0 * waveRaw)
                // Phase 2 (`0.38 . 0.96`): C2 quintic smootherstep collapses the vacated row height smoothly to 0pt
                let collapseRaw = min(1.0, max(0.0, (rawProgress - 0.38) / 0.58))
                let collapseSmooth = collapseRaw * collapseRaw * collapseRaw * (collapseRaw * (collapseRaw * 6.0 - 15.0) + 10.0)
                let heightFactor = CGFloat(1.0 - collapseSmooth)

                DisintegratingRowCollapseLayout(heightFactor: heightFactor) {
                    content
                        .scaleEffect(
                            1.0 - CGFloat(waveProgress) * 0.025,
                            anchor: isOutgoing ? .trailing : .leading
                        )
                        .mask {
                            GeometryReader { geo in
                                let w = max(1, geo.size.width)
                                let h = max(1, geo.size.height)
                                let band: CGFloat = min(64, max(28, w * 0.24))
                                let cutX = CGFloat(waveProgress) * (w + band) - band
                                HStack(spacing: 0) {
                                    Color.clear
                                        .frame(width: max(0, min(w, cutX)))
                                    LinearGradient(
                                        colors: [.clear, .black.opacity(0.45), .black],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                    .frame(width: min(band, max(0, w - max(0, cutX))))
                                    Color.black
                                        .frame(maxWidth: .infinity)
                                }
                                .frame(width: w, height: h, alignment: .leading)
                            }
                        }
                        .opacity(1.0 - pow(waveProgress, 2.0) * 0.96)
                        .overlay {
                            TelegramDustCloudCanvas(
                                progress: rawProgress,
                                isOutgoing: isOutgoing,
                                isDark: colorScheme == .dark,
                                seed: UInt64(bitPattern: seedId)
                            )
                            .padding(-36)
                            .allowsHitTesting(false)
                        }
                }
            }
            .onAppear {
                if startedAt == nil {
                    startedAt = Date()
                }
            }
        }
    }
}

private struct TelegramDustCloudCanvas: View {
    let progress: Double
    let isOutgoing: Bool
    let isDark: Bool
    let seed: UInt64

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let padOuter: CGFloat = 36
            let bubbleW = size.width - padOuter * 2
            let bubbleH = size.height - padOuter * 2
            guard bubbleW > 4, bubbleH > 4, progress > 0.005 else { return }

            // Dense fine-grained Telegram `spoiler_mess` dust field (`34 × 15 = 510` micro-particles)
            let cols = 34
            let rows = 15
            let padX: CGFloat = 6
            let padY: CGFloat = 5
            let innerW = max(8, bubbleW - padX * 2)
            let innerH = max(8, bubbleH - padY * 2)

            let primaryColor: Color = if isOutgoing {
                Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0)
            } else if isDark {
                Color(white: 0.76)
            } else {
                Color(white: 0.50)
            }
            let midAccentColor: Color = if isOutgoing {
                Color(red: 95.0 / 255.0, green: 185.0 / 255.0, blue: 255.0 / 255.0)
            } else if isDark {
                Color(white: 0.88)
            } else {
                Color(white: 0.64)
            }
            let highlightColor: Color = isOutgoing
                ? Color.white.opacity(0.95)
                : (isDark ? Color.white.opacity(0.68) : Color.black.opacity(0.36))

            for r in 0..<rows {
                for c in 0..<cols {
                    let idx = UInt64(r * cols + c)
                    var h = seed &+ (idx &* 0x9E37_79B9_7F4A_7C15)
                    h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
                    h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
                    h = h ^ (h >> 31)

                    let jitterX = CGFloat(h & 0xFF) / 255.0
                    let jitterY = CGFloat((h >> 8) & 0xFF) / 255.0
                    let normX = (CGFloat(c) + jitterX) / CGFloat(cols)
                    let normY = (CGFloat(r) + jitterY) / CGFloat(rows)

                    // Ignite smoothly along the sweeping diagonal erosion wave (`0.0 . 0.46`)
                    let triggerAt = Double(normX) * 0.44 + Double(normY) * 0.04
                    guard progress > triggerAt else { continue }
                    let lifeSpan = 0.52 + Double((h >> 40) & 0xFF) / 255.0 * 0.06
                    let localT = min(1.0, (progress - triggerAt) / max(0.28, min(lifeSpan, 1.0 - triggerAt)))

                    // Slow, weightless deceleration (`easeOutCubic` + gentle sinusoidal air curl)
                    let decel = 1.0 - pow(1.0 - localT, 2.8)
                    let vxSeed = (Double((h >> 16) & 0xFFFF) / 65535.0) - 0.18
                    let vySeed = (Double((h >> 32) & 0xFFFF) / 65535.0) - 0.72
                    let curlPhase = Double((h >> 48) & 0xFF) / 255.0 * (.pi * 2.0)

                    let curlX = sin(localT * 4.2 + curlPhase) * 6.5 * localT
                    let curlY = cos(localT * 3.6 + curlPhase) * 4.5 * localT
                    let driftX = CGFloat(vxSeed * 46.0 * decel + curlX)
                    let driftY = CGFloat(vySeed * 42.0 * decel - localT * localT * 18.0 + curlY)

                    let x = padOuter + padX + normX * innerW + driftX
                    let y = padOuter + padY + normY * innerH + driftY

                    // Smooth bell-curve fade in -> lingering float -> silky exponential fade out
                    let fadeIn = min(1.0, localT / 0.14)
                    let fadeOut = pow(max(0.0, 1.0 - localT), 1.65)
                    let twinkle = 0.82 + 0.18 * sin(localT * 11.0 + curlPhase)
                    let alpha = fadeIn * fadeOut * twinkle
                    guard alpha > 0.015 else { continue }

                    let sizeBucket = (h >> 56) & 7
                    let baseRadius: CGFloat = switch sizeBucket {
                    case 0: 1.95
                    case 1, 2: 1.45
                    case 3, 4, 5: 1.12
                    default: 0.85
                    }
                    let radius = max(0.45, baseRadius * CGFloat(1.0 - localT * 0.38))
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)

                    var particleCtx = context
                    particleCtx.opacity = alpha
                    let colorPick = (h >> 52) & 7
                    let tint: Color = switch colorPick {
                    case 0, 1: highlightColor
                    case 2, 3: midAccentColor
                    default: primaryColor
                    }
                    particleCtx.fill(Path(ellipseIn: rect), with: .color(tint))
                }
            }
        }
    }
}

extension View {
    func telegramOutgoingSendEntrance(
        renderIdentity: Int64,
        fallbackMessageId: Int64,
        isOutgoing: Bool
    ) -> some View {
        modifier(
            TelegramOutgoingSendEntranceModifier(
                renderIdentity: renderIdentity,
                fallbackMessageId: fallbackMessageId,
                isOutgoing: isOutgoing
            )
        )
    }

    func telegramParticleDisintegration(isDisintegrating: Bool, isOutgoing: Bool, seedId: Int64) -> some View {
        modifier(
            TelegramParticleDisintegrationModifier(
                isDisintegrating: isDisintegrating,
                isOutgoing: isOutgoing,
                seedId: seedId
            )
        )
    }
}
