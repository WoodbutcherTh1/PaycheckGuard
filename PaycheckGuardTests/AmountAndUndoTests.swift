import Foundation
import XCTest

@testable import PaycheckGuard

final class AmountInputTests: XCTestCase {
    private let english = Locale(identifier: "en_US")

    private func decimal(_ text: String) throws -> Decimal {
        try XCTUnwrap(Decimal(string: text))
    }

    func testParsesDecimalCommaAndGrouping() throws {
        XCTAssertEqual(try XCTUnwrap(AmountInput.parse("12.5", locale: english)), try decimal("12.5"))
        XCTAssertEqual(try XCTUnwrap(AmountInput.parse("12,5", locale: english)), try decimal("12.5"))
        XCTAssertEqual(try XCTUnwrap(AmountInput.parse("1,234", locale: english)), try decimal("1234"))
        XCTAssertEqual(try XCTUnwrap(AmountInput.parse("1,234.56", locale: english)), try decimal("1234.56"))
        XCTAssertEqual(try XCTUnwrap(AmountInput.parse("0.75", locale: english)), try decimal("0.75"))
    }

    func testParsesArabicIndicDigits() throws {
        let arabic = Locale(identifier: "ar_SA")
        XCTAssertEqual(try XCTUnwrap(AmountInput.parse("\u{0662}\u{0665}", locale: arabic)), try decimal("25"))
        XCTAssertEqual(
            try XCTUnwrap(AmountInput.parse("\u{0661}\u{0662}\u{066B}\u{0665}", locale: arabic)),
            try decimal("12.5")
        )
    }

    func testRejectsEmptyAndNonNumericInput() {
        XCTAssertNil(AmountInput.parse("", locale: english))
        XCTAssertNil(AmountInput.parse("   ", locale: english))
        XCTAssertNil(AmountInput.parse("abc", locale: english))
    }

    func testPlainFormattingAvoidsGroupingAndLeadingZeroClutter() throws {
        XCTAssertEqual(AmountInput.plain(20, locale: english), "20")
        XCTAssertEqual(AmountInput.plain(try decimal("12.5"), locale: english), "12.5")
        XCTAssertEqual(AmountInput.plain(try decimal("1234.5"), locale: english), "1234.5")
        XCTAssertEqual(AmountInput.plain(0, locale: english), "")
        XCTAssertEqual(
            AmountInput.plain(try decimal("12.5"), locale: Locale(identifier: "de_DE")),
            "12,5"
        )
    }
}

@MainActor
final class ExpenseEditingTests: XCTestCase {
    private let referenceDate = TestDates.date(2026, 3, 10)

    private func makeModel(store: InMemoryStore) -> AppViewModel {
        let now = referenceDate
        return AppViewModel(
            store: store,
            bridge: SharedIncomeBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { now }
        )
    }

    private func decimal(_ text: String) throws -> Decimal {
        try XCTUnwrap(Decimal(string: text))
    }

    func testUndoRemovesAFreshlyAddedExpense() {
        let store = InMemoryStore()
        let model = makeModel(store: store)

        XCTAssertTrue(model.addExpense(category: .coffeeDrinks, amount: 18))
        XCTAssertNotNil(model.undoEntry)

        model.undoExpenseChange()

        XCTAssertTrue(model.state.entries.isEmpty)
        XCTAssertEqual(store.lastSavedState?.entries.count, 0)
        XCTAssertNil(model.undoEntry)
    }

    func testUndoRestoresADeletedExpense() throws {
        let store = InMemoryStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.addExpense(category: .groceries, amount: 54))

        let entryID = try XCTUnwrap(model.state.entries.first?.id)
        model.deleteExpense(id: entryID)
        XCTAssertTrue(model.state.entries.isEmpty)

        model.undoExpenseChange()

        XCTAssertEqual(model.state.entries.first?.id, entryID)
        XCTAssertEqual(model.state.entries.first?.amount, 54)
        XCTAssertEqual(store.lastSavedState?.entries.count, 1)
    }

    func testUpdateExpenseReplacesAmountCategoryAndNote() throws {
        let store = InMemoryStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.addExpense(category: .groceries, amount: 30, note: "market"))

        let entryID = try XCTUnwrap(model.state.entries.first?.id)
        let amount = try decimal("22.5")
        XCTAssertTrue(
            model.updateExpense(id: entryID, category: .eatingOut, amount: amount, note: " lunch ")
        )

        XCTAssertEqual(model.state.entries.first?.category, .eatingOut)
        XCTAssertEqual(model.state.entries.first?.amount, amount)
        XCTAssertEqual(model.state.entries.first?.note, "lunch")
        XCTAssertEqual(model.monthCategoryTotals[.eatingOut], amount)
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.info)
        XCTAssertEqual(store.lastSavedState?.entries.first?.note, "lunch")
    }

    func testUpdateExpenseRejectsNonPositiveAmount() throws {
        let store = InMemoryStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.addExpense(category: .groceries, amount: 30))

        let entryID = try XCTUnwrap(model.state.entries.first?.id)
        XCTAssertFalse(model.updateExpense(id: entryID, category: .groceries, amount: 0, note: ""))

        XCTAssertEqual(model.state.entries.first?.amount, 30)
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.error)
    }
}
