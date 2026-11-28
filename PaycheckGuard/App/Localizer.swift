import Foundation

/// Explicit language resolution for the in-app switcher. Unlike relying on the
/// system locale, this lets a Hebrew or Arabic user flip the whole app
/// immediately — strings, layout direction, and number/currency formatting.
struct Localizer {
    static let supportedLanguages = ["en", "he", "ar"]
    static let fallbackLanguage = "en"

    /// Native names, as users expect to see them in a language picker.
    static let nativeNames: [String: String] = [
        "en": "English",
        "he": "עברית",
        "ar": "العربية"
    ]

    let languageCode: String
    let locale: Locale

    private let bundle: Bundle
    private let fallbackBundle: Bundle

    init(languageCode: String?, locale: Locale? = nil) {
        let resolved = Self.resolveLanguage(languageCode)
        self.languageCode = resolved
        self.locale = locale ?? Self.formattingLocale(for: resolved)
        self.bundle = Self.bundle(for: resolved) ?? Bundle.main
        self.fallbackBundle = Self.bundle(for: Self.fallbackLanguage) ?? Bundle.main
    }

    static func resolveLanguage(_ code: String?) -> String {
        guard let code else {
            let preferred = Locale.preferredLanguages.first ?? fallbackLanguage
            return normalizedLanguage(preferred)
        }
        return normalizedLanguage(code)
    }

    static func normalizedLanguage(_ raw: String) -> String {
        let lowered = raw.lowercased()
        let base = lowered
            .split(whereSeparator: { $0 == "-" || $0 == "_" })
            .first
            .map(String.init) ?? lowered
        return supportedLanguages.contains(base) ? base : fallbackLanguage
    }

    /// Keeps the device's region (and therefore number/currency conventions)
    /// while switching the app language.
    static func formattingLocale(for languageCode: String) -> Locale {
        let region = Locale.current.region?.identifier ?? "US"
        return Locale(identifier: "\(languageCode)_\(region)")
    }

    static func bundle(for languageCode: String) -> Bundle? {
        guard let path = Bundle.main.path(forResource: languageCode, ofType: "lproj") else {
            return nil
        }
        return Bundle(path: path)
    }

    func string(_ key: String) -> String {
        let primary = bundle.localizedString(forKey: key, value: nil, table: "Localizable")
        if primary != key {
            return primary
        }
        // Never leave a raw key on screen: fall back to English, then the key.
        return fallbackBundle.localizedString(forKey: key, value: key, table: "Localizable")
    }

    func string(_ key: String, _ arguments: [CVarArg]) -> String {
        let format = string(key)
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: locale, arguments: arguments)
    }
}
