import Foundation

/// Tunable, deterministic rules. Defaults are intentionally conservative: a
/// single expensive coffee is not a leak, a pattern is.
///
/// Ratios are stored as whole percentages on purpose: money math stays exact
/// (`average * 115 / 100`) instead of depending on binary float literals.
struct LeakThresholds: Equatable {
    /// A bill must be 15% above its trailing average to be a "spike".
    var billSpikePercent: Int = 15
    /// Ignore sub-unit noise so rounding never produces an alert.
    var minimumSpikeAmount: Money = 1
    var coffeeWeeklyLimit: Int = 4
    var takeoutWeeklyLimit: Int = 3
    var frequencyWindowDays: Int = 7
    /// Frequency projection is normalized to a 30-day month for stable math.
    var projectionDays: Int = 30
    /// Projected variable spend must exceed the budget by this factor.
    var paceOverrunRatio: Money = 1
    var minimumDaysElapsedForPace: Int = 3
}

struct LeakDetectorInput {
    var bills: [RecurringBill] = []
    var entries: [ExpenseEntry] = []
    var referenceDate: Date
    var daysElapsedInMonth: Int
    var daysInMonth: Int
    /// Money available for daily needs + leaks this month
    /// (income - fixed bills - savings target).
    var monthlyVariableBudget: Money = 0
    var netHourlyRate: Money = 0
    var calendar: Calendar = Calendar(identifier: .gregorian)
    var thresholds = LeakThresholds()
}

/// A rule hit, carrying raw numbers so the UI localizes and formats them
/// without the domain layer knowing about locales.
struct LeakAlert: Identifiable, Equatable {
    enum Kind: Equatable {
        case billSpike(category: ExpenseCategory, current: Money, average: Money)
        case frequency(category: ExpenseCategory, count: Int, windowDays: Int, projectedMonthly: Money)
        case paceOverrun(projectedMonthly: Money, budget: Money)
    }

    let kind: Kind
    /// The amount that triggered the alert (current bill, projected spend...).
    let amount: Money
    let workHours: Money?
    let severity: Int
    let id: String

    var category: ExpenseCategory? {
        switch kind {
        case let .billSpike(category, _, _):
            return category
        case let .frequency(category, _, _, _):
            return category
        case .paceOverrun:
            return nil
        }
    }

    /// Cutting a fifth of the offending amount is the suggested, achievable win.
    var potentialSaving: Money {
        (amount / 5).rounded()
    }

    var titleKey: String {
        switch kind {
        case .billSpike:
            return "bills.leak.spike.title"
        case .frequency:
            return "bills.leak.frequency.title"
        case .paceOverrun:
            return "bills.leak.pace.title"
        }
    }

    var bodyKey: String {
        switch kind {
        case .billSpike:
            return "bills.leak.spike.body"
        case .frequency:
            return "bills.leak.frequency.body"
        case .paceOverrun:
            return "bills.leak.pace.body"
        }
    }
}

/// Deterministic leak detection: same inputs always produce the same alerts,
/// independent of locale, device clock, or ordering of the input arrays.
struct LeakDetector {
    func detect(_ input: LeakDetectorInput) -> [LeakAlert] {
        var alerts = billSpikes(input)
        alerts.append(contentsOf: frequencyAlerts(input))
        if let pace = paceOverrun(input) {
            alerts.append(pace)
        }
        return alerts.sorted { lhs, rhs in
            if lhs.severity == rhs.severity {
                if lhs.amount == rhs.amount {
                    return lhs.id < rhs.id
                }
                return lhs.amount > rhs.amount
            }
            return lhs.severity > rhs.severity
        }
    }

    // MARK: - Recurring bill spikes

    private func billSpikes(_ input: LeakDetectorInput) -> [LeakAlert] {
        input.bills.compactMap { bill in
            guard let average = bill.trailingAverage, average > 0 else { return nil }
            let current = max(bill.monthlyAmount, 0)
            let increase = current - average
            let spikeThreshold = average * Decimal(100 + input.thresholds.billSpikePercent) / 100
            guard increase >= input.thresholds.minimumSpikeAmount, current > spikeThreshold else {
                return nil
            }
            return LeakAlert(
                kind: .billSpike(category: bill.category, current: current, average: average),
                amount: current,
                workHours: workHours(for: current, rate: input.netHourlyRate),
                severity: 3,
                id: "spike-\(bill.category.rawValue)"
            )
        }
    }

    // MARK: - High-frequency small spends

    private func frequencyAlerts(_ input: LeakDetectorInput) -> [LeakAlert] {
        let windowDays = max(input.thresholds.frequencyWindowDays, 1)
        let windowStart = input.calendar.date(
            byAdding: .day,
            value: -(windowDays - 1),
            to: input.calendar.startOfDay(for: input.referenceDate)
        ) ?? input.referenceDate
        let windowEnd = input.calendar.date(
            byAdding: .day,
            value: 1,
            to: input.calendar.startOfDay(for: input.referenceDate)
        ) ?? input.referenceDate

        let rules: [(ExpenseCategory, Int)] = [
            (.coffeeDrinks, input.thresholds.coffeeWeeklyLimit),
            (.eatingOut, input.thresholds.takeoutWeeklyLimit)
        ]

        return rules.compactMap { category, limit in
            let matching = input.entries.filter { entry in
                entry.category == category
                    && entry.date >= windowStart
                    && entry.date < windowEnd
            }
            guard matching.count >= limit else { return nil }

            let total = matching.map(\.amount).total
            let perDay = total / Decimal(windowDays)
            let projected = (perDay * Decimal(input.thresholds.projectionDays)).rounded()

            return LeakAlert(
                kind: .frequency(
                    category: category,
                    count: matching.count,
                    windowDays: windowDays,
                    projectedMonthly: projected
                ),
                amount: projected,
                workHours: workHours(for: projected, rate: input.netHourlyRate),
                severity: 1,
                id: "frequency-\(category.rawValue)"
            )
        }
    }

    // MARK: - End-of-month pace

    private func paceOverrun(_ input: LeakDetectorInput) -> LeakAlert? {
        guard input.monthlyVariableBudget > 0,
              input.daysInMonth > 0,
              input.daysElapsedInMonth >= input.thresholds.minimumDaysElapsedForPace else {
            return nil
        }

        let monthEntries = input.entries.filter { entry in
            let isVariable = entry.category.bucket == .dailyNeeds || entry.category.bucket == .dailyLeaks
            return isVariable && input.calendar.isDate(entry.date, equalTo: input.referenceDate, toGranularity: .month)
        }
        guard !monthEntries.isEmpty else { return nil }

        let spent = monthEntries.map(\.amount).total
        let projected = (spent / Decimal(input.daysElapsedInMonth) * Decimal(input.daysInMonth)).rounded()
        let ceiling = input.monthlyVariableBudget * input.thresholds.paceOverrunRatio
        guard projected > ceiling else { return nil }

        return LeakAlert(
            kind: .paceOverrun(projectedMonthly: projected, budget: input.monthlyVariableBudget.rounded()),
            amount: projected,
            workHours: workHours(for: projected, rate: input.netHourlyRate),
            severity: 2,
            id: "pace-variable"
        )
    }

    private func workHours(for amount: Money, rate: Money) -> Money? {
        guard rate > 0, amount > 0 else { return nil }
        return amount / rate
    }
}
