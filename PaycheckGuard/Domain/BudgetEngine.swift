import Foundation

/// Everything the engine needs. All values are injected so results are fully
/// deterministic and testable — no clock, no locale, no storage.
struct BudgetInputs: Equatable {
    var monthlyNetIncome: Money
    var netHourlyRate: Money
    var savingsTarget: Money
    var remainingDaysInMonth: Int
    var categoryTotals: [ExpenseCategory: Money]
    /// Planned fixed commitments from the Bills tab. The engine uses the
    /// larger of this and the fixed-bill payments actually logged, so a bill is
    /// never subtracted twice and an unbudgeted payment still counts.
    var scheduledFixedBills: Money

    init(
        monthlyNetIncome: Money = 0,
        netHourlyRate: Money = 0,
        savingsTarget: Money = 0,
        remainingDaysInMonth: Int = 0,
        categoryTotals: [ExpenseCategory: Money] = [:],
        scheduledFixedBills: Money = 0
    ) {
        self.monthlyNetIncome = monthlyNetIncome
        self.netHourlyRate = netHourlyRate
        self.savingsTarget = savingsTarget
        self.remainingDaysInMonth = remainingDaysInMonth
        self.categoryTotals = categoryTotals
        self.scheduledFixedBills = scheduledFixedBills
    }
}

/// One category's slice of the month, including its work-hours cost.
struct CategoryBreakdown: Identifiable, Equatable {
    let category: ExpenseCategory
    let amount: Money
    /// Share of all money accounted for this month (0...1).
    let share: Money
    /// How many hours of net work this category cost, when a rate is known.
    let workHours: Money?

    var id: String { category.rawValue }
}

/// An immutable, pre-computed view of the month. The UI renders this; the UI
/// never does money math itself.
struct BudgetSnapshot: Equatable {
    let monthlyNetIncome: Money
    let fixedBillsTotal: Money
    let needsSpent: Money
    let leaksSpent: Money
    let savingsSaved: Money
    let savingsTarget: Money
    let variableSpent: Money
    let remainingDaysInMonth: Int
    /// `(income - fixed - savingsTarget - variableSpent) / remainingDays`,
    /// clamped at zero and rounded down so we never over-promise.
    let safeToSpendDaily: Money
    /// Unclamped remainder after fixed bills, savings target and variable spend.
    let freeBalance: Money
    let needsRatio: Money
    let leaksRatio: Money
    let savingsRatio: Money
    /// Progress toward the savings target, clamped to 0...1.
    let savingsProgress: Money
    let netHourlyRate: Money
    let categoryTotals: [ExpenseCategory: Money]
    let breakdown: [CategoryBreakdown]

    var hasIncome: Bool { monthlyNetIncome > 0 }

    var isOverBudget: Bool { freeBalance < 0 }

    /// Work-hours equivalent for any amount. `nil` when no rate is configured
    /// (we never invent a rate) or when there is nothing to convert.
    func workHours(for amount: Money) -> Money? {
        guard netHourlyRate > 0, amount > 0 else { return nil }
        return amount / netHourlyRate
    }

    func workHours(for category: ExpenseCategory) -> Money? {
        workHours(for: categoryTotals[category] ?? 0)
    }

    func amount(for category: ExpenseCategory) -> Money {
        categoryTotals[category] ?? 0
    }
}

/// Pure, deterministic budgeting math.
struct BudgetEngine {
    func snapshot(for inputs: BudgetInputs) -> BudgetSnapshot {
        let income = max(inputs.monthlyNetIncome, 0)
        let savingsTarget = max(inputs.savingsTarget, 0)
        let totals = inputs.categoryTotals.filter { $0.value > 0 }

        let loggedFixed = total(for: .fixedBills, in: totals)
        let fixed = max(loggedFixed, max(inputs.scheduledFixedBills, 0)).rounded()
        let needs = total(for: .dailyNeeds, in: totals)
        let leaks = total(for: .dailyLeaks, in: totals)
        let saved = total(for: .savingsGoal, in: totals)
        let variable = needs + leaks

        let free = income - fixed - savingsTarget - variable
        let days = max(inputs.remainingDaysInMonth, 0)
        let daily: Money
        if days == 0 {
            // End of month / no days left: nothing is safe to spend today.
            daily = 0
        } else {
            daily = max(free, 0) / Decimal(days)
        }

        let accounted = fixed + variable + saved
        let breakdown = Self.breakdown(totals: totals, accounted: accounted, hourlyRate: inputs.netHourlyRate)

        return BudgetSnapshot(
            monthlyNetIncome: income.rounded(),
            fixedBillsTotal: fixed,
            needsSpent: needs,
            leaksSpent: leaks,
            savingsSaved: saved,
            savingsTarget: savingsTarget.rounded(),
            variableSpent: variable,
            remainingDaysInMonth: days,
            safeToSpendDaily: daily.roundedDown(),
            freeBalance: free.rounded(),
            needsRatio: ratio(needs, of: income),
            leaksRatio: ratio(leaks, of: income),
            savingsRatio: ratio(saved, of: income),
            savingsProgress: progress(saved: saved, target: savingsTarget),
            netHourlyRate: max(inputs.netHourlyRate, 0),
            categoryTotals: totals,
            breakdown: breakdown
        )
    }

    /// Biggest spend first, with a stable tie-break so results never flap
    /// between renders or machines.
    private static func breakdown(
        totals: [ExpenseCategory: Money],
        accounted: Money,
        hourlyRate: Money
    ) -> [CategoryBreakdown] {
        ExpenseCategory.allCases
            .compactMap { category -> CategoryBreakdown? in
                let amount = (totals[category] ?? 0).rounded()
                guard amount > 0 else { return nil }
                let share = accounted > 0 ? (amount / accounted).rounded(scale: 4) : 0
                let workHours = hourlyRate > 0 ? amount / hourlyRate : nil
                return CategoryBreakdown(
                    category: category,
                    amount: amount,
                    share: share,
                    workHours: workHours
                )
            }
            .sorted { lhs, rhs in
                if lhs.amount == rhs.amount {
                    return lhs.category.rawValue < rhs.category.rawValue
                }
                return lhs.amount > rhs.amount
            }
    }

    private func total(for bucket: ExpenseBucket, in totals: [ExpenseCategory: Money]) -> Money {
        totals.reduce(Decimal.zero) { partial, item in
            item.key.bucket == bucket ? partial + item.value : partial
        }
        .rounded()
    }

    private func ratio(_ amount: Money, of income: Money) -> Money {
        guard income > 0 else { return 0 }
        return (amount / income).rounded(scale: 4)
    }

    private func progress(saved: Money, target: Money) -> Money {
        guard target > 0 else { return saved > 0 ? 1 : 0 }
        return min(max(saved / target, 0), 1).rounded(scale: 4)
    }
}
