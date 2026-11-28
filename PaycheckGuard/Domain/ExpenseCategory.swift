import Foundation

/// The three spending buckets plus savings, as used by the budget engine.
enum ExpenseBucket: String, CaseIterable, Codable, Equatable {
    case fixedBills
    case dailyNeeds
    case dailyLeaks
    case savingsGoal

    var localizationKey: String {
        "bucket.\(rawValue)"
    }
}

/// Regional flavour of the household presets. The bucket structure is identical
/// everywhere; only the local labels change (e.g. Arnona vs Council Tax).
enum BudgetRegion: String, CaseIterable, Codable, Equatable {
    case israel
    case global

    static func forCurrencyCode(_ code: String) -> BudgetRegion {
        code.uppercased() == "ILS" ? .israel : .global
    }
}

/// Every category the app understands. Grouped by how it behaves in a budget:
/// fixed bills cannot be cut this month, daily needs are compressible, daily
/// leaks are the small recurring drains, and savings is goal money.
enum ExpenseCategory: String, CaseIterable, Codable, Equatable, Identifiable {
    // Fixed house bills
    case rent
    case propertyTax
    case electricity
    case water
    case heatingGas
    case buildingFee
    case internetMobile

    // Daily needs
    case groceries
    case fuelCommute

    // Daily leaks
    case coffeeDrinks
    case eatingOut
    case subscriptions
    case impulseOther

    // Savings goals
    case savingsGoal

    var id: String { rawValue }

    var bucket: ExpenseBucket {
        switch self {
        case .rent, .propertyTax, .electricity, .water, .heatingGas, .buildingFee, .internetMobile:
            return .fixedBills
        case .groceries, .fuelCommute:
            return .dailyNeeds
        case .coffeeDrinks, .eatingOut, .subscriptions, .impulseOther:
            return .dailyLeaks
        case .savingsGoal:
            return .savingsGoal
        }
    }

    /// Region-specific categories keep local vocabulary (Arnona, Va'ad Bayit)
    /// while other regions get neutral household terms.
    var usesRegionalLocalization: Bool {
        switch self {
        case .propertyTax, .heatingGas, .buildingFee:
            return true
        default:
            return false
        }
    }

    func localizationKey(region: BudgetRegion) -> String {
        guard usesRegionalLocalization, region == .israel else {
            return "category.\(rawValue)"
        }
        return "category.\(rawValue).il"
    }

    /// Categories a household is expected to budget for as fixed bills.
    static let fixedBillPresets: [ExpenseCategory] = [
        .rent,
        .propertyTax,
        .electricity,
        .water,
        .heatingGas,
        .buildingFee,
        .internetMobile
    ]

    var isLeakProne: Bool {
        bucket == .dailyLeaks
    }
}

/// Preset helpers for "smart regional household bills".
enum HouseholdPresets {
    static func fixedBillCategories(for region: BudgetRegion) -> [ExpenseCategory] {
        // The set is the same in every region; only the labels are localized.
        _ = region
        return ExpenseCategory.fixedBillPresets
    }

    static func bills(for region: BudgetRegion, startingAt date: Date) -> [RecurringBill] {
        fixedBillCategories(for: region).map { category in
            RecurringBill(category: category, monthlyAmount: 0, previousAmounts: [], createdAt: date)
        }
    }
}
