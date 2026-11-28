import Foundation
import SwiftUI

/// Locale-tolerant parsing for money the user types. Keeps `Decimal` end to
/// end: text is only a draft, never the source of truth.
enum AmountInput {
    private static let separators: Set<Character> = [".", ",", "\u{066B}", "\u{066C}"]

    /// Parses digits typed with either decimal point or comma, including
    /// Arabic-Indic digits. Group separators are discarded; a final separator
    /// followed by one or two digits is treated as the decimal mark.
    static func parse(_ raw: String, locale _: Locale) -> Money? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var digits = ""
        var separatorCount = 0
        var lastSeparatorIndex: Int?
        for character in trimmed {
            if let value = character.wholeNumberValue, (0...9).contains(value) {
                digits.append(Character(String(value)))
            } else if separators.contains(character) {
                separatorCount += 1
                lastSeparatorIndex = digits.count
            }
        }

        guard !digits.isEmpty, let separatorIndex = lastSeparatorIndex, separatorCount > 0 else {
            return Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX"))
        }

        let trailingDigits = digits.count - separatorIndex
        let readsAsGrouping = trailingDigits == 3 && digits.count > 3
        guard !readsAsGrouping else {
            return Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX"))
        }

        let integerPart = String(digits.prefix(separatorIndex))
        let fractionPart = String(digits.dropFirst(separatorIndex))
        let whole = integerPart.isEmpty ? "0" : integerPart
        let fraction = fractionPart.isEmpty ? "0" : fractionPart
        return Decimal(
            string: whole + "." + fraction,
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    /// Plain, grouping-free text for editing: "20" instead of "020.00", with
    /// the locale's own decimal separator and no currency clutter.
    static func plain(_ amount: Money, locale: Locale) -> String {
        guard amount > 0 else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? ""
    }
}

/// A large, focused amount field. The currency symbol is a static prefix so the
/// editable text stays free of leading zeros and formatting noise.
struct AmountEntry<Field: Hashable>: View {
    let title: String
    @Binding var text: String
    let currencySymbol: String
    let focus: FocusState<Field?>.Binding
    let field: Field
    var prompt: String = "0"
    var onSubmit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(currencySymbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                TextField(prompt, text: $text)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.leading)
                    .focused(focus, equals: field)
                    .submitLabel(.done)
                    .onSubmit(onSubmit)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(title)
            }
        }
        .accessibilityElement(children: .contain)
    }
}
