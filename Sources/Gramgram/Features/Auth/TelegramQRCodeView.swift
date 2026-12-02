import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// High-DPI CoreImage QR renderer (`CIQRCodeGenerator` at Quartile 25% error correction)
/// with rounded quiet-zone framing, centered `Gramgram` app icon badge, and 3-step instructions.
public struct TelegramQRCodeLoginView: View {
    public let qrLink: String?
    public let isRefreshing: Bool
    public let errorMessage: String?
    public let onSwitchToPhone: () -> Void
    public let onRetryQR: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        qrLink: String?,
        isRefreshing: Bool,
        errorMessage: String?,
        onSwitchToPhone: @escaping () -> Void,
        onRetryQR: @escaping () -> Void
    ) {
        self.qrLink = qrLink
        self.isRefreshing = isRefreshing
        self.errorMessage = errorMessage
        self.onSwitchToPhone = onSwitchToPhone
        self.onRetryQR = onRetryQR
    }

    public var body: some View {
        VStack(spacing: GramgramSpacing.lg) {
            qrCodeStage

            VStack(spacing: GramgramSpacing.xs) {
                Text("Log In to Telegram by QR Code")
                    .font(GramgramTypography.authTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .multilineTextAlignment(.center)

                if let errorMessage, !errorMessage.isEmpty {
                    AuthInlineErrorBanner(message: errorMessage)
                }
            }

            instructionList

            VStack(spacing: GramgramSpacing.xs) {
                Button(action: onSwitchToPhone) {
                    Text("Log In by Phone Number")
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.accent)
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.vertical, GramgramSpacing.xs)
                        .contentShape(.rect)
                }
                .buttonStyle(TactilePressButtonStyle())
                .keyboardShortcut("p", modifiers: [.command])
                .accessibilityHint("Switch to phone number sign-in")

                if qrLink == nil && !isRefreshing {
                    Button("Generate New QR Code", action: onRetryQR)
                        .font(GramgramTypography.captionMeta)
                        .buttonStyle(.link)
                }
            }
        }
    }

    // MARK: - Razor-Sharp High-DPI QR Quiet Zone + Center Badge

    private var qrCodeStage: some View {
        let highContrast = contrast == .increased
        let renderedQR = qrLink.flatMap { HighDPIQRCodeGenerator.makeCGImage(from: $0) }

        return ZStack {
            // Pure white quiet zone required by optical scanners in both Light and Dark appearances
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white)
                .frame(width: 200, height: 200)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            highContrast ? GramgramPalette.primaryLabel.opacity(0.45) : GramgramPalette.separator,
                            lineWidth: 1
                        )
                }
                .shadow(
                    color: Color.black.opacity(highContrast ? 0.0 : 0.06),
                    radius: 12,
                    y: 4
                )

            if let renderedQR {
                ZStack {
                    Image(decorative: renderedQR, scale: 2.0, orientation: .up)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 168, height: 168)
                        .id(qrLink)
                        .transition(.opacity)

                    GramgramQRCenterBadge()
                }
                .animation(GramgramMotion.resolved(.easeInOut(duration: 0.18), reduceMotion: reduceMotion), value: qrLink)
            } else {
                VStack(spacing: GramgramSpacing.sm) {
                    ProgressView()
                        .controlSize(.regular)
                        .tint(Color(red: 0.00, green: 0.42, blue: 0.84))

                    Text("Generating QR code…")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(Color.black.opacity(0.62))
                }
            }
        }
        .frame(width: 200, height: 200)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(qrLink != nil ? "Telegram login QR code ready to scan" : "Generating Telegram login QR code")
    }

    // MARK: - 3-Step Instructions

    private var instructionList: some View {
        VStack(alignment: .leading, spacing: GramgramSpacing.sm) {
            instructionStep(number: "1", text: "Open Telegram on your phone")
            instructionStep(number: "2", text: "Go to Settings → Devices → Link Desktop Device")
            instructionStep(number: "3", text: "Point your phone at this screen to confirm")
        }
        .padding(GramgramSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gramgramContentCard(cornerRadius: 10)
    }

    private func instructionStep(number: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: GramgramSpacing.sm) {
            Text(number)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(
                    Circle()
                        .fill(GramgramPalette.unreadBadgeFill)
                )
                .alignmentGuide(.firstTextBaseline) { dim in
                    dim[.bottom] - 4
                }

            Text(text)
                .font(GramgramTypography.bodyMessage)
                .foregroundStyle(GramgramPalette.primaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Crisp centered app badge rendered inside the QR matrix's 25% Quartile error-correction zone.
private struct GramgramQRCenterBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white)
                .frame(width: 42, height: 42)

            if let bundleIcon = Self.loadBundledAppIcon() {
                Image(nsImage: bundleIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .clipShape(.rect(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.16, green: 0.60, blue: 0.98),
                                Color(red: 0.02, green: 0.42, blue: 0.85)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 34, height: 34)
                    .overlay {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .offset(x: -0.5, y: 0.5)
                    }
            }
        }
        .accessibilityHidden(true)
    }

    private static func loadBundledAppIcon() -> NSImage? {
        if let pngURL = Bundle.main.url(forResource: "gramgram-icon", withExtension: "png"),
           let image = NSImage(contentsOf: pngURL) {
            return image
        }
        if Bundle.main.bundleURL.pathExtension == "app",
           let appIcon = NSApp?.applicationIconImage {
            return appIcon
        }
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: icnsURL) {
            return image
        }
        return nil
    }
}

/// CoreImage QR code generator producing crisp, unblurred integer-scaled `CGImage` bitmaps.
public enum HighDPIQRCodeGenerator {
    private static let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .highQualityDownsample: false
    ])

    /// Generates a sharp high-DPI monochrome QR code `CGImage` for `payload`.
    public static func makeCGImage(from payload: String, moduleScale: CGFloat = 12) -> CGImage? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let qrFilter = CIFilter.qrCodeGenerator()
        qrFilter.message = Data(trimmed.utf8)
        // Quartile ("Q", ~25% recovery) matches tdesktop's `Qr::Redundancy::Quartile` for center badge safety
        qrFilter.correctionLevel = "Q"

        guard let rawOutput = qrFilter.outputImage else { return nil }

        let falseColor = CIFilter.falseColor()
        falseColor.inputImage = rawOutput
        falseColor.color0 = CIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
        falseColor.color1 = CIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)

        guard let coloredOutput = falseColor.outputImage else { return nil }

        let scaled = coloredOutput.transformed(by: CGAffineTransform(scaleX: moduleScale, y: moduleScale))
        return ciContext.createCGImage(scaled, from: scaled.extent)
    }
}

/// Calm inline validation/transport error callout avoiding modal alerts, with subtle attention micro-wiggle.
public struct AuthInlineErrorBanner: View {
    public let message: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(message: String) {
        self.message = message
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: GramgramSpacing.xs) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GramgramPalette.destructive)
                .symbolEffect(.wiggle, value: message)
                .symbolEffectsRemoved(reduceMotion)

            Text(message)
                .font(GramgramTypography.sidebarSecondary)
                .foregroundStyle(GramgramPalette.destructive)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, GramgramSpacing.sm)
        .padding(.vertical, GramgramSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(GramgramPalette.destructive.opacity(0.10))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(GramgramPalette.destructive.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}
