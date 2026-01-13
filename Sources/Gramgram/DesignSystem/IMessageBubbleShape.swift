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


}
