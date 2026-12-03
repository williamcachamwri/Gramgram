import AppKit
import QuartzCore
import SwiftUI

/// `tdesktop`-exact AppKit `NSScrollView` + `CADisplayLink` (`NSView.displayLink`) coordinator porting
/// `HistoryWidget::animatedScrollToY` (`tdesktop/Telegram/SourceFiles/history/history_widget.cpp:1894-1976`).
struct ChatScrollCoordinatorRepresentable: NSViewRepresentable {
    let store: GramgramStore
    let chatId: Int64
    let topicId: Int64?
    let chatScrollGeneration: Int
    let historyPrependGeneration: Int
    let outgoingSendScrollTrigger: Int
    let highlightedMessageId: Int64?
    let isInitialHistorySettled: Bool
    let canLoadOlderMessages: Bool
    let isLoadingOlderMessages: Bool
    let messageCount: Int
    let tailMessageId: Int64?
    let tailMessageIsOutgoing: Bool
    let explicitBottomTrigger: Int
    let onNearBottomChanged: @MainActor (Bool) -> Void
    let onLiveScrollStateChanged: @MainActor (Bool) -> Void
    let onLoadOlderMessages: @MainActor () async -> Int

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> ScrollHookProbeView {
        let probe = ScrollHookProbeView()
        probe.coordinator = context.coordinator
        return probe
    }

    func updateNSView(_ nsView: ScrollHookProbeView, context: Context) {
        nsView.coordinator = context.coordinator
        context.coordinator.applyUpdate(from: self, probeView: nsView)
    }

    static func dismantleNSView(_ nsView: ScrollHookProbeView, coordinator: Coordinator) {
        coordinator.teardownAll()
        nsView.coordinator = nil
    }

    // MARK: - Zero-Size AppKit Probe View

    final class ScrollHookProbeView: NSView {
        weak var coordinator: Coordinator?

        override var acceptsFirstResponder: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            coordinator?.attachIfNeeded(from: self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.attachIfNeeded(from: self)
        }
    }

    // MARK: - AppKit + CADisplayLink Scroll Coordinator

    @MainActor
    final class Coordinator: NSObject {
        private struct PrependAnchor {
            let chatId: Int64
            let prevDistFromBottom: CGFloat
            let prevOriginY: CGFloat
            let prevDocHeight: CGFloat
            let armedAt: CFAbsoluteTime
        }

        private static var savedDistFromBottomByChatKey: [String: CGFloat] = [:]

        private static func chatKey(chatId: Int64, topicId: Int64?) -> String {
            "\(chatId):\(topicId ?? 0)"
        }

        var parent: ChatScrollCoordinatorRepresentable
        private weak var scrollView: NSScrollView?
        private weak var observedClipView: NSClipView?
        private weak var observedDocView: NSView?

        // Display-synced 120Hz velocity-preserving critically-damped oscillator flight state
        private var displayLink: CADisplayLink?
        private var lastAnimTickTime: CFTimeInterval = 0
        private var scrollVelocityPtPerSec: CGFloat = 0

        private var lastGeneration: Int
        private var lastHistoryPrependGeneration: Int
        private var lastOutgoingSendScrollTrigger: Int
        private var lastHighlightedMessageId: Int64?
        private var lastChatId: Int64
        private var lastTopicId: Int64?
        private var lastSettled: Bool
        private var lastTailMessageId: Int64?
        private var lastExplicitBottomTrigger: Int

        private var lastOriginY: CGFloat = 0
        private var lastObservedDocHeight: CGFloat = 0
        private var lockedDistFromBottom: CGFloat = 0
        private var lockedOriginY: CGFloat = 0
        private var isNearBottomReported = true
        private var isUserLiveScrolling = false
        private var isProgrammaticAnimating = false
        private var isRestoringBoundsInternally = false
        private var allowMidChatJumpUntil: CFAbsoluteTime = 0
        private var prependCompensationUntil: CFAbsoluteTime = 0
        private var recentBottomAppendUntil: CFAbsoluteTime = 0
        private var pendingSmoothBottomGlideUntil: CFAbsoluteTime = 0
        private var lastPaginationRequestAt: CFAbsoluteTime = 0
        private var lastPersistedAnchorUpdateAt: CFAbsoluteTime = 0
        private var pendingSavedRestoreDistFromBottom: CGFloat?
        private var suppressPersistenceUntilSettled = false
        private var keepPinnedDuringInitialHydration = true
        private var isFetchingOlder = false
        private var lastAttemptedHeadCount: Int = -1
        private var pendingPrependAnchor: PrependAnchor?

        init(parent: ChatScrollCoordinatorRepresentable) {
            self.parent = parent
            self.lastGeneration = parent.chatScrollGeneration
            self.lastHistoryPrependGeneration = parent.historyPrependGeneration
            self.lastOutgoingSendScrollTrigger = parent.outgoingSendScrollTrigger
            self.lastHighlightedMessageId = parent.highlightedMessageId
            self.lastChatId = parent.chatId
            self.lastTopicId = parent.topicId
            self.lastSettled = parent.isInitialHistorySettled
            self.lastTailMessageId = parent.tailMessageId
            self.lastExplicitBottomTrigger = parent.explicitBottomTrigger

            let initialKey = Self.chatKey(chatId: parent.chatId, topicId: parent.topicId)
            let diskAnchor = (parent.topicId == nil) ? parent.store.readingAnchorsByChatId[parent.chatId] : nil
            let initialSavedDist = Self.savedDistFromBottomByChatKey[initialKey]
                ?? diskAnchor.map { CGFloat($0.distFromBottom) }

            if parent.highlightedMessageId != nil {
                self.keepPinnedDuringInitialHydration = false
                self.isNearBottomReported = false
                self.suppressPersistenceUntilSettled = true
            } else if let savedDist = initialSavedDist, savedDist > 200 {
                Self.savedDistFromBottomByChatKey[initialKey] = savedDist
                self.pendingSavedRestoreDistFromBottom = savedDist
                self.lockedDistFromBottom = savedDist
                self.keepPinnedDuringInitialHydration = false
                self.isNearBottomReported = false
                self.suppressPersistenceUntilSettled = true
            }
            super.init()
        }

        func attachIfNeeded(from probe: NSView) {
            parent.store.willPrependActiveChatHistory = { [weak self] in
                self?.capturePrePrependAnchor()
            }
            guard let foundScrollView = findEnclosingScrollView(from: probe) else { return }
            if scrollView !== foundScrollView {
                teardownAll(persistBeforeTeardown: false)
                parent.store.willPrependActiveChatHistory = { [weak self] in
                    self?.capturePrePrependAnchor()
                }
                scrollView = foundScrollView
                setupObservers(for: foundScrollView)
                if pendingSavedRestoreDistFromBottom != nil {
                    reportNearBottomIfNeeded(false)
                    scheduleSavedPositionRestorePasses()
                } else if parent.highlightedMessageId != nil {
                    keepPinnedDuringInitialHydration = false
                } else {
                    lockedDistFromBottom = 0
                    scheduleTwoPassImmediateBottomSnap()
                }
            } else if observedDocView !== foundScrollView.documentView {
                rebindDocumentObserver(for: foundScrollView)
            }
        }

        func capturePrePrependAnchor() {
            guard let sv = scrollView, let doc = sv.documentView else { return }
            let g = computeGeometry(sv: sv, doc: doc)
            pendingPrependAnchor = PrependAnchor(
                chatId: parent.chatId,
                prevDistFromBottom: g.distFromBottom,
                prevOriginY: g.originY,
                prevDocHeight: g.docHeight,
                armedAt: CFAbsoluteTimeGetCurrent()
            )
        }

        private func findEnclosingScrollView(from view: NSView) -> NSScrollView? {
            var cursor: NSView? = view
            while let current = cursor {
                if let sv = current as? NSScrollView {
                    return sv
                }
                cursor = current.superview
            }
            return nil
        }

        private func setupObservers(for sv: NSScrollView) {
            let nc = NotificationCenter.default
            let clip = sv.contentView
            clip.postsBoundsChangedNotifications = true
            observedClipView = clip

            nc.addObserver(
                self,
                selector: #selector(clipBoundsDidChange(_:)),
                name: NSView.boundsDidChangeNotification,
                object: clip
            )
            nc.addObserver(
                self,
                selector: #selector(willStartLiveScroll(_:)),
                name: NSScrollView.willStartLiveScrollNotification,
                object: sv
            )
            nc.addObserver(
                self,
                selector: #selector(didEndLiveScroll(_:)),
                name: NSScrollView.didEndLiveScrollNotification,
                object: sv
            )

            rebindDocumentObserver(for: sv)
        }

        private func rebindDocumentObserver(for sv: NSScrollView) {
            let nc = NotificationCenter.default
            if let oldDoc = observedDocView {
                nc.removeObserver(self, name: NSView.frameDidChangeNotification, object: oldDoc)
            }
            if let doc = sv.documentView {
                doc.postsFrameChangedNotifications = true
                observedDocView = doc
                lastObservedDocHeight = doc.frame.height
                nc.addObserver(
                    self,
                    selector: #selector(documentFrameDidChange(_:)),
                    name: NSView.frameDidChangeNotification,
                    object: doc
                )
            }
        }

        func teardownAll(persistBeforeTeardown: Bool = true) {
            if persistBeforeTeardown {
                persistCurrentScrollOffsetImmediately()
            }
            cancelScrollAnimation()
            displayLink?.invalidate()
            displayLink = nil
            NotificationCenter.default.removeObserver(self)
        }

        private func persistCurrentScrollOffsetImmediately() {
            guard !suppressPersistenceUntilSettled,
                  pendingSavedRestoreDistFromBottom == nil
            else { return }
            let key = Self.chatKey(chatId: lastChatId, topicId: lastTopicId)
            var currentDist = lockedDistFromBottom
            var currentDocH = max(1, lastObservedDocHeight)
            if let sv = scrollView, let doc = sv.documentView {
                let g = computeGeometry(sv: sv, doc: doc)
                if g.docHeight > g.clipHeight + 20 {
                    currentDist = g.distFromBottom
                    currentDocH = g.docHeight
                }
            }
            if currentDist > 200 {
                Self.savedDistFromBottomByChatKey[key] = currentDist
                if lastTopicId == nil {
                    parent.store.updatePersistedReadingPosition(
                        chatId: lastChatId,
                        distFromBottom: currentDist,
                        docHeight: currentDocH
                    )
                }
            } else if currentDocH > 200 {
                Self.savedDistFromBottomByChatKey.removeValue(forKey: key)
                if lastTopicId == nil {
                    parent.store.updatePersistedReadingPosition(
                        chatId: lastChatId,
                        distFromBottom: 0,
                        docHeight: currentDocH
                    )
                }
            }
        }

        // MARK: - Unified Inset-Aware Scroll Geometry

        private func computeGeometry(sv: NSScrollView, doc: NSView) -> (
            originY: CGFloat,
            docHeight: CGFloat,
            clipHeight: CGFloat,
            maxBottomOriginY: CGFloat,
            distFromTop: CGFloat,
            distFromBottom: CGFloat
        ) {
            let clip = sv.contentView
            let originY = clip.bounds.origin.y
            let docHeight = doc.frame.height
            let clipHeight = max(1, clip.bounds.height)
            let topInset = sv.contentInsets.top
            let bottomInset = sv.contentInsets.bottom

            if doc.isFlipped {
                let minTopY = -topInset
                let maxBottomY = max(minTopY, docHeight + bottomInset - clipHeight)
                let distTop = max(0, originY - minTopY)
                let distBottom = max(0, maxBottomY - originY)
                return (originY, docHeight, clipHeight, maxBottomY, distTop, distBottom)
            } else {
                let maxBottomY = -bottomInset
                let maxTopY = max(maxBottomY, docHeight + topInset - clipHeight)
                let distBottom = max(0, originY - maxBottomY)
                let distTop = max(0, maxTopY - originY)
                return (originY, docHeight, clipHeight, maxBottomY, distTop, distBottom)
            }
        }

        private func originYForDistFromBottom(
            _ targetDistFromBottom: CGFloat,
            sv: NSScrollView,
            doc: NSView,
            maxBottomOriginY: CGFloat
        ) -> CGFloat {
            let topInset = sv.contentInsets.top
            if doc.isFlipped {
                let minTopY = -topInset
                return max(minTopY, maxBottomOriginY - targetDistFromBottom)
            } else {
                return maxBottomOriginY + targetDistFromBottom
            }
        }

        func applyUpdate(from next: ChatScrollCoordinatorRepresentable, probeView: NSView) {
            attachIfNeeded(from: probeView)
            let prev = self.parent
            self.parent = next

            // 0. Explicit jump to highlighted reply / pinned / search message
            if next.highlightedMessageId != lastHighlightedMessageId {
                lastHighlightedMessageId = next.highlightedMessageId
                if next.highlightedMessageId != nil {
                    cancelScrollAnimation()
                    pendingPrependAnchor = nil
                    pendingSavedRestoreDistFromBottom = nil
                    keepPinnedDuringInitialHydration = false
                    allowMidChatJumpUntil = CFAbsoluteTimeGetCurrent() + 1.4
                    if next.store.detachedSliceChatIds.contains(next.chatId) {
                        reportNearBottomIfNeeded(false)
                    }
                }
            }

            // 1. Chat switch or Forum Topic switch (saves & restores per-chat reading position — P1.8.)
            if next.chatScrollGeneration != lastGeneration
                || next.chatId != lastChatId
                || next.topicId != lastTopicId {
                // Persist previous chat's reading offset when user was reading older messages (both RAM & Disk Cache)
                let prevKey = Self.chatKey(chatId: lastChatId, topicId: lastTopicId)
                if !isNearBottomReported && lockedDistFromBottom > 240 {
                    Self.savedDistFromBottomByChatKey[prevKey] = lockedDistFromBottom
                    if lastTopicId == nil, let sv = scrollView, let doc = sv.documentView {
                        prev.store.updatePersistedReadingPosition(
                            chatId: lastChatId,
                            distFromBottom: lockedDistFromBottom,
                            docHeight: doc.frame.height
                        )
                    }
                } else {
                    Self.savedDistFromBottomByChatKey.removeValue(forKey: prevKey)
                    if lastTopicId == nil {
                        prev.store.updatePersistedReadingPosition(chatId: lastChatId, distFromBottom: 0, docHeight: 1)
                    }
                }

                cancelScrollAnimation()
                lastGeneration = next.chatScrollGeneration
                lastHistoryPrependGeneration = next.historyPrependGeneration
                lastOutgoingSendScrollTrigger = next.outgoingSendScrollTrigger
                lastExplicitBottomTrigger = next.explicitBottomTrigger
                lastChatId = next.chatId
                lastTopicId = next.topicId
                lastSettled = next.isInitialHistorySettled
                lastTailMessageId = next.tailMessageId
                if isUserLiveScrolling {
                    isUserLiveScrolling = false
                    reportLiveScrollState(false)
                }
                pendingPrependAnchor = nil
                prependCompensationUntil = 0
                recentBottomAppendUntil = 0
                isFetchingOlder = false
                lastAttemptedHeadCount = -1

                let nextKey = Self.chatKey(chatId: next.chatId, topicId: next.topicId)
                let diskAnchor = (next.topicId == nil) ? next.store.readingAnchorsByChatId[next.chatId] : nil
                let effectiveSavedDist = Self.savedDistFromBottomByChatKey[nextKey]
                    ?? diskAnchor.map { CGFloat($0.distFromBottom) }
                if next.highlightedMessageId == nil,
                   let savedDist = effectiveSavedDist,
                   savedDist > 200
                {
                    Self.savedDistFromBottomByChatKey[nextKey] = savedDist
                    pendingSavedRestoreDistFromBottom = savedDist
                    lockedDistFromBottom = savedDist
                    keepPinnedDuringInitialHydration = false
                    suppressPersistenceUntilSettled = true
                    reportNearBottomIfNeeded(false)
                    scheduleSavedPositionRestorePasses()
                } else {
                    pendingSavedRestoreDistFromBottom = nil
                    suppressPersistenceUntilSettled = false
                    lockedDistFromBottom = 0
                    keepPinnedDuringInitialHydration = true
                    reportNearBottomIfNeeded(true)
                    scheduleTwoPassImmediateBottomSnap()
                }
                return
            }

            // 2. Outgoing message send (`outgoingSendScrollTrigger`) or `[⌄]` Back-to-Latest (`explicitBottomTrigger`)
            if next.outgoingSendScrollTrigger != lastOutgoingSendScrollTrigger
                || next.explicitBottomTrigger != lastExplicitBottomTrigger {
                lastOutgoingSendScrollTrigger = next.outgoingSendScrollTrigger
                lastExplicitBottomTrigger = next.explicitBottomTrigger
                lastHistoryPrependGeneration = next.historyPrependGeneration
                lastTailMessageId = next.tailMessageId
                pendingPrependAnchor = nil
                prependCompensationUntil = 0
                pendingSavedRestoreDistFromBottom = nil
                suppressPersistenceUntilSettled = false
                Self.savedDistFromBottomByChatKey.removeValue(forKey: Self.chatKey(chatId: next.chatId, topicId: next.topicId))
                if next.topicId == nil {
                    next.store.updatePersistedReadingPosition(chatId: next.chatId, distFromBottom: 0, docHeight: 1)
                }
                keepPinnedDuringInitialHydration = false
                lockedDistFromBottom = 0
                pendingSmoothBottomGlideUntil = CFAbsoluteTimeGetCurrent() + 0.55
                reportNearBottomIfNeeded(true)

                // Start 120Hz CADisplayLink glide immediately if layout already updated, otherwise keep.
                if let sv = scrollView, let doc = sv.documentView, computeGeometry(sv: sv, doc: doc).distFromBottom > 1.0 {
                    pendingSmoothBottomGlideUntil = 0
                    animatedScrollToBottomTDesktop()
                } else {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, let sv = self.scrollView, let doc = sv.documentView else { return }
                        if self.computeGeometry(sv: sv, doc: doc).distFromBottom > 1.0 {
                            self.pendingSmoothBottomGlideUntil = 0
                            self.animatedScrollToBottomTDesktop()
                        }
                    }
                }
                return
            }

            // 3. Upward history prepend committed (`historyPrependGeneration` increments ONLY when `addedCount > 0`)
            if next.historyPrependGeneration != lastHistoryPrependGeneration {
                lastHistoryPrependGeneration = next.historyPrependGeneration
                prependCompensationUntil = CFAbsoluteTimeGetCurrent() + 0.12
                if let sv = scrollView, let doc = sv.documentView {
                    _ = compensateDocHeightChangeIfNeeded(sv: sv, doc: doc)
                }
            }

            // 4. Initial history settled transition
            if !lastSettled && next.isInitialHistorySettled {
                lastSettled = true
                lastTailMessageId = next.tailMessageId
                if pendingSavedRestoreDistFromBottom != nil && !isUserLiveScrolling {
                    scheduleSavedPositionRestorePasses(markSettledAfterPass: true)
                } else if keepPinnedDuringInitialHydration && !isUserLiveScrolling {
                    lockedDistFromBottom = 0
                    scheduleTwoPassImmediateBottomSnap()
                } else {
                    suppressPersistenceUntilSettled = false
                }
                return
            }
            lastSettled = next.isInitialHistorySettled

            // 5. New incoming tail message arrived
            if let newTailId = next.tailMessageId {
                let prevTail = lastTailMessageId
                lastTailMessageId = newTailId
                if next.isInitialHistorySettled,
                   let prevTail,
                   newTailId != prevTail,
                   prev.messageCount <= next.messageCount {
                    let shouldFollow = (isNearBottomReported && !isUserLiveScrolling && CFAbsoluteTimeGetCurrent() >= prependCompensationUntil)
                        || next.tailMessageIsOutgoing
                    if shouldFollow {
                        lockedDistFromBottom = 0
                        pendingSmoothBottomGlideUntil = CFAbsoluteTimeGetCurrent() + 0.55
                        if let sv = scrollView, let doc = sv.documentView, computeGeometry(sv: sv, doc: doc).distFromBottom > 1.0 {
                            pendingSmoothBottomGlideUntil = 0
                            animatedScrollToBottomTDesktop()
                        } else {
                            DispatchQueue.main.async { [weak self] in
                                guard let self, let sv = self.scrollView, let doc = self.scrollView?.documentView else { return }
                                if self.computeGeometry(sv: sv, doc: doc).distFromBottom > 1.0 {
                                    self.pendingSmoothBottomGlideUntil = 0
                                    self.animatedScrollToBottomTDesktop()
                                }
                            }
                        }
                    } else {
                        // User is reading older messages above: mark bottom growth so `originY` stays 100% still.
                        recentBottomAppendUntil = CFAbsoluteTimeGetCurrent() + 0.45
                    }
                }
            }
        }

        // MARK: - 120Hz Velocity-Continuous Critically-Damped Spring Scroll (`Apple ProMotion + tdesktop`)

        func animatedScrollToBottomTDesktop() {
            guard let sv = scrollView, let doc = sv.documentView else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                scrollToBottomImmediate()
                return
            }

            var g = computeGeometry(sv: sv, doc: doc)
            lockedDistFromBottom = 0
            reportNearBottomIfNeeded(true)

            // Already within 1.0pt of bottom and stationary: snap cleanly without spinning up CADisplayLink
            if g.distFromBottom <= 1.0 && abs(scrollVelocityPtPerSec) < 8.0 {
                cancelScrollAnimation()
                applyImmediateBoundsOriginY(g.maxBottomOriginY, in: sv, doc: doc, updateLockedDist: false)
                return
            }

            // Exact `tdesktop` viewport cap (`const auto max = _scroll->height`): Never animate across thousands of pixels of.
            let maxAnimatedDistance = max(260, g.clipHeight * 0.90)
            if g.distFromBottom > maxAnimatedDistance {
                let preJumpY = originYForDistFromBottom(
                    maxAnimatedDistance,
                    sv: sv,
                    doc: doc,
                    maxBottomOriginY: g.maxBottomOriginY
                )
                applyImmediateBoundsOriginY(preJumpY, in: sv, doc: doc, updateLockedDist: false)
                g = computeGeometry(sv: sv, doc: doc)
            }

            // CRITICAL FOR RAPID-FIRE BURSTS: If `isProgrammaticAnimating` is ALREADY active, DO NOT reset.
            if !isProgrammaticAnimating {
                lastAnimTickTime = CACurrentMediaTime()
                // Crisp Frame-1 velocity synchronized with `CKThrowAnimationManager` (`0.32s` critically-damped curve)
                scrollVelocityPtPerSec = min(320, max(64, g.distFromBottom * 2.1))
                isProgrammaticAnimating = true
            }

            if displayLink == nil {
                let link = sv.displayLink(target: self, selector: #selector(stepScrollAnimation(_:)))
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
            displayLink?.isPaused = false
        }

        @objc private func stepScrollAnimation(_ link: CADisplayLink) {
            guard isProgrammaticAnimating,
                  !isUserLiveScrolling,
                  let sv = scrollView,
                  let doc = sv.documentView
            else {
                cancelScrollAnimation()
                return
            }

            let now = CACurrentMediaTime()
            let dt = min(1.0 / 30.0, max(1.0 / 240.0, now - lastAnimTickTime))
            lastAnimTickTime = now

            let g = computeGeometry(sv: sv, doc: doc)
            let x0 = Double(max(0, g.distFromBottom))
            // `v0` is velocity of `x` (`dx/dt`), negative because `distFromBottom` shrinks toward `0`
            let v0 = -Double(scrollVelocityPtPerSec)

            // Exact closed-form critically-damped harmonic oscillator (`zeta = 1.0`, `omega = 20.5 rad/s` -> ~0.31s silky.
            let omega = 20.5
            let expTerm = exp(-omega * dt)
            let c2 = v0 + omega * x0
            let nextDist = max(0.0, (x0 + c2 * dt) * expTerm)
            let nextDxDt = (v0 - omega * c2 * dt) * expTerm
            scrollVelocityPtPerSec = CGFloat(max(0.0, -nextDxDt))

            if nextDist <= 0.45 && scrollVelocityPtPerSec < 12.0 {
                applyImmediateBoundsOriginY(g.maxBottomOriginY, in: sv, doc: doc, updateLockedDist: false)
                lockedDistFromBottom = 0
                cancelScrollAnimation()
                return
            }

            let nextY = originYForDistFromBottom(
                CGFloat(nextDist),
                sv: sv,
                doc: doc,
                maxBottomOriginY: g.maxBottomOriginY
            )
            applyImmediateBoundsOriginY(nextY, in: sv, doc: doc, updateLockedDist: false)
        }

        private func cancelScrollAnimation() {
            isProgrammaticAnimating = false
            scrollVelocityPtPerSec = 0
            displayLink?.isPaused = true
        }

        // MARK: - Notification Handlers

        private func willStartLiveScrollImpl() {
            // Instant interruptibility (`_scrollAnimation.stop` in `tdesktop`)
            cancelScrollAnimation()
            keepPinnedDuringInitialHydration = false
            pendingSavedRestoreDistFromBottom = nil
            suppressPersistenceUntilSettled = false
            if !isUserLiveScrolling {
                isUserLiveScrolling = true
                reportLiveScrollState(true)
            }
        }

        @objc private func willStartLiveScroll(_ notification: Notification) {
            willStartLiveScrollImpl()
        }

        /// Exact `0.0pt`-push height compensator that NEVER fights `NSScrollView` or `UpdatedHostingScrollView`.
        @discardableResult
        private func compensateDocHeightChangeIfNeeded(sv: NSScrollView, doc: NSView) -> Bool {
            let newDocHeight = doc.frame.height
            let deltaH = newDocHeight - lastObservedDocHeight
            guard lastObservedDocHeight > 1, abs(deltaH) > 0.5 else {
                if lastObservedDocHeight <= 1 && newDocHeight > 1 {
                    lastObservedDocHeight = newDocHeight
                }
                return false
            }

            // Initial chat open hydration: stay flush at bottom
            if keepPinnedDuringInitialHydration && !parent.isInitialHistorySettled && !isUserLiveScrolling {
                lastObservedDocHeight = newDocHeight
                lockedDistFromBottom = 0
                scrollToBottomImmediate()
                return true
            }

            // Let CADisplayLink track live `maxBottomOriginY` smoothly
            if isProgrammaticAnimating {
                lastObservedDocHeight = newDocHeight
                return false
            }

            let now = CFAbsoluteTimeGetCurrent()

            // Case 0: Outgoing send or incoming tail message just grew `doc.frame.height`.
            if now < pendingSmoothBottomGlideUntil && deltaH > 0.5 {
                lastObservedDocHeight = newDocHeight
                pendingSmoothBottomGlideUntil = 0
                animatedScrollToBottomTDesktop()
                return true
            }

            // Case 1: Exact `distFromBottom` invariant on upward history prepend (`0.0pt` scroll push.)
            if let anchor = pendingPrependAnchor,
               anchor.chatId == parent.chatId,
               now - anchor.armedAt < 1.2,
               newDocHeight > anchor.prevDocHeight + 4
            {
                let g = computeGeometry(sv: sv, doc: doc)
                let userDeltaSinceArm = isUserLiveScrolling ? (g.originY - anchor.prevOriginY) : 0
                // Only add upward user scroll delta if `originY` hasn't already been shifted by `+deltaH`
                let adjustedDist = abs(userDeltaSinceArm) < 180
                    ? max(0, anchor.prevDistFromBottom - userDeltaSinceArm)
                    : anchor.prevDistFromBottom
                let targetY = originYForDistFromBottom(
                    adjustedDist,
                    sv: sv,
                    doc: doc,
                    maxBottomOriginY: g.maxBottomOriginY
                )
                pendingPrependAnchor = nil
                applyImmediateBoundsOriginY(targetY, in: sv, doc: doc, updateLockedDist: true)
                syncNearBottomHysteresis(distFromBottom: computeGeometry(sv: sv, doc: doc).distFromBottom)
                return true
            }

            // Case 2: New message appended at bottom while reading older messages above — keep `origin.y` untouched.
            if now < recentBottomAppendUntil && !isNearBottomReported {
                lastObservedDocHeight = newDocHeight
                let g = computeGeometry(sv: sv, doc: doc)
                lockedDistFromBottom = g.distFromBottom
                lockedOriginY = g.originY
                syncNearBottomHysteresis(distFromBottom: g.distFromBottom)
                return true
            }

            // Case 3: Stationary right at the very bottom (`<= 32pt`): keep flush above composer when previews/banners expand.
            if !isUserLiveScrolling
                && now >= allowMidChatJumpUntil
                && parent.highlightedMessageId == nil
                && !parent.store.detachedSliceChatIds.contains(parent.chatId)
                && isNearBottomReported
                && lockedDistFromBottom <= 32
            {
                let g = computeGeometry(sv: sv, doc: doc)
                let restoredY = originYForDistFromBottom(
                    lockedDistFromBottom,
                    sv: sv,
                    doc: doc,
                    maxBottomOriginY: g.maxBottomOriginY
                )
                applyImmediateBoundsOriginY(restoredY, in: sv, doc: doc, updateLockedDist: false)
                syncNearBottomHysteresis(distFromBottom: 0)
                return true
            }

            lastObservedDocHeight = newDocHeight
            let g = computeGeometry(sv: sv, doc: doc)
            syncNearBottomHysteresis(distFromBottom: g.distFromBottom)
            return false
        }

        private func syncNearBottomHysteresis(distFromBottom: CGFloat) {
            if isNearBottomReported {
                if distFromBottom > 190 {
                    reportNearBottomIfNeeded(false)
                }
            } else {
                if distFromBottom <= 140 {
                    reportNearBottomIfNeeded(true)
                }
            }
        }

        private func scheduleSavedPositionRestorePasses(markSettledAfterPass: Bool = false) {
            DispatchQueue.main.async { [weak self] in
                self?.restoreSavedScrollPositionIfNeeded(allowFinalize: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak self] in
                    self?.restoreSavedScrollPositionIfNeeded(allowFinalize: false)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.065) { [weak self] in
                        guard let self else { return }
                        self.restoreSavedScrollPositionIfNeeded(
                            allowFinalize: markSettledAfterPass || self.parent.isInitialHistorySettled
                        )
                    }
                }
            }
        }

        private func restoreSavedScrollPositionIfNeeded(allowFinalize: Bool = false) {
            guard let targetDist = pendingSavedRestoreDistFromBottom,
                  !isUserLiveScrolling,
                  let sv = scrollView,
                  let doc = sv.documentView
            else { return }

            // If `loadInitialHistory` switched into a detached deep slice (`>10,000` unread), let `silentRestoreAnchorTrigger`.
            if parent.store.detachedSliceChatIds.contains(parent.chatId) {
                pendingSavedRestoreDistFromBottom = nil
                suppressPersistenceUntilSettled = false
                reportNearBottomIfNeeded(false)
                return
            }

            let g = computeGeometry(sv: sv, doc: doc)
            guard g.docHeight > g.clipHeight + 24 else { return }
            let maxScrollableDist = max(0, g.docHeight - g.clipHeight)
            let clampedDist = min(targetDist, maxScrollableDist)
            let targetY = originYForDistFromBottom(
                clampedDist,
                sv: sv,
                doc: doc,
                maxBottomOriginY: g.maxBottomOriginY
            )
            applyImmediateBoundsOriginY(targetY, in: sv, doc: doc, updateLockedDist: true)
            syncNearBottomHysteresis(distFromBottom: clampedDist)
            if allowFinalize && parent.isInitialHistorySettled && (maxScrollableDist >= min(targetDist * 0.75, 600) || maxScrollableDist > 120) {
                pendingSavedRestoreDistFromBottom = nil
                suppressPersistenceUntilSettled = false
            }
        }

        @objc private func didEndLiveScroll(_ notification: Notification) {
            if let sv = scrollView, let doc = sv.documentView {
                let g = computeGeometry(sv: sv, doc: doc)
                lockedDistFromBottom = g.distFromBottom
                lockedOriginY = g.originY
                syncNearBottomHysteresis(distFromBottom: g.distFromBottom)
                if parent.topicId == nil {
                    parent.store.updatePersistedReadingPosition(
                        chatId: parent.chatId,
                        distFromBottom: g.distFromBottom,
                        docHeight: g.docHeight
                    )
                }
            }
            if isUserLiveScrolling {
                isUserLiveScrolling = false
                reportLiveScrollState(false)
            }
            evaluateScrollMetrics(allowPagination: true)
        }

        @objc private func clipBoundsDidChange(_ notification: Notification) {
            guard !isRestoringBoundsInternally else { return }
            guard let sv = scrollView, let doc = sv.documentView else { return }

            if compensateDocHeightChangeIfNeeded(sv: sv, doc: doc) {
                evaluateScrollMetrics(allowPagination: true)
                return
            }

            evaluateScrollMetrics(allowPagination: true)
        }

        @objc private func documentFrameDidChange(_ notification: Notification) {
            guard !isRestoringBoundsInternally else { return }
            guard let sv = scrollView, let doc = sv.documentView else { return }
            if pendingSavedRestoreDistFromBottom != nil && !isUserLiveScrolling {
                restoreSavedScrollPositionIfNeeded()
                return
            }
            _ = compensateDocHeightChangeIfNeeded(sv: sv, doc: doc)
        }

        private func applyImmediateBoundsOriginY(
            _ targetY: CGFloat,
            in sv: NSScrollView,
            doc: NSView,
            updateLockedDist: Bool
        ) {
            let clip = sv.contentView
            isRestoringBoundsInternally = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: targetY))
            sv.reflectScrolledClipView(clip)
            CATransaction.commit()
            isRestoringBoundsInternally = false

            let g = computeGeometry(sv: sv, doc: doc)
            lastOriginY = g.originY
            lockedOriginY = g.originY
            lastObservedDocHeight = g.docHeight
            if updateLockedDist {
                lockedDistFromBottom = g.distFromBottom
            }
        }

        private func evaluateScrollMetrics(allowPagination: Bool) {
            guard let sv = scrollView, let doc = sv.documentView else { return }
            let g = computeGeometry(sv: sv, doc: doc)

            let scrolledUpward = doc.isFlipped ? (g.originY < lastOriginY - 0.5) : (g.originY > lastOriginY + 0.5)
            lastOriginY = g.originY
            lastObservedDocHeight = g.docHeight
            lockedDistFromBottom = g.distFromBottom
            lockedOriginY = g.originY

            let now = CFAbsoluteTimeGetCurrent()
            syncNearBottomHysteresis(distFromBottom: g.distFromBottom)

            // Continuously track reading position across trackpad, mouse wheel, and scrollbar drags
            if !suppressPersistenceUntilSettled,
               pendingSavedRestoreDistFromBottom == nil,
               parent.isInitialHistorySettled,
               g.docHeight > g.clipHeight + 40
            {
                let key = Self.chatKey(chatId: parent.chatId, topicId: parent.topicId)
                if g.distFromBottom > 200 {
                    Self.savedDistFromBottomByChatKey[key] = g.distFromBottom
                    if parent.topicId == nil, now - lastPersistedAnchorUpdateAt > 0.35 {
                        lastPersistedAnchorUpdateAt = now
                        parent.store.updatePersistedReadingPosition(
                            chatId: parent.chatId,
                            distFromBottom: g.distFromBottom,
                            docHeight: g.docHeight
                        )
                    }
                } else if g.distFromBottom <= 160 {
                    if Self.savedDistFromBottomByChatKey.removeValue(forKey: key) != nil || parent.store.readingAnchorsByChatId[parent.chatId] != nil {
                        lastPersistedAnchorUpdateAt = now
                        if parent.topicId == nil {
                            parent.store.updatePersistedReadingPosition(
                                chatId: parent.chatId,
                                distFromBottom: 0,
                                docHeight: g.docHeight
                            )
                        }
                    }
                }
            }

            // `tdesktop` `HistoryWidget::preloadHistoryByScroll` (`kPreloadHeightsCount * scrollHeight`): Preload older.
            let preloadThreshold = max(1_400, g.clipHeight * 2.4)
            guard allowPagination,
                  (scrolledUpward || g.distFromTop < 520),
                  g.distFromTop < preloadThreshold,
                  now - lastPaginationRequestAt > 0.22,
                  parent.isInitialHistorySettled,
                  parent.canLoadOlderMessages,
                  !parent.isLoadingOlderMessages,
                  !isFetchingOlder,
                  parent.messageCount > 0,
                  lastAttemptedHeadCount != parent.messageCount else {
                return
            }

            lastPaginationRequestAt = now
            lastAttemptedHeadCount = parent.messageCount
            isFetchingOlder = true

            let loadAction = parent.onLoadOlderMessages
            Task { @MainActor [weak self] in
                _ = await loadAction()
                guard let self else { return }
                self.isFetchingOlder = false
            }
        }

        private func reportNearBottomIfNeeded(_ nearBottom: Bool) {
            guard isNearBottomReported != nearBottom else { return }
            isNearBottomReported = nearBottom
            // Defer SwiftUI `@State` / `@Observable` mutations outside AppKit's current `NSDisplayCycleFlush` so.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.parent.onNearBottomChanged(self.isNearBottomReported)
            }
        }

        private func reportLiveScrollState(_ liveScrolling: Bool) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.parent.onLiveScrollStateChanged(self.isUserLiveScrolling)
            }
        }

        private func scheduleTwoPassImmediateBottomSnap() {
            DispatchQueue.main.async { [weak self] in
                self?.scrollToBottomImmediate()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                    guard let self, self.keepPinnedDuringInitialHydration || self.isNearBottomReported else { return }
                    if !self.isUserLiveScrolling && !self.isProgrammaticAnimating {
                        self.scrollToBottomImmediate()
                    }
                }
            }
        }

        func scrollToBottomImmediate() {
            guard let sv = scrollView, let doc = sv.documentView else { return }
            cancelScrollAnimation()
            let g = computeGeometry(sv: sv, doc: doc)
            lockedDistFromBottom = 0
            applyImmediateBoundsOriginY(g.maxBottomOriginY, in: sv, doc: doc, updateLockedDist: false)
            reportNearBottomIfNeeded(true)
        }
    }
}
