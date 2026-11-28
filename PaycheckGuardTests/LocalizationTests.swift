import Foundation
import XCTest

@testable import PaycheckGuard

final class LocalizationTests: XCTestCase {
    private static let languages = ["en", "he", "ar"]

    // MARK: - Source catalogs

    private func resourcesRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("PaycheckGuard/Resources", isDirectory: true)
    }

    /// Minimal, exact parser for the `"key" = "value";` catalog format used
    /// here (values contain no escaped quotes), so the check does not depend on
    /// property-list parsing behaviour.
    private func table(for language: String) throws -> [String: String] {
        let url = resourcesRoot()
            .appendingPathComponent("\(language).lproj/Localizable.strings")
        let contents = try String(contentsOf: url, encoding: .utf8)

        var table: [String: String] = [:]
        for rawLine in contents.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("\""), line.hasSuffix("\";") else { continue }
            let body = String(line.dropFirst().dropLast(2))
            let parts = body.components(separatedBy: "\" = \"")
            guard parts.count == 2 else { continue }
            table[parts[0]] = parts[1]
        }

        XCTAssertGreaterThan(table.count, 80, "Suspiciously small catalog for \(language)")
        return table
    }

    func testAllLanguagesShareTheSameKeySet() throws {
        let english = try table(for: "en")
        XCTAssertGreaterThan(english.count, 80)

        for language in Self.languages where language != "en" {
            let other = try table(for: language)
            XCTAssertEqual(Set(other.keys), Set(english.keys), "Key mismatch in \(language)")
        }
    }

    func testNoEmptyOrUntranslatedValues() throws {
        for language in Self.languages {
            let table = try table(for: language)
            for (key, value) in table {
                XCTAssertFalse(
                    value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(language): \(key) is empty"
                )
                XCTAssertNotEqual(key, value, "\(language): \(key) is untranslated")
            }
        }
    }

    func testFormatSpecifiersMatchAcrossLanguages() throws {
        let english = try table(for: "en")

        for language in Self.languages where language != "en" {
            let table = try table(for: language)
            for (key, englishValue) in english {
                let localized = try XCTUnwrap(table[key], "\(language): missing \(key)")
                XCTAssertEqual(
                    placeholders(in: localized),
                    placeholders(in: englishValue),
                    "\(language): placeholders differ for \(key)"
                )
            }
        }
    }

    func testHebrewAndArabicAreActuallyTranslated() throws {
        let english = try table(for: "en")
        let hebrew = try table(for: "he")
        let arabic = try table(for: "ar")

        let sharedEnglishKeys = english.keys.filter { key in
            key.hasPrefix("tab.") || key.hasPrefix("category.")
        }
        XCTAssertFalse(sharedEnglishKeys.isEmpty)

        for key in sharedEnglishKeys {
            XCTAssertNotEqual(hebrew[key], english[key], "he: \(key) matches English")
            XCTAssertNotEqual(arabic[key], english[key], "ar: \(key) matches English")
        }
    }

    // MARK: - Built app bundle

    func testAppBundleContainsEveryKeyInEveryLanguage() throws {
        let english = try table(for: "en")

        for language in Self.languages {
            let bundle = try XCTUnwrap(
                Localizer.bundle(for: language),
                "Missing \(language).lproj in the built app bundle"
            )
            for key in english.keys {
                let value = bundle.localizedString(forKey: key, value: nil, table: "Localizable")
                XCTAssertNotEqual(value, key, "\(language): \(key) missing from the app bundle")
            }
        }
    }

    func testLocalizerResolvesEachLanguage() {
        XCTAssertEqual(Localizer(languageCode: "en").string("tab.summary"), "Summary")
        XCTAssertEqual(Localizer(languageCode: "he").string("tab.summary"), "סיכום")
        XCTAssertEqual(Localizer(languageCode: "ar").string("tab.summary"), "الملخص")
    }

    func testLocalizerFormatsArgumentsPerLanguage() throws {
        let hebrew = Localizer(languageCode: "he").string("summary.daysLeft", 5)
        let arabic = Localizer(languageCode: "ar").string("summary.daysLeft", 5)

        XCTAssertTrue(hebrew.contains("5"), "Unexpected Hebrew output: \(hebrew)")
        XCTAssertTrue(arabic.contains("5"), "Unexpected Arabic output: \(arabic)")
        XCTAssertNotEqual(hebrew, arabic)
    }

    // MARK: - Direction and fallback

    func testRTLDirectionForHebrewAndArabic() {
        XCTAssertEqual(Localizer(languageCode: "he").locale.language.characterDirection, .rightToLeft)
        XCTAssertEqual(Localizer(languageCode: "ar").locale.language.characterDirection, .rightToLeft)
        XCTAssertEqual(Localizer(languageCode: "en").locale.language.characterDirection, .leftToRight)
    }

    func testLanguageNormalization() {
        XCTAssertEqual(Localizer.resolveLanguage("he-IL"), "he")
        XCTAssertEqual(Localizer.resolveLanguage("AR_SA"), "ar")
        XCTAssertEqual(Localizer.resolveLanguage("ar-SA"), "ar")
        XCTAssertEqual(Localizer.resolveLanguage("fr"), "en")
        XCTAssertEqual(Localizer.resolveLanguage("en-GB"), "en")
        XCTAssertEqual(Localizer.resolveLanguage(nil), "en")
    }

    func testUnsupportedLanguageFallsBackToEnglish() {
        let localizer = Localizer(languageCode: "fr")
        XCTAssertEqual(localizer.languageCode, "en")
        XCTAssertEqual(localizer.string("tab.settings"), "Settings")
    }

    func testUnknownKeyIsReturnedUnchanged() {
        XCTAssertEqual(Localizer(languageCode: "he").string("missing.key"), "missing.key")
    }

    // MARK: - Helpers

    private func placeholders(in value: String) -> [String] {
        let pattern = "%(?:[0-9]+\\$)?(?:lld|ld|d|@|f|%)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.matches(in: value, range: range)
            .compactMap { match in
                Range(match.range, in: value).map { String(value[$0]) }
            }
            .sorted()
    }
}
