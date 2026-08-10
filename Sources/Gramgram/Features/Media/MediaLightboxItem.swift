import Foundation
import SwiftUI

/// Selective 4-corner continuous radii for standalone (`18pt` all around) vs captioned (`18pt` top, `0pt` bottom) media cards.
public struct MediaBubbleCornerRadii: Equatable, Hashable, Sendable {
    public var topLeading: CGFloat
    public var topTrailing: CGFloat
    public var bottomLeading: CGFloat
    public var bottomTrailing: CGFloat

    public init(
        topLeading: CGFloat = 18,
        topTrailing: CGFloat = 18,
        bottomLeading: CGFloat = 18,
        bottomTrailing: CGFloat = 18
    ) {
        self.topLeading = max(0, topLeading)
        self.topTrailing = max(0, topTrailing)
        self.bottomLeading = max(0, bottomLeading)
        self.bottomTrailing = max(0, bottomTrailing)
    }

    public init(uniform radius: CGFloat) {
        let clamped = max(0, radius)
        self.init(topLeading: clamped, topTrailing: clamped, bottomLeading: clamped, bottomTrailing: clamped)
    }

    public init(top: CGFloat, bottom: CGFloat) {
        self.init(topLeading: top, topTrailing: top, bottomLeading: bottom, bottomTrailing: bottom)
    }

    public var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topLeading,
            bottomLeadingRadius: bottomLeading,
            bottomTrailingRadius: bottomTrailing,
            topTrailingRadius: topTrailing,
            style: .continuous
        )
    }
}

/// Media item kind displayed inside `MediaLightboxWindowView` and `PhotoAlbumGridView`.
