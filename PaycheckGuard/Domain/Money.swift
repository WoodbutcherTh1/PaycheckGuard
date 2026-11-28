import Foundation

/// Monetary values are always `Decimal` so cent-level arithmetic stays exact.
/// Everything in the domain layer is deterministic: no locale, clock, or
/// filesystem access happens here unless it is explicitly injected.
typealias Money = Decimal

extension Decimal {
    /// Rounds using an explicit rounding mode and scale.
    func rounded(scale: Int = 2, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, scale, mode)
        return result
    }

    /// Conservative rounding used for spendable amounts: never round up.
    func roundedDown(scale: Int = 2) -> Decimal {
        rounded(scale: scale, mode: .down)
    }

    /// Bridge for Swift Charts and other APIs that require `Double`.
    /// Only use this for display; never for money arithmetic.
    var chartValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }

    var isPositive: Bool {
        self > 0
    }
}

extension Sequence where Element == Decimal {
    var total: Decimal {
        reduce(Decimal.zero, +)
    }
}
