import AppKit
import SwiftUI

/// Synchronous `@MainActor` lookup bridge allowing `FormattedTextView` in `DesignSystem`
/// to resolve downloaded TDLib `textEntityTypeCustomEmoji` images inline at locked 120fps.
public struct CustomEmojiImageLookup: Sendable {
    public let resolve: @MainActor @Sendable (Int64, CGFloat) -> NSImage?
    public let version: Int

    public init(
        resolve: @escaping @MainActor @Sendable (Int64, CGFloat) -> NSImage?,
        version: Int = 0
    ) {
        self.resolve = resolve
        self.version = version
    }
}

/// Live `@MainActor` view factory allowing `FormattedTextView` to mount animated `.tgs` / `.webm`
/// `CustomEmojiInlineIconView` overlays over inline `textEntityTypeCustomEmoji` runs when stationary.
public struct AnimatedCustomEmojiViewFactory: Sendable {
    public let makeView: @MainActor @Sendable (Int64, CGFloat) -> AnyView

    public init(
        makeView: @escaping @MainActor @Sendable (Int64, CGFloat) -> AnyView
    ) {
        self.makeView = makeView
    }
}

extension EnvironmentValues {
    @Entry public var customEmojiImageLookup: CustomEmojiImageLookup? = nil
    @Entry public var animatedCustomEmojiFactory: AnimatedCustomEmojiViewFactory? = nil
}

/// Semantic callback action emitted when a user clicks an interactive TDLib text entity.
public enum FormattedEntityAction: Hashable, Sendable {
    case url(URL)
    case mention(String)
    case mentionUser(userID: Int64, text: String)
    case hashtag(String)
    case cashtag(String)
    case botCommand(String)
    case email(String)
    case phoneNumber(String)
}

/// Renders real TDLib `FormattedTextContent` in native SwiftUI at locked 120fps.
///
/// - Fast-paths plain messages (`entities.isEmpty`) directly to intrinsic `Text(content.text)` with zero allocations.
/// - Caches segmented blocks, pre-built `AttributedString` runs, inline custom emoji `Text` compositions,
///   and syntax-highlighted `PreCode` blocks in `NSCache` so `LazyVStack` scrolling never recomputes UTF-16 ranges inside `body`.
/// - Preserves intrinsic text width (never stretches short bubbles like `"Hi"` or `"Ok"`).
public struct FormattedTextView: View {
    public let content: FormattedTextContent
    public let isOutgoingBubble: Bool
    public let baseFont: Font
    public let baseFontSize: CGFloat
    public let lineSpacing: CGFloat
    public let cacheKey: String?
    public let enablesTextSelection: Bool
    public let onEntityAction: ((FormattedEntityAction) -> Void)?

    public init(
        content: FormattedTextContent,
        isOutgoingBubble: Bool = false,
        baseFont: Font = GramgramTypography.bodyMessage,
        baseFontSize: CGFloat = 13,
        lineSpacing: CGFloat = 2,
        cacheKey: String? = nil,
        enablesTextSelection: Bool = false,
        onEntityAction: ((FormattedEntityAction) -> Void)? = nil
    ) {
        self.content = content
        self.isOutgoingBubble = isOutgoingBubble
        self.baseFont = baseFont
        self.baseFontSize = baseFontSize
        self.lineSpacing = lineSpacing
        self.cacheKey = cacheKey
        self.enablesTextSelection = enablesTextSelection
        self.onEntityAction = onEntityAction
    }

    public init(
        text: String,
        entities: [TextEntitySpan] = [],
        isOutgoingBubble: Bool = false,
        baseFont: Font = GramgramTypography.bodyMessage,
        baseFontSize: CGFloat = 13,
        lineSpacing: CGFloat = 2,
        cacheKey: String? = nil,
        enablesTextSelection: Bool = false,
        onEntityAction: ((FormattedEntityAction) -> Void)? = nil
    ) {
        self.init(
            content: FormattedTextContent(text: text, entities: entities),
            isOutgoingBubble: isOutgoingBubble,
            baseFont: baseFont,
            baseFontSize: baseFontSize,
            lineSpacing: lineSpacing,
            cacheKey: cacheKey,
            enablesTextSelection: enablesTextSelection,
            onEntityAction: onEntityAction
        )
    }

    public var body: some View {
        if content.entities.isEmpty {
            // Zero-allocation fast path for plain text messages (hugs intrinsic glyph width, zero NSTextSelection overhead unless opted in)
            Text(content.text)
                .font(baseFont)
                .foregroundStyle(isOutgoingBubble ? Color.white : GramgramPalette.primaryLabel)
                .lineSpacing(lineSpacing)
                .optionalFormattedTextSelection(enablesTextSelection)
        } else if hasCustomEmojiEntities {
            CustomEmojiAwareFormattedBlocksView(
                content: content,
                isOutgoingBubble: isOutgoingBubble,
                baseFontSize: baseFontSize,
                lineSpacing: lineSpacing,
                cacheKey: cacheKey,
                enablesTextSelection: enablesTextSelection,
                onEntityAction: onEntityAction
            )
        } else {
            StandardFormattedBlocksView(
                content: content,
                isOutgoingBubble: isOutgoingBubble,
                baseFontSize: baseFontSize,
                lineSpacing: lineSpacing,
                cacheKey: cacheKey,
                enablesTextSelection: enablesTextSelection,
                onEntityAction: onEntityAction
            )
        }
    }

    private var hasCustomEmojiEntities: Bool {
        content.entities.contains { span in
            if case .customEmoji = span.kind {
                return true
            }
            return false
        }
    }
}

/// Renders formatted text without subscribing to `@Environment(\.customEmojiImageLookup)`,
/// ensuring zero body invalidation on standard messages when custom emojis finish downloading.
private struct StandardFormattedBlocksView: View {
    let content: FormattedTextContent
    let isOutgoingBubble: Bool
    let baseFontSize: CGFloat
    let lineSpacing: CGFloat
    let cacheKey: String?
    let enablesTextSelection: Bool
    let onEntityAction: ((FormattedEntityAction) -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let plan = FormattedTextPlanCache.shared.plan(
            for: content,
            isOutgoingBubble: isOutgoingBubble,
            baseFontSize: baseFontSize,
            colorScheme: colorScheme,
            explicitKey: cacheKey,
            containsCustomEmoji: false,
            customEmojiLookup: nil
        )
        RenderedPlanBlocksContent(
            plan: plan,
            isOutgoingBubble: isOutgoingBubble,
            lineSpacing: lineSpacing,
            enablesTextSelection: enablesTextSelection,
            onEntityAction: onEntityAction
        )
    }
}

/// Subscribes to `@Environment(\.customEmojiImageLookup)` strictly for messages containing `.customEmoji` spans.
private struct CustomEmojiAwareFormattedBlocksView: View {
    let content: FormattedTextContent
    let isOutgoingBubble: Bool
    let baseFontSize: CGFloat
    let lineSpacing: CGFloat
    let cacheKey: String?
    let enablesTextSelection: Bool
    let onEntityAction: ((FormattedEntityAction) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.customEmojiImageLookup) private var customEmojiLookup

    var body: some View {
        let plan = FormattedTextPlanCache.shared.plan(
            for: content,
            isOutgoingBubble: isOutgoingBubble,
            baseFontSize: baseFontSize,
            colorScheme: colorScheme,
            explicitKey: cacheKey,
            containsCustomEmoji: true,
            customEmojiLookup: customEmojiLookup
        )
        RenderedPlanBlocksContent(
            plan: plan,
            isOutgoingBubble: isOutgoingBubble,
            lineSpacing: lineSpacing,
            enablesTextSelection: enablesTextSelection,
            onEntityAction: onEntityAction
        )
    }
}

private struct BlockExpandsInColumnKey: LayoutValueKey {
    static let defaultValue: Bool = false
}

/// Measures each formatted block's true intrinsic/wrapped width (using `.unspecified` first for expandable
/// blockquote/code cards so short quotes never bloat narrow bubbles), then places expandable cards across the
/// full resolved width of the text column (`1:1 tdesktop` `Ui::Text::BlockquoteBlock`).
private struct BlockColumnSynchronizerLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let maxW = proposal.width
        var widest: CGFloat = 0

        for sub in subviews {
            if sub[BlockExpandsInColumnKey.self] {
                let ideal = sub.sizeThatFits(.unspecified)
                if let maxW {
                    widest = max(widest, min(maxW, ideal.width))
                } else {
                    widest = max(widest, ideal.width)
                }
            } else {
                let sz = sub.sizeThatFits(ProposedViewSize(width: maxW, height: nil))
                if let maxW {
                    widest = max(widest, min(maxW, sz.width))
                } else {
                    widest = max(widest, sz.width)
                }
            }
        }

        let resolvedW = max(1, widest)
        var totalH: CGFloat = 0
        for (idx, sub) in subviews.enumerated() {
            let h = sub.sizeThatFits(ProposedViewSize(width: resolvedW, height: nil)).height
            totalH += h
            if idx > 0 {
                totalH += spacing
            }
        }
        return CGSize(width: ceil(resolvedW), height: ceil(totalH))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columnW = bounds.width
        var cursorY = bounds.minY
        for (idx, sub) in subviews.enumerated() {
            let h = sub.sizeThatFits(ProposedViewSize(width: columnW, height: nil)).height
            sub.place(
                at: CGPoint(x: bounds.minX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: columnW, height: h)
            )
            cursorY += h + (idx + 1 < subviews.count ? spacing : 0)
        }
    }
}

private struct RenderedPlanBlocksContent: View {
    let plan: CachedRenderPlan
    let isOutgoingBubble: Bool
    let lineSpacing: CGFloat
    let enablesTextSelection: Bool
    let onEntityAction: ((FormattedEntityAction) -> Void)?

    var body: some View {
        if plan.blocks.count == 1, case .paragraph(let paragraphPlan) = plan.blocks[0].kind {
            CachedInlineParagraphView(
                plan: paragraphPlan,
                isOutgoingBubble: isOutgoingBubble,
                lineSpacing: lineSpacing,
                enablesTextSelection: enablesTextSelection,
                onEntityAction: onEntityAction
            )
        } else {
            BlockColumnSynchronizerLayout(spacing: GramgramSpacing.xs) {
                ForEach(plan.blocks) { block in
                    switch block.kind {
                    case .paragraph(let paragraphPlan):
                        CachedInlineParagraphView(
                            plan: paragraphPlan,
                            isOutgoingBubble: isOutgoingBubble,
                            lineSpacing: lineSpacing,
                            enablesTextSelection: enablesTextSelection,
                            onEntityAction: onEntityAction
                        )

                    case .blockquote(let paragraphPlan, let isExpandable):
                        TelegramBlockquoteView(
                            paragraphPlan: paragraphPlan,
                            isExpandable: isExpandable,
                            isOutgoingBubble: isOutgoingBubble,
                            enablesTextSelection: enablesTextSelection,
                            onEntityAction: onEntityAction
                        )
                        .layoutValue(key: BlockExpandsInColumnKey.self, value: true)

                    case .codeBlock(let language, let rawCode, let highlighted):
                        TelegramCodeBlockCardView(
                            language: language,
                            code: rawCode,
                            highlightedCode: highlighted,
                            isOutgoingBubble: isOutgoingBubble,
                            enablesTextSelection: enablesTextSelection
                        )
                        .layoutValue(key: BlockExpandsInColumnKey.self, value: true)
                    }
                }
            }
        }
    }
}

// MARK: - 120fps `@MainActor` NSCache Plan Store

@MainActor
private final class FormattedTextPlanCache {
    static let shared = FormattedTextPlanCache()

    private let cache: NSCache<NSString, CachedRenderPlanBox> = {
        let store = NSCache<NSString, CachedRenderPlanBox>()
        store.countLimit = 320
        return store
    }()

    private init() {}

    func plan(
        for content: FormattedTextContent,
        isOutgoingBubble: Bool,
        baseFontSize: CGFloat,
        colorScheme: ColorScheme,
        explicitKey: String?,
        containsCustomEmoji: Bool,
        customEmojiLookup: CustomEmojiImageLookup?
    ) -> CachedRenderPlan {
        let isDark = (colorScheme == .dark)
        let fontDeciPt = Int(baseFontSize * 10)
        let baseKey: String = if let explicitKey {
            "\(explicitKey)|\(isOutgoingBubble ? 1 : 0)|\(isDark ? 1 : 0)|\(fontDeciPt)"
        } else {
            "\(content.hashValue)|\(content.text.utf16.count)|\(isOutgoingBubble ? 1 : 0)|\(isDark ? 1 : 0)|\(fontDeciPt)"
        }
        let keyString: NSString = if containsCustomEmoji {
            "\(baseKey)|ce:\(customEmojiLookup?.version ?? -1)" as NSString
        } else {
            baseKey as NSString
        }

        if let hit = cache.object(forKey: keyString) {
            return hit.plan
        }

        let built = Self.buildPlan(
            for: content,
            isOutgoingBubble: isOutgoingBubble,
            baseFontSize: baseFontSize,
            colorScheme: colorScheme,
            customEmojiLookup: customEmojiLookup
        )
        cache.setObject(CachedRenderPlanBox(plan: built), forKey: keyString)
        return built
    }

    private static func buildPlan(
        for content: FormattedTextContent,
        isOutgoingBubble: Bool,
        baseFontSize: CGFloat,
        colorScheme: ColorScheme,
        customEmojiLookup: CustomEmojiImageLookup?
    ) -> CachedRenderPlan {
        let rawSegments = FormattedBlockSegmenter.segment(content)
        let blocks: [CachedBlockItem] = rawSegments.map { seg in
            switch seg.kind {
            case .paragraph(let range):
                let paragraphPlan = InlineParagraphBuilder.build(
                    sourceText: content.text,
                    utf16Range: range,
                    entities: content.entities,
                    isOutgoingBubble: isOutgoingBubble,
                    baseFontSize: baseFontSize,
                    colorScheme: colorScheme,
                    customEmojiLookup: customEmojiLookup
                )
                return CachedBlockItem(id: seg.id, kind: .paragraph(paragraphPlan))

            case .blockquote(let range, let isExpandable):
                let quotePlan = InlineParagraphBuilder.build(
                    sourceText: content.text,
                    utf16Range: range,
                    entities: content.entities,
                    isOutgoingBubble: isOutgoingBubble,
                    baseFontSize: max(12, baseFontSize - 0.5),
                    colorScheme: colorScheme,
                    customEmojiLookup: customEmojiLookup
                )
                return CachedBlockItem(id: seg.id, kind: .blockquote(quotePlan, isExpandable: isExpandable))

            case .codeBlock(let language, let code):
                let highlighted = CodeSyntaxHighlighter.highlight(
                    code: code,
                    isOutgoingBubble: isOutgoingBubble,
                    colorScheme: colorScheme
                )
                return CachedBlockItem(
                    id: seg.id,
                    kind: .codeBlock(language: language, rawCode: code, highlighted: highlighted)
                )
            }
        }
        return CachedRenderPlan(blocks: blocks)
    }
}

private final class CachedRenderPlanBox {
    let plan: CachedRenderPlan

    init(plan: CachedRenderPlan) {
        self.plan = plan
    }
}

private struct CachedRenderPlan {
    let blocks: [CachedBlockItem]
}

private struct CachedBlockItem: Identifiable {
    enum Kind {
        case paragraph(PrebuiltParagraphPlan)
        case blockquote(PrebuiltParagraphPlan, isExpandable: Bool)
        case codeBlock(language: String, rawCode: String, highlighted: AttributedString)
    }

    let id: String
    let kind: Kind
}

private struct PrebuiltParagraphPlan {
    let composedText: Text
    let singleAttributedString: AttributedString?
    let containsSpoiler: Bool
    let containsCustomEmoji: Bool
    let actionTable: [String: FormattedEntityAction]
}

// MARK: - Block Segmentation (UTF-16 Safe)

private struct FormattedBlockSegment: Identifiable {
    enum Kind {
        case paragraph(Range<Int>)
        case blockquote(Range<Int>, isExpandable: Bool)
        case codeBlock(language: String, code: String)
    }

    let id: String
    let kind: Kind
}

private enum FormattedBlockSegmenter {
    static func segment(_ content: FormattedTextContent) -> [FormattedBlockSegment] {
        let totalUTF16 = content.text.utf16.count
        guard totalUTF16 > 0 else { return [] }

        let rawBlockSpans = content.entities
            .filter { span in
                switch span.kind {
                case .pre, .preCode, .blockquote, .expandableBlockquote:
                    span.length > 0 && span.offset >= 0 && span.offset < totalUTF16
                default:
                    false
                }
            }
            .sorted { lhs, rhs in
                if lhs.offset != rhs.offset { return lhs.offset < rhs.offset }
                return lhs.length > rhs.length
            }

        guard rawBlockSpans.isEmpty == false else {
            return [FormattedBlockSegment(id: "p-0-\(totalUTF16)", kind: .paragraph(0..<totalUTF16))]
        }

        var segments: [FormattedBlockSegment] = []
        var cursor = 0

        for span in rawBlockSpans {
            let start = max(cursor, min(span.offset, totalUTF16))
            let end = max(start, min(span.offset + span.length, totalUTF16))
            guard end > start else { continue }

            if start > cursor {
                let trimmedRange = trimBoundaryNewline(
                    in: content.text,
                    range: cursor..<start,
                    trimLeading: cursor > 0,
                    trimTrailing: true
                )
                if !trimmedRange.isEmpty {
                    segments.append(
                        FormattedBlockSegment(
                            id: "p-\(trimmedRange.lowerBound)-\(trimmedRange.upperBound)",
                            kind: .paragraph(trimmedRange)
                        )
                    )
                }
            }

            switch span.kind {
            case .pre:
                let code = UTF16SafeSlicer.substring(in: content.text, range: start..<end)
                segments.append(
                    FormattedBlockSegment(
                        id: "code-\(start)-\(end)",
                        kind: .codeBlock(language: "", code: code)
                    )
                )
            case .preCode(let language):
                let code = UTF16SafeSlicer.substring(in: content.text, range: start..<end)
                segments.append(
                    FormattedBlockSegment(
                        id: "code-\(start)-\(end)",
                        kind: .codeBlock(language: language, code: code)
                    )
                )
            case .blockquote:
                segments.append(
                    FormattedBlockSegment(
                        id: "quote-\(start)-\(end)",
                        kind: .blockquote(start..<end, isExpandable: false)
                    )
                )
            case .expandableBlockquote:
                segments.append(
                    FormattedBlockSegment(
                        id: "equote-\(start)-\(end)",
                        kind: .blockquote(start..<end, isExpandable: true)
                    )
                )
            default:
                break
            }

            cursor = end
        }

        if cursor < totalUTF16 {
            let trimmedTail = trimBoundaryNewline(
                in: content.text,
                range: cursor..<totalUTF16,
                trimLeading: true,
                trimTrailing: false
            )
            if !trimmedTail.isEmpty {
                segments.append(
                    FormattedBlockSegment(
                        id: "p-\(trimmedTail.lowerBound)-\(trimmedTail.upperBound)",
                        kind: .paragraph(trimmedTail)
                    )
                )
            }
        }

        return segments
    }

    private static func trimBoundaryNewline(
        in source: String,
        range: Range<Int>,
        trimLeading: Bool,
        trimTrailing: Bool
    ) -> Range<Int> {
        var lower = range.lowerBound
        var upper = range.upperBound
        let units = Array(source.utf16)

        if trimLeading, lower < upper, units[lower] == 0x0A {
            lower += 1
        }
        if trimTrailing, upper > lower, units[upper - 1] == 0x0A {
            upper -= 1
        }
        return lower..<upper
    }
}

private enum UTF16SafeSlicer {
    static func substring(in source: String, range: Range<Int>) -> String {
        guard !range.isEmpty else { return "" }
        let utf16 = source.utf16
        let clampedLower = max(0, min(range.lowerBound, utf16.count))
        let clampedUpper = max(clampedLower, min(range.upperBound, utf16.count))
        guard clampedUpper > clampedLower else { return "" }

        let rawStart = utf16.index(utf16.startIndex, offsetBy: clampedLower)
        let rawEnd = utf16.index(utf16.startIndex, offsetBy: clampedUpper)

        let safeStart = source.unicodeScalars.index(roundingDown: rawStart)
        let safeEnd = source.unicodeScalars.index(roundingDown: rawEnd)
        guard safeEnd > safeStart else { return "" }
        return String(source[safeStart..<safeEnd])
    }
}

extension String.UnicodeScalarView {
    fileprivate func index(roundingDown utf16Index: String.UTF16View.Index) -> String.Index {
        if let exact = utf16Index.samePosition(in: self) {
            return exact
        }
        if utf16Index > startIndex {
            let prev = String(self).utf16.index(before: utf16Index)
            if let aligned = prev.samePosition(in: self) {
                return aligned
            }
        }
        return startIndex
    }
}

// MARK: - Prebuilt Inline Paragraph Compiler & View

private struct SpoilerRunAttribute: TextAttribute {}

private struct CustomEmojiRunAttribute: TextAttribute, Hashable {
    let customEmojiId: Int64
    let pointSize: CGFloat
}

private struct InlineRunSlice {
    let text: String
    var isBold = false
    var isItalic = false
    var isUnderline = false
    var isStrikethrough = false
    var isInlineCode = false
    var isSpoiler = false
    var actionURL: URL?
    var customEmojiId: Int64?
    var customEmojiImage: NSImage?
    var isSuppressedCustomEmojiContinuation = false
}

private enum InlineParagraphBuilder {
    @MainActor
    static func build(
        sourceText: String,
        utf16Range: Range<Int>,
        entities: [TextEntitySpan],
        isOutgoingBubble: Bool,
        baseFontSize: CGFloat,
        colorScheme: ColorScheme,
        customEmojiLookup: CustomEmojiImageLookup? = nil
    ) -> PrebuiltParagraphPlan {
        let overlapping = entities.filter { span in
            guard span.length > 0 else { return false }
            switch span.kind {
            case .pre, .preCode, .blockquote, .expandableBlockquote:
                return false
            default:
                let start = span.offset
                let end = span.offset + span.length
                return end > utf16Range.lowerBound && start < utf16Range.upperBound
            }
        }

        let defaultForeground: Color = isOutgoingBubble ? .white : GramgramPalette.primaryLabel
        let linkColor: Color = isOutgoingBubble ? .white : GramgramPalette.iMessageBlue

        if overlapping.isEmpty {
            let plain = UTF16SafeSlicer.substring(in: sourceText, range: utf16Range)
            var attr = AttributedString(plain)
            attr.font = .system(size: baseFontSize, weight: .regular)
            attr.foregroundColor = defaultForeground
            return PrebuiltParagraphPlan(
                composedText: Text(attr),
                singleAttributedString: attr,
                containsSpoiler: false,
                containsCustomEmoji: false,
                actionTable: [:]
            )
        }

        var boundaries: Set<Int> = [utf16Range.lowerBound, utf16Range.upperBound]
        for span in overlapping {
            boundaries.insert(max(utf16Range.lowerBound, min(span.offset, utf16Range.upperBound)))
            boundaries.insert(max(utf16Range.lowerBound, min(span.offset + span.length, utf16Range.upperBound)))
        }
        let sortedPoints = boundaries.sorted()

        var slices: [InlineRunSlice] = []
        var containsSpoiler = false
        var containsResolvedCustomEmoji = false
        var actionTable: [String: FormattedEntityAction] = [:]
        let displayEmojiPointSize = max(14, round(baseFontSize + 3))

        for idx in 0..<(sortedPoints.count - 1) {
            let segStart = sortedPoints[idx]
            let segEnd = sortedPoints[idx + 1]
            guard segEnd > segStart else { continue }

            let segmentText = UTF16SafeSlicer.substring(in: sourceText, range: segStart..<segEnd)
            guard !segmentText.isEmpty else { continue }

            var slice = InlineRunSlice(text: segmentText)
            for span in overlapping {
                let sStart = max(utf16Range.lowerBound, span.offset)
                let sEnd = min(utf16Range.upperBound, span.offset + span.length)
                guard segStart >= sStart && segEnd <= sEnd else { continue }

                switch span.kind {
                case .bold:
                    slice.isBold = true
                case .italic:
                    slice.isItalic = true
                case .underline:
                    slice.isUnderline = true
                case .strikethrough:
                    slice.isStrikethrough = true
                case .spoiler:
                    slice.isSpoiler = true
                    containsSpoiler = true
                case .code:
                    slice.isInlineCode = true
                case .textUrl(let rawURL):
                    if let parsed = normalizedWebURL(rawURL) {
                        let token = "act-\(span.offset)-\(span.length)"
                        actionTable[token] = .url(parsed)
                        slice.actionURL = URL(string: "gramgram-entity://\(token)")
                    }
                case .url:
                    let fullSpanText = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    if let parsed = normalizedWebURL(fullSpanText) {
                        let token = "act-\(span.offset)-\(span.length)"
                        actionTable[token] = .url(parsed)
                        slice.actionURL = URL(string: "gramgram-entity://\(token)")
                    }
                case .mention:
                    let mentionText = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    let token = "act-\(span.offset)-\(span.length)"
                    actionTable[token] = .mention(mentionText)
                    slice.actionURL = URL(string: "gramgram-entity://\(token)")
                case .mentionName(let userId):
                    let mentionText = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    let token = "act-\(span.offset)-\(span.length)"
                    actionTable[token] = .mentionUser(userID: userId, text: mentionText)
                    slice.actionURL = URL(string: "gramgram-entity://\(token)")
                case .hashtag:
                    let tag = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    let token = "act-\(span.offset)-\(span.length)"
                    actionTable[token] = .hashtag(tag)
                    slice.actionURL = URL(string: "gramgram-entity://\(token)")
                case .cashtag:
                    let tag = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    let token = "act-\(span.offset)-\(span.length)"
                    actionTable[token] = .cashtag(tag)
                    slice.actionURL = URL(string: "gramgram-entity://\(token)")
                case .botCommand:
                    let cmd = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    let token = "act-\(span.offset)-\(span.length)"
                    actionTable[token] = .botCommand(cmd)
                    slice.actionURL = URL(string: "gramgram-entity://\(token)")
                case .emailAddress:
                    let email = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    let token = "act-\(span.offset)-\(span.length)"
                    actionTable[token] = .email(email)
                    slice.actionURL = URL(string: "gramgram-entity://\(token)")
                case .phoneNumber:
                    let phone = UTF16SafeSlicer.substring(in: sourceText, range: sStart..<sEnd)
                    let token = "act-\(span.offset)-\(span.length)"
                    actionTable[token] = .phoneNumber(phone)
                    slice.actionURL = URL(string: "gramgram-entity://\(token)")
                case .customEmoji(let customEmojiId):
                    if segStart == sStart {
                        slice.customEmojiId = customEmojiId
                        if let rawEmojiImage = customEmojiLookup?.resolve(customEmojiId, baseFontSize + 4) {
                            slice.customEmojiImage = sizedInlineEmojiImage(
                                rawEmojiImage,
                                displayPointSize: displayEmojiPointSize
                            )
                        } else {
                            slice.customEmojiImage = transparentPlaceholderEmojiImage(
                                displayPointSize: displayEmojiPointSize
                            )
                        }
                        containsResolvedCustomEmoji = true
                    } else {
                        slice.isSuppressedCustomEmojiContinuation = true
                    }
                case .pre, .preCode, .blockquote, .expandableBlockquote:
                    break
                }
            }

            if !slice.isSuppressedCustomEmojiContinuation {
                slices.append(slice)
            }
        }

        if !containsSpoiler && !containsResolvedCustomEmoji {
            // Merge into a single unified AttributedString for 120fps native rendering
            var fullAttributed = AttributedString()
            for slice in slices {
                fullAttributed.append(
                    makeAttributedPiece(
                        for: slice,
                        baseFontSize: baseFontSize,
                        isOutgoingBubble: isOutgoingBubble,
                        colorScheme: colorScheme,
                        defaultForeground: defaultForeground,
                        linkColor: linkColor
                    )
                )
            }
            return PrebuiltParagraphPlan(
                composedText: Text(fullAttributed),
                singleAttributedString: fullAttributed,
                containsSpoiler: false,
                containsCustomEmoji: false,
                actionTable: actionTable
            )
        }

        var pieces: [Text] = []
        var accumulatedAttrString = AttributedString()

        func flushAccumulatedAttrString() {
            guard !accumulatedAttrString.characters.isEmpty else { return }
            pieces.append(Text(accumulatedAttrString))
            accumulatedAttrString = AttributedString()
        }

        for slice in slices {
            if let emojiImage = slice.customEmojiImage {
                flushAccumulatedAttrString()
                var piece: Text = Text(Image(nsImage: emojiImage)).baselineOffset(-2.5)
                if let customEmojiId = slice.customEmojiId {
                    piece = piece.customAttribute(
                        CustomEmojiRunAttribute(
                            customEmojiId: customEmojiId,
                            pointSize: displayEmojiPointSize
                        )
                    )
                }
                if slice.isSpoiler {
                    piece = piece.customAttribute(SpoilerRunAttribute())
                }
                pieces.append(piece)
            } else if slice.isSpoiler {
                flushAccumulatedAttrString()
                let attr = makeAttributedPiece(
                    for: slice,
                    baseFontSize: baseFontSize,
                    isOutgoingBubble: isOutgoingBubble,
                    colorScheme: colorScheme,
                    defaultForeground: defaultForeground,
                    linkColor: linkColor
                )
                pieces.append(Text(attr).customAttribute(SpoilerRunAttribute()))
            } else {
                accumulatedAttrString.append(
                    makeAttributedPiece(
                        for: slice,
                        baseFontSize: baseFontSize,
                        isOutgoingBubble: isOutgoingBubble,
                        colorScheme: colorScheme,
                        defaultForeground: defaultForeground,
                        linkColor: linkColor
                    )
                )
            }
        }
        flushAccumulatedAttrString()

        let combinedText: Text
        if let first = pieces.first {
            var builder = first
            for idx in 1..<pieces.count {
                builder = Text("\(builder)\(pieces[idx])")
            }
            combinedText = builder
        } else {
            combinedText = Text("")
        }

        return PrebuiltParagraphPlan(
            composedText: combinedText,
            singleAttributedString: nil,
            containsSpoiler: containsSpoiler,
            containsCustomEmoji: containsResolvedCustomEmoji,
            actionTable: actionTable
        )
    }

    private nonisolated(unsafe) static let placeholderCache: NSCache<NSNumber, NSImage> = NSCache()

    private static func transparentPlaceholderEmojiImage(displayPointSize: CGFloat) -> NSImage {
        let key = NSNumber(value: Int((displayPointSize * 10).rounded()))
        if let hit = placeholderCache.object(forKey: key) {
            return hit
        }
        let img = NSImage(size: NSSize(width: displayPointSize, height: displayPointSize))
        img.isTemplate = false
        placeholderCache.setObject(img, forKey: key)
        return img
    }

    private static func sizedInlineEmojiImage(_ rawImage: NSImage, displayPointSize: CGFloat) -> NSImage {
        let target = NSSize(width: displayPointSize, height: displayPointSize)
        if abs(rawImage.size.width - target.width) < 0.05,
           abs(rawImage.size.height - target.height) < 0.05,
           rawImage.isTemplate == false
        {
            return rawImage
        }
        if let cgImage = rawImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let wrapped = NSImage(cgImage: cgImage, size: target)
            wrapped.isTemplate = false
            return wrapped
        }
        if let copied = rawImage.copy() as? NSImage {
            copied.size = target
            copied.isTemplate = false
            return copied
        }
        return rawImage
    }

    private static func makeAttributedPiece(
        for slice: InlineRunSlice,
        baseFontSize: CGFloat,
        isOutgoingBubble: Bool,
        colorScheme: ColorScheme,
        defaultForeground: Color,
        linkColor: Color
    ) -> AttributedString {
        var attr = AttributedString(slice.text)

        if slice.isInlineCode {
            attr.font = .system(
                size: max(11, baseFontSize - 1),
                weight: slice.isBold ? .semibold : .medium,
                design: .monospaced
            )
            attr.backgroundColor = isOutgoingBubble
                ? Color.black.opacity(0.20)
                : (colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.065))
        } else {
            var font = Font.system(
                size: baseFontSize,
                weight: slice.isBold ? .semibold : .regular
            )
            if slice.isItalic {
                font = font.italic()
            }
            attr.font = font
        }

        if let actionURL = slice.actionURL {
            attr.link = actionURL
            attr.foregroundColor = linkColor
            if isOutgoingBubble || slice.isUnderline {
                attr.underlineStyle = .single
            }
        } else {
            attr.foregroundColor = defaultForeground
            if slice.isUnderline {
                attr.underlineStyle = .single
            }
        }

        if slice.isStrikethrough {
            attr.strikethroughStyle = .single
        }

        return attr
    }

    private static func normalizedWebURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = URL(string: trimmed), direct.scheme != nil {
            return direct
        }
        return URL(string: "https://\(trimmed)")
    }
}

private struct InlineCustomEmojiSlotItem: Identifiable {
    let id: String
    let customEmojiId: Int64
    let pointSize: CGFloat
    let midX: CGFloat
    let midY: CGFloat
}

private struct CachedInlineParagraphView: View {
    let plan: PrebuiltParagraphPlan
    let isOutgoingBubble: Bool
    let lineSpacing: CGFloat
    let enablesTextSelection: Bool
    let onEntityAction: ((FormattedEntityAction) -> Void)?

    @State private var isSpoilerRevealed = false
    @State private var isHoveringUnrevealedSpoiler = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.animatedCustomEmojiFactory) private var animatedCustomEmojiFactory

    var body: some View {
        let baseText: Text = if let single = plan.singleAttributedString {
            Text(single)
        } else {
            plan.composedText
        }

        let hasLiveEmojiOverlay = plan.containsCustomEmoji && animatedCustomEmojiFactory != nil

        let configuredText = baseText
            .lineSpacing(lineSpacing)
            .environment(\.openURL, OpenURLAction { url in
                handleTappedURL(url, actionTable: plan.actionTable)
            })

        if plan.containsSpoiler {
            let hasUnrevealedSpoiler = !isSpoilerRevealed
            configuredText
                .textRenderer(
                    SpoilerVeilTextRenderer(
                        revealProgress: isSpoilerRevealed ? 1.0 : 0.0,
                        maskColor: isOutgoingBubble ? .white : .primary,
                        reduceMotion: reduceMotion,
                        hideCustomEmojiGlyphs: hasLiveEmojiOverlay
                    )
                )
                .modifier(
                    AnimatedCustomEmojiLayoutOverlayModifier(
                        isEnabled: hasLiveEmojiOverlay,
                        isSpoilerRevealed: isSpoilerRevealed,
                        factory: animatedCustomEmojiFactory
                    )
                )
                .contentShape(.rect)
                .onHover { hovering in
                    isHoveringUnrevealedSpoiler = hovering && !isSpoilerRevealed
                    if hasUnrevealedSpoiler {
                        if hovering {
                            NSCursor.pointingHand.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                }
                .onDisappear {
                    if isHoveringUnrevealedSpoiler {
                        NSCursor.pop()
                        isHoveringUnrevealedSpoiler = false
                    }
                }
                .simultaneousGesture(
                    TapGesture().onEnded {
                        guard !isSpoilerRevealed else { return }
                        if isHoveringUnrevealedSpoiler {
                            NSCursor.pop()
                            isHoveringUnrevealedSpoiler = false
                        }
                        withAnimation(
                            GramgramMotion.resolved(
                                .spring(response: 0.32, dampingFraction: 1.0),
                                reduceMotion: reduceMotion
                            )
                        ) {
                            isSpoilerRevealed = true
                        }
                    }
                )
                .optionalFormattedTextSelection(enablesTextSelection)
                .accessibilityHint(hasUnrevealedSpoiler ? "Contains hidden spoiler text. Click to reveal." : "")
                .accessibilityAddTraits(hasUnrevealedSpoiler ? .isButton : [])
                .accessibilityAction(named: Text("Reveal Spoiler")) {
                    isSpoilerRevealed = true
                }
        } else if hasLiveEmojiOverlay {
            configuredText
                .textRenderer(
                    SpoilerVeilTextRenderer(
                        revealProgress: 1.0,
                        maskColor: .primary,
                        reduceMotion: reduceMotion,
                        hideCustomEmojiGlyphs: true
                    )
                )
                .modifier(
                    AnimatedCustomEmojiLayoutOverlayModifier(
                        isEnabled: true,
                        isSpoilerRevealed: true,
                        factory: animatedCustomEmojiFactory
                    )
                )
                .optionalFormattedTextSelection(enablesTextSelection)
        } else {
            configuredText
                .optionalFormattedTextSelection(enablesTextSelection)
        }
    }

    private func handleTappedURL(
        _ url: URL,
        actionTable: [String: FormattedEntityAction]
    ) -> OpenURLAction.Result {
        if url.scheme == "gramgram-entity", let host = url.host, let action = actionTable[host] {
            if let onEntityAction {
                onEntityAction(action)
                return .handled
            }
            switch action {
            case .url(let webURL):
                NSWorkspace.shared.open(webURL)
            case .mention(let handle):
                let clean = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                if let tgURL = URL(string: "https://t.me/\(clean)") {
                    NSWorkspace.shared.open(tgURL)
                }
            case .email(let email):
                if let mailURL = URL(string: "mailto:\(email)") {
                    NSWorkspace.shared.open(mailURL)
                }
            case .phoneNumber(let phone):
                let digits = phone.filter { $0.isNumber || $0 == "+" }
                if let telURL = URL(string: "tel:\(digits)") {
                    NSWorkspace.shared.open(telURL)
                }
            case .mentionUser, .hashtag, .cashtag, .botCommand:
                break
            }
            return .handled
        }

        if let onEntityAction {
            onEntityAction(.url(url))
            return .handled
        }
        return .systemAction
    }
}

private struct AnimatedCustomEmojiLayoutOverlayModifier: ViewModifier {
    let isEnabled: Bool
    let isSpoilerRevealed: Bool
    let factory: AnimatedCustomEmojiViewFactory?

    func body(content: Content) -> some View {
        if !isEnabled, factory == nil {
            content
        } else {
            content.overlayPreferenceValue(Text.LayoutKey.self) { anchoredLayouts in
                if isEnabled, let factory, !anchoredLayouts.isEmpty {
                    GeometryReader { proxy in
                        let slots = Self.extractSlots(
                            from: anchoredLayouts,
                            proxy: proxy,
                            isSpoilerRevealed: isSpoilerRevealed
                        )
                        ForEach(slots) { slot in
                            factory.makeView(slot.customEmojiId, slot.pointSize)
                                .frame(width: slot.pointSize, height: slot.pointSize)
                                .position(x: slot.midX, y: slot.midY)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }

    private static func extractSlots(
        from anchoredLayouts: [Text.LayoutKey.AnchoredLayout],
        proxy: GeometryProxy,
        isSpoilerRevealed: Bool
    ) -> [InlineCustomEmojiSlotItem] {
        var items: [InlineCustomEmojiSlotItem] = []
        var ordinal = 0
        for anchored in anchoredLayouts {
            let origin = proxy[anchored.origin]
            for line in anchored.layout {
                for run in line {
                    guard let ceAttr = run[CustomEmojiRunAttribute.self] else { continue }
                    if run[SpoilerRunAttribute.self] != nil && !isSpoilerRevealed {
                        ordinal &+= 1
                        continue
                    }
                    let rect = run.typographicBounds.rect
                    items.append(
                        InlineCustomEmojiSlotItem(
                            id: "\(ordinal)-\(ceAttr.customEmojiId)",
                            customEmojiId: ceAttr.customEmojiId,
                            pointSize: ceAttr.pointSize,
                            midX: origin.x + rect.midX,
                            midY: origin.y + rect.midY
                        )
                    )
                    ordinal &+= 1
                }
            }
        }
        return items
    }
}

/// Zero-idle-CPU `TextRenderer` drawing Telegram's blurred particle-speckle veil over unrevealed spoiler runs
/// and optionally suppressing static placeholder glyphs under live animated Custom Emoji overlays.
private struct SpoilerVeilTextRenderer: TextRenderer {
    var revealProgress: Double
    var maskColor: Color
    var reduceMotion: Bool
    var hideCustomEmojiGlyphs: Bool = false

    var animatableData: Double {
        get { revealProgress }
        set { revealProgress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                if run[SpoilerRunAttribute.self] != nil && revealProgress < 0.995 {
                    let bounds = run.typographicBounds.rect
                    let veilOpacity = max(0, 1.0 - revealProgress)

                    if revealProgress > 0.01 && !(hideCustomEmojiGlyphs && run[CustomEmojiRunAttribute.self] != nil) {
                        var revealedCtx = context
                        revealedCtx.opacity = revealProgress
                        if !reduceMotion {
                            revealedCtx.addFilter(.blur(radius: veilOpacity * 5.0))
                        }
                        revealedCtx.draw(run)
                    }

                    var veilCtx = context
                    veilCtx.opacity = veilOpacity
                    let pillRect = bounds.insetBy(dx: -2, dy: -0.5)
                    let pillPath = Path(roundedRect: pillRect, cornerRadius: 4)
                    veilCtx.fill(pillPath, with: .color(maskColor.opacity(reduceMotion ? 0.28 : 0.14)))

                    if !reduceMotion {
                        var blurredGlyphCtx = context
                        blurredGlyphCtx.opacity = veilOpacity * 0.45
                        blurredGlyphCtx.addFilter(.blur(radius: 4.2))
                        blurredGlyphCtx.draw(run)

                        drawSpeckleField(in: pillRect, into: &veilCtx)
                    }
                } else if hideCustomEmojiGlyphs && run[CustomEmojiRunAttribute.self] != nil {
                    // Drawn by AnimatedCustomEmojiLayoutOverlayModifier (`CustomEmojiInlineIconView`)
                    continue
                } else {
                    context.draw(run)
                }
            }
        }
    }

    private func drawSpeckleField(in rect: CGRect, into context: inout GraphicsContext) {
        guard rect.width > 2, rect.height > 2 else { return }
        let cols = max(3, Int(rect.width / 4.0))
        let rows = max(2, Int(rect.height / 4.0))
        var dotsPath = Path()

        for row in 0..<rows {
            for col in 0..<cols {
                let seed = UInt64((row &* 73856093) ^ (col &* 19349663) ^ Int(rect.minX * 13))
                let jitterX = CGFloat(seed % 11) / 11.0 * 2.6 - 1.3
                let jitterY = CGFloat((seed >> 4) % 11) / 11.0 * 2.2 - 1.1
                let x = rect.minX + 2.0 + CGFloat(col) * ((rect.width - 4.0) / CGFloat(max(cols - 1, 1))) + jitterX
                let y = rect.minY + 2.0 + CGFloat(row) * ((rect.height - 4.0) / CGFloat(max(rows - 1, 1))) + jitterY
                if rect.insetBy(dx: 1, dy: 1).contains(CGPoint(x: x, y: y)) {
                    let radius: CGFloat = ((seed >> 8) % 3 == 0) ? 1.15 : 0.85
                    dotsPath.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                }
            }
        }

        context.fill(dotsPath, with: .color(maskColor.opacity(0.42)))
    }
}

// MARK: - Intrinsic-Width Telegram Blockquote View

private struct TelegramBlockquoteView: View {
    let paragraphPlan: PrebuiltParagraphPlan
    let isExpandable: Bool
    let isOutgoingBubble: Bool
    let enablesTextSelection: Bool
    let onEntityAction: ((FormattedEntityAction) -> Void)?

    @State private var isExpanded = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let highContrast = contrast == .increased
        let barColor: Color = isOutgoingBubble ? .white.opacity(0.90) : GramgramPalette.iMessageBlue
        let fill: Color = isOutgoingBubble
            ? Color.white.opacity(highContrast ? 0.22 : 0.14)
            : Color.primary.opacity(highContrast ? 0.10 : 0.06)

        HStack(alignment: .top, spacing: GramgramSpacing.xs) {
            Capsule()
                .fill(barColor)
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 4) {
                CachedInlineParagraphView(
                    plan: paragraphPlan,
                    isOutgoingBubble: isOutgoingBubble,
                    lineSpacing: 2,
                    enablesTextSelection: enablesTextSelection && (!isExpandable || isExpanded),
                    onEntityAction: onEntityAction
                )
                .lineLimit(isExpandable && !isExpanded ? 3 : nil)
                .mask {
                    if isExpandable && !isExpanded {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black, location: 0.68),
                                .init(color: .black.opacity(0.28), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else {
                        Color.black
                    }
                }

                if isExpandable {
                    HStack {
                        Spacer(minLength: 0)
                        Button {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                                isExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(isExpanded ? "Collapse" : "Expand")
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(barColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(isOutgoingBubble ? Color.white.opacity(0.16) : barColor.opacity(0.12))
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isExpanded ? "Collapse quote" : "Expand quote")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, GramgramSpacing.xs)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(fill)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture {
            guard isExpandable, !isExpanded else { return }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                isExpanded = true
            }
        }
        .overlay {
            if highContrast {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(barColor.opacity(0.45), lineWidth: 1)
            }
        }
    }
}

// MARK: - Cached Syntax-Styled PreCode Card with One-Click Copy

private struct TelegramCodeBlockCardView: View {
    let language: String
    let code: String
    let highlightedCode: AttributedString
    let isOutgoingBubble: Bool
    let enablesTextSelection: Bool

    @State private var didCopy = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var normalizedLanguageLabel: String {
        let trimmed = language.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "CODE" : trimmed.uppercased()
    }

    var body: some View {
        let highContrast = contrast == .increased
        let headerFg: Color = isOutgoingBubble ? .white.opacity(0.88) : GramgramPalette.secondaryLabel
        let borderColor: Color = if highContrast {
            isOutgoingBubble ? Color.white.opacity(0.45) : GramgramPalette.primaryLabel.opacity(0.35)
        } else {
            isOutgoingBubble ? Color.white.opacity(0.16) : GramgramPalette.separator
        }

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(headerFg)

                Text(normalizedLanguageLabel)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(headerFg)

                Spacer(minLength: GramgramSpacing.md)

                Button {
                    copyCodeToClipboard()
                } label: {
                    HStack(spacing: GramgramSpacing.xxs) {
                        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                        Text(didCopy ? "Copied" : "Copy")
                            .font(GramgramTypography.sectionLabel)
                    }
                    .foregroundStyle(isOutgoingBubble ? .white : (didCopy ? GramgramPalette.iMessageBlue : GramgramPalette.secondaryLabel))
                    .padding(.horizontal, GramgramSpacing.xs)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isOutgoingBubble ? Color.white.opacity(0.14) : Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(TactilePressButtonStyle())
                .accessibilityLabel(didCopy ? "Copied code block" : "Copy code block")
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, 6)
            .background(
                isOutgoingBubble
                    ? Color.black.opacity(0.16)
                    : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04)
            )

            Divider()
                .overlay(borderColor)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(highlightedCode)
                    .font(GramgramTypography.codeBlock)
                    .lineSpacing(2)
                    .optionalFormattedTextSelection(enablesTextSelection)
                    .padding(GramgramSpacing.sm)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    GramgramPalette.codeBlockBackground(
                        isOutgoingBubble: isOutgoingBubble,
                        colorScheme: colorScheme,
                        highContrast: highContrast
                    )
                )
        )
        .clipShape(.rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        }
    }

    private func copyCodeToClipboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
            didCopy = true
        }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                didCopy = false
            }
        }
    }
}

/// Fast single-pass lexical syntax styler cached inside `FormattedTextPlanCache`.
private enum CodeSyntaxHighlighter {
    private static let keywords: Set<String> = [
        "actor", "as", "async", "await", "auto", "break", "case", "catch", "class", "const",
        "continue", "def", "default", "defer", "do", "else", "enum", "export", "extension",
        "false", "fileprivate", "final", "fn", "for", "from", "func", "function", "guard",
        "if", "impl", "import", "in", "init", "inout", "interface", "internal", "let", "mut",
        "namespace", "nil", "null", "override", "package", "private", "protocol", "pub",
        "public", "return", "self", "Self", "some", "static", "struct", "switch", "template",
        "throws", "throw", "trait", "true", "try", "type", "typealias", "typename", "using",
        "var", "void", "where", "while", "yield"
    ]

    static func highlight(
        code: String,
        isOutgoingBubble: Bool,
        colorScheme: ColorScheme
    ) -> AttributedString {
        var result = AttributedString(code)
        let baseColor: Color = isOutgoingBubble ? .white : GramgramPalette.primaryLabel
        let commentColor: Color = if isOutgoingBubble {
            Color.white.opacity(0.68)
        } else {
            GramgramPalette.secondaryLabel
        }
        let stringColor: Color = if isOutgoingBubble {
            Color(red: 1.00, green: 0.88, blue: 0.68)
        } else {
            colorScheme == .dark
                ? Color(red: 0.98, green: 0.56, blue: 0.48)
                : Color(red: 0.76, green: 0.18, blue: 0.14)
        }
        let keywordColor: Color = if isOutgoingBubble {
            Color(red: 0.86, green: 0.94, blue: 1.00)
        } else {
            colorScheme == .dark
                ? Color(red: 0.84, green: 0.58, blue: 0.98)
                : Color(red: 0.60, green: 0.14, blue: 0.58)
        }
        let numberColor: Color = if isOutgoingBubble {
            Color(red: 0.80, green: 0.98, blue: 0.88)
        } else {
            colorScheme == .dark
                ? Color(red: 0.52, green: 0.78, blue: 0.98)
                : Color(red: 0.00, green: 0.42, blue: 0.84)
        }

        result.foregroundColor = baseColor

        let chars = Array(code)
        let count = chars.count
        var index = 0

        func applyColor(_ color: Color, weight: Font.Weight = .regular, charStart: Int, charEnd: Int) {
            guard charEnd > charStart else { return }
            let sIdx = code.index(code.startIndex, offsetBy: charStart)
            let eIdx = code.index(code.startIndex, offsetBy: charEnd)
            guard let attrRange = Range(sIdx..<eIdx, in: result) else { return }
            result[attrRange].foregroundColor = color
            if weight != .regular {
                result[attrRange].font = .system(size: 12, weight: weight, design: .monospaced)
            }
        }

        while index < count {
            let ch = chars[index]

            if (ch == "/" && index + 1 < count && chars[index + 1] == "/") || ch == "#" {
                let start = index
                while index < count && chars[index] != "\n" {
                    index += 1
                }
                applyColor(commentColor, charStart: start, charEnd: index)
                continue
            }

            if ch == "/" && index + 1 < count && chars[index + 1] == "*" {
                let start = index
                index += 2
                while index + 1 < count && !(chars[index] == "*" && chars[index + 1] == "/") {
                    index += 1
                }
                index = min(count, index + 2)
                applyColor(commentColor, charStart: start, charEnd: index)
                continue
            }

            if ch == "\"" || ch == "'" {
                let quote = ch
                let start = index
                index += 1
                while index < count && chars[index] != quote && chars[index] != "\n" {
                    if chars[index] == "\\" {
                        index += 1
                    }
                    index += 1
                }
                if index < count && chars[index] == quote {
                    index += 1
                }
                applyColor(stringColor, charStart: start, charEnd: index)
                continue
            }

            if ch.isLetter || ch == "_" || ch == "@" {
                let start = index
                index += 1
                while index < count && (chars[index].isLetter || chars[index].isNumber || chars[index] == "_") {
                    index += 1
                }
                let word = String(chars[start..<index])
                if word.hasPrefix("@") && word.count > 1 {
                    applyColor(keywordColor, weight: .medium, charStart: start, charEnd: index)
                } else if keywords.contains(word) {
                    applyColor(keywordColor, weight: .semibold, charStart: start, charEnd: index)
                }
                continue
            }

            if ch.isNumber {
                let start = index
                index += 1
                while index < count && (chars[index].isNumber || chars[index] == "." || chars[index] == "_" || chars[index] == "x" || chars[index].isHexDigit) {
                    index += 1
                }
                applyColor(numberColor, charStart: start, charEnd: index)
                continue
            }

            index += 1
        }

        return result
    }
}

private extension View {
    @ViewBuilder
    func optionalFormattedTextSelection(_ isEnabled: Bool) -> some View {
        if isEnabled {
            self.textSelection(.enabled)
        } else {
            self
        }
    }
}
