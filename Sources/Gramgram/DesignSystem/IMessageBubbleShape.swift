import SwiftUI

/// Authentic Apple Messages (iMessage) macOS Tahoe bubble shape with continuous `18pt` corners,
/// optional tight `6pt` inner-cluster corners, and the signature swept curved bubble tail.
///
/// Designed so short messages (`"Hi"`, `"Ok"`, `"..."`) form crisp intrinsic-width pills while
/// consecutive bubble walls stay pixel-aligned whether `hasTail` is `true` or `false`.
public struct IMessageBubbleShape: InsettableShape, Sendable {
    public var isOutgoing: Bool
    public var hasTail: Bool
    public var mergesWithPrevious: Bool
    public var mergesWithNext: Bool
    public var cornerRadius: CGFloat
    public var tightCornerRadius: CGFloat
    public var includesTailWithinBounds: Bool
    private var insetAmount: CGFloat = 0

    /// Creates an Apple Messages bubble shape.
    ///
    /// - Parameters:
    ///   - isOutgoing: `true` places the tail and cluster corners on the trailing (right) edge; `false` on leading (left).
    ///   - hasTail: `true` renders the curved iMessage tail at the bottom corner (use on the last bubble of a cluster).
    ///   - mergesWithPrevious: Tightens the top inner-cluster corner radius to `tightCornerRadius`.
    ///   - mergesWithNext: Tightens the bottom inner-cluster corner radius when `hasTail` is `false`.
    ///   - cornerRadius: Standard outer corner radius (`18pt` matching macOS Tahoe Messages).
    ///   - tightCornerRadius: Inner grouped corner radius (`6pt`) when `mergesWithPrevious`/`mergesWithNext` is enabled.
    ///   - includesTailWithinBounds: Set `true` when using `.clipShape(...)` on media so the tail stays inside `rect`.
    ///     Leave `false` (default) when using `.background(IMessageBubbleShape(...).fill(...))` so vertical bubble walls align.
    public init(
        isOutgoing: Bool,
        hasTail: Bool = true,
        mergesWithPrevious: Bool = false,
        mergesWithNext: Bool = false,
        cornerRadius: CGFloat = 18,
        tightCornerRadius: CGFloat = 6,
        includesTailWithinBounds: Bool = false
    ) {
        self.isOutgoing = isOutgoing
        self.hasTail = hasTail
        self.mergesWithPrevious = mergesWithPrevious
        self.mergesWithNext = mergesWithNext
        self.cornerRadius = cornerRadius
        self.tightCornerRadius = tightCornerRadius
        self.includesTailWithinBounds = includesTailWithinBounds
    }

    public func inset(by amount: CGFloat) -> IMessageBubbleShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let tailReserve: CGFloat = (hasTail && includesTailWithinBounds) ? 5.5 : 0
        var bodyRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        if tailReserve > 0 {
            if isOutgoing {
                bodyRect.size.width = max(0, bodyRect.width - tailReserve)
            } else {
                bodyRect.origin.x += tailReserve
                bodyRect.size.width = max(0, bodyRect.width - tailReserve)
            }
        }

        guard bodyRect.width > 4, bodyRect.height > 4 else {
            return Path(roundedRect: bodyRect, cornerRadius: 4)
        }

        let maxR = min(cornerRadius, bodyRect.width * 0.5, bodyRect.height * 0.5)
        let tightR = min(tightCornerRadius, maxR)

        if !hasTail {
            let radii: RectangleCornerRadii = if isOutgoing {
                RectangleCornerRadii(
                    topLeading: maxR,
                    bottomLeading: maxR,
                    bottomTrailing: mergesWithNext ? tightR : maxR,
                    topTrailing: mergesWithPrevious ? tightR : maxR
                )
            } else {
                RectangleCornerRadii(
                    topLeading: mergesWithPrevious ? tightR : maxR,
                    bottomLeading: mergesWithNext ? tightR : maxR,
                    bottomTrailing: maxR,
                    topTrailing: maxR
                )
            }
            return Path(roundedRect: bodyRect, cornerRadii: radii, style: .continuous)
        }

        let rightTailedPath = Self.buildRightTailedPath(
            in: bodyRect,
            outerRadius: maxR,
            topRightRadius: mergesWithPrevious ? tightR : maxR
        )

        if isOutgoing {
            return rightTailedPath
        } else {
            let mirror = CGAffineTransform(translationX: bodyRect.minX + bodyRect.maxX, y: 0)
                .scaledBy(x: -1, y: 1)
            return rightTailedPath.applying(mirror)
        }
    }

    private static func buildRightTailedPath(
        in rect: CGRect,
        outerRadius r: CGFloat,
        topRightRadius rTR: CGFloat
    ) -> Path {
        let minX = rect.minX
        let maxX = rect.maxX
        let minY = rect.minY
        let maxY = rect.maxY

        let tailStartOffsetY = min(14.0, max(8.0, rect.height * 0.42))
        let tailEntryY = max(minY + rTR, maxY - tailStartOffsetY)
        let tailBottomJoinX = max(minX + r, maxX - min(12.0, rect.width * 0.36))

        var path = Path()
        path.move(to: CGPoint(x: minX + r, y: minY))

        // Top edge + top-right corner
        path.addLine(to: CGPoint(x: maxX - rTR, y: minY))
        path.addArc(
            center: CGPoint(x: maxX - rTR, y: minY + rTR),
            radius: rTR,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )

        // Right vertical wall down to tail inflection
        path.addLine(to: CGPoint(x: maxX, y: tailEntryY))

        // Swept iMessage curved tail tip (`+5.0pt` outward) and concave underside tuck
        path.addCurve(
            to: CGPoint(x: maxX + 5.0, y: maxY + 0.4),
            control1: CGPoint(x: maxX, y: maxY - 4.2),
            control2: CGPoint(x: maxX + 2.0, y: maxY - 0.5)
        )
        path.addCurve(
            to: CGPoint(x: maxX - 4.0, y: maxY - 2.6),
            control1: CGPoint(x: maxX + 1.8, y: maxY + 1.1),
            control2: CGPoint(x: maxX - 1.5, y: maxY - 0.2)
        )
        path.addQuadCurve(
            to: CGPoint(x: tailBottomJoinX, y: maxY),
            control: CGPoint(x: maxX - 6.4, y: maxY)
        )

        // Bottom edge + bottom-left corner + left wall + top-left corner
        path.addLine(to: CGPoint(x: minX + r, y: maxY))
        path.addArc(
            center: CGPoint(x: minX + r, y: maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: minX, y: minY + r))
        path.addArc(
            center: CGPoint(x: minX + r, y: minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.closeSubpath()

        return path
    }
}

extension View {
    /// Applies the exact Apple Messages bubble fill (`#0A84FF`/`#007AFF` outgoing, `#262629`/`#E9E9EB` incoming)
    /// and curved `IMessageBubbleShape` without adding borders in standard contrast.
    public func iMessageBubbleBackground(
        isOutgoing: Bool,
        hasTail: Bool = true,
        mergesWithPrevious: Bool = false,
        mergesWithNext: Bool = false,
        colorScheme: ColorScheme,
        highContrast: Bool = false
    ) -> some View {
        let shape = IMessageBubbleShape(
            isOutgoing: isOutgoing,
            hasTail: hasTail,
            mergesWithPrevious: mergesWithPrevious,
            mergesWithNext: mergesWithNext
        )
        let fill = isOutgoing
            ? GramgramPalette.outgoingBubbleFill(colorScheme: colorScheme, highContrast: highContrast)
            : GramgramPalette.incomingBubbleFill(colorScheme: colorScheme, highContrast: highContrast)

        return self
            .background(shape.fill(fill))
            .overlay {
                if highContrast {
                    shape.strokeBorder(GramgramPalette.primaryLabel.opacity(0.42), lineWidth: 1)
                }
            }
    }
}
