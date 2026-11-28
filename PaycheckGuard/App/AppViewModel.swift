import Combine
import Foundation

/// Single source of truth. All persistence happens through `PersistableStore`,
/// all math through the pure domain types, so the whole view model can be
/// driven by a fake store in tests.
@MainActor
final class AppViewModel: ObservableObject {
    struct Notice: Identifiable, Equatable {
        enum Kind: Equatable {
            case info
            case error
        }

        let id = UUID()
        let kind: Kind
        let message: String
    }

    static let quickAmounts: [Money] = [10, 20, 50, 100]
    static let quickCategories: [ExpenseCategory] = [
        .fuelCommute, .coffeeDrinks, .groceries, .eatingOut, .electricity, .water
    ]

    @Published private(set) var state: AppState
    @Published var notice: Notice?

    private let store: PersistableStore
    private let engine: BudgetEngine
    private let leakDetector: LeakDetector
    private let backupExporter: BackupExporter
    private let bridge: SharedIncomeBridge
    private let calendar: Calendar
    private let now: () -> Date

    private var localizer: Localizer

    init(
        store: PersistableStore,
        engine: BudgetEngine = BudgetEngine(),
        leakDetector: LeakDetector = LeakDetector(),
        backupExporter: BackupExporter = BackupExporter(),
        bridge: SharedIncomeBridge = SharedIncomeBridge(),
        calendar: Calendar = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.engine = engine
        self.leakDetector = leakDetector
        self.backupExporter = backupExporter
        self.bridge = bridge
        self.calendar = calendar
        self.now = now
        self.state = AppState.makeDefault(now: now())
        self.localizer = Localizer(languageCode: nil)
        load()
    }

    // MARK: - Derived state

    var currentDate: Date { now() }

    var locale: Locale { localizer.locale }

    var region: BudgetRegion {
        BudgetRegion.forCurrencyCode(effectiveCurrencyCode)
    }

    var deviceCurrencyCode: String {
        CurrencyCatalog.deviceCurrencyCode()
    }

    var effectiveCurrencyCode: String {
        let candidate = state.settings.currencyCode ?? deviceCurrencyCode
        return CurrencyCatalog.isValid(candidate) ? candidate.uppercased() : CurrencyCatalog.fallbackCode
    }

    var currencyDisplayName: String {
        locale.localizedString(forCurrencyCode: effectiveCurrencyCode) ?? effectiveCurrencyCode
    }

    var currencyOptions: [String] {
        CurrencyCatalog.selectableCodes(deviceCode: deviceCurrencyCode)
    }

    var snapshot: BudgetSnapshot {
        engine.snapshot(for: budgetInputs)
    }

    var alerts: [LeakAlert] {
        let inputs = LeakDetectorInput(
            bills: state.bills,
            entries: state.entries,
            referenceDate: currentDate,
            daysElapsedInMonth: daysElapsedInMonth,
            daysInMonth: daysInMonth,
            monthlyVariableBudget: max(
                state.settings.monthlyNetIncome - snapshot.fixedBillsTotal - state.settings.savingsTarget,
                0
            ),
            netHourlyRate: state.settings.netHourlyRate,
            calendar: calendar
        )
        return leakDetector.detect(inputs)
    }

    var monthCategoryTotals: [ExpenseCategory: Money] {
        var totals: [ExpenseCategory: Money] = [:]
        for entry in state.entries where isInCurrentMonth(entry.date) {
            totals[entry.category, default: 0] += max(entry.amount, 0)
        }
        return totals
    }

    var todaySpent: Money {
        state.entries
            .filter { calendar.isDate($0.date, inSameDayAs: currentDate) }
            .map(\.amount)
            .total
            .rounded()
    }

    var daysInMonth: Int {
        calendar.range(of: .day, in: .month, for: currentDate)?.count ?? 30
    }

    var daysElapsedInMonth: Int {
        calendar.component(.day, from: currentDate)
    }

    var remainingDaysInMonth: Int {
        max(daysInMonth - daysElapsedInMonth + 1, 0)
    }

    var isBridgeAvailable: Bool { bridge.isAvailable }

    private var budgetInputs: BudgetInputs {
        BudgetInputs(
            monthlyNetIncome: state.settings.monthlyNetIncome,
            netHourlyRate: state.settings.netHourlyRate,
            savingsTarget: state.settings.savingsTarget,
            remainingDaysInMonth: remainingDaysInMonth,
            categoryTotals: monthCategoryTotals,
            scheduledFixedBills: state.bills.map(\.monthlyAmount).total
        )
    }

    // MARK: - Localization & formatting

    func t(_ key: String, _ arguments: CVarArg...) -> String {
        localizer.string(key, arguments)
    }

    func categoryName(_ category: ExpenseCategory) -> String {
        t(category.localizationKey(region: region))
    }

    func billName(_ bill: RecurringBill) -> String {
        if let custom = bill.customName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return categoryName(bill.category)
    }

    func bucketName(_ bucket: ExpenseBucket) -> String {
        t(bucket.localizationKey)
    }

    func money(_ amount: Money) -> String {
        amount.formatted(Decimal.FormatStyle.Currency(code: effectiveCurrencyCode, locale: locale))
    }

    func percent(_ ratio: Money) -> String {
        ratio.formatted(.percent.precision(.fractionLength(0)))
    }

    func workHoursText(_ hours: Money?) -> String? {
        guard let hours, hours > 0 else { return nil }
        let number = hours.formatted(.number.precision(.fractionLength(1)))
        return t("summary.workHours", number)
    }

    func workHours(for amount: Money) -> Money? {
        snapshot.workHours(for: amount)
    }

    // MARK: - Expenses

    @discardableResult
    func addExpense(category: ExpenseCategory, amount: Money, date: Date? = nil, note: String = "") -> Bool {
        guard amount > 0 else {
            notice = Notice(kind: .error, message: t("checkin.invalidAmount"))
            return false
        }
        let entry = ExpenseEntry(
            date: date ?? currentDate,
            category: category,
            amount: amount.rounded(),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        state.entries.append(entry)
        guard persist() else { return false }
        notice = Notice(kind: .info, message: t("checkin.saved"))
        return true
    }

    func deleteExpense(id: UUID) {
        state.entries.removeAll { $0.id == id }
        persist()
    }

    // MARK: - Bills

    func updateBillAmount(id: UUID, amount: Money) {
        guard let index = state.bills.firstIndex(where: { $0.id == id }) else { return }
        state.bills[index] = state.bills[index].recording(amount: amount)
        persist()
    }

    func renameBill(id: UUID, name: String?) {
        guard let index = state.bills.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        state.bills[index].customName = (trimmed?.isEmpty ?? true) ? nil : trimmed
        persist()
    }

    func addBill(category: ExpenseCategory) {
        guard !state.bills.contains(where: { $0.category == category }) else {
            notice = Notice(kind: .info, message: t("bills.alreadyExists"))
            return
        }
        state.bills.append(RecurringBill(category: category, monthlyAmount: 0, createdAt: currentDate))
        persist()
    }

    func removeBill(id: UUID) {
        state.bills.removeAll { $0.id == id }
        persist()
    }

    func addPresetBills() {
        let before = state.bills.count
        state.ensurePresetBills(region: region, now: currentDate)
        guard state.bills.count != before else {
            notice = Notice(kind: .info, message: t("bills.alreadyExists"))
            return
        }
        persist()
    }

    /// Bills the user has not given an amount to yet.
    var billsNeedingAmount: Int {
        state.bills.filter { $0.monthlyAmount <= 0 }.count
    }

    // MARK: - Settings

    func setCurrencyCode(_ code: String?) {
        guard let code else {
            state.settings.currencyCode = nil
            state.ensurePresetBills(region: region, now: currentDate)
            persist()
            return
        }
        guard CurrencyCatalog.isValid(code) else {
            notice = Notice(kind: .error, message: t("error.import.invalidCurrency"))
            return
        }
        state.settings.currencyCode = code.uppercased()
        state.ensurePresetBills(region: region, now: currentDate)
        persist()
    }

    func setLanguageCode(_ code: String?) {
        guard state.settings.languageCode != code else { return }
        state.settings.languageCode = code
        refreshLocalizer()
        persist()
    }

    func setMonthlyNetIncome(_ value: Money) {
        let rounded = max(value, 0).rounded()
        guard rounded != state.settings.monthlyNetIncome else { return }
        state.settings.monthlyNetIncome = rounded
        persist()
    }

    func setNetHourlyRate(_ value: Money) {
        let rounded = max(value, 0).rounded()
        guard rounded != state.settings.netHourlyRate else { return }
        state.settings.netHourlyRate = rounded
        persist()
    }

    func setSavingsTarget(_ value: Money) {
        let rounded = max(value, 0).rounded()
        guard rounded != state.settings.savingsTarget else { return }
        state.settings.savingsTarget = rounded
        persist()
    }

    // MARK: - Import

    @discardableResult
    func importFromBridge() -> Bool {
        do {
            let payload = try bridge.read()
            applyImport(payload)
            return true
        } catch {
            notice = Notice(kind: .error, message: importErrorMessage(error))
            return false
        }
    }

    @discardableResult
    func handleImportURL(_ url: URL) -> Bool {
        do {
            let payload = try IncomeImportParser.parse(url: url)
            applyImport(payload)
            return true
        } catch {
            notice = Notice(kind: .error, message: importErrorMessage(error))
            return false
        }
    }

    func applyImport(_ payload: IncomeImportPayload) {
        state.settings.monthlyNetIncome = max(payload.monthlyNetIncome, 0).rounded()
        if let hourly = payload.netHourlyRate, hourly > 0 {
            state.settings.netHourlyRate = hourly.rounded()
        }
        if let currency = payload.currencyCode, CurrencyCatalog.isValid(currency) {
            state.settings.currencyCode = currency.uppercased()
        }
        state.settings.lastImportAt = currentDate
        state.settings.lastImportSource = payload.sourceLabel
        state.ensurePresetBills(region: region, now: currentDate)
        persist()
        notice = Notice(kind: .info, message: t("settings.import.success"))
    }

    // MARK: - Backup

    func exportBackup() -> URL? {
        do {
            let url = try backupExporter.export(state, now: currentDate)
            notice = Notice(kind: .info, message: t("notice.backupWritten", url.lastPathComponent))
            return url
        } catch {
            notice = Notice(kind: .error, message: t("notice.exportFailed"))
            return nil
        }
    }

    // MARK: - Loading

    private func load() {
        do {
            state = try store.load()
            state.ensurePresetBills(region: region, now: currentDate)
        } catch let error as PersistenceError {
            if case let .corruptData(quarantinedAt, _) = error {
                state = AppState.makeDefault(now: currentDate, region: region)
                let detail = quarantinedAt?.lastPathComponent ?? "-"
                notice = Notice(kind: .error, message: t("notice.corruptQuarantined", detail))
            } else if error == .fileNotFound {
                state = AppState.makeDefault(now: currentDate, region: region)
            } else {
                state = AppState.makeDefault(now: currentDate, region: region)
                notice = Notice(kind: .error, message: t("notice.loadFailed", error.errorDescription ?? ""))
            }
        } catch {
            state = AppState.makeDefault(now: currentDate, region: region)
            notice = Notice(kind: .error, message: t("notice.loadFailed", error.localizedDescription))
        }
        refreshLocalizer()
    }

    private func refreshLocalizer() {
        localizer = Localizer(languageCode: state.settings.languageCode)
    }

    @discardableResult
    private func persist() -> Bool {
        do {
            try store.save(state)
            return true
        } catch {
            notice = Notice(kind: .error, message: t("notice.saveFailed", error.localizedDescription))
            return false
        }
    }

    private func importErrorMessage(_ error: Error) -> String {
        if let incomeError = error as? IncomeImportError {
            return incomeError.errorDescription ?? t("settings.import.failed")
        }
        if let persistenceError = error as? PersistenceError {
            return persistenceError.errorDescription ?? t("settings.import.failed")
        }
        return error.localizedDescription
    }

    private func isInCurrentMonth(_ date: Date) -> Bool {
        calendar.isDate(date, equalTo: currentDate, toGranularity: .month)
    }
}
