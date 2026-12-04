import AppKit
import SwiftUI

/// Apple Wallet-styled Telegram Stars, Subscriptions, and Passport experience with continuous card-stack
/// choreography, velocity-projected drag-to-deck dismissal, specular hover tilt, and 3D pass flip.
public struct PaymentsAndPassportSheet: View {
    public enum Tab: String, CaseIterable, Identifiable, Sendable {
        case starsAndPayments
        case passport

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .starsAndPayments: "Stars & Payments"
            case .passport: "Passport"
            }
        }
    }

    private enum DeckMode: Equatable {
        case stack
        case focused(WalletPassKind)
    }

    private enum StarFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case incoming = "Received"
        case outgoing = "Spent"

        var id: String { rawValue }
    }

    private enum AddPassportKind: String, CaseIterable, Identifiable {
        case personalDetails = "Personal Details"
        case address = "Residential Address"

        var id: String { rawValue }
    }

    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var systemDismiss
    @Environment(\.railPageClose) private var railClose

    private func dismiss() { if let railClose { railClose() } else { systemDismiss() } }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    // Deck & gesture physics state
    @State private var deckMode: DeckMode
    @State private var flippedPass: WalletPassKind?
    @State private var hoveredStackPass: WalletPassKind?
    @State private var pressedPass: WalletPassKind?
    @State private var hoverTilt: CGPoint = .zero
    @State private var heroDragOffsetY: CGFloat = 0
    @State private var stackDragOffsetY: CGFloat = 0

    // Stars & Subscriptions state
    @State private var starBalance: Int64 = 0
    @State private var nanostarBalance: Int32 = 0
    @State private var starTransactions: [WalletStarTransaction] = []
    @State private var nextTransactionsOffset: String = ""
    @State private var starFilter: StarFilter = .all
    @State private var starSubscriptions: [WalletStarSubscription] = []
    @State private var topUpOptions: [WalletStarTopUpOption] = []
    @State private var isLoadingStars: Bool = false
    @State private var starsError: String?
    @State private var selectedReceipt: WalletStarTransaction?
    @State private var isAddStarsPresented: Bool = false

    // Passport state
    @State private var hasTwoStepPassword: Bool = true
    @State private var passwordHint: String = ""
    @State private var unlockedPasswordSession: String = ""
    @State private var twoFactorPassword: String = ""
    @State private var passportElements: [WalletPassportElement] = []
    @State private var hasUnlockedPassport: Bool = false
    @State private var isLoadingPassport: Bool = false
    @State private var passportError: String?
    @State private var passwordShakeOffset: CGFloat = 0
    @State private var isAddPassportPresented: Bool = false
    @State private var addPassportKind: AddPassportKind = .personalDetails
    @State private var draftFirstName: String = ""
    @State private var draftLastName: String = ""
    @State private var draftBirthYear: String = "1998"
    @State private var draftBirthMonth: String = "1"
    @State private var draftBirthDay: String = "1"
    @State private var draftCountryCode: String = "VN"
    @State private var draftStreet: String = ""
    @State private var draftCity: String = ""
    @State private var draftPostCode: String = ""

    public init(store: GramgramStore, initialTab: Tab = .starsAndPayments) {
        self.store = store
        self._deckMode = State(initialValue: initialTab == .passport ? .focused(.passport) : .stack)
        self._starBalance = State(initialValue: store.ownedStarCount)
    }

    private var focusedPass: WalletPassKind? {
        if case .focused(let kind) = deckMode { return kind }
        return nil
    }

    private var filteredTransactions: [WalletStarTransaction] {
        switch starFilter {
        case .all:
            starTransactions
        case .incoming:
            starTransactions.filter(\.isIncoming)
        case .outgoing:
            starTransactions.filter { !$0.isIncoming }
        }
    }

    private var activeSubscriptionsCount: Int {
        starSubscriptions.filter { !$0.isCanceled }.count
    }

    private var monthlySubscriptionStars: Int64 {
        starSubscriptions.filter { !$0.isCanceled }.reduce(0) { $0 + $1.starCountPerPeriod }
    }

    private var walletSpring: Animation {
        reduceMotion
            ? .easeOut(duration: 0.18)
            : .spring(response: 0.40, dampingFraction: 0.84)
    }

    private var flipSpring: Animation {
        reduceMotion
            ? .easeOut(duration: 0.20)
            : .spring(response: 0.48, dampingFraction: 0.82)
    }

    public var body: some View {
        VStack(spacing: 0) {
            walletTopBar

            GeometryReader { geo in
                if focusedPass == nil {
                    // The pass stack and the activity list scroll together as one page.
                    let stackBlock = AppleWalletMetrics.cardHeight
                        + CGFloat(WalletPassKind.allCases.count - 1) * AppleWalletMetrics.stackRevealStep + 22
                    let contentHeight = max(geo.size.height, stackBlock + 360)
                    ScrollView(.vertical, showsIndicators: false) {
                        walletStage(in: CGSize(width: geo.size.width, height: contentHeight))
                            .frame(width: geo.size.width, height: contentHeight)
                    }
                } else {
                    walletStage(in: geo.size)
                }
            }
        }
        .frame(minWidth: railClose == nil ? 500 : 0, maxWidth: railClose == nil ? 500 : 560, minHeight: railClose == nil ? 690 : 0, maxHeight: railClose == nil ? 690 : .infinity)
        .background { if railClose == nil { walletBackdrop } }
        .popover(isPresented: $isAddStarsPresented, arrowEdge: .top) {
            addStarsPopover
        }
        .popover(item: $selectedReceipt, arrowEdge: .bottom) { tx in
            transactionReceiptPopover(tx)
        }
        .sheet(isPresented: $isAddPassportPresented) {
            addPassportElementSheet
        }
        .task {
            await loadAllWalletData()
        }
    }

    // MARK: - Ambient Wallet Backdrop & Top Navigation Bar

    private var walletBackdrop: some View {
        ZStack {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.07, green: 0.075, blue: 0.095),
                        Color(red: 0.04, green: 0.045, blue: 0.06)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.955, green: 0.96, blue: 0.975),
                        Color(red: 0.92, green: 0.925, blue: 0.945)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }

    private var walletTopBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: 10) {
                if focusedPass != nil {
                    Button {
                        collapseToStack()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.backward")
                                .font(.system(size: 12, weight: .bold))
                            Text("Wallet")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .help("Show All Passes in Wallet Stack")
                } else {
                    Text("Wallet")
                        .font(.system(size: 30, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(GramgramPalette.primaryLabel)
                }

                Spacer()

                if focusedPass == .stars || focusedPass == nil {
                    Button {
                        isAddStarsPresented = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13.5, weight: .bold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Add Telegram Stars")
                }

                Button {
                    Task { await loadAllWalletData() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(isLoadingStars || isLoadingPassport)
                .help("Refresh Wallet")

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Unified Single-Coordinate-Space Card Deck + Detail Stage

    private func walletStage(in size: CGSize) -> some View {
        let dragProgress = min(max(heroDragOffsetY / 165.0, 0), 1)
        let detailTop = AppleWalletMetrics.cardHeight + 16
        let detailBottomInset = AppleWalletMetrics.tuckedTrayPeekHeight + 14

        return ZStack(alignment: .top) {
            // 1. Focused Pass Detail List (sits directly below the Hero card and above the bottom tucked tray)
            if let active = focusedPass {
                focusedDetailArea(for: active)
                    .padding(.top, detailTop)
                    .padding(.bottom, detailBottomInset)
                    .padding(.horizontal, 28)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .opacity(Double(1.0 - dragProgress * 1.25))
                    .scaleEffect(1.0 - dragProgress * 0.035, anchor: .top)
                    .offset(y: max(0, heroDragOffsetY * 0.35))
                    .transition(.opacity.combined(with: .offset(y: 12)))
            } else {
                stackOverviewFooter
                    .padding(.top, AppleWalletMetrics.cardHeight + CGFloat(WalletPassKind.allCases.count - 1) * AppleWalletMetrics.stackRevealStep + 22)
                    .padding(.horizontal, 28)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .transition(.opacity)
            }

            // 2. Physical Wallet Passes (hit-testing modifiers attached BEFORE scale/offset so bottom tray clicks hit accurately)
            ForEach(WalletPassKind.allCases) { kind in
                let metrics = cardLayoutMetrics(for: kind, in: size, dragProgress: dragProgress)
                let isHero = (focusedPass == kind)
                let isPressing = (pressedPass == kind)

                AppleWalletPhysicalPassView(
                    kind: kind,
                    isFocused: isHero,
                    isFlipped: flippedPass == kind,
                    tilt: isHero ? hoverTilt : .zero,
                    holderName: store.currentUser?.fullName ?? "Telegram User",
                    holderHandle: formattedCurrentHandle,
                    holderUserId: store.currentUser?.id ?? 0,
                    holderAvatarURL: store.fileURL(for: store.currentUser?.avatarFileId),
                    starBalance: starBalance,
                    nanostarBalance: nanostarBalance,
                    transactionCount: starTransactions.count,
                    activeSubscriptionsCount: activeSubscriptionsCount,
                    monthlySubscriptionStars: monthlySubscriptionStars,
                    isPassportUnlocked: hasUnlockedPassport,
                    passportElementCount: passportElements.count,
                    hasTwoStepPassword: hasTwoStepPassword,
                    onToggleFlip: {
                        withAnimation(flipSpring) {
                            flippedPass = (flippedPass == kind) ? nil : kind
                        }
                    }
                )
                .contentShape(RoundedRectangle(cornerRadius: AppleWalletMetrics.cornerRadius, style: .continuous))
                .onContinuousHover { phase in
                    handleHover(phase: phase, kind: kind, isHero: isHero)
                }
                .onTapGesture {
                    handleCardTap(kind)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            if !isHero, abs(val.translation.height) < 6, pressedPass != kind {
                                withAnimation(.easeOut(duration: 0.09)) {
                                    pressedPass = kind
                                }
                            } else if abs(val.translation.height) >= 6, pressedPass != nil {
                                pressedPass = nil
                            }
                        }
                        .onEnded { _ in
                            if pressedPass != nil {
                                withAnimation(.easeOut(duration: 0.12)) {
                                    pressedPass = nil
                                }
                            }
                        }
                )
                .gesture(cardDragGesture(for: kind, isHero: isHero))
                .scaleEffect(metrics.scale * (isPressing ? 0.984 : 1.0), anchor: .top)
                .offset(y: metrics.y)
                .zIndex(metrics.zIndex)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }

    private struct CardPlacement {
        let y: CGFloat
        let scale: CGFloat
        let zIndex: Double
    }

    private func cardLayoutMetrics(for kind: WalletPassKind, in size: CGSize, dragProgress: CGFloat) -> CardPlacement {
        let stackY = 10 + CGFloat(kind.rawValue) * AppleWalletMetrics.stackRevealStep + stackDragOffsetY

        guard let active = focusedPass else {
            let hoverLift: CGFloat = (!reduceMotion && hoveredStackPass == kind && kind != WalletPassKind.allCases.last) ? -10 : 0
            return CardPlacement(
                y: stackY + hoverLift,
                scale: 1.0,
                zIndex: Double(kind.rawValue)
            )
        }

        if kind == active {
            let rawY = heroDragOffsetY
            let trackedY: CGFloat = rawY >= 0
                ? rawY
                : -AppleWalletMetrics.rubberband(-rawY, dimension: 180)
            return CardPlacement(
                y: 6 + trackedY,
                scale: 1.0 - dragProgress * 0.02,
                zIndex: 100
            )
        } else {
            let others = WalletPassKind.allCases.filter { $0 != active }
            let trayIdx = others.firstIndex(of: kind) ?? 0
            let hoverLift: CGFloat = (!reduceMotion && hoveredStackPass == kind) ? -12 : 0
            let trayBaseY = size.height - AppleWalletMetrics.tuckedTrayPeekHeight + CGFloat(trayIdx) * AppleWalletMetrics.tuckedTrayStep + hoverLift
            let trayScale: CGFloat = 0.92 + CGFloat(trayIdx) * 0.03

            // Linked value: while dragging Hero downward, bottom tray cards rise smoothly toward their Stack positions
            let interpolatedY = trayBaseY + (stackY - trayBaseY) * dragProgress
            let interpolatedScale = trayScale + (1.0 - trayScale) * dragProgress

            return CardPlacement(
                y: interpolatedY,
                scale: interpolatedScale,
                zIndex: Double(20 + trayIdx)
            )
        }
    }

    // MARK: - Gestures & Transitions

    private func handleHover(phase: HoverPhase, kind: WalletPassKind, isHero: Bool) {
        switch phase {
        case .active(let pt):
            if isHero {
                let nx = min(max((pt.x / AppleWalletMetrics.cardWidth) * 2.0 - 1.0, -1.0), 1.0)
                let ny = min(max((pt.y / AppleWalletMetrics.cardHeight) * 2.0 - 1.0, -1.0), 1.0)
                withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.84)) {
                    hoverTilt = CGPoint(x: nx, y: ny)
                }
            } else if hoveredStackPass != kind {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    hoveredStackPass = kind
                }
            }
        case .ended:
            if isHero {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                    hoverTilt = .zero
                }
            } else if hoveredStackPass == kind {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    hoveredStackPass = nil
                }
            }
        }
    }

    private func handleCardTap(_ kind: WalletPassKind) {
        if focusedPass == kind {
            return
        }
        hoveredStackPass = nil
        pressedPass = nil
        hoverTilt = .zero
        withAnimation(walletSpring) {
            flippedPass = nil
            heroDragOffsetY = 0
            deckMode = .focused(kind)
        }
    }

    private func collapseToStack() {
        hoverTilt = .zero
        hoveredStackPass = nil
        withAnimation(walletSpring) {
            flippedPass = nil
            heroDragOffsetY = 0
            deckMode = .stack
        }
    }

    /// Unified drag gesture: Hero card drags down to return to stack; bottom tucked cards drag up to open; stack rubber-bands.
    private func cardDragGesture(for kind: WalletPassKind, isHero: Bool) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                if isHero {
                    heroDragOffsetY = value.translation.height
                } else if focusedPass == nil {
                    let raw = value.translation.height
                    let sign: CGFloat = raw >= 0 ? 1 : -1
                    stackDragOffsetY = sign * AppleWalletMetrics.rubberband(abs(raw), dimension: 200, constant: 0.42)
                }
            }
            .onEnded { value in
                let dy = value.translation.height
                let vy = value.velocity.height
                if isHero {
                    let projected = dy + AppleWalletMetrics.projectMomentum(velocity: vy)

                    if dy > 85 || vy > 420 || projected > 165 {
                        let releaseSpring: Animation = reduceMotion
                            ? .easeOut(duration: 0.18)
                            : .spring(response: 0.38, dampingFraction: 0.80)
                        withAnimation(releaseSpring) {
                            flippedPass = nil
                            hoverTilt = .zero
                            heroDragOffsetY = 0
                            deckMode = .stack
                        }
                    } else {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                            heroDragOffsetY = 0
                        }
                    }
                } else if focusedPass != nil {
                    // Pulling upward on a tucked bottom card opens it directly
                    if dy < -20 || vy < -240 {
                        handleCardTap(kind)
                    } else if dy > 30 || vy > 260 {
                        collapseToStack()
                    }
                } else {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                        stackDragOffsetY = 0
                    }
                }
            }
    }

    private var stackOverviewFooter: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Recent Activity")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                    Spacer()
                    Button {
                        isAddStarsPresented = true
                    } label: {
                        Label("Add Stars", systemImage: "plus.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }

                if starTransactions.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                        Text("Click any pass above to open Stars Cash, Subscriptions, or Telegram Passport.")
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .subsystemGroupCard(cornerRadius: 14)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(starTransactions.prefix(6).enumerated()), id: \.element.id) { idx, tx in
                            Button {
                                selectedReceipt = tx
                            } label: {
                                starTransactionRow(tx)
                            }
                            .buttonStyle(.plain)

                            if idx < min(starTransactions.count, 6) - 1 {
                                Divider().opacity(0.38).padding(.leading, 54)
                            }
                        }
                    }
                    .subsystemGroupCard(cornerRadius: 16)
                }
            }
            .padding(.bottom, 18)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - Focused Pass Detail Views

    @ViewBuilder
    private func focusedDetailArea(for kind: WalletPassKind) -> some View {
        switch kind {
        case .stars:
            starsDetailContent
        case .subscriptions:
            subscriptionsDetailContent
        case .passport:
            passportDetailContent
        }
    }

    // MARK: 1. Stars Cash Detail (Action Bar + Latest Transactions)

    private var starsDetailContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    isAddStarsPresented = true
                } label: {
                    Label("Add Stars", systemImage: "plus.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)

                Spacer()

                Picker("Filter", selection: $starFilter) {
                    ForEach(StarFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 196)
            }

            Text("Latest Transactions")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(GramgramPalette.primaryLabel)

            ScrollView {
                if isLoadingStars && starTransactions.isEmpty {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Updating Stars ledger…")
                            .font(.system(size: 12))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else if filteredTransactions.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 26))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                        Text(starFilter == .all ? "No Star Transactions Yet" : "No \(starFilter.rawValue) Transactions")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Text(starsError ?? "Mini app purchases, creator reactions, and Star gifts appear here.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .subsystemGroupCard(cornerRadius: 16)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filteredTransactions.enumerated()), id: \.element.id) { idx, tx in
                            Button {
                                selectedReceipt = tx
                            } label: {
                                starTransactionRow(tx)
                            }
                            .buttonStyle(.plain)

                            if idx < filteredTransactions.count - 1 {
                                Divider()
                                    .opacity(0.38)
                                    .padding(.leading, 54)
                            }
                        }

                        if !nextTransactionsOffset.isEmpty && starFilter == .all {
                            Divider().opacity(0.35)
                            Button {
                                Task { await loadMoreStarTransactions() }
                            } label: {
                                Text(isLoadingStars ? "Loading…" : "Load Older Transactions")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoadingStars)
                        }
                    }
                    .subsystemGroupCard(cornerRadius: 16)
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func starTransactionRow(_ tx: WalletStarTransaction) -> some View {
        HStack(spacing: 11) {
            if let pid = tx.peerId, pid != 0 {
                PeerAvatarView(
                    peerID: pid,
                    title: tx.title,
                    avatarURL: store.fileURL(for: tx.avatarFileId),
                    size: 36
                )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            tx.isIncoming
                                ? SubsystemTahoeStyle.callAcceptGreen.opacity(0.16)
                                : Color.orange.opacity(0.16)
                        )
                        .frame(width: 36, height: 36)
                    Image(systemName: tx.categoryIcon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(tx.isIncoming ? SubsystemTahoeStyle.callAcceptGreen : Color.orange)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(tx.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)
                    if tx.isRefund {
                        Text("REFUND")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(SubsystemTahoeStyle.callAcceptGreen)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(SubsystemTahoeStyle.callAcceptGreen.opacity(0.14)))
                    }
                }
                Text("\(tx.subtitle) · \(tx.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            HStack(spacing: 4) {
                Text("\(tx.isIncoming ? "+" : "")\(tx.starCount.formatted()) ★")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(tx.isIncoming ? SubsystemTahoeStyle.callAcceptGreen : GramgramPalette.primaryLabel)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    // MARK: 2. Subscriptions Detail

    private var subscriptionsDetailContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recurring Star Memberships")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(GramgramPalette.primaryLabel)

            ScrollView {
                if starSubscriptions.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 26))
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                        Text("No Active Star Subscriptions")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                        Text("Channel and bot Star subscriptions you join appear on this titanium pass.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .subsystemGroupCard(cornerRadius: 16)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(starSubscriptions.enumerated()), id: \.element.id) { idx, sub in
                            HStack(spacing: 11) {
                                PeerAvatarView(
                                    peerID: sub.chatId,
                                    title: sub.title,
                                    avatarURL: store.fileURL(for: sub.avatarFileId),
                                    size: 36
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sub.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                        .lineLimit(1)
                                    Text(
                                        sub.isCanceled
                                            ? "Expires \(sub.expirationDate.formatted(date: .abbreviated, time: .omitted))"
                                            : "Renews \(sub.expirationDate.formatted(date: .abbreviated, time: .omitted))"
                                    )
                                    .font(.system(size: 11))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 3) {
                                    Text("★ \(sub.starCountPerPeriod.formatted())/mo")
                                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(GramgramPalette.primaryLabel)

                                    Button(sub.isCanceled ? "Renew" : "Cancel") {
                                        Task { await toggleSubscription(sub) }
                                    }
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(sub.isCanceled ? SubsystemTahoeStyle.messagesBlue : SubsystemTahoeStyle.callHangupRed)
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)

                            if idx < starSubscriptions.count - 1 {
                                Divider().opacity(0.38).padding(.leading, 58)
                            }
                        }
                    }
                    .subsystemGroupCard(cornerRadius: 16)
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: 3. Passport Digital ID Detail

    private var passportDetailContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !hasUnlockedPassport {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(SubsystemTahoeStyle.messagesBlue.opacity(0.15))
                                    .frame(width: 36, height: 36)
                                Image(systemName: "key.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Unlock Identity Vault")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                Text(
                                    hasTwoStepPassword
                                        ? (passwordHint.isEmpty
                                            ? "Enter your Two-Step Verification password to decrypt your credentials."
                                            : "Password hint: \(passwordHint)")
                                        : "Enable Two-Step Verification in Privacy Settings before storing Passport documents."
                                )
                                .font(.system(size: 11.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                        }

                        if hasTwoStepPassword {
                            HStack(spacing: 8) {
                                SecureField("Two-Step Verification Password", text: $twoFactorPassword)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 13))
                                    .offset(x: passwordShakeOffset)
                                    .onSubmit { unlockPassport() }

                                Button {
                                    unlockPassport()
                                } label: {
                                    Text(isLoadingPassport ? "Unlocking…" : "Unlock")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .padding(.horizontal, 8)
                                }
                                .buttonStyle(.glassProminent)
                                .buttonBorderShape(.capsule)
                                .tint(SubsystemTahoeStyle.messagesBlue)
                                .disabled(twoFactorPassword.isEmpty || isLoadingPassport)
                            }
                        }

                        if let passportError {
                            Text(passportError)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(SubsystemTahoeStyle.callHangupRed)
                        }
                    }
                    .padding(14)
                    .subsystemGroupCard(cornerRadius: 16)
                }
                .scrollContentBackground(.hidden)
            } else {
                HStack {
                    Text("Identity Credentials")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Spacer()

                    Button {
                        isAddPassportPresented = true
                    } label: {
                        Label("Add", systemImage: "plus.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)

                    Button {
                        withAnimation(walletSpring) {
                            hasUnlockedPassport = false
                            unlockedPasswordSession = ""
                            passportElements.removeAll()
                        }
                    } label: {
                        Label("Lock", systemImage: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }

                if passportElements.isEmpty {
                    ScrollView {
                        VStack(spacing: 8) {
                            Image(systemName: "person.text.rectangle")
                                .font(.system(size: 28))
                                .foregroundStyle(GramgramPalette.tertiaryLabel)
                            Text("No Stored Identity Documents")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(GramgramPalette.primaryLabel)
                            Text("Add your personal details or residential address for instant one-click verification with services that support Telegram Passport.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .subsystemGroupCard(cornerRadius: 16)
                    }
                    .scrollContentBackground(.hidden)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(passportElements.enumerated()), id: \.element.id) { idx, elem in
                                HStack(spacing: 11) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(SubsystemTahoeStyle.messagesBlue.opacity(0.14))
                                            .frame(width: 36, height: 36)
                                        Image(systemName: elem.icon)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(elem.title)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(GramgramPalette.primaryLabel)
                                            if elem.isVerified {
                                                Image(systemName: "checkmark.seal.fill")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(SubsystemTahoeStyle.callAcceptGreen)
                                            }
                                        }
                                        Text(elem.summary)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(GramgramPalette.secondaryLabel)
                                            .lineLimit(2)
                                    }

                                    Spacer()

                                    Button("Remove", role: .destructive) {
                                        deletePassportElement(typeName: elem.typeName)
                                    }
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(SubsystemTahoeStyle.callHangupRed)
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)

                                if idx < passportElements.count - 1 {
                                    Divider().opacity(0.38).padding(.leading, 58)
                                }
                            }
                        }
                        .subsystemGroupCard(cornerRadius: 16)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
        }
    }

    // MARK: - Apple Wallet Popovers & Sheets (Receipt, Add Stars, Add Passport)

    private func transactionReceiptPopover(_ tx: WalletStarTransaction) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text("\(tx.isIncoming ? "+" : "")\(tx.starCount.formatted()) ★")
                    .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(tx.isIncoming ? SubsystemTahoeStyle.callAcceptGreen : GramgramPalette.primaryLabel)

                Text(tx.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text(tx.date.formatted(date: .long, time: .shortened))
                    .font(.system(size: 11.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .padding(.top, 6)

            VStack(spacing: 8) {
                receiptField("Status", value: tx.isRefund ? "Refunded" : "Approved")
                Divider().opacity(0.35)
                receiptField("Category", value: tx.subtitle)
                Divider().opacity(0.35)
                HStack {
                    Text("Transaction ID")
                        .font(.system(size: 11.5))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                    Spacer()
                    Button {
                        store.copyToPasteboard(tx.id)
                        store.presentToast("Transaction ID copied", kind: .copied)
                    } label: {
                        HStack(spacing: 4) {
                            Text(tx.id.prefix(14))
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10))
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                }
            }
            .padding(12)
            .subsystemGroupCard(cornerRadius: 12)
        }
        .padding(16)
        .frame(width: 296)
    }

    private func receiptField(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.secondaryLabel)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(GramgramPalette.primaryLabel)
        }
    }

    private var addStarsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Stars")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text("Top up your Telegram Stars Cash balance")
                        .font(.system(size: 11.5))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                Spacer()
                Text("★ \(starBalance.formatted())")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.orange)
            }

            let options = topUpOptions.isEmpty ? Self.fallbackTopUpOptions : topUpOptions
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(options.prefix(8)) { opt in
                        Button {
                            isAddStarsPresented = false
                            openTopUpBotOrLink(for: opt)
                        } label: {
                            HStack {
                                HStack(spacing: 6) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(Color.orange)
                                    Text("\(opt.starCount.formatted()) Stars")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(GramgramPalette.primaryLabel)
                                }
                                Spacer()
                                Text(opt.formattedPrice)
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(SubsystemTahoeStyle.messagesBlue)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(SubsystemTahoeStyle.messagesBlue.opacity(0.12)))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(14)
        .frame(width: 288)
    }

    private var addPassportElementSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Add Identity Credential")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Spacer()
                Button("Cancel") { isAddPassportPresented = false }
                    .buttonStyle(.plain)
            }

            Picker("Credential Type", selection: $addPassportKind) {
                ForEach(AddPassportKind.allCases) { k in
                    Text(k.rawValue).tag(k)
                }
            }
            .pickerStyle(.segmented)

            if addPassportKind == .personalDetails {
                TextField("First Name", text: $draftFirstName)
                    .textFieldStyle(.roundedBorder)
                TextField("Last Name", text: $draftLastName)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    TextField("Birth Year", text: $draftBirthYear)
                        .textFieldStyle(.roundedBorder)
                    TextField("Month", text: $draftBirthMonth)
                        .textFieldStyle(.roundedBorder)
                    TextField("Day", text: $draftBirthDay)
                        .textFieldStyle(.roundedBorder)
                }
                TextField("Country Code (ISO 2-letter, e.g. VN, US)", text: $draftCountryCode)
                    .textFieldStyle(.roundedBorder)
            } else {
                TextField("Street Line", text: $draftStreet)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    TextField("City", text: $draftCity)
                        .textFieldStyle(.roundedBorder)
                    TextField("Postal Code", text: $draftPostCode)
                        .textFieldStyle(.roundedBorder)
                }
                TextField("Country Code (ISO 2-letter, e.g. VN, US)", text: $draftCountryCode)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("Save to Encrypted Vault") {
                    Task { await saveDraftPassportElement() }
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    // MARK: - Live TDLib Data Loading & Mutations

    private var formattedCurrentHandle: String {
        guard let u = store.currentUser?.username, !u.isEmpty else { return "" }
        return u.hasPrefix("@") ? u : "@\(u)"
    }

    private static let fallbackTopUpOptions: [WalletStarTopUpOption] = [
        WalletStarTopUpOption(id: "50", starCount: 50, formattedPrice: "$0.99", isAdditional: false),
        WalletStarTopUpOption(id: "100", starCount: 100, formattedPrice: "$1.99", isAdditional: false),
        WalletStarTopUpOption(id: "250", starCount: 250, formattedPrice: "$4.99", isAdditional: false),
        WalletStarTopUpOption(id: "500", starCount: 500, formattedPrice: "$9.99", isAdditional: false),
        WalletStarTopUpOption(id: "1000", starCount: 1000, formattedPrice: "$19.99", isAdditional: false)
    ]

    private func loadAllWalletData() async {
        guard store.authState.isReady else { return }
        async let starsTask: Void = loadStarLedger(reset: true)
        async let subsTask: Void = loadStarSubscriptions()
        async let optsTask: Void = loadStarTopUpOptions()
        async let pwdTask: Void = loadPasswordState()
        _ = await (starsTask, subsTask, optsTask, pwdTask)
    }

    private func loadPasswordState() async {
        guard let resp = try? await store.engine.send(["@type": "getPasswordState"]) else { return }
        hasTwoStepPassword = resp["has_password"].boolValue ?? true
        passwordHint = resp["password_hint"].stringValue ?? ""
    }

    private func loadStarTopUpOptions() async {
        guard let resp = try? await store.engine.send(["@type": "getStarPaymentOptions"]) else { return }
        var opts: [WalletStarTopUpOption] = []
        for (idx, item) in (resp["options"].arrayValue ?? []).enumerated() {
            let stars = item["star_count"].int64Value ?? 0
            guard stars > 0 else { continue }
            let currency = item["currency"].stringValue ?? "USD"
            let rawAmount = item["amount"].int64Value ?? 0
            let formatted = Self.formatMinorCurrency(amount: rawAmount, currency: currency)
            opts.append(
                WalletStarTopUpOption(
                    id: "\(stars)-\(idx)",
                    starCount: stars,
                    formattedPrice: formatted,
                    isAdditional: item["is_additional"].boolValue ?? false
                )
            )
        }
        if !opts.isEmpty {
            topUpOptions = opts
        }
    }

    private func loadStarSubscriptions() async {
        guard let resp = try? await store.engine.send([
            "@type": "getStarSubscriptions",
            "only_expiring": false,
            "offset": ""
        ]) else { return }

        var parsed: [WalletStarSubscription] = []
        for item in resp["subscriptions"].arrayValue ?? [] {
            let id = item["id"].stringValue ?? UUID().uuidString
            let chatId = item["chat_id"].int64Value ?? 0
            if chatId != 0 && store.dialogsById[chatId] == nil {
                if let chatJson = try? await store.engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
                    store.ingestChat(chatJson)
                }
            }
            let chat = store.dialogsById[chatId]
            let stars = item["pricing"]["star_count"].int64Value ?? 0
            let period = item["pricing"]["period"].int32Value ?? 2_592_000
            let exp = Date(timeIntervalSince1970: TimeInterval(item["expiration_date"].int64Value ?? 0))
            parsed.append(
                WalletStarSubscription(
                    id: id,
                    chatId: chatId,
                    title: chat?.title ?? "Telegram Channel",
                    avatarFileId: chat?.avatarFileId,
                    starCountPerPeriod: stars,
                    periodSeconds: period,
                    expirationDate: exp,
                    isCanceled: item["is_canceled"].boolValue ?? false,
                    isExpiring: item["is_expiring"].boolValue ?? false
                )
            )
        }
        starSubscriptions = parsed
    }

    private func loadStarLedger(reset: Bool) async {
        guard store.authState.isReady, let myId = store.currentUser?.id else { return }
        isLoadingStars = true
        starsError = nil
        do {
            let resp = try await store.engine.send([
                "@type": "getStarTransactions",
                "owner_id": [
                    "@type": "messageSenderUser",
                    "user_id": .int(myId)
                ],
                "subscription_id": "",
                "direction": .null,
                "offset": .string(reset ? "" : nextTransactionsOffset),
                "limit": 50
            ])
            withAnimation(walletSpring) {
                starBalance = resp["star_amount"]["star_count"].int64Value ?? resp["star_count"].int64Value ?? starBalance
                nanostarBalance = resp["star_amount"]["nanostar_count"].int32Value ?? 0
            }
            nextTransactionsOffset = resp["next_offset"].stringValue ?? ""

            let batch = await parseTransactions(resp["transactions"].arrayValue ?? [])
            if reset {
                starTransactions = batch
            } else {
                let existing = Set(starTransactions.map(\.id))
                starTransactions.append(contentsOf: batch.filter { !existing.contains($0.id) })
            }
        } catch {
            starsError = error.message
        }
        isLoadingStars = false
    }

    private func loadMoreStarTransactions() async {
        guard !nextTransactionsOffset.isEmpty, !isLoadingStars else { return }
        await loadStarLedger(reset: false)
    }

    private func parseTransactions(_ rawList: [TDJSON]) async -> [WalletStarTransaction] {
        var result: [WalletStarTransaction] = []
        for item in rawList {
            let id = item["id"].stringValue ?? UUID().uuidString
            let stars = item["star_amount"]["star_count"].int64Value ?? item["star_count"].int64Value ?? 0
            let nanos = item["star_amount"]["nanostar_count"].int32Value ?? 0
            let isRefund = item["is_refund"].boolValue ?? false
            let ts = Date(timeIntervalSince1970: TimeInterval(item["date"].int64Value ?? 0))
            let typeNode = item["type"]
            let typeName = typeNode.typeName ?? ""

            var peerId: Int64?
            var avatarFileId: Int32?
            var peerName: String?

            if let uid = typeNode["user_id"].int64Value, uid != 0 {
                peerId = uid
                if store.usersById[uid] == nil,
                   let uJson = try? await store.engine.send(["@type": "getUser", "user_id": .int(uid)]),
                   let profile = TDLibMapper.parseUser(uJson)
                {
                    store.usersById[uid] = profile
                }
                peerName = store.usersById[uid]?.fullName
                avatarFileId = store.usersById[uid]?.avatarFileId
            } else if let cid = typeNode["chat_id"].int64Value, cid != 0 {
                peerId = cid
                if store.dialogsById[cid] == nil,
                   let cJson = try? await store.engine.send(["@type": "getChat", "chat_id": .int(cid)])
                {
                    store.ingestChat(cJson)
                }
                peerName = store.dialogsById[cid]?.title
                avatarFileId = store.dialogsById[cid]?.avatarFileId
            } else if let senderUid = typeNode["owner_id"]["user_id"].int64Value, senderUid != 0 {
                peerId = senderUid
                peerName = store.usersById[senderUid]?.fullName
                avatarFileId = store.usersById[senderUid]?.avatarFileId
            }

            let meta = Self.describeStarTransactionType(typeName, typeNode: typeNode, resolvedPeerName: peerName)
            result.append(
                WalletStarTransaction(
                    id: id,
                    starCount: stars,
                    nanostarCount: nanos,
                    date: ts,
                    title: meta.title,
                    subtitle: meta.subtitle,
                    categoryIcon: meta.icon,
                    peerId: peerId,
                    avatarFileId: avatarFileId,
                    isRefund: isRefund
                )
            )
        }
        return result
    }

    private static func describeStarTransactionType(
        _ typeName: String,
        typeNode: TDJSON,
        resolvedPeerName: String?
    ) -> (title: String, subtitle: String, icon: String) {
        switch typeName {
        case "starTransactionTypeAppStoreDeposit":
            return ("App Store Top-Up", "Telegram Stars Deposit", "apple.logo")
        case "starTransactionTypeGooglePlayDeposit":
            return ("Google Play Top-Up", "Telegram Stars Deposit", "bag.fill")
        case "starTransactionTypeFragmentDeposit":
            return ("Fragment Top-Up", "TON / Fragment Deposit", "bolt.horizontal.circle.fill")
        case "starTransactionTypeFragmentWithdrawal":
            return ("Fragment Withdrawal", "Stars Payout", "arrow.up.right.circle.fill")
        case "starTransactionTypeUserDeposit":
            return (resolvedPeerName ?? "Gifted Stars", "Stars Gift Received", "gift.fill")
        case "starTransactionTypeGiveawayDeposit":
            return (resolvedPeerName ?? "Giveaway Prize", "Channel Giveaway", "sparkles")
        case "starTransactionTypePremiumBotDeposit":
            return ("Premium Bot Top-Up", "Telegram Stars Deposit", "star.circle.fill")
        case "starTransactionTypeBotInvoicePurchase", "starTransactionTypeBotInvoiceSale":
            let product = typeNode["product_info"]["title"].stringValue
            return (resolvedPeerName ?? product ?? "Mini App Purchase", product ?? "Bot Invoice", "bag.fill")
        case "starTransactionTypeBotPaidMediaPurchase", "starTransactionTypeBotPaidMediaSale",
             "starTransactionTypeChannelPaidMediaPurchase", "starTransactionTypeChannelPaidMediaSale":
            return (resolvedPeerName ?? "Paid Media", "Unlocked Media Content", "photo.stack.fill")
        case "starTransactionTypeChannelPaidReactionSend", "starTransactionTypeChannelPaidReactionReceive":
            return (resolvedPeerName ?? "Star Reaction", "Creator Support Reaction", "star.bubble.fill")
        case "starTransactionTypeChannelSubscriptionPurchase", "starTransactionTypeChannelSubscriptionSale",
             "starTransactionTypeBotSubscriptionPurchase", "starTransactionTypeBotSubscriptionSale":
            return (resolvedPeerName ?? "Star Subscription", "Monthly Membership", "sparkles.rectangle.stack.fill")
        case "starTransactionTypeGiftPurchase", "starTransactionTypeGiftSale", "starTransactionTypeGiftTransfer", "starTransactionTypeGiftUpgrade":
            return (resolvedPeerName ?? "Star Gift", "Collectible / Profile Gift", "gift.fill")
        case "starTransactionTypeAffiliateProgramCommission":
            return (resolvedPeerName ?? "Affiliate Commission", "Mini App Referral", "percent")
        default:
            let pretty = typeName
                .replacing("starTransactionType", with: "")
                .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            return (resolvedPeerName ?? (pretty.isEmpty ? "Telegram Stars" : pretty), pretty.isEmpty ? "Ledger Entry" : pretty, "star.fill")
        }
    }

    private static func formatMinorCurrency(amount: Int64, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        let divisor: Double = (currency == "JPY" || currency == "KRW" || currency == "VND") ? 1.0 : 100.0
        return formatter.string(from: NSNumber(value: Double(amount) / divisor)) ?? "\(amount) \(currency)"
    }

    private func openTopUpBotOrLink(for option: WalletStarTopUpOption) {
        if let url = URL(string: "https://t.me/PremiumBot?start=stars") {
            NSWorkspace.shared.open(url)
        }
        dismiss()
    }

    private func toggleSubscription(_ sub: WalletStarSubscription) async {
        do {
            if sub.isCanceled {
                _ = try await store.engine.send([
                    "@type": "reuseStarSubscription",
                    "subscription_id": .string(sub.id)
                ])
            } else {
                _ = try await store.engine.send([
                    "@type": "cancelStarSubscription",
                    "subscription_id": .string(sub.id),
                    "is_canceled": true
                ])
            }
            await loadStarSubscriptions()
        } catch {
            store.presentToast(error.message, kind: .error)
        }
    }

    // MARK: - Passport Unlock, Parse & Save

    private func unlockPassport() {
        let password = twoFactorPassword
        guard !password.isEmpty else { return }
        isLoadingPassport = true
        passportError = nil

        Task {
            do {
                let resp = try await store.engine.send([
                    "@type": "getAllPassportElements",
                    "password": .string(password)
                ])
                let items = Self.parsePassportElements(resp["elements"].arrayValue ?? [])
                withAnimation(walletSpring) {
                    passportElements = items
                    hasUnlockedPassport = true
                    unlockedPasswordSession = password
                    twoFactorPassword = ""
                }
            } catch let tdErr as TDLibError {
                passportError = tdErr.message
                if !reduceMotion {
                    withAnimation(.spring(response: 0.12, dampingFraction: 0.35)) {
                        passwordShakeOffset = 10
                    }
                    try? await Task.sleep(for: .milliseconds(120))
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
                        passwordShakeOffset = 0
                    }
                }
            } catch {
                passportError = error.localizedDescription
            }
            isLoadingPassport = false
        }
    }

    private static func parsePassportElements(_ elements: [TDJSON]) -> [WalletPassportElement] {
        var items: [WalletPassportElement] = []
        for el in elements {
            let rawType = el.typeName ?? "passportElement"
            let deleteType = rawType.replacing("passportElement", with: "passportElementType")
            let meta = describePassportElement(el, rawType: rawType)
            items.append(
                WalletPassportElement(
                    typeName: deleteType,
                    title: meta.title,
                    summary: meta.summary,
                    icon: meta.icon,
                    isVerified: true
                )
            )
        }
        return items
    }

    private static func describePassportElement(_ el: TDJSON, rawType: String) -> (title: String, summary: String, icon: String) {
        switch rawType {
        case "passportElementPersonalDetails":
            let pd = el["personal_details"]
            let full = [pd["first_name"].stringValue, pd["last_name"].stringValue]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let cc = pd["country_code"].stringValue ?? ""
            return ("Personal Details", [full, cc].filter { !$0.isEmpty }.joined(separator: " · "), "person.text.rectangle.fill")
        case "passportElementPassport":
            let num = el["passport"]["number"].stringValue ?? "Encrypted passport scan"
            return ("Passport", num, "globe")
        case "passportElementDriverLicense":
            let num = el["driver_license"]["number"].stringValue ?? "Encrypted driver license"
            return ("Driver License", num, "car.fill")
        case "passportElementIdentityCard":
            let num = el["identity_card"]["number"].stringValue ?? "Encrypted national ID"
            return ("Identity Card", num, "creditcard.and.123")
        case "passportElementInternalPassport":
            let num = el["internal_passport"]["number"].stringValue ?? "Encrypted internal passport"
            return ("Internal Passport", num, "book.closed.fill")
        case "passportElementAddress":
            let addr = el["address"]
            let parts = [
                addr["street_line1"].stringValue,
                addr["city"].stringValue,
                addr["post_code"].stringValue,
                addr["country_code"].stringValue
            ].compactMap { $0 }.filter { !$0.isEmpty }
            return ("Residential Address", parts.isEmpty ? "Saved address" : parts.joined(separator: ", "), "house.fill")
        case "passportElementPhoneNumber":
            return ("Phone Number", el["phone_number"].stringValue ?? "Verified phone", "phone.fill")
        case "passportElementEmailAddress":
            return ("Email Address", el["email_address"].stringValue ?? "Verified email", "envelope.fill")
        case "passportElementBankStatement":
            return ("Bank Statement", "Verified financial statement", "building.columns.fill")
        case "passportElementUtilityBill":
            return ("Utility Bill", "Verified proof of address", "bolt.fill")
        default:
            let clean = rawType
                .replacing("passportElement", with: "")
                .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            return (clean.isEmpty ? "Identity Document" : clean, "Encrypted in Telegram Passport", "checkmark.shield.fill")
        }
    }

    private func saveDraftPassportElement() async {
        guard !unlockedPasswordSession.isEmpty else { return }
        let elementJSON: TDJSON
        switch addPassportKind {
        case .personalDetails:
            elementJSON = [
                "@type": "inputPassportElementPersonalDetails",
                "personal_details": [
                    "@type": "personalDetails",
                    "first_name": .string(draftFirstName.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "middle_name": "",
                    "last_name": .string(draftLastName.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "native_first_name": "",
                    "native_middle_name": "",
                    "native_last_name": "",
                    "birthdate": [
                        "@type": "date",
                        "day": .int(Int64(Int(draftBirthDay) ?? 1)),
                        "month": .int(Int64(Int(draftBirthMonth) ?? 1)),
                        "year": .int(Int64(Int(draftBirthYear) ?? 1998))
                    ],
                    "gender": "male",
                    "country_code": .string(draftCountryCode.uppercased()),
                    "residence_country_code": .string(draftCountryCode.uppercased())
                ]
            ]
        case .address:
            elementJSON = [
                "@type": "inputPassportElementAddress",
                "address": [
                    "@type": "address",
                    "street_line1": .string(draftStreet.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "street_line2": "",
                    "city": .string(draftCity.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "state": "",
                    "post_code": .string(draftPostCode.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "country_code": .string(draftCountryCode.uppercased())
                ]
            ]
        }

        do {
            _ = try await store.engine.send([
                "@type": "setPassportElement",
                "element": elementJSON,
                "password": .string(unlockedPasswordSession)
            ])
            let refreshed = try await store.engine.send([
                "@type": "getAllPassportElements",
                "password": .string(unlockedPasswordSession)
            ])
            withAnimation(walletSpring) {
                passportElements = Self.parsePassportElements(refreshed["elements"].arrayValue ?? [])
            }
            isAddPassportPresented = false
        } catch {
            store.presentToast(error.message, kind: .error)
        }
    }

    private func deletePassportElement(typeName: String) {
        Task {
            do {
                _ = try await store.engine.send([
                    "@type": "deletePassportElement",
                    "type": ["@type": .string(typeName)]
                ])
                withAnimation(walletSpring) {
                    passportElements.removeAll { $0.typeName == typeName }
                }
            } catch let tdErr as TDLibError {
                passportError = tdErr.message
            } catch {
                passportError = error.localizedDescription
            }
        }
    }
}
