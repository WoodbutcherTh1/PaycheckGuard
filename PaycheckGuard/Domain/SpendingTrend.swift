import Foundation

/// One month of the spending trend. Every figure comes from a `BudgetSnapshot`
/// so the trend screen never repeats money math.
struct MonthlySpendPoint: Identifiable, Equatable {
    let monthStart: Date
    let snapshot: BudgetSnapshot

    var id: Date { monthStart }

    /// Money that actually left the account this month: fixed bills plus the
    /// two variable buckets. Savings set aside is tracked separately.
    var totalSpend: Money {
        snapshot.fixedBillsTotal + snapshot.variableSpent
    }

    var fixedBills: Money { snapshot.fixedBillsTotal }
    var needsSpend: Money { snapshot.needsSpent }
    var leaksSpend: Money { snapshot.leaksSpent }
    var variableSpend: Money { snapshot.variableSpent }
    var savingsSetAside: Money { snapshot.savingsSaved }

    var hasActivity: Bool {
        totalSpend > 0 || savingsSetAside > 0
    }
}

/// Builds a month-by-month series on top of the existing `BudgetEngine`, so the
/// trend and the Summary tab always agree on what a month cost.
enum SpendingTrendBuilder {
    /// Oldest month first, ending with the month containing `referenceDate`.
    /// Historical income is not stored, so each month is evaluated against the
    /// current settings; totals such as spend and bills are historical.
    static func points(
        months: Int,
        referenceDate: Date,
        calendar: Calendar,
        entries: [ExpenseEntry],
        settings: AppSettings,
        bills: [RecurringBill],
        engine: BudgetEngine = BudgetEngine()
    ) -> [MonthlySpendPoint] {
        let count = max(months, 1)
        guard let currentMonth = calendar.dateInterval(of: .month, for: referenceDate)?.start else {
            return []
        }
        let scheduledFixed = bills.map(\.monthlyAmount).total

        return (0..<count).reversed().compactMap { offset in
            guard let monthStart = calendar.date(byAdding: .month, value: -offset, to: currentMonth) else {
                return nil
            }
            let inputs = BudgetInputs(
                monthlyNetIncome: settings.monthlyNetIncome,
                netHourlyRate: settings.netHourlyRate,
                savingsTarget: settings.savingsTarget,
                remainingDaysInMonth: 0,
                categoryTotals: totals(in: monthStart, entries: entries, calendar: calendar),
                scheduledFixedBills: scheduledFixed
            )
            return MonthlySpendPoint(
                monthStart: monthStart,
                snapshot: engine.snapshot(for: inputs)
            )
        }
    }

    private static func totals(
        in month: Date,
        entries: [ExpenseEntry],
        calendar: Calendar
    ) -> [ExpenseCategory: Money] {
        var totals: [ExpenseCategory: Money] = [:]
        for entry in entries where calendar.isDate(entry.date, equalTo: month, toGranularity: .month) {
            totals[entry.category, default: 0] += max(entry.amount, 0)
        }
        return totals
    }
}

extension Array where Element == MonthlySpendPoint {
    /// Mean monthly spend across the series, rounded to cents.
    var averageSpend: Money {
        guard !isEmpty else { return 0 }
        return (map(\.totalSpend).total / Decimal(count)).rounded()
    }

    /// Month-to-month change; `nil` when there is no earlier month to compare.
    func changeFromPrevious() -> Money? {
        guard count >= 2 else { return nil }
        return self[count - 1].totalSpend - self[count - 2].totalSpend
    }
}
