import Foundation

/// User preferences. `nil` currency/language means "follow the device", which
/// keeps the app correct as the user travels or changes system language.
struct AppSettings: Codable, Equatable {
    var currencyCode: String?
    var languageCode: String?
    var monthlyNetIncome: Money
    var netHourlyRate: Money
    var savingsTarget: Money
    var lastImportAt: Date?
    var lastImportSource: String?

    init(
        currencyCode: String? = nil,
        languageCode: String? = nil,
        monthlyNetIncome: Money = 0,
        netHourlyRate: Money = 0,
        savingsTarget: Money = 0,
        lastImportAt: Date? = nil,
        lastImportSource: String? = nil
    ) {
        self.currencyCode = currencyCode
        self.languageCode = languageCode
        self.monthlyNetIncome = monthlyNetIncome
        self.netHourlyRate = netHourlyRate
        self.savingsTarget = savingsTarget
        self.lastImportAt = lastImportAt
        self.lastImportSource = lastImportSource
    }

    /// Tolerate older/newer documents: unknown or missing fields never fail a
    /// load, because losing a user's budget to a schema bump is unacceptable.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currencyCode = try container.decodeIfPresent(String.self, forKey: .currencyCode)
        languageCode = try container.decodeIfPresent(String.self, forKey: .languageCode)
        monthlyNetIncome = try container.decodeIfPresent(Money.self, forKey: .monthlyNetIncome) ?? 0
        netHourlyRate = try container.decodeIfPresent(Money.self, forKey: .netHourlyRate) ?? 0
        savingsTarget = try container.decodeIfPresent(Money.self, forKey: .savingsTarget) ?? 0
        lastImportAt = try container.decodeIfPresent(Date.self, forKey: .lastImportAt)
        lastImportSource = try container.decodeIfPresent(String.self, forKey: .lastImportSource)
    }
}

/// The single persisted document: settings, expenses, and recurring bills.
struct AppState: Codable, Equatable {
    static let currentSchemaVersion = 2

    var schemaVersion: Int
    var settings: AppSettings
    var entries: [ExpenseEntry]
    var bills: [RecurringBill]
    /// Sessions imported from HoursTracker, kept so pay-period income and
    /// fallback earnings survive relaunches.
    var shifts: [ImportedShift]
    var hoursSettings: HoursTrackerSettings

    init(
        schemaVersion: Int = AppState.currentSchemaVersion,
        settings: AppSettings = AppSettings(),
        entries: [ExpenseEntry] = [],
        bills: [RecurringBill] = [],
        shifts: [ImportedShift] = [],
        hoursSettings: HoursTrackerSettings = HoursTrackerSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.settings = settings
        self.entries = entries
        self.bills = bills
        self.shifts = shifts
        self.hoursSettings = hoursSettings
    }

    /// Fresh install: seed the seven household bill slots so the app opens with
    /// locally meaningful categories (Arnona for ILS, Council Tax elsewhere).
    static func makeDefault(now: Date = Date(), region: BudgetRegion = .global) -> AppState {
        AppState(
            schemaVersion: currentSchemaVersion,
            settings: AppSettings(),
            entries: [],
            bills: HouseholdPresets.bills(for: region, startingAt: now)
        )
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? AppState.currentSchemaVersion
        settings = try container.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        entries = try container.decodeIfPresent([ExpenseEntry].self, forKey: .entries) ?? []
        bills = try container.decodeIfPresent([RecurringBill].self, forKey: .bills) ?? []
        shifts = try container.decodeIfPresent([ImportedShift].self, forKey: .shifts) ?? []
        hoursSettings = try container.decodeIfPresent(HoursTrackerSettings.self, forKey: .hoursSettings)
            ?? HoursTrackerSettings()
    }

    /// Adds any missing preset bill slots without touching existing amounts.
    mutating func ensurePresetBills(region: BudgetRegion, now: Date) {
        let existing = Set(bills.map(\.category))
        let missing = HouseholdPresets.fixedBillCategories(for: region).filter { !existing.contains($0) }
        bills.append(contentsOf: missing.map { category in
            RecurringBill(category: category, monthlyAmount: 0, previousAmounts: [], createdAt: now)
        })
    }
}
