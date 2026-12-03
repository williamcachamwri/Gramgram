import AppKit
import SwiftUI

// MARK: - Wallet Pass Identifiers & Data Models

enum WalletPassKind: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case stars = 0
    case subscriptions = 1
    case passport = 2

    var id: Int { rawValue }

    var passTitle: String {
        switch self {
        case .stars: "Telegram Stars"
        case .subscriptions: "Subscriptions"
        case .passport: "Telegram Passport"
        }
    }
}

struct WalletStarTransaction: Identifiable, Hashable, Sendable {
    let id: String
    let starCount: Int64
    let nanostarCount: Int32
    let date: Date
    let title: String
    let subtitle: String
    let categoryIcon: String
    let peerId: Int64?
    let avatarFileId: Int32?
    let isRefund: Bool

    var isIncoming: Bool { starCount > 0 || (starCount == 0 && nanostarCount > 0) }
}

struct WalletStarSubscription: Identifiable, Hashable, Sendable {
    let id: String
    let chatId: Int64
    let title: String
    let avatarFileId: Int32?
    let starCountPerPeriod: Int64
    let periodSeconds: Int32
    let expirationDate: Date
    let isCanceled: Bool
    let isExpiring: Bool
}

struct WalletStarTopUpOption: Identifiable, Hashable, Sendable {
    let id: String
    let starCount: Int64
    let formattedPrice: String
    let isAdditional: Bool
}

struct WalletPassportElement: Identifiable, Hashable, Sendable {
    let typeName: String
    let title: String
    let summary: String
    let icon: String
    let isVerified: Bool

    var id: String { typeName }
}

// MARK: - Apple Wallet Pass Geometry Constants

enum AppleWalletMetrics {
    static let cardWidth: CGFloat = 440
    static let cardHeight: CGFloat = 276 // Exact ISO/IEC 7810 ID-1 credit-card aspect ratio (1.594)
    static let cornerRadius: CGFloat = 20
    static let stackRevealStep: CGFloat = 66
    static let tuckedTrayPeekHeight: CGFloat = 54
    static let tuckedTrayStep: CGFloat = 11

    /// Progressive boundary resistance from WWDC18 Designing Fluid Interfaces.
    static func rubberband(_ overshoot: CGFloat, dimension: CGFloat, constant: CGFloat = 0.52) -> CGFloat {
        guard dimension > 0 else { return 0 }
        return (overshoot * dimension * constant) / (dimension + constant * abs(overshoot))
    }

    /// Exponential deceleration endpoint projection matching iOS/macOS scroll & Wallet physics.
    static func projectMomentum(velocity: CGFloat, decelerationRate: CGFloat = 0.992) -> CGFloat {
        (velocity / 1000.0) * decelerationRate / (1.0 - decelerationRate)
    }
}

// MARK: - Two-Sided 3D Flipping Apple Wallet Card Container

struct AppleWalletPhysicalPassView: View {
    let kind: WalletPassKind
    let isFocused: Bool
    let isFlipped: Bool
    let tilt: CGPoint // normalized [-1...1] pointer offset
    let holderName: String
    let holderHandle: String
    let holderUserId: Int64
    let holderAvatarURL: URL?

    // Stars data
    let starBalance: Int64
    let nanostarBalance: Int32
    let transactionCount: Int

    // Subscriptions data
    let activeSubscriptionsCount: Int
    let monthlySubscriptionStars: Int64

    // Passport data
    let isPassportUnlocked: Bool
    let passportElementCount: Int
    let hasTwoStepPassword: Bool

    let onToggleFlip: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppleWalletMetrics.cornerRadius, style: .continuous)
        let flipDegrees: Double = (isFocused && isFlipped) ? 180.0 : 0.0
        let pitchDegrees: Double = (isFocused && !isFlipped && !reduceMotion) ? Double(-tilt.y * 4.5) : 0
        let rollDegrees: Double = (isFocused && !isFlipped && !reduceMotion) ? Double(tilt.x * 5.2) : 0

        ZStack {
            frontFace
                .opacity(isFlipped && isFocused ? 0 : 1)

            backFace
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(isFlipped && isFocused ? 1 : 0)
        }
        .frame(width: AppleWalletMetrics.cardWidth, height: AppleWalletMetrics.cardHeight)
        .clipShape(shape)
        .overlay {
            // Overhead specular rim catchlight
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        kind == .subscriptions ? Color.white.opacity(0.92) : Color.white.opacity(0.36),
                        kind == .subscriptions ? Color.black.opacity(0.10) : Color.white.opacity(0.10),
                        kind == .subscriptions ? Color.black.opacity(0.18) : Color.white.opacity(0.05)
                    ],
                    startPoint: UnitPoint(x: 0.25 + tilt.x * 0.2, y: 0),
                    endPoint: UnitPoint(x: 0.75 - tilt.x * 0.2, y: 1)
                ),
                lineWidth: 1.0
            )
        }
        .shadow(color: Color.black.opacity(isFocused ? 0.34 : 0.24), radius: isFocused ? 24 : 14, x: 0, y: isFocused ? 14 : 6)
        .shadow(color: Color.black.opacity(0.14), radius: 3, x: 0, y: -1)
        .rotation3DEffect(
            .degrees(reduceMotion ? 0 : flipDegrees),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.42
        )
        .rotation3DEffect(
            .degrees(pitchDegrees),
            axis: (x: 1, y: 0, z: 0),
            perspective: 0.55
        )
        .rotation3DEffect(
            .degrees(rollDegrees),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.55
        )
    }

    // MARK: - Front Faces

    @ViewBuilder
    private var frontFace: some View {
        switch kind {
        case .stars:
            appleCashStarsFront
        case .subscriptions:
            appleCardTitaniumSubscriptionsFront
        case .passport:
            appleDigitalIDPassportFront
        }
    }

    /// Modeled after Apple Cash: matte obsidian card with rainbow prismatic dot-matrix shimmer and bold tabular balance.
    private var appleCashStarsFront: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.09, blue: 0.12),
                    Color(red: 0.04, green: 0.04, blue: 0.06),
                    Color(red: 0.09, green: 0.10, blue: 0.15)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            AppleCashIridescentMatrixCanvas(tilt: tilt, isAnimated: isFocused && !reduceMotion)
                .blendMode(.screen)
                .opacity(0.86)

            specularSheenOverlay(intensity: 0.18)

            VStack(alignment: .leading, spacing: 0) {
                // Top 56pt strip — always visible in stacked Wallet deck
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 1.0, green: 0.86, blue: 0.32),
                                            Color(red: 0.96, green: 0.62, blue: 0.12)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 24, height: 24)
                            Image(systemName: "star.fill")
                                .font(.system(size: 12, weight: .black))
                                .foregroundStyle(Color.black.opacity(0.86))
                        }

                        Text("Stars Cash")
                            .font(.system(size: 16.5, weight: .semibold, design: .rounded))
                            .tracking(-0.3)
                            .foregroundStyle(Color.white)
                    }

                    Spacer()

                    if isFocused {
                        passInfoFlipButton(darkForeground: false)
                    } else {
                        Text("★ \(starBalance.formatted())")
                            .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.92))
                    }
                }

                Spacer()

                VStack(alignment: .leading, spacing: 4) {
                    Text("AVAILABLE BALANCE")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(Color.white.opacity(0.54))

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("★")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [
                                        Color(red: 1.0, green: 0.89, blue: 0.42),
                                        Color(red: 0.98, green: 0.67, blue: 0.18)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                        Text(formattedStarsHeadline)
                            .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                            .tracking(-1.0)
                            .foregroundStyle(Color.white)
                            .contentTransition(.numericText(value: Double(starBalance)))
                    }
                }

                Spacer(minLength: 14)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(holderName.isEmpty ? "Telegram Member" : holderName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.86))
                            .lineLimit(1)
                        if !holderHandle.isEmpty {
                            Text(holderHandle)
                                .font(.system(size: 11, weight: .regular).monospaced())
                                .foregroundStyle(Color.white.opacity(0.5))
                        }
                    }

                    Spacer()

                    Image(systemName: "wave.3.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.52))
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
        }
    }

    /// Modeled after Apple Card: laser-etched brushed white/silver titanium metallic pass.
    private var appleCardTitaniumSubscriptionsFront: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.96, green: 0.965, blue: 0.975),
                    Color(red: 0.86, green: 0.875, blue: 0.90),
                    Color(red: 0.93, green: 0.935, blue: 0.95)
                ],
                startPoint: UnitPoint(x: 0.15 + tilt.x * 0.15, y: 0.05),
                endPoint: UnitPoint(x: 0.85 - tilt.x * 0.15, y: 0.95)
            )

            // Subtle Apple Card prismatic titanium wash when tilted
            RadialGradient(
                colors: [
                    Color(red: 1.0, green: 0.82, blue: 0.64).opacity(isFocused ? 0.28 : 0.14),
                    Color(red: 0.68, green: 0.84, blue: 1.0).opacity(isFocused ? 0.26 : 0.12),
                    Color.clear
                ],
                center: UnitPoint(x: 0.52 + tilt.x * 0.26, y: 0.48 + tilt.y * 0.24),
                startRadius: 12,
                endRadius: 240
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(red: 0.14, green: 0.15, blue: 0.18))
                        Text("Subscriptions")
                            .font(.system(size: 16.5, weight: .semibold, design: .rounded))
                            .tracking(-0.3)
                            .foregroundStyle(Color(red: 0.12, green: 0.13, blue: 0.16))
                    }

                    Spacer()

                    if isFocused {
                        passInfoFlipButton(darkForeground: true)
                    } else {
                        Text("\(activeSubscriptionsCount) Active")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(red: 0.28, green: 0.30, blue: 0.35))
                    }
                }

                Spacer()

                // Laser-etched EMV chip silhouette
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.80, green: 0.78, blue: 0.72),
                                Color(red: 0.68, green: 0.67, blue: 0.62)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 40, height: 30)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.16), lineWidth: 0.7)
                    }

                Spacer(minLength: 18)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(holderName.isEmpty ? "Telegram Member" : holderName)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.16, green: 0.17, blue: 0.21))
                            .lineLimit(1)
                        Text(
                            activeSubscriptionsCount == 0
                                ? "No recurring Star memberships"
                                : "\(activeSubscriptionsCount) active · ★ \(monthlySubscriptionStars.formatted())/mo"
                        )
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color(red: 0.38, green: 0.40, blue: 0.46))
                    }

                    Spacer()

                    Text("TITANIUM")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.3)
                        .foregroundStyle(Color.black.opacity(0.32))
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
        }
    }

    /// Modeled after Apple Wallet Digital ID / Passport: sovereign security guilloché + holographic crest + MRZ strip.
    private var appleDigitalIDPassportFront: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.09, green: 0.13, blue: 0.26),
                    Color(red: 0.16, green: 0.11, blue: 0.26),
                    Color(red: 0.06, green: 0.08, blue: 0.17)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            PassportGuillocheSecurityCanvas(tilt: tilt)
                .opacity(0.55)

            specularSheenOverlay(intensity: 0.22)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.62, green: 0.88, blue: 1.0),
                                        Color(red: 0.86, green: 0.74, blue: 1.0)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        VStack(alignment: .leading, spacing: 0) {
                            Text("PASSPORT")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(1.6)
                                .foregroundStyle(Color(red: 0.74, green: 0.84, blue: 1.0))
                            Text("Telegram Identity")
                                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.white)
                        }
                    }

                    Spacer()

                    if isFocused {
                        HStack(spacing: 8) {
                            passportStatusPill
                            passInfoFlipButton(darkForeground: false)
                        }
                    } else {
                        passportStatusPill
                    }
                }

                Spacer()

                HStack(alignment: .center, spacing: 14) {
                    PeerAvatarView(
                        peerID: holderUserId,
                        title: holderName.isEmpty ? "ID" : holderName,
                        avatarURL: holderAvatarURL,
                        size: 56
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("HOLDER")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(Color.white.opacity(0.50))
                        Text((holderName.isEmpty ? "TELEGRAM USER" : holderName).uppercased())
                            .font(.system(size: 15.5, weight: .bold))
                            .tracking(0.3)
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        Text(
                            isPassportUnlocked
                                ? "\(passportElementCount) verified \(passportElementCount == 1 ? "credential" : "credentials") in vault"
                                : (hasTwoStepPassword ? "End-to-end encrypted · 2FA protected" : "Two-Step Verification required")
                        )
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.68))
                    }

                    Spacer()

                    // Holographic sovereign seal that shifts color with pointer tilt
                    ZStack {
                        Circle()
                            .fill(
                                AngularGradient(
                                    colors: [
                                        Color(red: 0.45, green: 0.92, blue: 0.98),
                                        Color(red: 0.96, green: 0.78, blue: 0.42),
                                        Color(red: 0.86, green: 0.56, blue: 1.0),
                                        Color(red: 0.45, green: 0.92, blue: 0.98)
                                    ],
                                    center: .center,
                                    angle: .degrees(Double(tilt.x * 55 + tilt.y * 40))
                                )
                            )
                            .opacity(0.28)
                            .frame(width: 48, height: 48)
                        Image(systemName: isPassportUnlocked ? "lock.open.shield" : "lock.shield")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.86))
                    }
                }

                Spacer(minLength: 14)

                // Machine-Readable Zone (MRZ) subtle footer line
                Text(mrzFooterLine)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(Color.white.opacity(0.36))
                    .lineLimit(1)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
    }

    private var passportStatusPill: some View {
        HStack(spacing: 4) {
            Image(systemName: isPassportUnlocked ? "checkmark.seal.fill" : "lock.fill")
                .font(.system(size: 10, weight: .bold))
            Text(isPassportUnlocked ? "UNLOCKED" : "LOCKED")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
        }
        .foregroundStyle(isPassportUnlocked ? Color(red: 0.46, green: 0.96, blue: 0.68) : Color.white.opacity(0.82))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.12)))
    }

    // MARK: - Back Face (3D Card Flip Inspection)

    private var backFace: some View {
        let isLightCard = (kind == .subscriptions)
        let primaryText = isLightCard ? Color(red: 0.12, green: 0.13, blue: 0.16) : Color.white
        let secondaryText = isLightCard ? Color(red: 0.36, green: 0.38, blue: 0.44) : Color.white.opacity(0.66)

        return ZStack {
            if isLightCard {
                Color(red: 0.90, green: 0.91, blue: 0.93)
            } else {
                Color(red: 0.08, green: 0.09, blue: 0.14)
            }

            VStack(alignment: .leading, spacing: 12) {
                // Magnetic / optical security stripe at top of card back
                Rectangle()
                    .fill(isLightCard ? Color.black.opacity(0.75) : Color.white.opacity(0.12))
                    .frame(height: 34)
                    .padding(.horizontal, -22)

                HStack {
                    Text("\(kind.passTitle) · Pass Details")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(primaryText)
                    Spacer()
                    Button {
                        onToggleFlip()
                    } label: {
                        Label("Done", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(isLightCard ? Color.black.opacity(0.08) : Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 6) {
                    switch kind {
                    case .stars:
                        backDetailRow("Account Holder", value: holderName.isEmpty ? "Telegram User" : holderName, primary: primaryText, secondary: secondaryText)
                        backDetailRow("Exact Balance", value: formattedStarsExact, primary: primaryText, secondary: secondaryText)
                        backDetailRow("Recent Entries", value: "\(transactionCount) loaded", primary: primaryText, secondary: secondaryText)
                        Text("Telegram Stars pay for digital goods, mini apps, creator reactions, and channel memberships across Telegram.")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryText)
                            .padding(.top, 4)
                    case .subscriptions:
                        backDetailRow("Active Subscriptions", value: "\(activeSubscriptionsCount)", primary: primaryText, secondary: secondaryText)
                        backDetailRow("Recurring Total", value: "★ \(monthlySubscriptionStars.formatted()) / month", primary: primaryText, secondary: secondaryText)
                        Text("Recurring channel and bot memberships renew automatically from your Telegram Stars balance until canceled.")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryText)
                            .padding(.top, 4)
                    case .passport:
                        backDetailRow("Encryption", value: "End-to-End 2FA Client Key", primary: primaryText, secondary: secondaryText)
                        backDetailRow("Stored Elements", value: isPassportUnlocked ? "\(passportElementCount)" : "Locked", primary: primaryText, secondary: secondaryText)
                        Text("Passport documents are encrypted on your device with your Two-Step Verification password. Telegram servers cannot read them.")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryText)
                            .padding(.top, 4)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
    }

    private func backDetailRow(_ label: String, value: String, primary: Color, secondary: Color) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(primary)
        }
    }

    private func passInfoFlipButton(darkForeground: Bool) -> some View {
        Button(action: onToggleFlip) {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(darkForeground ? Color(red: 0.14, green: 0.15, blue: 0.18) : Color.white)
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(darkForeground ? Color.black.opacity(0.08) : Color.white.opacity(0.16))
                )
        }
        .buttonStyle(TactilePressButtonStyle())
        .help("Pass Details")
        .accessibilityLabel("Flip pass for details")
    }

    private func specularSheenOverlay(intensity: Double) -> some View {
        LinearGradient(
            colors: [
                Color.clear,
                Color.white.opacity(intensity * 0.35),
                Color.white.opacity(intensity),
                Color.white.opacity(intensity * 0.25),
                Color.clear
            ],
            startPoint: UnitPoint(x: 0.15 + tilt.x * 0.35, y: 0.0 + tilt.y * 0.25),
            endPoint: UnitPoint(x: 0.85 + tilt.x * 0.35, y: 1.0 + tilt.y * 0.25)
        )
        .allowsHitTesting(false)
    }

    private var formattedStarsHeadline: String {
        if nanostarBalance > 0 {
            let frac = Double(starBalance) + Double(nanostarBalance) / 1_000_000_000.0
            return String(format: "%.2f", frac)
        }
        return starBalance.formatted()
    }

    private var formattedStarsExact: String {
        if nanostarBalance > 0 {
            return "\(starBalance.formatted()).\(String(format: "%02d", nanostarBalance / 10_000_000)) ★"
        }
        return "\(starBalance.formatted()) ★"
    }

    private var mrzFooterLine: String {
        let clean = holderName
            .uppercased()
            .filter { $0.isASCII && ($0.isLetter || $0 == " ") }
            .replacing(" ", with: "<")
        let padded = ("ID<TGP<<" + clean + String(repeating: "<", count: 44)).prefix(42)
        return String(padded)
    }
}

// MARK: - Apple Cash Iridescent Prismatic Micro-Dot Canvas

private struct AppleCashIridescentMatrixCanvas: View {
    let tilt: CGPoint
    let isAnimated: Bool

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let center = CGPoint(x: size.width * 0.72, y: size.height * 0.48)
            let cols = 28
            let rows = 17
            let stepX = size.width / CGFloat(cols)
            let stepY = size.height / CGFloat(rows)
            let phaseShift = Double(tilt.x * 0.38 + tilt.y * 0.28)

            for r in 0...rows {
                for c in 0...cols {
                    let x = CGFloat(c) * stepX
                    let y = CGFloat(r) * stepY
                    let dx = (x - center.x) / size.width
                    let dy = (y - center.y) / size.height
                    let dist = sqrt(dx * dx + dy * dy)
                    let angle = atan2(Double(dy), Double(dx)) / (2.0 * .pi)
                    let hue = (angle + Double(dist) * 1.35 + phaseShift + 2.0).truncatingRemainder(dividingBy: 1.0)
                    let radialFade = max(0.0, 1.0 - Double(dist) * 1.15)
                    let radius = 1.1 + radialFade * 1.85
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(Color(hue: hue, saturation: 0.72, brightness: 0.98, opacity: 0.14 + radialFade * 0.42))
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Sovereign Passport Security Guilloché Wave Canvas

private struct PassportGuillocheSecurityCanvas: View {
    let tilt: CGPoint

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let waveCount = 9
            let shift = tilt.x * 18.0
            for idx in 0..<waveCount {
                var path = Path()
                let baseY = size.height * (0.18 + CGFloat(idx) * 0.085)
                let amp: CGFloat = 14 + CGFloat(idx % 3) * 5
                let freq: CGFloat = 0.018 + CGFloat(idx) * 0.0014
                path.move(to: CGPoint(x: 0, y: baseY))
                var x: CGFloat = 0
                while x <= size.width {
                    let y = baseY + sin((x + shift) * freq + CGFloat(idx) * 0.7) * amp
                    path.addLine(to: CGPoint(x: x, y: y))
                    x += 8
                }
                let hue = (0.56 + Double(idx) * 0.035 + Double(tilt.y) * 0.08).truncatingRemainder(dividingBy: 1.0)
                context.stroke(
                    path,
                    with: .color(Color(hue: hue, saturation: 0.55, brightness: 0.95, opacity: 0.18)),
                    lineWidth: 0.85
                )
            }
        }
        .allowsHitTesting(false)
    }
}
