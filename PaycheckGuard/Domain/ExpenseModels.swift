import Foundation

/// A single logged expense. Amounts are always positive; direction is implied
/// by the category bucket (savings goal entries are money set aside).
struct ExpenseEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var category: ExpenseCategory
    var amount: Money
    var note: String

    init(id: UUID = UUID(), date: Date, category: ExpenseCategory, amount: Money, note: String = "") {
        self.id = id
        self.date = date
        self.category = category
        self.amount = amount
        self.note = note
    }
}

/// A recurring household bill plus a short history, used by the leak detector
/// to compare this month's charge with the trailing three-month average.
struct RecurringBill: Identifiable, Codable, Equatable {
    var id: UUID
    var category: ExpenseCategory
    var customName: String?
    var monthlyAmount: Money
    /// Most recent first, capped at 12 entries.
    var previousAmounts: [Money]
    var createdAt: Date

    init(
        id: UUID = UUID(),
        category: ExpenseCategory,
        customName: String? = nil,
        monthlyAmount: Money,
        previousAmounts: [Money] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.category = category
        self.customName = customName
        self.monthlyAmount = monthlyAmount
        self.previousAmounts = Array(previousAmounts.prefix(12))
        self.createdAt = createdAt
    }

    /// Average of up to three archived months. Requires at least two data
    /// points so a single bill is never treated as its own baseline.
    var trailingAverage: Money? {
        let window = Array(previousAmounts.prefix(3))
        guard window.count >= 2 else { return nil }
        return (window.total / Decimal(window.count)).rounded()
    }

    /// Returns a copy with the new amount, archiving the old one for trend
    /// detection. A no-op amount keeps history untouched.
    func recording(amount: Money) -> RecurringBill {
        let clamped = max(amount, 0)
        guard clamped != monthlyAmount else {
            var unchanged = self
            unchanged.monthlyAmount = clamped
            return unchanged
        }
        var updated = self
        updated.previousAmounts = Array(([monthlyAmount] + previousAmounts).prefix(12))
        updated.monthlyAmount = clamped
        return updated
    }
}
