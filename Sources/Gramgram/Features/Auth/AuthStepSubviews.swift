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

    private var countrySelectorRow: some View {
        Button {
            countrySearchText = ""
            isCountryPickerPresented = true
        } label: {
            HStack(spacing: GramgramSpacing.sm) {
                Text(selectedCountry.flagEmoji)
                    .font(.system(size: 16))

                Text(selectedCountry.name)
                    .font(GramgramTypography.bodyMessage)
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .lineLimit(1)

                Spacer()

                Text("+\(selectedCountry.callingCode)")
                    .font(GramgramTypography.tabularMeta)
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            .padding(.horizontal, GramgramSpacing.md)
            .padding(.vertical, GramgramSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Country: \(selectedCountry.name), plus \(selectedCountry.callingCode)")
        .popover(isPresented: $isCountryPickerPresented, arrowEdge: .bottom) {
            countryPickerPopover
        }
    }

    private var phoneNumberInputRow: some View {
        HStack(spacing: GramgramSpacing.xs) {
            HStack(spacing: 2) {
                Text("+")
                    .font(GramgramTypography.rowTitle)
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                TextField("1", text: $callingCodeInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .frame(width: 44)
                    .focused($focusedField, equals: .dialCode)
                    .onChange(of: callingCodeInput) { _, newValue in
                        let filtered = String(newValue.filter(\.isNumber).prefix(4))
                        if filtered != newValue {
                            callingCodeInput = filtered
                        }
                        if let matched = effectiveCatalog.first(where: { $0.callingCode == filtered }) {
                            selectedCountry = matched
                        }
                        localValidationError = nil
                    }
                    .onSubmit {
                        focusedField = .phoneNumber
                    }
                    .accessibilityLabel("Country calling code")
            }

            Divider()
                .frame(height: 18)

            TextField("Phone number", text: $nationalNumberInput)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .regular).monospacedDigit())
                .focused($focusedField, equals: .phoneNumber)
                .onChange(of: nationalNumberInput) { _, newValue in
                    handlePhoneInputMutation(newValue)
                }
                .onSubmit {
                    attemptSubmit()
                }
                .accessibilityLabel("Phone number")
        }
        .padding(.horizontal, GramgramSpacing.md)
        .padding(.vertical, GramgramSpacing.sm)
    }

    private var countryPickerPopover: some View {
        let filteredCountries: [CountryCallingCode] = {
            let trimmed = countrySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return effectiveCatalog }
            let cleanDigits = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "+"))
            return effectiveCatalog.filter { entry in
                entry.name.localizedStandardContains(trimmed)
                    || entry.countryCode.localizedStandardContains(trimmed)
                    || (!cleanDigits.isEmpty && entry.callingCode.hasPrefix(cleanDigits))
            }
        }()

        return VStack(spacing: 0) {
            HStack(spacing: GramgramSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                TextField("Search country or code", text: $countrySearchText)
                    .textFieldStyle(.plain)
                    .font(GramgramTypography.bodyMessage)
            }
            .padding(GramgramSpacing.sm)

            Divider()

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filteredCountries) { country in
                        Button {
                            selectedCountry = country
                            callingCodeInput = country.callingCode
                            isCountryPickerPresented = false
                            focusedField = .phoneNumber
                        } label: {
                            HStack(spacing: GramgramSpacing.xs) {
                                Text(country.flagEmoji)
                                    .font(.system(size: 15))
                                Text(country.name)
                                    .font(GramgramTypography.bodyMessage)
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)
                                Spacer()
                                Text("+\(country.callingCode)")
                                    .font(GramgramTypography.tabularMeta)
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                            .padding(.horizontal, GramgramSpacing.sm)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(country.id == selectedCountry.id ? GramgramPalette.accent.opacity(0.14) : .clear)
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(GramgramSpacing.xs)
            }
            .frame(height: 240)
        }
        .frame(width: 288)
    }

    private func handlePhoneInputMutation(_ raw: String) {
        localValidationError = nil
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // Support pasting full international E.164 numbers like `+49 170 1234567`
        if trimmed.hasPrefix("+") {
            let allDigits = trimmed.filter(\.isNumber)
            let sortedByLongestCode = effectiveCatalog.sorted { $0.callingCode.count > $1.callingCode.count }
            if let matched = sortedByLongestCode.first(where: { allDigits.hasPrefix($0.callingCode) }) {
                selectedCountry = matched
                callingCodeInput = matched.callingCode
                let remainder = String(allDigits.dropFirst(matched.callingCode.count))
                nationalNumberInput = Self.formatNationalDigits(remainder)
                return
            }
        }

        let formatted = Self.formatNationalDigits(raw)
        if formatted != raw {
            nationalNumberInput = formatted
        }
    }

    private func attemptSubmit() {
        let codeDigits = callingCodeInput.filter(\.isNumber)
        let bodyDigits = nationalNumberInput.filter(\.isNumber)
        guard !codeDigits.isEmpty, bodyDigits.count >= 5 else {
            localValidationError = "Enter a complete phone number including your area code."
            return
        }
        onSubmitPhone("+\(codeDigits)\(bodyDigits)")
    }

    private static func formatNationalDigits(_ raw: String) -> String {
        let digits = String(raw.filter(\.isNumber).prefix(15))
        guard digits.count > 3 else { return digits }
        var output = ""
        for (idx, char) in digits.enumerated() {
            if idx == 3 || idx == 6 || idx == 10 {
                output.append(" ")
            }
            output.append(char)
        }
        return output
    }

    private static func preferredDefaultCountry(in catalog: [CountryCallingCode]) -> CountryCallingCode {
        if let regionCode = Locale.current.region?.identifier.uppercased(),
           let match = catalog.first(where: { $0.countryCode.uppercased() == regionCode }) {
            return match
        }
        return catalog.first ?? CountryCallingCode(countryCode: "US", name: "United States", callingCode: "1")
    }
}

// MARK: - Step 3: Verification Code (`checkAuthenticationCode`)

public struct TelegramVerificationCodeStepView: View {
    public let phoneNumberDisplay: String
    public let deliveryDescription: String
    public let canResendCode: Bool
    public let nextCodeTypeSummary: String?
    public let isSubmitting: Bool
    public let errorMessage: String?
    public let onClearError: (() -> Void)?
    public let onSubmitCode: (String) -> Void
    public let onResendCode: () -> Void
    public let onBackToPhone: () -> Void

    @State private var codeText = ""
    @State private var didRequestResend = false
    @FocusState private var isCodeFocused: Bool

    public init(
        phoneNumberDisplay: String,
        deliveryDescription: String,
        canResendCode: Bool = true,
        nextCodeTypeSummary: String? = nil,
        isSubmitting: Bool,
        errorMessage: String?,
        onClearError: (() -> Void)? = nil,
        onSubmitCode: @escaping (String) -> Void,
        onResendCode: @escaping () -> Void,
        onBackToPhone: @escaping () -> Void
    ) {
        self.phoneNumberDisplay = phoneNumberDisplay
        self.deliveryDescription = deliveryDescription
        self.canResendCode = canResendCode
        self.nextCodeTypeSummary = nextCodeTypeSummary
        self.isSubmitting = isSubmitting
        self.errorMessage = errorMessage
        self.onClearError = onClearError
        self.onSubmitCode = onSubmitCode
        self.onResendCode = onResendCode
        self.onBackToPhone = onBackToPhone
    }

    private var sanitizedCode: String {
        codeText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var body: some View {
        VStack(spacing: GramgramSpacing.lg) {
            VStack(spacing: GramgramSpacing.xs) {
                AuthStepSymbolHeader(symbolName: "message.badge.filled.fill")

                Text(phoneNumberDisplay.isEmpty ? "Enter Verification Code" : phoneNumberDisplay)
                    .font(GramgramTypography.authTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text(
                    deliveryDescription.isEmpty
                        ? "We sent a login code to your Telegram app on another device."
                        : deliveryDescription
                )
                .font(GramgramTypography.bodyMessage)
                .foregroundStyle(GramgramPalette.secondaryLabel)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: GramgramSpacing.xs) {
                TextField("Verification code", text: $codeText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20, weight: .semibold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .focused($isCodeFocused)
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.vertical, GramgramSpacing.sm)
                    .gramgramContentCard(cornerRadius: 10)
                    .onChange(of: codeText) { _, newValue in
                        let filtered = String(newValue.filter { $0.isNumber || $0.isLetter }.prefix(8))
                        if filtered != newValue {
                            codeText = filtered
                        }
                        onClearError?()
                    }
                    .onSubmit {
                        submitIfValid()
                    }
                    .accessibilityLabel("Telegram verification code")
            }

            if let errorMessage, !errorMessage.isEmpty {
                AuthInlineErrorBanner(message: errorMessage)
            }

            VStack(spacing: GramgramSpacing.sm) {
                Button {
                    submitIfValid()
                } label: {
                    HStack(spacing: GramgramSpacing.xs) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Verify Code")
                            .font(GramgramTypography.rowTitle)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(GramgramPalette.accent)
                .controlSize(.large)
                .disabled(sanitizedCode.count < 4 || isSubmitting)
                .keyboardShortcut(.defaultAction)

                HStack(spacing: GramgramSpacing.md) {
                    if canResendCode {
                        Button {
                            didRequestResend = true
                            onResendCode()
                        } label: {
                            let resendLabel = if didRequestResend {
                                "Code Resent"
                            } else if let nextCodeTypeSummary, !nextCodeTypeSummary.isEmpty {
                                "Resend Code (\(nextCodeTypeSummary))"
                            } else {
                                "Resend Code"
                            }
                            Text(resendLabel)
                                .font(GramgramTypography.controlLabel)
                                .foregroundStyle(GramgramPalette.accent)
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .disabled(isSubmitting)

                        Text("·")
                            .foregroundStyle(GramgramPalette.tertiaryLabel)
                    }

                    Button(action: onBackToPhone) {
                        Text("Change Number")
                            .font(GramgramTypography.controlLabel)
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                }
            }
        }
        .onAppear {
            isCodeFocused = true
        }
    }

    private func submitIfValid() {
        guard sanitizedCode.count >= 4, !isSubmitting else { return }
        onSubmitCode(sanitizedCode)
    }
}

// MARK: - Step 4: Two-Step Verification Cloud Password (`checkAuthenticationPassword`)

public struct TelegramCloudPasswordStepView: View {
    public let passwordHint: String
    public let isSubmitting: Bool
    public let errorMessage: String?
    public let onSubmitPassword: (String) -> Void
    public let onBackToStart: () -> Void

    @State private var password = ""
    @State private var isPasswordVisible = false
    @FocusState private var isPasswordFieldFocused: Bool

    public init(
        passwordHint: String,
        isSubmitting: Bool,
        errorMessage: String?,
        onSubmitPassword: @escaping (String) -> Void,
        onBackToStart: @escaping () -> Void
    ) {
        self.passwordHint = passwordHint
        self.isSubmitting = isSubmitting
        self.errorMessage = errorMessage
        self.onSubmitPassword = onSubmitPassword
        self.onBackToStart = onBackToStart
    }

    public var body: some View {
        VStack(spacing: GramgramSpacing.lg) {
            VStack(spacing: GramgramSpacing.xs) {
                AuthStepSymbolHeader(symbolName: "lock.fill")

                Text("Two-Step Verification")
                    .font(GramgramTypography.authTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text("Your account is protected with an additional cloud password.")
                    .font(GramgramTypography.bodyMessage)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: GramgramSpacing.xs) {
                HStack(spacing: GramgramSpacing.xs) {
                    Group {
                        if isPasswordVisible {
                            TextField("Cloud password", text: $password)
                        } else {
                            SecureField("Cloud password", text: $password)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(GramgramTypography.bodyMessage)
                    .focused($isPasswordFieldFocused)
                    .onSubmit {
                        submitIfValid()
                    }

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isPasswordVisible.toggle()
                        }
                        isPasswordFieldFocused = true
                    } label: {
                        Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 24, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isPasswordVisible ? "Hide password" : "Show password")
                }
                .padding(.horizontal, GramgramSpacing.md)
                .padding(.vertical, GramgramSpacing.sm)
                .gramgramContentCard(cornerRadius: 10)

                if !passwordHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Password hint: \(passwordHint)")
                        .font(GramgramTypography.captionMeta)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.horizontal, GramgramSpacing.xxs)
                }
            }

            if let errorMessage, !errorMessage.isEmpty {
                AuthInlineErrorBanner(message: errorMessage)
            }

            VStack(spacing: GramgramSpacing.sm) {
                Button {
                    submitIfValid()
                } label: {
                    HStack(spacing: GramgramSpacing.xs) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Unlock Account")
                            .font(GramgramTypography.rowTitle)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(GramgramPalette.accent)
                .controlSize(.large)
                .disabled(password.isEmpty || isSubmitting)
                .keyboardShortcut(.defaultAction)

                Button(action: onBackToStart) {
                    Text("Back to Login")
                        .font(GramgramTypography.controlLabel)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .buttonStyle(TactilePressButtonStyle())
            }
        }
        .onAppear {
            isPasswordFieldFocused = true
        }
    }

    private func submitIfValid() {
        guard !password.isEmpty, !isSubmitting else { return }
        onSubmitPassword(password)
    }
}

// MARK: - Step 5: Account Registration (`registerUser` for `.waitRegistration`)

public struct TelegramRegistrationStepView: View {
    public let isSubmitting: Bool
    public let errorMessage: String?
    public let onSubmitRegistration: (String, String) -> Void
    public let onCancelRegistration: () -> Void

    @State private var firstName = ""
    @State private var lastName = ""
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case firstName
        case lastName
    }

    public init(
        isSubmitting: Bool,
        errorMessage: String?,
        onSubmitRegistration: @escaping (String, String) -> Void,
        onCancelRegistration: @escaping () -> Void
    ) {
        self.isSubmitting = isSubmitting
        self.errorMessage = errorMessage
        self.onSubmitRegistration = onSubmitRegistration
        self.onCancelRegistration = onCancelRegistration
    }

    private var trimmedFirst: String {
        firstName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedLast: String {
        lastName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var body: some View {
        VStack(spacing: GramgramSpacing.lg) {
            VStack(spacing: GramgramSpacing.xs) {
                AuthStepSymbolHeader(symbolName: "person.badge.plus")

                Text("Your Name")
                    .font(GramgramTypography.authTitle)
                    .foregroundStyle(GramgramPalette.primaryLabel)

                Text("Enter your name as it will appear to contacts on Telegram.")
                    .font(GramgramTypography.bodyMessage)
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 0) {
                TextField("First name (required)", text: $firstName)
                    .textFieldStyle(.plain)
                    .font(GramgramTypography.bodyMessage)
                    .focused($focusedField, equals: .firstName)
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.vertical, GramgramSpacing.sm)
                    .onSubmit { focusedField = .lastName }

                Divider()
                    .padding(.leading, GramgramSpacing.md)

                TextField("Last name (optional)", text: $lastName)
                    .textFieldStyle(.plain)
                    .font(GramgramTypography.bodyMessage)
                    .focused($focusedField, equals: .lastName)
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.vertical, GramgramSpacing.sm)
                    .onSubmit { submitIfValid() }
            }
            .gramgramContentCard(cornerRadius: 10)

            if let errorMessage, !errorMessage.isEmpty {
                AuthInlineErrorBanner(message: errorMessage)
            }

            VStack(spacing: GramgramSpacing.sm) {
                Button {
                    submitIfValid()
                } label: {
                    HStack(spacing: GramgramSpacing.xs) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Complete Sign Up")
                            .font(GramgramTypography.rowTitle)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(GramgramPalette.accent)
                .controlSize(.large)
                .disabled(trimmedFirst.isEmpty || isSubmitting)
                .keyboardShortcut(.defaultAction)

                Button(action: onCancelRegistration) {
                    Text("Cancel")
                        .font(GramgramTypography.controlLabel)
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                .buttonStyle(TactilePressButtonStyle())
            }
        }
        .onAppear {
            focusedField = .firstName
        }
    }

    private func submitIfValid() {
        guard !trimmedFirst.isEmpty, !isSubmitting else { return }
        onSubmitRegistration(trimmedFirst, trimmedLast)
    }
}

/// Restrained macOS onboarding symbol badge used across secondary auth steps.
private struct AuthStepSymbolHeader: View {
    let symbolName: String

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(GramgramPalette.unreadBadgeFill)
            .frame(width: 48, height: 48)
            .overlay {
                Image(systemName: symbolName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.bottom, GramgramSpacing.xxs)
            .accessibilityHidden(true)
    }
}
