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
    static let stackRevealStep: CGFloat = 68
    static let tuckedTrayPeekHeight: CGFloat = 98
    static let tuckedTrayStep: CGFloat = 44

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
            shape.strokeBorder(
                kind == .subscriptions ? Color.black.opacity(0.10) : Color.white.opacity(0.16),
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

    /// Wallet-style card: one flat color, a symbol and title top-left, a single large value bottom-left.
    private func cleanCard<Trailing: View>(
        top: Color,
        bottom: Color,
        symbol: String,
        title: String,
        caption: String,
        value: String,
        footer: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        ZStack {
            LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                    Spacer()
                    trailing()
                }
                .foregroundStyle(.white)

                Spacer()

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(caption)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                        Text(value)
                            .font(.system(size: 34, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    Spacer()
                    Text(footer)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
            }
            .padding(20)
        }
    }

    private var appleCashStarsFront: some View {
        cleanCard(
            top: Color(red: 0.16, green: 0.16, blue: 0.18),
            bottom: Color(red: 0.07, green: 0.07, blue: 0.08),
            symbol: "star.fill",
            title: "Stars",
            caption: "Balance",
            value: formattedStarsHeadline,
            footer: holderHandle
        ) {
            if isFocused {
                passInfoFlipButton(darkForeground: false)
            }
        }
    }

    private var appleCardTitaniumSubscriptionsFront: some View {
        cleanCard(
            top: Color(red: 0.20, green: 0.55, blue: 0.93),
            bottom: Color(red: 0.12, green: 0.38, blue: 0.78),
            symbol: "arrow.triangle.2.circlepath",
            title: "Subscriptions",
            caption: "Active",
            value: "\(activeSubscriptionsCount)",
            footer: activeSubscriptionsCount == 0 ? "" : "★ \(monthlySubscriptionStars.formatted()) / month"
        ) {
            if isFocused {
                passInfoFlipButton(darkForeground: false)
            }
        }
    }

    private var appleDigitalIDPassportFront: some View {
        cleanCard(
            top: Color(red: 0.24, green: 0.30, blue: 0.38),
            bottom: Color(red: 0.14, green: 0.18, blue: 0.24),
            symbol: "person.text.rectangle.fill",
            title: "Passport",
            caption: isPassportUnlocked ? "Documents" : "Status",
            value: isPassportUnlocked ? "\(passportElementCount)" : "Locked",
            footer: holderName
        ) {
            if isFocused {
                passInfoFlipButton(darkForeground: false)
            } else if !isPassportUnlocked {
                Image(systemName: "lock.fill").font(.system(size: 14, weight: .semibold))
            }
        }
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
