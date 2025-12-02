import AppKit
import SwiftUI

/// Compact `tdesktop`-matching byte count formatter (`34 B`, `40 B`, `118 KB`, `1.9 MB`, `1.25 GB`)
/// avoiding verbose `"34 bytes"` output from `ByteCountFormatter`.
public enum MediaCompactByteFormatter {
    public static func string(fromByteCount bytes: Int64) -> String {
        let clamped = max(0, bytes)
        if clamped < 1_024 {
            return "\(clamped) B"
        }
        if clamped < 1_024 * 1_024 {
            let kb = Double(clamped) / 1_024.0
            if kb < 10 {
                let tenths = (kb * 10).rounded() / 10
                if tenths.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(tenths)) KB"
                }
                return String(format: "%.1f KB", tenths)
            }
            return "\(Int(kb.rounded())) KB"
        }
        if clamped < 1_024 * 1_024 * 1_024 {
            let mb = Double(clamped) / (1_024.0 * 1_024.0)
            let tenths = (mb * 10).rounded() / 10
            if tenths >= 100 {
                return "\(Int(tenths.rounded())) MB"
            }
            return String(format: "%.1f MB", tenths)
        }
        let gb = Double(clamped) / (1_024.0 * 1_024.0 * 1_024.0)
        return String(format: "%.2f GB", gb)
    }
}

/// Intrinsic-width layout wrapper that caps maximum proposed width (`maxWidth`) without stretching
/// narrower content out to `maxWidth` inside iMessage-style chat bubbles.
internal struct IntrinsicMaxWidthBubbleLayout: Layout {
    var maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let cappedWidth = min(proposal.width ?? maxWidth, maxWidth)
        let childSize = first.sizeThatFits(ProposedViewSize(width: cappedWidth, height: proposal.height))
        return CGSize(width: min(childSize.width, cappedWidth), height: childSize.height)
    }


}
