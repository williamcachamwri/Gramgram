import AppKit
import SwiftUI

/// Strict base-4 / base-8 spacing tokens preventing arbitrary layout rhythm across macOS surfaces.
public enum GramgramSpacing {
    /// 4pt micro gap (inline icon-to-label, compact metadata stacks).
    public static let xxs: CGFloat = 4
    /// 8pt related control gap and compact internal padding.
    public static let xs: CGFloat = 8
    /// 12pt standard row / bubble internal horizontal padding.
    public static let sm: CGFloat = 12
    /// 16pt card padding and grouped control spacing.
    public static let md: CGFloat = 16
    /// 20pt standard macOS window / dialog margin.
    public static let lg: CGFloat = 20
    /// 24pt major section separation.
    public static let xl: CGFloat = 24
    /// 32pt wide structural stage separation.
    public static let xxl: CGFloat = 32
}

/// Native macOS SF Pro and SF Mono typographic hierarchy calibrated for Apple Messages on macOS Tahoe.
public enum GramgramTypography {
    /// 20pt Semibold — calm onboarding and authentication window title.
    public static let authTitle = Font.system(size: 20, weight: .semibold)
    /// 15pt Semibold — primary window, sheet, and inspector header title.
    public static let headerTitle = Font.system(size: 15, weight: .semibold)
    /// 14pt Semibold — grouped card or subsection title.
    public static let sectionTitle = Font.system(size: 14, weight: .semibold)
    /// 13.5pt Semibold — Apple Messages sidebar conversation row title.
    public static let dialogRowTitle = Font.system(size: 13.5, weight: .semibold)
    /// 13pt Semibold — conversation row title and emphasized desktop label.
    public static let rowTitle = Font.system(size: 13, weight: .semibold)
    /// 13pt Regular — standard macOS desktop body and iMessage bubble copy.
    public static let bodyMessage = Font.system(size: 13, weight: .regular)
    /// 12pt Regular — sidebar 2-line message preview and secondary supporting copy.
    public static let sidebarSecondary = Font.system(size: 12, weight: .regular)
    /// 12pt Medium — compact control label, sender header, and banner title.
    public static let controlLabel = Font.system(size: 12, weight: .medium)
    /// 11pt Regular — metadata, centered iMessage date headers, and delivery status.
    public static let captionMeta = Font.system(size: 11, weight: .regular)
    /// 11pt Regular Tabular — timestamps, counters, durations, and byte sizes.
    public static let tabularMeta = Font.system(size: 11, weight: .regular).monospacedDigit()
    /// 11pt Medium — compact section headers and badge labels.
    public static let sectionLabel = Font.system(size: 11, weight: .medium)
    /// 12pt SF Mono Regular — multi-line `PreCode` blocks and diagnostics.
    public static let codeBlock = Font.system(size: 12, weight: .regular, design: .monospaced)
    /// 12pt SF Mono Medium — inline `code` entities within message text.
    public static let inlineCode = Font.system(size: 12, weight: .medium, design: .monospaced)
}

/// Fluid, interruptible spring curves grounded in Apple's Designing Fluid Interfaces principles.
