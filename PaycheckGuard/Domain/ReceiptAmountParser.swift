import Foundation

/// Result of reading a receipt's text layer. `amount` is the best candidate
/// (the line labelled "total" when present, otherwise the largest value).
struct ReceiptParseResult: Equatable {
    let amount: Money
    /// 0...1 — how much the parser trusts the candidate.
    let confidence: Money
    let matchedTotalKeyword: Bool
}

/// Pure, deterministic receipt amount extraction. Works with Latin, Hebrew and
/// Arabic receipts, localized decimal separators, and Arabic-Indic digits.
enum ReceiptAmountParser {
    /// Labels that reliably mean "the number to record". Lowercased matching.
    static let totalKeywords: [String] = [
        "total", "grand total", "amount due", "balance due", "to pay",
        "סה\"כ", "סהכ", "לתשלום", "סכום", "הסכום לתשלום",
        "المجموع", "الاجمالي", "الإجمالي", "إجمالي", "المبلغ المستحق"
    ]

    static func parse(lines: [String]) -> ReceiptParseResult? {
        var labelled: [Money] = []
        var all: [Money] = []

        for line in lines {
            let normalized = normalizeDigits(line)
            let hasKeyword = containsTotalKeyword(normalized)
            let amounts = amounts(in: normalized)
            all.append(contentsOf: amounts)
            if hasKeyword {
                labelled.append(contentsOf: amounts)
            }
        }

        if let best = labelled.max(), best > 0 {
            return ReceiptParseResult(amount: best, confidence: 0.9, matchedTotalKeyword: true)
        }
        if let best = all.filter({ $0 > 0 }).max() {
            return ReceiptParseResult(amount: best, confidence: 0.55, matchedTotalKeyword: false)
        }
        return nil
    }

    static func containsTotalKeyword(_ line: String) -> Bool {
        let lowercased = line.lowercased()
        return totalKeywords.contains { lowercased.contains($0) }
    }

    /// All money-looking tokens in a line, in order.
    static func amounts(in line: String) -> [Money] {
        let normalized = normalizeDigits(line)
        var results: [Money] = []
        var current = ""

        for character in normalized {
            if character.isNumber || character == "." || character == "," {
                current.append(character)
            } else if !current.isEmpty {
                if let value = parseToken(current), value > 0 {
                    results.append(value)
                }
                current = ""
            }
        }
        if !current.isEmpty, let value = parseToken(current), value > 0 {
            results.append(value)
        }
        return results
    }

    /// Converts Arabic-Indic (٠-٩) and Extended Arabic-Indic (۰-۹) digits to
    /// ASCII, plus the Arabic decimal (٫) and thousands (٬) separators, so the
    /// numeric pipeline is shared everywhere.
    static func normalizeDigits(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if let asciiValue = asciiEquivalent(for: scalar),
               let ascii = UnicodeScalar(UInt8(asciiValue)) {
                scalars.append(ascii)
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    // MARK: - Internals

    private static func asciiEquivalent(for scalar: UnicodeScalar) -> UInt32? {
        switch scalar.value {
        case 0x0660...0x0669:
            return scalar.value - 0x0660 + 0x30
        case 0x06F0...0x06F9:
            return scalar.value - 0x06F0 + 0x30
        case 0x066B:
            return 0x2E
        case 0x066C:
            return 0x2C
        default:
            return nil
        }
    }

    /// Separator heuristics, chosen to favour typical receipt layouts:
    /// - both separators: last one is decimal, the other groups thousands;
    /// - single `,` with 1–2 trailing digits: decimal comma (EU/IL style);
    /// - single `,` with exactly 3 trailing digits: thousands separator;
    /// - single `.`: decimal (receipts rarely write 1.234 for 1234).
    static func parseToken(_ token: String) -> Money? {
        guard !token.isEmpty else { return nil }

        let hasDot = token.contains(".")
        let hasComma = token.contains(",")
        var normalized = token

        if hasDot && hasComma {
            guard let lastDot = token.lastIndex(of: "."),
                  let lastComma = token.lastIndex(of: ",") else {
                return nil
            }
            if lastComma > lastDot {
                normalized = token
                    .replacingOccurrences(of: ".", with: "")
                    .replacingOccurrences(of: ",", with: ".")
            } else {
                normalized = token.replacingOccurrences(of: ",", with: "")
            }
        } else if hasComma {
            let parts = token.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let fraction = parts[1]
            if fraction.count == 3 {
                normalized = token.replacingOccurrences(of: ",", with: "")
            } else {
                normalized = token.replacingOccurrences(of: ",", with: ".")
            }
        }

        guard normalized.filter({ $0 == "." }).count <= 1 else { return nil }
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        return value.rounded()
    }
}
