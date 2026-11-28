import Foundation
import XCTest

@testable import PaycheckGuard

final class SpendingTrendTests: XCTestCase {
    private let referenceDate = TestDates.date(2026, 3, 10)
    private let calendar = TestDates.calendar
    private let engine = BudgetEngine()

    private func points(
        months: Int,
        entries: [ExpenseEntry] = [],
        settings: AppSettings = AppSettings(monthlyNetIncome: 3_000),
        bills: [RecurringBill] = []
    ) -> [MonthlySpendPoint] {
        SpendingTrendBuilder.points(
            months: months,
            referenceDate: referenceDate,
            calendar: calendar,
            entries: entries,
            settings: settings,
            bills: bills,
            engine: engine
        )
    }

    func testPointsCoverRequestedMonthsOldestFirst() {
        let series = points(months: 3)

        XCTAssertEqual(series.count, 3)
        let monthNumbers = series.map { calendar.component(.month, from: $0.monthStart) }
        XCTAssertEqual(monthNumbers, [1, 2, 3])
        XCTAssertEqual(calendar.component(.day, from: series[0].monthStart), 1)
    }

    func testSpendAggregatesFixedBillsAndVariableBuckets() throws {
        let entries = [
            ExpenseEntry(date: TestDates.date(2026, 1, 5), category: .rent, amount: 1_000),
            ExpenseEntry(date: TestDates.date(2026, 1, 12), category: .groceries, amount: 300),
            ExpenseEntry(date: TestDates.date(2026, 1, 20), category: .coffeeDrinks, amount: 50)
        ]

        let january = try XCTUnwrap(points(months: 2, entries: entries).first)

        XCTAssertEqual(january.fixedBills, 1_000)
        XCTAssertEqual(january.needsSpend, 300)
        XCTAssertEqual(january.leaksSpend, 50)
        XCTAssertEqual(january.variableSpend, 350)
        XCTAssertEqual(january.totalSpend, 1_350)
    }

    func testEntriesFromOtherMonthsAreIgnored() throws {
        let entries = [
            ExpenseEntry(date: TestDates.date(2026, 1, 5), category: .groceries, amount: 100),
            ExpenseEntry(date: TestDates.date(2026, 2, 5), category: .groceries, amount: 200)
        ]

        let series = points(months: 2, entries: entries)

        XCTAssertEqual(series[0].totalSpend, 100)
        XCTAssertEqual(series[1].totalSpend, 200)
    }

    func testSavingsAreTrackedSeparatelyFromSpending() throws {
        let entries = [
            ExpenseEntry(date: TestDates.date(2026, 2, 3), category: .savingsGoal, amount: 400)
        ]

        let february = try XCTUnwrap(points(months: 2, entries: entries).first)

        XCTAssertEqual(february.savingsSetAside, 400)
        XCTAssertEqual(february.totalSpend, 0)
        XCTAssertTrue(february.hasActivity)
    }

    func testScheduledBillsApplyEvenWhenNothingWasLogged() throws {
        let bills = [
            RecurringBill(category: .rent, monthlyAmount: 900, createdAt: referenceDate)
        ]

        let february = try XCTUnwrap(points(months: 2, bills: bills).first)

        XCTAssertEqual(february.fixedBills, 900)
        XCTAssertEqual(february.totalSpend, 900)
    }

    func testAverageAndMonthToMonthChange() {
        let entries = [
            ExpenseEntry(date: TestDates.date(2026, 1, 5), category: .groceries, amount: 1_000),
            ExpenseEntry(date: TestDates.date(2026, 2, 5), category: .groceries, amount: 1_200),
            ExpenseEntry(date: TestDates.date(2026, 3, 5), category: .groceries, amount: 1_400)
        ]

        let series = points(months: 3, entries: entries)

        XCTAssertEqual(series.averageSpend, 1_200)
        XCTAssertEqual(series.changeFromPrevious(), 200)
    }

    func testEmptySeriesHasZeroAverageAndNoChange() {
        let series = points(months: 1)

        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series.averageSpend, 0)
        XCTAssertNil(series.changeFromPrevious())
        XCTAssertFalse(series[0].hasActivity)
    }

    @MainActor
    func testViewModelTrendIncludesCurrentMonthExpense() throws {
        let now = referenceDate
        let model = AppViewModel(
            store: InMemoryStore(state: AppState(settings: AppSettings(monthlyNetIncome: 3_000))),
            calendar: TestDates.calendar,
            now: { now }
        )

        XCTAssertTrue(model.addExpense(category: .eatingOut, amount: 65))

        let series = model.spendingTrend(months: 3)
        let march = try XCTUnwrap(series.last)

        XCTAssertEqual(series.count, 3)
        XCTAssertEqual(march.totalSpend, 65)
        XCTAssertEqual(series.changeFromPrevious(), 65)
    }
}
