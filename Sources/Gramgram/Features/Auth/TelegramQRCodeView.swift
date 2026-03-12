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


}
