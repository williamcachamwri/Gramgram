import AppKit
import SwiftUI

/// Sides of a grouped media mosaic touched by an individual cell (`tdesktop` `RectPart` port).
public struct AlbumCellSides: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let top = AlbumCellSides(rawValue: 1 << 0)
    public static let bottom = AlbumCellSides(rawValue: 1 << 1)
    public static let left = AlbumCellSides(rawValue: 1 << 2)
    public static let right = AlbumCellSides(rawValue: 1 << 3)
}

/// Computed cell frame and edge flags produced by `TDesktopGroupedMediaLayouter`.
public struct TDesktopAlbumCellPlacement: Equatable, Sendable {
    public let index: Int
    public let frame: CGRect
    public let sides: AlbumCellSides
}

/// Complete mosaic geometry returned by `TDesktopGroupedMediaLayouter.layout(...)`.
public struct TDesktopGroupLayoutResult: Equatable, Sendable {
    public let totalSize: CGSize
    public let placements: [TDesktopAlbumCellPlacement]
}

/// Faithful 1:1 Swift 6 port of `tdesktop/Telegram/SourceFiles/ui/grouped_layout.cpp` (`Ui::Layouter` + `Ui::ComplexLayouter`).
///
/// Classifies each item's real aspect ratio (`'w'` > 1.2, `'n'` < 0.8, `'q'` square-ish) and computes exact
/// mosaic placements for 1..10 photos/videos (`FourLeftAndOther` portrait hero left + 3 stacked right, `FourTopAndOther`,
/// `ThreeLeftAndOther`, `ThreeTopAndOther`, `TwoTopBottom`/`LeftRight`, and multi-row `ComplexLayouter` for 5..10 items).
public enum TDesktopGroupedMediaLayouter {
    private static func sRound(_ value: Double) -> Int {
        Int(value.rounded())
    }

    public static func layout(
        sizes: [CGSize],
        maxWidth: CGFloat,
        minWidth: CGFloat = 68,
        spacing: CGFloat = 2,
        fillsMaxWidth: Bool = true
    ) -> TDesktopGroupLayoutResult {
        guard !sizes.isEmpty else {
            return TDesktopGroupLayoutResult(totalSize: .zero, placements: [])
        }

        let maxW = max(120, Int(maxWidth.rounded()))
        let minW = max(36, min(Int(minWidth.rounded()), maxW / 3))
        let gap = max(1, Int(spacing.rounded()))

        let raw = Layouter(sizes: sizes, maxWidth: maxW, minWidth: minW, spacing: gap).layout()
        guard !raw.isEmpty else {
            return TDesktopGroupLayoutResult(totalSize: .zero, placements: [])
        }

        let naturalWidth = raw.map { $0.frame.maxX }.max() ?? CGFloat(maxW)
        let naturalHeight = raw.map { $0.frame.maxY }.max() ?? CGFloat(maxW)

        if !fillsMaxWidth || naturalWidth <= 0 || abs(naturalWidth - CGFloat(maxW)) <= 0.5 {
            return TDesktopGroupLayoutResult(
                totalSize: CGSize(width: naturalWidth, height: naturalHeight),
                placements: raw
            )
        }

        // Normalize horizontally to span 100.0% of `maxWidth` edge-to-edge (zero side void on captioned cards)
        let targetW = CGFloat(maxW)
        let scaleX = targetW / naturalWidth
        let scaleY: CGFloat = scaleX > 1.0 ? min(scaleX, 1.16) : 1.0
        let targetH = round(naturalHeight * scaleY)

        let normalized: [TDesktopAlbumCellPlacement] = raw.map { item in
            let x = item.sides.contains(.left) ? 0 : round(item.frame.minX * scaleX)
            let maxX = item.sides.contains(.right) ? targetW : round(item.frame.maxX * scaleX)
            let y = item.sides.contains(.top) ? 0 : round(item.frame.minY * scaleY)
            let maxY = item.sides.contains(.bottom) ? targetH : round(item.frame.maxY * scaleY)
            return TDesktopAlbumCellPlacement(
                index: item.index,
                frame: CGRect(x: x, y: y, width: max(1, maxX - x), height: max(1, maxY - y)),
                sides: item.sides
            )
        }

        return TDesktopGroupLayoutResult(
            totalSize: CGSize(width: targetW, height: targetH),
            placements: normalized
        )
    }

    // MARK: - `Ui::Layouter` (1..4 Items)

    private struct Layouter {
        let sizes: [CGSize]
        let ratios: [Double]
        let proportions: [Character]
        let count: Int
        let maxWidth: Int
        let maxHeight: Int
        let minWidth: Int
        let spacing: Int
        let averageRatio: Double
        let maxSizeRatio: Double

        init(sizes: [CGSize], maxWidth: Int, minWidth: Int, spacing: Int) {
            self.sizes = sizes
            let computedRatios: [Double] = sizes.map { sz in
                let w = max(1.0, Double(sz.width))
                let h = max(1.0, Double(sz.height))
                return min(max(w / h, 0.25), 4.0)
            }
            self.ratios = computedRatios
            self.proportions = computedRatios.map { r in
                if r > 1.2 { return "w" }
                if r < 0.8 { return "n" }
                return "q"
            }
            self.count = computedRatios.count
            self.maxWidth = maxWidth
            self.maxHeight = maxWidth
            self.minWidth = minWidth
            self.spacing = spacing
            self.averageRatio = (1.0 + computedRatios.reduce(0.0, +)) / Double(max(1, computedRatios.count))
            self.maxSizeRatio = Double(maxWidth) / Double(max(1, maxWidth))
        }

        func layout() -> [TDesktopAlbumCellPlacement] {
            if count == 0 { return [] }
            if count == 1 { return layoutOne() }

            if count >= 5 || ratios.contains(where: { $0 > 2.0 }) {
                return ComplexLayouter(
                    ratios: ratios,
                    averageRatio: averageRatio,
                    maxWidth: maxWidth,
                    minWidth: minWidth,
                    spacing: spacing
                ).layout()
            }

            if count == 2 { return layoutTwo() }
            if count == 3 { return layoutThree() }
            return layoutFour()
        }

        private func layoutOne() -> [TDesktopAlbumCellPlacement] {
            let width = maxWidth
            let rawH = Double(width) / ratios[0]
            let height = min(max(minWidth, sRound(rawH)), Int(Double(maxHeight) * 1.25))
            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: width, height: height),
                    sides: [.left, .top, .right, .bottom]
                )
            ]
        }

        private func layoutTwo() -> [TDesktopAlbumCellPlacement] {
            let propStr = String(proportions)
            if propStr == "ww",
               averageRatio > 1.4 * maxSizeRatio,
               (ratios[1] - ratios[0]) < 0.2
            {
                return layoutTwoTopBottom()
            } else if propStr == "ww" || propStr == "qq" {
                return layoutTwoLeftRightEqual()
            }
            return layoutTwoLeftRight()
        }

        private func layoutTwoTopBottom() -> [TDesktopAlbumCellPlacement] {
            let width = maxWidth
            let height = max(
                minWidth,
                sRound(min(Double(width) / ratios[0], min(Double(width) / ratios[1], Double(maxHeight - spacing) / 2.0)))
            )
            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: width, height: height),
                    sides: [.left, .top, .right]
                ),
                TDesktopAlbumCellPlacement(
                    index: 1,
                    frame: CGRect(x: 0, y: height + spacing, width: width, height: height),
                    sides: [.left, .bottom, .right]
                )
            ]
        }

        private func layoutTwoLeftRightEqual() -> [TDesktopAlbumCellPlacement] {
            let width = (maxWidth - spacing) / 2
            let secondWidth = maxWidth - width - spacing
            let height = max(
                minWidth,
                sRound(min(Double(width) / ratios[0], min(Double(width) / ratios[1], Double(maxHeight))))
            )
            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: width, height: height),
                    sides: [.top, .left, .bottom]
                ),
                TDesktopAlbumCellPlacement(
                    index: 1,
                    frame: CGRect(x: width + spacing, y: 0, width: secondWidth, height: height),
                    sides: [.top, .right, .bottom]
                )
            ]
        }

        private func layoutTwoLeftRight() -> [TDesktopAlbumCellPlacement] {
            let minimalWidth = sRound(Double(minWidth) * 1.5)
            let avail = Double(maxWidth - spacing)
            let secondWidth = min(
                sRound(max(0.4 * avail, (avail / ratios[0]) / (1.0 / ratios[0] + 1.0 / ratios[1]))),
                maxWidth - spacing - minimalWidth
            )
            let firstWidth = maxWidth - secondWidth - spacing
            let height = max(
                minWidth,
                min(maxHeight, sRound(min(Double(firstWidth) / ratios[0], Double(secondWidth) / ratios[1])))
            )
            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: firstWidth, height: height),
                    sides: [.top, .left, .bottom]
                ),
                TDesktopAlbumCellPlacement(
                    index: 1,
                    frame: CGRect(x: firstWidth + spacing, y: 0, width: secondWidth, height: height),
                    sides: [.top, .right, .bottom]
                )
            ]
        }

        private func layoutThree() -> [TDesktopAlbumCellPlacement] {
            if proportions[0] == "n" {
                return layoutThreeLeftAndOther()
            }
            return layoutThreeTopAndOther()
        }

        private func layoutThreeLeftAndOther() -> [TDesktopAlbumCellPlacement] {
            let firstHeight = maxHeight
            let thirdHeight = max(
                minWidth / 2,
                sRound(
                    min(
                        Double(maxHeight - spacing) / 2.0,
                        (ratios[1] * Double(maxWidth - spacing)) / (ratios[2] + ratios[1])
                    )
                )
            )
            let secondHeight = max(minWidth / 2, firstHeight - thirdHeight - spacing)
            let rightWidth = max(
                minWidth,
                sRound(
                    min(
                        Double(maxWidth - spacing) / 2.0,
                        min(Double(thirdHeight) * ratios[2], Double(secondHeight) * ratios[1])
                    )
                )
            )
            let leftWidth = max(minWidth, min(sRound(Double(firstHeight) * ratios[0]), maxWidth - spacing - rightWidth))

            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: leftWidth, height: firstHeight),
                    sides: [.top, .left, .bottom]
                ),
                TDesktopAlbumCellPlacement(
                    index: 1,
                    frame: CGRect(x: leftWidth + spacing, y: 0, width: rightWidth, height: secondHeight),
                    sides: [.top, .right]
                ),
                TDesktopAlbumCellPlacement(
                    index: 2,
                    frame: CGRect(x: leftWidth + spacing, y: secondHeight + spacing, width: rightWidth, height: thirdHeight),
                    sides: [.bottom, .right]
                )
            ]
        }

        private func layoutThreeTopAndOther() -> [TDesktopAlbumCellPlacement] {
            let firstWidth = maxWidth
            let firstHeight = max(
                minWidth,
                sRound(min(Double(firstWidth) / ratios[0], Double(maxHeight - spacing) * 0.66))
            )
            let secondWidth = (maxWidth - spacing) / 2
            let secondHeight = max(
                minWidth,
                min(
                    maxHeight - firstHeight - spacing,
                    sRound(min(Double(secondWidth) / ratios[1], Double(secondWidth) / ratios[2]))
                )
            )
            let thirdWidth = firstWidth - secondWidth - spacing

            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: firstWidth, height: firstHeight),
                    sides: [.left, .top, .right]
                ),
                TDesktopAlbumCellPlacement(
                    index: 1,
                    frame: CGRect(x: 0, y: firstHeight + spacing, width: secondWidth, height: secondHeight),
                    sides: [.bottom, .left]
                ),
                TDesktopAlbumCellPlacement(
                    index: 2,
                    frame: CGRect(x: secondWidth + spacing, y: firstHeight + spacing, width: thirdWidth, height: secondHeight),
                    sides: [.bottom, .right]
                )
            ]
        }

        private func layoutFour() -> [TDesktopAlbumCellPlacement] {
            if proportions[0] == "w" {
                return layoutFourTopAndOther()
            }
            return layoutFourLeftAndOther()
        }

        private func layoutFourTopAndOther() -> [TDesktopAlbumCellPlacement] {
            let w = maxWidth
            let h0 = max(
                minWidth,
                sRound(min(Double(w) / ratios[0], Double(maxHeight - spacing) * 0.66))
            )
            let h = max(
                minWidth / 2,
                sRound(Double(maxWidth - 2 * spacing) / (ratios[1] + ratios[2] + ratios[3]))
            )
            let w0 = max(
                minWidth,
                sRound(min(Double(maxWidth - 2 * spacing) * 0.4, Double(h) * ratios[1]))
            )
            let w2 = sRound(
                max(max(Double(minWidth), Double(maxWidth - 2 * spacing) * 0.33), Double(h) * ratios[3])
            )
            let w1 = max(minWidth / 2, w - w0 - w2 - 2 * spacing)
            let h1 = max(minWidth / 2, min(maxHeight - h0 - spacing, h))

            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: w, height: h0),
                    sides: [.left, .top, .right]
                ),
                TDesktopAlbumCellPlacement(
                    index: 1,
                    frame: CGRect(x: 0, y: h0 + spacing, width: w0, height: h1),
                    sides: [.bottom, .left]
                ),
                TDesktopAlbumCellPlacement(
                    index: 2,
                    frame: CGRect(x: w0 + spacing, y: h0 + spacing, width: w1, height: h1),
                    sides: [.bottom]
                ),
                TDesktopAlbumCellPlacement(
                    index: 3,
                    frame: CGRect(x: w0 + spacing + w1 + spacing, y: h0 + spacing, width: max(1, w - (w0 + spacing + w1 + spacing)), height: h1),
                    sides: [.right, .bottom]
                )
            ]
        }

        private func layoutFourLeftAndOther() -> [TDesktopAlbumCellPlacement] {
            let h = maxHeight
            let w0 = max(
                minWidth,
                sRound(min(Double(h) * ratios[0], Double(maxWidth - spacing) * 0.6))
            )
            let invSum = (1.0 / ratios[1]) + (1.0 / ratios[2]) + (1.0 / ratios[3])
            let w = max(minWidth, sRound(Double(maxHeight - 2 * spacing) / invSum))
            let h0 = max(minWidth / 2, sRound(Double(w) / ratios[1]))
            let h1 = max(minWidth / 2, sRound(Double(w) / ratios[2]))
            let h2 = max(minWidth / 2, h - h0 - h1 - 2 * spacing)
            let w1 = max(minWidth, min(maxWidth - w0 - spacing, w))

            return [
                TDesktopAlbumCellPlacement(
                    index: 0,
                    frame: CGRect(x: 0, y: 0, width: w0, height: h),
                    sides: [.top, .left, .bottom]
                ),
                TDesktopAlbumCellPlacement(
                    index: 1,
                    frame: CGRect(x: w0 + spacing, y: 0, width: w1, height: h0),
                    sides: [.top, .right]
                ),
                TDesktopAlbumCellPlacement(
                    index: 2,
                    frame: CGRect(x: w0 + spacing, y: h0 + spacing, width: w1, height: h1),
                    sides: [.right]
                ),
                TDesktopAlbumCellPlacement(
                    index: 3,
                    frame: CGRect(x: w0 + spacing, y: h0 + h1 + 2 * spacing, width: w1, height: h2),
                    sides: [.bottom, .right]
                )
            ]
        }
    }

    // MARK: - `Ui::ComplexLayouter` (5..10 Items & Wide Panoramas)

    private struct ComplexLayouter {
        struct Attempt {
            let lineCounts: [Int]
            let heights: [Double]
        }

        let ratios: [Double]
        let count: Int
        let maxWidth: Int
        let maxHeight: Int
        let minWidth: Int
        let spacing: Int
        let averageRatio: Double

        init(ratios: [Double], averageRatio: Double, maxWidth: Int, minWidth: Int, spacing: Int) {
            self.ratios = ratios.map { r in
                if averageRatio > 1.1 {
                    return min(max(r, 1.0), 2.75)
                } else {
                    return min(max(r, 0.6667), 1.0)
                }
            }
            self.count = ratios.count
            self.maxWidth = maxWidth
            self.maxHeight = (maxWidth * 4) / 3
            self.minWidth = minWidth
            self.spacing = spacing
            self.averageRatio = averageRatio
        }

        private func multiHeight(offset: Int, lineCount: Int) -> Double {
            let sum = ratios[offset..<(offset + lineCount)].reduce(0.0, +)
            return Double(maxWidth - (lineCount - 1) * spacing) / max(0.1, sum)
        }

        func layout() -> [TDesktopAlbumCellPlacement] {
            var attempts: [Attempt] = []

            func pushAttempt(_ lineCounts: [Int]) {
                var heights: [Double] = []
                heights.reserveCapacity(lineCounts.count)
                var offset = 0
                for c in lineCounts {
                    heights.append(multiHeight(offset: offset, lineCount: c))
                    offset += c
                }
                attempts.append(Attempt(lineCounts: lineCounts, heights: heights))
            }

            if count >= 2 {
                for first in 1..<count {
                    let second = count - first
                    if first <= 3 && second <= 3 {
                        pushAttempt([first, second])
                    }
                }
            }
            if count >= 3 {
                let maxSecond = (averageRatio < 0.85) ? 4 : 3
                for first in 1..<(count - 1) {
                    for second in 1..<(count - first) {
                        let third = count - first - second
                        if first <= 3 && second <= maxSecond && third <= 3 {
                            pushAttempt([first, second, third])
                        }
                    }
                }
            }
            if count >= 4 {
                for first in 1..<(count - 2) {
                    for second in 1..<(count - first - 1) {
                        for third in 1..<(count - first - second) {
                            let fourth = count - first - second - third
                            if first <= 3 && second <= 3 && third <= 3 && fourth <= 3 {
                                pushAttempt([first, second, third, fourth])
                            }
                        }
                    }
                }
            }

            if attempts.isEmpty {
                // Fallback chunking into rows of 3 for >10 items
                var fallbackCounts: [Int] = []
                var rem = count
                while rem > 0 {
                    let take = min(3, rem)
                    fallbackCounts.append(take)
                    rem -= take
                }
                pushAttempt(fallbackCounts)
            }

            var optimal = attempts[0]
            var optimalDiff = Double.greatestFiniteMagnitude

            for attempt in attempts {
                let lineCount = attempt.lineCounts.count
                let totalHeight = attempt.heights.reduce(0.0, +) + Double(spacing * (lineCount - 1))
                let minLineHeight = attempt.heights.min() ?? 0
                let bad1 = (minLineHeight < Double(minWidth)) ? 1.5 : 1.0
                var bad2 = 1.0
                for line in 1..<lineCount where attempt.lineCounts[line - 1] > attempt.lineCounts[line] {
                    bad2 = 1.5
                    break
                }
                let diff = abs(totalHeight - Double(maxHeight)) * bad1 * bad2
                if diff < optimalDiff {
                    optimalDiff = diff
                    optimal = attempt
                }
            }

            var placements: [TDesktopAlbumCellPlacement] = []
            placements.reserveCapacity(count)
            let rowCount = optimal.lineCounts.count
            var index = 0
            var y = 0

            for row in 0..<rowCount {
                let colCount = optimal.lineCounts[row]
                let lineHeight = optimal.heights[row]
                let height = max(minWidth / 2, sRound(lineHeight))
                var x = 0

                for col in 0..<colCount {
                    var sides: AlbumCellSides = []
                    if row == 0 { sides.insert(.top) }
                    if row == rowCount - 1 { sides.insert(.bottom) }
                    if col == 0 { sides.insert(.left) }
                    if col == colCount - 1 { sides.insert(.right) }

                    let ratio = ratios[index]
                    let width = (col == colCount - 1)
                        ? max(1, maxWidth - x)
                        : max(1, sRound(ratio * lineHeight))

                    placements.append(
                        TDesktopAlbumCellPlacement(
                            index: index,
                            frame: CGRect(x: x, y: y, width: width, height: height),
                            sides: sides
                        )
                    )
                    x += width + spacing
                    index += 1
                }
                y += height + spacing
            }

            return placements
        }
    }
}

/// Grouped Telegram media album mosaic (`mediaAlbumId`) powered by `TDesktopGroupedMediaLayouter`,
/// supporting 2..10 proportional photos/videos/GIFs, live leaf-level `FileTransferSlot` updates,
/// selective `UnevenRoundedRectangle` outer corner rounding, and Lightbox gallery navigation on click.
public struct PhotoAlbumGridView: View {
    public struct CellSlotPair {
        public var primary: FileTransferSlot?
        public var secondary: FileTransferSlot?
        public init(primary: FileTransferSlot? = nil, secondary: FileTransferSlot? = nil) {
            self.primary = primary
            self.secondary = secondary
        }
    }

    public let items: [MediaLightboxItem]
    public let maxWidth: CGFloat
    public var fillsMaxWidth: Bool
    public var cornerRadii: MediaBubbleCornerRadii
    public var slotPairsByItemID: [String: CellSlotPair] = [:]
    public var onMissingLocalFile: ((Int32) -> Void)? = nil
    public let onRequestDownload: ((Int32) -> Void)?

    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        items: [MediaLightboxItem],
        maxWidth: CGFloat = 368,
        fillsMaxWidth: Bool = true,
        cornerRadius: CGFloat = 18,
        topLeadingRadius: CGFloat? = nil,
        topTrailingRadius: CGFloat? = nil,
        bottomLeadingRadius: CGFloat? = nil,
        bottomTrailingRadius: CGFloat? = nil,
        topCorners: CGFloat? = nil,
        bottomCorners: CGFloat? = nil,
        onRequestDownload: ((Int32) -> Void)? = nil
    ) {
        self.items = items
        self.maxWidth = maxWidth
        self.fillsMaxWidth = fillsMaxWidth
        let tl = topLeadingRadius ?? topCorners ?? cornerRadius
        let tr = topTrailingRadius ?? topCorners ?? cornerRadius
        let bl = bottomLeadingRadius ?? bottomCorners ?? cornerRadius
        let br = bottomTrailingRadius ?? bottomCorners ?? cornerRadius
        self.cornerRadii = MediaBubbleCornerRadii(
            topLeading: tl,
            topTrailing: tr,
            bottomLeading: bl,
            bottomTrailing: br
        )
        self.onRequestDownload = onRequestDownload
    }

    public func mediaCornerRadii(
        topLeading: CGFloat,
        topTrailing: CGFloat,
        bottomLeading: CGFloat,
        bottomTrailing: CGFloat
    ) -> PhotoAlbumGridView {
        var copy = self
        copy.cornerRadii = MediaBubbleCornerRadii(
            topLeading: topLeading,
            topTrailing: topTrailing,
            bottomLeading: bottomLeading,
            bottomTrailing: bottomTrailing
        )
        return copy
    }

    public func mediaCornerRadii(top: CGFloat, bottom: CGFloat) -> PhotoAlbumGridView {
        mediaCornerRadii(topLeading: top, topTrailing: top, bottomLeading: bottom, bottomTrailing: bottom)
    }

    public static func computeMosaicSize(
        for items: [MediaLightboxItem],
        maxWidth: CGFloat,
        fillsMaxWidth: Bool = true
    ) -> CGSize {
        let visible = Array(items.prefix(10))
        let sizes = visible.map { CGSize(width: $0.pixelWidth, height: $0.pixelHeight) }
        return TDesktopGroupedMediaLayouter.layout(
            sizes: sizes,
            maxWidth: maxWidth,
            fillsMaxWidth: fillsMaxWidth
        ).totalSize
    }

    public var body: some View {
        let visibleItems = Array(items.prefix(10))
        let overflowCount = max(0, items.count - 10)
        let sizes = visibleItems.map { CGSize(width: $0.pixelWidth, height: $0.pixelHeight) }
        let layoutResult = TDesktopGroupedMediaLayouter.layout(
            sizes: sizes,
            maxWidth: maxWidth,
            minWidth: 68,
            spacing: 2,
            fillsMaxWidth: fillsMaxWidth
        )
        let outerShape = cornerRadii.shape

        ZStack(alignment: .topLeading) {
            ForEach(layoutResult.placements, id: \.index) { placement in
                let item = visibleItems[placement.index]
                let isLastCell = placement.index == visibleItems.count - 1
                albumCell(
                    item,
                    frame: placement.frame,
                    overflowBadge: isLastCell ? overflowCount : 0
                )
                .frame(width: placement.frame.width, height: placement.frame.height)
                .offset(x: placement.frame.minX, y: placement.frame.minY)
            }
        }
        .frame(width: layoutResult.totalSize.width, height: layoutResult.totalSize.height, alignment: .topLeading)
        .clipShape(outerShape)
        .overlay {
            if contrast == .increased {
                outerShape.strokeBorder(GramgramPalette.primaryLabel.opacity(0.32), lineWidth: 1)
            }
        }
    }

    @ViewBuilder
    private func albumCell(
        _ item: MediaLightboxItem,
        frame: CGRect,
        overflowBadge: Int
    ) -> some View {
        let slotPair = slotPairsByItemID[item.id]
        let allSlots = items.compactMap { slotPairsByItemID[$0.id]?.primary }

        ZStack {
            switch item.kind {
            case .animation:
                var gifView = NativeLoopingGifView(
                    localFileURL: item.localFileURL,
                    minithumbnailData: item.minithumbnailData,
                    contentMode: .fill,
                    showsGifBadge: true,
                    hasSpoiler: item.hasSpoiler,
                    maxBubbleWidth: frame.width,
                    maxBubbleHeight: frame.height,
                    onRequestDownload: {
                        if let thumbID = item.thumbnailFileID {
                            onRequestDownload?(thumbID)
                        }
                        if let fileID = item.fileID {
                            onRequestDownload?(fileID)
                        }
                    }
                )
                let _ = {
                    gifView.primarySlot = slotPair?.primary
                    gifView.secondarySlot = slotPair?.secondary
                }()
                gifView
                    .frame(width: frame.width, height: frame.height)
                    .clipped()

            case .video:
                AlbumVideoCellView(
                    item: item,
                    width: frame.width,
                    height: frame.height,
                    primarySlot: slotPair?.primary,
                    secondarySlot: slotPair?.secondary,
                    onRequestDownload: {
                        if let thumbID = item.thumbnailFileID {
                            onRequestDownload?(thumbID)
                        } else if let fileID = item.fileID {
                            onRequestDownload?(fileID)
                        }
                    },
                    onOpenLightbox: {
                        if let fileID = item.fileID {
                            onRequestDownload?(fileID)
                        }
                        MediaLightboxController.shared.present(items: items, initialID: item.id, slots: allSlots)
                    }
                )

            case .photo:
                var photoView = ProgressivePhotoMediaView(
                    itemID: item.id,
                    fileID: item.fileID,
                    localFileURL: item.localFileURL,
                    minithumbnailData: item.minithumbnailData,
                    pixelWidth: item.pixelWidth,
                    pixelHeight: item.pixelHeight,
                    hasSpoiler: item.hasSpoiler,
                    caption: item.caption,
                    senderName: item.senderName,
                    timestamp: item.timestamp,
                    maxBubbleWidth: frame.width,
                    maxBubbleHeight: frame.height,
                    fillsExactSize: CGSize(width: frame.width, height: frame.height),
                    cornerRadius: 0,
                    onRequestDownload: {
                        if let thumbID = item.thumbnailFileID {
                            onRequestDownload?(thumbID)
                        }
                        if let fileID = item.fileID {
                            onRequestDownload?(fileID)
                        }
                    },
                    onCustomSelect: {
                        MediaLightboxController.shared.present(items: items, initialID: item.id, slots: allSlots)
                    }
                )
                let _ = {
                    photoView.primarySlot = slotPair?.primary
                    photoView.secondarySlot = slotPair?.secondary
                    if let fileID = item.fileID {
                        photoView.onMissingLocalFile = {
                            if let onMissingLocalFile {
                                onMissingLocalFile(fileID)
                            } else {
                                onRequestDownload?(fileID)
                            }
                        }
                    }
                }()
                photoView
            }

            if overflowBadge > 0 {
                Color.black.opacity(0.48)
                    .overlay {
                        Text("+\(overflowBadge)")
                            .font(.system(size: 20, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .allowsHitTesting(false)
            }
        }
        .frame(width: frame.width, height: frame.height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            if item.kind == .video, let fileID = item.fileID {
                onRequestDownload?(fileID)
            }
            MediaLightboxController.shared.present(items: items, initialID: item.id, slots: allSlots)
        }
    }
}

/// Compact video tile inside `PhotoAlbumGridView` rendering thumbnail + centered `play.fill` badge + `MM:SS` pill.
private struct AlbumVideoCellView: View {
    let item: MediaLightboxItem
    let width: CGFloat
    let height: CGFloat
    let primarySlot: FileTransferSlot?
    let secondarySlot: FileTransferSlot?
    let onRequestDownload: () -> Void
    let onOpenLightbox: () -> Void

    @State private var decodeTick: Int = 0

    private var thumbURL: URL? {
        secondarySlot?.localURL
    }

    var body: some View {
        let _ = decodeTick
        let targetPx = max(width, height) <= 190 ? 280 : 520
        let poster = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: targetPx)
            ?? MinithumbnailImageDecoder.cachedDataImage(item.minithumbnailData, cacheKey: "albvid-\(item.id)")

        ZStack {
            if let poster {
                Image(nsImage: poster)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .blur(radius: thumbURL == nil ? 10 : 0)
                    .clipped()
            } else {
                GramgramPalette.controlBackground
                    .frame(width: width, height: height)
            }

            Circle()
                .fill(.black.opacity(0.46))
                .frame(width: 38, height: 38)
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
                }
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: 1.2)
                }

            if let secs = item.durationSeconds, secs > 0 {
                VStack {
                    HStack {
                        Text(String(format: "%d:%02d", secs / 60, secs % 60))
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(.black.opacity(0.52)))
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpenLightbox)
        .task(id: thumbURL ?? URL(fileURLWithPath: "/albvid-pending-\(item.id)")) {
            if thumbURL == nil {
                onRequestDownload()
            }
            if let thumbURL {
                guard MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: targetPx) == nil else { return }
                let img = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: targetPx)
                guard !Task.isCancelled, img != nil else { return }
                decodeTick &+= 1
            } else if let miniData = item.minithumbnailData,
                      MinithumbnailImageDecoder.cachedDataImage(miniData, cacheKey: "albvid-\(item.id)") == nil
            {
                let mini = await MinithumbnailImageDecoder.decodeDataAsync(miniData, cacheKey: "albvid-\(item.id)")
                guard !Task.isCancelled, mini != nil else { return }
                decodeTick &+= 1
            }
        }
    }
}
