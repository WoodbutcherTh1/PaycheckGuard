import Foundation
import XCTest

@testable import PaycheckGuard

@MainActor
final class AppViewModelTests: XCTestCase {
    private let referenceDate = TestDates.date(2026, 3, 10)

    private func makeModel(store: InMemoryStore, bridge: SharedIncomeBridge? = nil) -> AppViewModel {
        let now = referenceDate
        return AppViewModel(
            store: store,
            bridge: bridge ?? SharedIncomeBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { now }
        )
    }

    func testLoadsStateAndSeedsMissingPresetBills() {
        let state = AppState(settings: AppSettings(currencyCode: "ILS"))
        let model = makeModel(store: InMemoryStore(state: state))

        XCTAssertEqual(model.region, .israel)
        XCTAssertEqual(model.state.bills.count, ExpenseCategory.fixedBillPresets.count)
        XCTAssertEqual(
            Set(model.state.bills.map(\.category)),
            Set(ExpenseCategory.fixedBillPresets)
        )
    }

    func testFreshInstallStartsWithEmptyData() {
        let model = makeModel(store: InMemoryStore(loadResult: .failure(.fileNotFound)))

        XCTAssertTrue(model.state.entries.isEmpty)
        XCTAssertNil(model.notice)
        XCTAssertFalse(model.snapshot.hasIncome)
    }

    func testCorruptLoadSurfacesQuarantineNotice() {
        let store = InMemoryStore(
            loadResult: .failure(.corruptData(
                quarantinedAt: URL(fileURLWithPath: "/tmp/quarantine.json"),
                reason: "bad json"
            ))
        )
        let model = makeModel(store: store)

        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.error)
        XCTAssertTrue(model.state.entries.isEmpty)
    }

    func testAddExpenseUpdatesSnapshotAndPersists() throws {
        let store = InMemoryStore(state: AppState(settings: AppSettings(monthlyNetIncome: 3_000)))
        let model = makeModel(store: store)

        XCTAssertTrue(model.addExpense(category: .coffeeDrinks, amount: 15))

        XCTAssertEqual(model.snapshot.leaksSpent, 15)
        XCTAssertEqual(model.monthCategoryTotals[.coffeeDrinks], 15)
        XCTAssertEqual(store.lastSavedState?.entries.count, 1)
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.info)
        XCTAssertEqual(model.todaySpent, 15)
        // March 10 has 22 days left, including today.
        XCTAssertEqual(model.remainingDaysInMonth, 22)
    }

    func testExpenseWithNonPositiveAmountIsRejected() {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)

        XCTAssertFalse(model.addExpense(category: .groceries, amount: 0))
        XCTAssertFalse(model.addExpense(category: .groceries, amount: -5))

        XCTAssertTrue(model.state.entries.isEmpty)
        XCTAssertNil(store.lastSavedState)
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.error)
    }

    func testDeleteExpensePersists() {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)
        XCTAssertTrue(model.addExpense(category: .groceries, amount: 42))

        let entryID = model.state.entries[0].id
        model.deleteExpense(id: entryID)

        XCTAssertTrue(model.state.entries.isEmpty)
        XCTAssertEqual(store.lastSavedState?.entries.count, 0)
    }

    func testSaveFailureIsSurfacedAndNotReportedAsSuccess() {
        let store = InMemoryStore(state: AppState(), saveResult: .writeFailed("disk full"))
        let model = makeModel(store: store)

        XCTAssertFalse(model.addExpense(category: .coffeeDrinks, amount: 12))

        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.error)
        XCTAssertNil(store.lastSavedState)
    }

    func testBillUpdateArchivesPreviousAmount() {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)
        model.addPresetBills()

        let bill = model.state.bills[0]
        model.updateBillAmount(id: bill.id, amount: 320)
        model.updateBillAmount(id: bill.id, amount: 400)

        let updated = model.state.bills[0]
        XCTAssertEqual(updated.monthlyAmount, 400)
        XCTAssertEqual(updated.previousAmounts, [320, 0])
        XCTAssertEqual(store.lastSavedState?.bills[0].monthlyAmount, 400)
    }

    func testRecurringBillsReduceTheSafeToSpendAllowance() throws {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)
        model.setMonthlyNetIncome(3_000)

        let bill = model.state.bills[0]
        model.updateBillAmount(id: bill.id, amount: 500)

        XCTAssertEqual(model.snapshot.fixedBillsTotal, 500)
        // (3000 - 500) / 22 remaining days in March, rounded down.
        XCTAssertEqual(model.snapshot.safeToSpendDaily, try XCTUnwrap(Decimal(string: "113.63")))
    }

    func testCurrencyChangeUpdatesRegionWithoutDuplicatingBills() {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)

        model.setCurrencyCode("ILS")

        XCTAssertEqual(model.effectiveCurrencyCode, "ILS")
        XCTAssertEqual(model.region, .israel)
        let categories = model.state.bills.map(\.category)
        XCTAssertEqual(categories.count, Set(categories).count)
    }

    func testCurrencyOverrideCanReturnToDeviceDefault() {
        let store = InMemoryStore(state: AppState(settings: AppSettings(currencyCode: "GBP")))
        let model = makeModel(store: store)

        model.setCurrencyCode(nil)

        XCTAssertNil(model.state.settings.currencyCode)
        XCTAssertEqual(model.effectiveCurrencyCode, model.deviceCurrencyCode)
    }

    func testInvalidCurrencyIsRejected() {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)

        model.setCurrencyCode("US")

        XCTAssertNil(model.state.settings.currencyCode)
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.error)
    }

    func testLanguageSwitchChangesLocalizedText() {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)

        model.setLanguageCode("he")

        XCTAssertEqual(model.t("tab.summary"), "סיכום")
        XCTAssertEqual(model.locale.language.characterDirection, .rightToLeft)
        XCTAssertEqual(store.lastSavedState?.settings.languageCode, "he")
    }

    func testImportFromSharedBridgeAppliesIncomeRateAndCurrency() throws {
        let directory = try makeTemporaryDirectory(self)
        let envelope = directory.appendingPathComponent(SharedIncomeBridge.envelopeFileName)
        let json = #"{"source":"HoursTracker","monthlyNet":14500.5,"hourly":92.5,"currency":"ILS"}"#
        try Data(json.utf8).write(to: envelope)

        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store, bridge: SharedIncomeBridge(containerURL: directory))

        XCTAssertTrue(model.importFromBridge())

        XCTAssertEqual(model.state.settings.monthlyNetIncome, try XCTUnwrap(Decimal(string: "14500.5")))
        XCTAssertEqual(model.state.settings.netHourlyRate, try XCTUnwrap(Decimal(string: "92.5")))
        XCTAssertEqual(model.effectiveCurrencyCode, "ILS")
        XCTAssertEqual(model.state.settings.lastImportSource, "HoursTracker")
        XCTAssertEqual(model.state.settings.lastImportAt, referenceDate)
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.info)
        XCTAssertEqual(store.lastSavedState?.settings.monthlyNetIncome, try XCTUnwrap(Decimal(string: "14500.5")))
    }

    func testDeepLinkImportUpdatesSettings() throws {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)
        let url = try XCTUnwrap(
            URL(string: "paycheckguard://import-income?net=12000&hourly=75&currency=EUR")
        )

        XCTAssertTrue(model.handleImportURL(url))

        XCTAssertEqual(model.state.settings.monthlyNetIncome, 12_000)
        XCTAssertEqual(model.state.settings.netHourlyRate, 75)
        XCTAssertEqual(model.effectiveCurrencyCode, "EUR")
        XCTAssertEqual(model.state.settings.lastImportSource, "deep-link")
    }

    func testInvalidDeepLinkReportsError() throws {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)
        let url = try XCTUnwrap(URL(string: "paycheckguard://import-income?net=oops"))

        XCTAssertFalse(model.handleImportURL(url))

        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.error)
        XCTAssertEqual(model.state.settings.monthlyNetIncome, 0)
    }

    func testBackupExportProducesShareableFile() throws {
        let directory = try makeTemporaryDirectory(self)
        let store = InMemoryStore(state: AppState(settings: AppSettings(monthlyNetIncome: 5_000)))
        let now = referenceDate
        let model = AppViewModel(
            store: store,
            backupExporter: BackupExporter(directory: directory),
            bridge: SharedIncomeBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { now }
        )

        let url = try XCTUnwrap(model.exportBackup())

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.info)
    }

    func testWorkHoursTextUsesConfiguredRate() throws {
        let store = InMemoryStore(state: AppState())
        let model = makeModel(store: store)
        model.setMonthlyNetIncome(10_000)
        model.setNetHourlyRate(50)

        let hours = try XCTUnwrap(model.workHours(for: 100))
        XCTAssertEqual(hours, 2)

        let text = try XCTUnwrap(model.workHoursText(hours))
        XCTAssertTrue(text.contains("2"), "Unexpected output: \(text)")
        XCTAssertNil(model.workHoursText(nil))
        XCTAssertNil(model.workHoursText(0))
    }
}
