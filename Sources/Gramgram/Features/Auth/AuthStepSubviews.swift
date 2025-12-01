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


}
