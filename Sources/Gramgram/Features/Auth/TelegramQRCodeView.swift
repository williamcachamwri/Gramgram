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


}
