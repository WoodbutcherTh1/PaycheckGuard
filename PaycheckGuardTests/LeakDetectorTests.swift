import Foundation
import XCTest

@testable import PaycheckGuard

final class LeakDetectorTests: XCTestCase {
    private let detector = LeakDetector()
    private let referenceDate = TestDates.date(2026, 3, 15)

    private func input(
        bills: [RecurringBill] = [],
        entries: [ExpenseEntry] = [],
        daysElapsed: Int = 15,
        daysInMonth: Int = 31,
        variableBudget: Money = 3_000,
        rate: Money = 30,
        thresholds: LeakThresholds = LeakThresholds()
    ) -> LeakDetectorInput {
        LeakDetectorInput(
            bills: bills,
            entries: entries,
            referenceDate: referenceDate,
            daysElapsedInMonth: daysElapsed,
            daysInMonth: daysInMonth,
            monthlyVariableBudget: variableBudget,
            netHourlyRate: rate,
            calendar: TestDates.calendar,
            thresholds: thresholds
        )
    }

    private func bill(current: Money, history: [Money], category: ExpenseCategory = .electricity) -> RecurringBill {
        RecurringBill(category: category, monthlyAmount: current, previousAmounts: history)
    }

    // MARK: - Bill spikes

    func testBillSpikeAboveFifteenPercentIsFlagged() throws {
        let alerts = detector.detect(input(bills: [bill(current: 120, history: [100, 100, 100])]))
        let alert = try XCTUnwrap(alerts.first)

        XCTAssertEqual(alerts.count, 1)
        guard case let .billSpike(category, current, average) = alert.kind else {
            return XCTFail("Expected a bill spike, got \(alert.kind)")
        }
        XCTAssertEqual(category, .electricity)
        XCTAssertEqual(current, 120)
        XCTAssertEqual(average, 100)
        XCTAssertEqual(alert.severity, 3)
        XCTAssertEqual(alert.workHours, Decimal(4))
    }

    func testBillIncreaseAtExactlyFifteenPercentIsNotFlagged() {
        let alerts = detector.detect(input(bills: [bill(current: 115, history: [100, 100, 100])]))

        XCTAssertTrue(alerts.isEmpty)
    }

    func testBillSpikeNeedsAtLeastTwoHistoricalPoints() {
        XCTAssertTrue(detector.detect(input(bills: [bill(current: 500, history: [100])])).isEmpty)
        XCTAssertTrue(detector.detect(input(bills: [bill(current: 500, history: [])])).isEmpty)
    }

    func testBillSpikeIgnoresZeroAverage() {
        XCTAssertTrue(detector.detect(input(bills: [bill(current: 500, history: [0, 0, 0])])).isEmpty)
    }

    func testBillSpikeUsesOnlyThreeMostRecentMonths() throws {
        let bill = bill(current: 130, history: [100, 100, 100, 900, 900])
        let alert = try XCTUnwrap(detector.detect(input(bills: [bill])).first)

        guard case let .billSpike(_, _, average) = alert.kind else {
            return XCTFail("Expected a bill spike")
        }
        XCTAssertEqual(average, 100)
    }

    func testBillDropIsNeverFlagged() {
        XCTAssertTrue(detector.detect(input(bills: [bill(current: 60, history: [100, 100, 100])])).isEmpty)
    }

    // MARK: - Frequency

    func testCoffeeFrequencyAtLimitIsFlagged() throws {
        let entries = (0..<4).map { offset in
            ExpenseEntry(
                date: TestDates.date(2026, 3, 12 + offset),
                category: .coffeeDrinks,
                amount: 15
            )
        }

        let alerts = detector.detect(input(entries: entries, variableBudget: 10_000))
        let alert = try XCTUnwrap(alerts.first)

        guard case let .frequency(category, count, windowDays, projected) = alert.kind else {
            return XCTFail("Expected a frequency alert, got \(alert.kind)")
        }
        XCTAssertEqual(category, .coffeeDrinks)
        XCTAssertEqual(count, 4)
        XCTAssertEqual(windowDays, 7)
        // 60 over 7 days, projected to a 30-day month.
        XCTAssertEqual(projected, try XCTUnwrap(Decimal(string: "257.14")))
        XCTAssertEqual(alert.severity, 1)
    }

    func testCoffeeBelowLimitIsQuiet() {
        let entries = (0..<3).map { offset in
            ExpenseEntry(
                date: TestDates.date(2026, 3, 13 + offset),
                category: .coffeeDrinks,
                amount: 15
            )
        }

        XCTAssertTrue(detector.detect(input(entries: entries, variableBudget: 10_000)).isEmpty)
    }

    func testTakeoutFrequencyUsesItsOwnLimit() throws {
        let entries = (0..<3).map { offset in
            ExpenseEntry(
                date: TestDates.date(2026, 3, 13 + offset),
                category: .eatingOut,
                amount: 60
            )
        }

        let alerts = detector.detect(input(entries: entries, variableBudget: 10_000))
        guard case .frequency(.eatingOut, _, _, _) = try XCTUnwrap(alerts.first).kind else {
            return XCTFail("Expected a takeout frequency alert")
        }
    }

    func testEntriesOutsideTheWindowAreIgnored() throws {
        // 8 days before the reference date falls outside the 7-day window.
        let old = ExpenseEntry(date: TestDates.date(2026, 3, 7), category: .coffeeDrinks, amount: 15)
        let recent = (0..<3).map { offset in
            ExpenseEntry(
                date: TestDates.date(2026, 3, 13 + offset),
                category: .coffeeDrinks,
                amount: 15
            )
        }

        XCTAssertTrue(detector.detect(input(entries: [old] + recent, variableBudget: 10_000)).isEmpty)
    }

    // MARK: - Pace

    func testPaceOverrunIsFlagged() throws {
        let entries = [
            ExpenseEntry(date: TestDates.date(2026, 3, 2), category: .groceries, amount: 800),
            ExpenseEntry(date: TestDates.date(2026, 3, 9), category: .eatingOut, amount: 700)
        ]

        let alerts = detector.detect(input(entries: entries, daysElapsed: 10, daysInMonth: 31, variableBudget: 3_000))
        let alert = try XCTUnwrap(alerts.first)

        guard case let .paceOverrun(projected, budget) = alert.kind else {
            return XCTFail("Expected a pace alert, got \(alert.kind)")
        }
        // 1500 / 10 * 31 = 4650
        XCTAssertEqual(projected, 4_650)
        XCTAssertEqual(budget, 3_000)
        XCTAssertEqual(alert.severity, 2)
    }

    func testPaceOnTrackIsQuiet() {
        let entries = [
            ExpenseEntry(date: TestDates.date(2026, 3, 2), category: .groceries, amount: 400)
        ]

        let alerts = detector.detect(
            input(entries: entries, daysElapsed: 15, daysInMonth: 31, variableBudget: 3_000)
        )
        XCTAssertTrue(alerts.isEmpty)
    }

    func testPaceRequiresAMinimumOfElapsedDays() {
        let entries = [ExpenseEntry(date: TestDates.date(2026, 3, 1), category: .groceries, amount: 900)]

        XCTAssertTrue(detector.detect(input(entries: entries, daysElapsed: 2, daysInMonth: 31)).isEmpty)
    }

    func testPaceExcludesFixedBillsFromVariableRunRate() {
        let entries = [
            ExpenseEntry(date: TestDates.date(2026, 3, 1), category: .rent, amount: 5_000),
            ExpenseEntry(date: TestDates.date(2026, 3, 1), category: .groceries, amount: 100)
        ]

        let alerts = detector.detect(
            input(entries: entries, daysElapsed: 10, daysInMonth: 31, variableBudget: 3_000)
        )
        XCTAssertTrue(alerts.isEmpty)
    }

    func testPaceIgnoresOtherMonths() {
        let entries = [ExpenseEntry(date: TestDates.date(2026, 2, 20), category: .groceries, amount: 2_000)]

        XCTAssertTrue(detector.detect(input(entries: entries)).isEmpty)
    }

    // MARK: - Ordering and aggregation

    func testAlertsAreOrderedBySeverity() {
        let bills = [bill(current: 150, history: [100, 100, 100])]
        let coffee = (0..<4).map { offset in
            ExpenseEntry(date: TestDates.date(2026, 3, 12 + offset), category: .coffeeDrinks, amount: 15)
        }
        let groceries = ExpenseEntry(date: TestDates.date(2026, 3, 3), category: .groceries, amount: 2_500)

        let alerts = detector.detect(
            input(bills: bills, entries: coffee + [groceries], daysElapsed: 10, daysInMonth: 31)
        )

        XCTAssertEqual(alerts.map(\.severity), [3, 2, 1])
    }

    func testDetectionIsDeterministic() {
        let bills = [bill(current: 150, history: [100, 100, 100])]
        let entries = (0..<4).map { offset in
            ExpenseEntry(date: TestDates.date(2026, 3, 12 + offset), category: .coffeeDrinks, amount: 15)
        }

        let first = detector.detect(input(bills: bills, entries: entries))
        let second = detector.detect(input(bills: bills, entries: entries))

        XCTAssertEqual(first, second)
    }

    func testPotentialSavingIsAFifthOfTheAmount() {
        let alert = LeakAlert(
            kind: .paceOverrun(projectedMonthly: 5_000, budget: 4_000),
            amount: 5_000,
            workHours: 10,
            severity: 2,
            id: "pace-variable"
        )

        XCTAssertEqual(alert.potentialSaving, 1_000)
    }
}
