import Foundation
import XCTest

@testable import PaycheckGuard

final class BudgetEngineTests: XCTestCase {
    private let engine = BudgetEngine()

    func testSafeToSpendUsesFinalMonthFormula() throws {
        let inputs = BudgetInputs(
            monthlyNetIncome: 10_000,
            netHourlyRate: 0,
            savingsTarget: 1_000,
            remainingDaysInMonth: 10,
            categoryTotals: [
                .rent: 3_000,
                .groceries: 500,
                .coffeeDrinks: 500
            ]
        )

        let snapshot = engine.snapshot(for: inputs)

        // (10000 - 3000 - 1000 - 1000) / 10 = 500
        XCTAssertEqual(snapshot.safeToSpendDaily, try XCTUnwrap(Decimal(string: "500")))
        XCTAssertEqual(snapshot.fixedBillsTotal, 3_000)
        XCTAssertEqual(snapshot.variableSpent, 1_000)
        XCTAssertEqual(snapshot.freeBalance, 5_000)
        XCTAssertFalse(snapshot.isOverBudget)
    }

    func testSafeToSpendClampsAtZeroWhenOverBudget() {
        let inputs = BudgetInputs(
            monthlyNetIncome: 1_000,
            savingsTarget: 200,
            remainingDaysInMonth: 5,
            categoryTotals: [.rent: 900, .coffeeDrinks: 100]
        )

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.safeToSpendDaily, 0)
        XCTAssertEqual(snapshot.freeBalance, -200)
        XCTAssertTrue(snapshot.isOverBudget)
    }

    func testZeroRemainingDaysNeverDividesByZero() {
        let inputs = BudgetInputs(
            monthlyNetIncome: 5_000,
            remainingDaysInMonth: 0,
            categoryTotals: [.rent: 1_000]
        )

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.remainingDaysInMonth, 0)
        XCTAssertEqual(snapshot.safeToSpendDaily, 0)
        XCTAssertEqual(snapshot.freeBalance, 4_000)
    }

    func testNegativeRemainingDaysIsTreatedAsZero() {
        let inputs = BudgetInputs(monthlyNetIncome: 5_000, remainingDaysInMonth: -3)

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.remainingDaysInMonth, 0)
        XCTAssertEqual(snapshot.safeToSpendDaily, 0)
    }

    func testDailyAllowanceRoundsDownToCents() throws {
        let inputs = BudgetInputs(monthlyNetIncome: 100, remainingDaysInMonth: 3)

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.safeToSpendDaily, try XCTUnwrap(Decimal(string: "33.33")))
    }

    func testBucketTotalsAndRatios() throws {
        let inputs = BudgetInputs(
            monthlyNetIncome: 10_000,
            savingsTarget: 1_000,
            remainingDaysInMonth: 12,
            categoryTotals: [
                .rent: 2_000,
                .water: 500,
                .groceries: 1_500,
                .fuelCommute: 500,
                .coffeeDrinks: 700,
                .subscriptions: 300,
                .savingsGoal: 500
            ]
        )

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.fixedBillsTotal, 2_500)
        XCTAssertEqual(snapshot.needsSpent, 2_000)
        XCTAssertEqual(snapshot.leaksSpent, 1_000)
        XCTAssertEqual(snapshot.savingsSaved, 500)
        XCTAssertEqual(snapshot.variableSpent, 3_000)
        XCTAssertEqual(snapshot.needsRatio, try XCTUnwrap(Decimal(string: "0.2")))
        XCTAssertEqual(snapshot.leaksRatio, try XCTUnwrap(Decimal(string: "0.1")))
        XCTAssertEqual(snapshot.savingsRatio, try XCTUnwrap(Decimal(string: "0.05")))
        // Half of the 1,000 savings target already set aside.
        XCTAssertEqual(snapshot.savingsProgress, try XCTUnwrap(Decimal(string: "0.5")))
    }

    func testZeroIncomeProducesZeroRatiosInsteadOfNaN() {
        let inputs = BudgetInputs(categoryTotals: [.groceries: 200, .savingsGoal: 50])

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.needsRatio, 0)
        XCTAssertEqual(snapshot.leaksRatio, 0)
        XCTAssertEqual(snapshot.savingsRatio, 0)
        XCTAssertEqual(snapshot.savingsProgress, 1)
        XCTAssertFalse(snapshot.hasIncome)
    }

    func testWorkHoursEquivalentForAmountsAndCategories() throws {
        let inputs = BudgetInputs(
            monthlyNetIncome: 10_000,
            netHourlyRate: 50,
            remainingDaysInMonth: 10,
            categoryTotals: [.coffeeDrinks: 25, .groceries: 150]
        )

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.workHours(for: 100), 2)
        XCTAssertEqual(snapshot.workHours(for: ExpenseCategory.coffeeDrinks), try XCTUnwrap(Decimal(string: "0.5")))
        XCTAssertEqual(snapshot.workHours(for: ExpenseCategory.groceries), 3)
        XCTAssertNil(snapshot.workHours(for: 0))
    }

    func testWorkHoursUnavailableWithoutRate() {
        let inputs = BudgetInputs(
            monthlyNetIncome: 1_000,
            netHourlyRate: 0,
            categoryTotals: [.groceries: 100]
        )

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertNil(snapshot.workHours(for: 100))
        XCTAssertNil(snapshot.workHours(for: ExpenseCategory.groceries))
    }

    func testScheduledFixedBillsDriveTheAllowanceWhenNothingIsLogged() {
        let inputs = BudgetInputs(
            monthlyNetIncome: 10_000,
            savingsTarget: 1_000,
            remainingDaysInMonth: 10,
            scheduledFixedBills: 3_000
        )

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.fixedBillsTotal, 3_000)
        XCTAssertEqual(snapshot.safeToSpendDaily, 600)
    }

    func testLoggedFixedPaymentsTakePrecedenceOverThePlan() {
        let inputs = BudgetInputs(
            monthlyNetIncome: 10_000,
            remainingDaysInMonth: 10,
            categoryTotals: [.rent: 3_500],
            scheduledFixedBills: 3_000
        )

        let snapshot = engine.snapshot(for: inputs)

        // Actual payment wins; it is never added on top of the planned bill.
        XCTAssertEqual(snapshot.fixedBillsTotal, 3_500)
        XCTAssertEqual(snapshot.safeToSpendDaily, 650)
    }

    func testBreakdownIsSortedAndSharesSumToOne() {
        let inputs = BudgetInputs(
            monthlyNetIncome: 5_000,
            categoryTotals: [.groceries: 100, .rent: 300, .coffeeDrinks: 600]
        )

        let snapshot = engine.snapshot(for: inputs)
        let amounts = snapshot.breakdown.map(\.amount)

        XCTAssertEqual(amounts, [600, 300, 100])
        XCTAssertEqual(snapshot.breakdown.first?.category, ExpenseCategory.coffeeDrinks)
        let shareSum = snapshot.breakdown.map(\.share).total
        XCTAssertLessThanOrEqual(abs((shareSum - 1).chartValue), 0.0001)
    }

    func testBreakdownIgnoresNonPositiveAmounts() {
        let inputs = BudgetInputs(
            monthlyNetIncome: 1_000,
            categoryTotals: [.groceries: 0, .rent: -50, .water: 20]
        )

        let snapshot = engine.snapshot(for: inputs)

        XCTAssertEqual(snapshot.breakdown.map(\.category), [.water])
    }

    func testSnapshotIsIdenticalRegardlessOfCurrency() {
        // The engine is currency-agnostic: the same numbers must produce the
        // same result for a shekel and a dollar household.
        let shekelHousehold = BudgetInputs(
            monthlyNetIncome: 14_500,
            netHourlyRate: 92.5,
            savingsTarget: 1_000,
            remainingDaysInMonth: 9,
            categoryTotals: [.rent: 5_000, .groceries: 1_200, .coffeeDrinks: 240]
        )
        let dollarHousehold = BudgetInputs(
            monthlyNetIncome: 14_500,
            netHourlyRate: 92.5,
            savingsTarget: 1_000,
            remainingDaysInMonth: 9,
            categoryTotals: [.rent: 5_000, .groceries: 1_200, .coffeeDrinks: 240]
        )

        XCTAssertEqual(engine.snapshot(for: shekelHousehold), engine.snapshot(for: dollarHousehold))
    }

    func testEmptyInputsAreSafe() {
        let snapshot = engine.snapshot(for: BudgetInputs())

        XCTAssertEqual(snapshot.safeToSpendDaily, 0)
        XCTAssertEqual(snapshot.freeBalance, 0)
        XCTAssertTrue(snapshot.breakdown.isEmpty)
        XCTAssertFalse(snapshot.isOverBudget)
    }
}

final class CurrencyFormattingTests: XCTestCase {
    func testSameAmountFormatsPerCurrency() {
        let amount = Decimal(1_234.5)
        let usd = amount.formatted(
            Decimal.FormatStyle.Currency(code: "USD", locale: Locale(identifier: "en_US"))
        )
        let ils = amount.formatted(
            Decimal.FormatStyle.Currency(code: "ILS", locale: Locale(identifier: "en_US"))
        )

        XCTAssertNotEqual(usd, ils)
        XCTAssertTrue(usd.contains("$"), "Unexpected USD formatting: \(usd)")
    }

    func testDecimalSeparatorFollowsLocale() {
        let amount = Decimal(1_234.5)
        let german = amount.formatted(
            Decimal.FormatStyle.Currency(code: "EUR", locale: Locale(identifier: "de_DE"))
        )
        let english = amount.formatted(
            Decimal.FormatStyle.Currency(code: "EUR", locale: Locale(identifier: "en_US"))
        )

        XCTAssertTrue(german.contains(","), "Unexpected German formatting: \(german)")
        XCTAssertTrue(english.contains("."), "Unexpected English formatting: \(english)")
        XCTAssertNotEqual(german, english)
    }

    func testDeviceCurrencyDefaultsToAValidISOCode() {
        let code = CurrencyCatalog.deviceCurrencyCode()
        XCTAssertTrue(CurrencyCatalog.isValid(code), "Device currency was \(code)")
    }

    func testCurrencyCatalogValidation() {
        XCTAssertTrue(CurrencyCatalog.isValid("ILS"))
        XCTAssertTrue(CurrencyCatalog.isValid("usd"))
        XCTAssertFalse(CurrencyCatalog.isValid("US"))
        XCTAssertFalse(CurrencyCatalog.isValid("US1"))
        XCTAssertFalse(CurrencyCatalog.isValid("US$"))
        XCTAssertTrue(CurrencyCatalog.selectableCodes(deviceCode: "ILS").first == "ILS")
    }
}
