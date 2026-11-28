import Foundation

/// Currency choices surfaced in Settings. The device currency is always the
/// default; these are explicit overrides for travellers and multi-currency
/// households.
enum CurrencyCatalog {
    static let supportedCodes: [String] = [
        "USD", "EUR", "GBP", "ILS", "AED", "SAR",
        "CAD", "AUD", "CHF", "INR", "JPY", "ZAR"
    ]

    static let fallbackCode = "USD"

    /// Defaults to the user's device currency, falling back to USD when the
    /// platform reports none.
    static func deviceCurrencyCode(locale: Locale = .current) -> String {
        locale.currency?.identifier ?? fallbackCode
    }

    /// Codes offered in the picker: the device currency first, then the rest.
    static func selectableCodes(deviceCode: String) -> [String] {
        var codes = [deviceCode.uppercased()]
        for code in supportedCodes where !codes.contains(code) {
            codes.append(code)
        }
        return codes
    }

    static func isValid(_ code: String) -> Bool {
        let upper = code.uppercased()
        return upper.count == 3 && upper.allSatisfy { $0.isASCII && $0.isLetter }
    }
}
