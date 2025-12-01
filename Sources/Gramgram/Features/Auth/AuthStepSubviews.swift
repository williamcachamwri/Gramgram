import AppKit
import SwiftUI

// MARK: - Mode 2: Phone Number Login (`setAuthenticationPhoneNumber`)

public struct TelegramPhoneLoginStepView: View {
    public let countries: [CountryCallingCode]
    public let isSubmitting: Bool
    public let errorMessage: String?
    public let onSubmitPhone: (String) -> Void
    public let onSwitchToQR: () -> Void

    @State private var selectedCountry: CountryCallingCode
    @State private var callingCodeInput: String
    @State private var nationalNumberInput: String = ""
    @State private var localValidationError: String?
    @State private var isCountryPickerPresented = false
    @State private var countrySearchText = ""

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case dialCode
        case phoneNumber
    }

    public init(
        countries: [CountryCallingCode],
        isSubmitting: Bool,
        errorMessage: String?,
        onSubmitPhone: @escaping (String) -> Void,
        onSwitchToQR: @escaping () -> Void
    ) {
        let catalog = countries.isEmpty ? CountryCallingCode.defaultCatalog : countries
        let initialCountry = Self.preferredDefaultCountry(in: catalog)
        self.countries = catalog
        self.isSubmitting = isSubmitting
        self.errorMessage = errorMessage
        self.onSubmitPhone = onSubmitPhone
        self.onSwitchToQR = onSwitchToQR
        self._selectedCountry = State(initialValue: initialCountry)
        self._callingCodeInput = State(initialValue: initialCountry.callingCode)
    }

    private var effectiveCatalog: [CountryCallingCode] {
        countries.isEmpty ? CountryCallingCode.defaultCatalog : countries
    }

    private var fullE164PhoneNumber: String {
        let codeDigits = callingCodeInput.filter(\.isNumber)
        let bodyDigits = nationalNumberInput.filter(\.isNumber)
        return "+\(codeDigits)\(bodyDigits)"
    }

    private var canSubmit: Bool {
        let totalDigits = fullE164PhoneNumber.filter(\.isNumber).count
        return totalDigits >= 6 && !isSubmitting
    }

    public var body: some View {
        VStack(spacing: GramgramSpacing.lg) {
            VStack(spacing: GramgramSpacing.xs) {
                AuthStepSymbolHeader(symbolName: "phone.fill")

                Text("Your Phone Number")
                    .font(GramgramTypography.authTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text("Confirm your country code and enter your Telegram phone number.")
                    .font(GramgramTypography.bodyMessage)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 0) {
                countrySelectorRow

                Divider()
                    .padding(.leading, GramgramSpacing.md)

                phoneNumberInputRow
            }
            .gramgramContentCard(cornerRadius: 10)

            if let displayedError = localValidationError ?? errorMessage, !displayedError.isEmpty {
                AuthInlineErrorBanner(message: displayedError)
            }

            VStack(spacing: GramgramSpacing.sm) {
                Button {
                    attemptSubmit()
                } label: {
                    HStack(spacing: GramgramSpacing.xs) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Continue")
                            .font(GramgramTypography.rowTitle)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(GramgramPalette.accent)
                .controlSize(.large)
                .disabled(!canSubmit)
                .keyboardShortcut(.defaultAction)

                Button(action: onSwitchToQR) {
                    Text("Log In by QR Code")
                        .font(GramgramTypography.rowTitle)
                        .foregroundStyle(GramgramPalette.accent)
                        .padding(.vertical, GramgramSpacing.xxs)
                }
                .buttonStyle(TactilePressButtonStyle())
            }
        }
        .onAppear {
            focusedField = .phoneNumber
        }
    }


}
