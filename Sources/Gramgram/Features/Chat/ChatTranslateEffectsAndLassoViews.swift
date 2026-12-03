import AppKit
import NaturalLanguage
import SwiftUI

/// `1:1 tdesktop` `TranslateBar` (`history_view_translate_bar.cpp`):
/// Auto-detects foreign-language conversations via `NLLanguageRecognizer` and offers 1-click live translation
/// of the entire visible chat (and newly arriving messages) via TDLib `translateText`.
struct TranslateConversationTopBarView: View {
    @Bindable var store: GramgramStore
    let chatId: Int64
    let messages: [ChatMessage]

    @State private var detectedForeignLangCode: String?
    @State private var isBatchTranslating = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var systemLangCode: String {
        Locale.current.language.languageCode?.identifier ?? "vi"
    }

    private var systemLanguageDisplayName: String {
        Locale.current.localizedString(forLanguageCode: systemLangCode)?.capitalized ?? systemLangCode.uppercased()
    }

    private var isAutoTranslating: Bool {
        store.autoTranslateEnabledChatIds.contains(chatId)
    }

    private var isDismissed: Bool {
        store.dismissedTranslateBarChatIds.contains(chatId)
    }

    var body: some View {
        Group {
            if !isDismissed && (isAutoTranslating || detectedForeignLangCode != nil) {
                HStack(spacing: 8) {
                    Image(systemName: "character.bubble.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)

                    if isAutoTranslating {
                        Text("Translated to \(systemLanguageDisplayName)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)
                    } else {
                        Text("Translate conversation to \(systemLanguageDisplayName)?")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GramgramPalette.primaryLabel)
                            .lineLimit(1)
                    }

                    if isBatchTranslating {
                        ProgressView()
                            .controlSize(.mini)
                    }

                    Spacer(minLength: 6)

                    Button {
                        if isAutoTranslating {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                _ = store.autoTranslateEnabledChatIds.remove(chatId)
                                store.clearTranslationsForChat(chatId)
                            }
                        } else {
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                _ = store.autoTranslateEnabledChatIds.insert(chatId)
                            }
                            isBatchTranslating = true
                            Task {
                                await store.translateRecentMessagesInChat(chatId)
                                isBatchTranslating = false
                            }
                        }
                    } label: {
                        Text(isAutoTranslating ? "Show Original" : "Translate")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(GramgramPalette.iMessageBlue.opacity(0.14)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(TactilePressButtonStyle())

                    Button {
                        withAnimation(GramgramMotion.resolved(GramgramMotion.structural, reduceMotion: reduceMotion)) {
                            _ = store.autoTranslateEnabledChatIds.remove(chatId)
                            _ = store.dismissedTranslateBarChatIds.insert(chatId)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(GramgramPalette.floatingChromeSecondaryIcon(for: colorScheme))
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .help("Dismiss Translation Bar")
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .adaptiveFunctionalGlass(
                    in: Capsule(),
                    interactive: true,
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: "\(chatId)-\(messages.last?.id ?? 0)") {
            evaluateForeignLanguageSample()
            if store.autoTranslateEnabledChatIds.contains(chatId) {
                await store.translateRecentMessagesInChat(chatId)
            }
        }
    }

    private func evaluateForeignLanguageSample() {
        let sampleTexts = messages
            .suffix(14)
            .filter { !$0.isOutgoing && $0.text.count >= 12 }
            .map(\.text)
        guard sampleTexts.count >= 2 else {
            detectedForeignLangCode = nil
            return
        }
        let combined = String(sampleTexts.joined(separator: "\n").prefix(600))
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(combined)
        guard let dominant = recognizer.dominantLanguage else {
            detectedForeignLangCode = nil
            return
        }
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        let confidence = hypotheses[dominant] ?? 0
        let domCode = dominant.rawValue.split(separator: "-").first.map(String.init) ?? dominant.rawValue
        let sysBase = systemLangCode.split(separator: "-").first.map(String.init) ?? systemLangCode
        if confidence >= 0.72 && domCode != sysBase && dominant != .undetermined {
            detectedForeignLangCode = domCode
        } else {
            detectedForeignLangCode = nil
        }
    }
}

/// `1:1 tdesktop` `EmojiInteractions` (`emoji_interactions.cpp`) + `MessageEffectId` 120fps Full-Stage Celebration Overlay.
struct CelebrationEmojiEffectsOverlayView: View {
    let burstID: UUID
    let emoji: String
    let startDate: Date
    let onComplete: () -> Void

    private struct CelebrationParticle: Sendable {
        let angle: Double
        let velocity: Double
        let gravity: Double
        let spinSpeed: Double
        let scale: CGFloat
        let delay: Double
        let symbol: String
    }

    private let particles: [CelebrationParticle]

    init(burstID: UUID, emoji: String, startDate: Date, onComplete: @escaping () -> Void) {
        self.burstID = burstID
        self.emoji = emoji
        self.startDate = startDate
        self.onComplete = onComplete
        let accents = Self.secondarySymbols(for: emoji)
        self.particles = (0..<34).map { idx in
            let golden = Double(idx) * 2.399963229728653
            let sym = (idx % 3 == 0) ? accents[idx % accents.count] : emoji
            return CelebrationParticle(
                angle: golden - .pi * 0.5,
                velocity: 150.0 + Double((idx * 37) % 210),
                gravity: 220.0 + Double((idx * 19) % 90),
                spinSpeed: (idx.isMultiple(of: 2) ? 1.0 : -1.0) * (1.4 + Double(idx % 4) * 0.6),
                scale: CGFloat(0.75 + Double(idx % 5) * 0.22),
                delay: Double(idx % 6) * 0.025,
                symbol: sym
            )
        }
    }

    private static func secondarySymbols(for primary: String) -> [String] {
        switch primary {
        case "🔥": return ["✨", "💥", "🔥"]
        case "❤️", "🥰": return ["💖", "✨", "💕"]
        case "🎉", "🎆": return ["✨", "🎊", "⭐"]
        case "👍": return ["⭐", "✨", "💫"]
        case "💩": return ["💨", "✨", "💩"]
        default: return ["✨", "⭐", primary]
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startDate)
            Canvas { ctx, size in
                guard elapsed >= 0, elapsed <= 1.65 else { return }
                let center = CGPoint(x: size.width * 0.52, y: size.height * 0.52)
                for p in particles {
                    let t = max(0, elapsed - p.delay)
                    guard t > 0 else { continue }
                    let life = min(1.0, t / 1.45)
                    let alpha = life < 0.2 ? (life / 0.2) : max(0, 1.0 - pow((life - 0.2) / 0.8, 1.5))
                    let dx = cos(p.angle) * p.velocity * pow(t, 0.82)
                    let dy = sin(p.angle) * p.velocity * pow(t, 0.82) + 0.5 * p.gravity * t * t - 95.0 * t
                    let pt = CGPoint(x: center.x + CGFloat(dx), y: center.y + CGFloat(dy))
                    let fontSize = 26.0 * p.scale * CGFloat(1.05 - 0.30 * life)

                    var localCtx = ctx
                    localCtx.opacity = alpha
                    localCtx.translateBy(x: pt.x, y: pt.y)
                    localCtx.rotate(by: .radians(t * p.spinSpeed))
                    let resolved = localCtx.resolve(Text(p.symbol).font(.system(size: fontSize)))
                    localCtx.draw(resolved, at: .zero, anchor: .center)
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: burstID) {
            try? await Task.sleep(for: .milliseconds(1680))
            onComplete()
        }
    }
}
