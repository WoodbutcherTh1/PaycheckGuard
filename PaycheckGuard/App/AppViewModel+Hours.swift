import Foundation

/// HoursTracker sync: importing shifts, computing the active pay period, and
/// optionally feeding that period's earnings into the budget as income.
extension AppViewModel {
    /// Pay period containing today, respecting the imported `payrollStartDay`.
    /// The interval is half-open: start inclusive, end exclusive.
    var activePayPeriod: DateInterval {
        let startDay = min(max(state.hoursSettings.payrollStartDay, 1), 28)
        let currentDay = calendar.component(.day, from: currentDate)
        let anchor = currentDay >= startDay
            ? currentDate
            : calendar.date(byAdding: .month, value: -1, to: currentDate) ?? currentDate

        var components = calendar.dateComponents([.year, .month], from: anchor)
        components.day = startDay
        components.hour = 0
        components.minute = 0
        components.second = 0

        let start = calendar.date(from: components) ?? currentDate
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        return DateInterval(start: start, end: end)
    }

    var currentPeriodShifts: [ImportedShift] {
        let period = activePayPeriod
        return state.shifts.filter { $0.clockIn >= period.start && $0.clockIn < period.end }
    }

    var currentPeriodEarnings: Money {
        currentPeriodShifts.map(\.netPay).total.rounded()
    }

    var currentPeriodEstimatedNet: Money {
        currentPeriodShifts.filter(\.isEstimated).map(\.netPay).total.rounded()
    }

    var currentPeriodHours: Money {
        currentPeriodShifts.map(\.workedHours).total.rounded()
    }

    var currentPeriodShiftCount: Int {
        currentPeriodShifts.count
    }

    var hasImportedShifts: Bool {
        !state.shifts.isEmpty
    }

    var isIncomeSyncedToPayPeriod: Bool {
        let earnings = currentPeriodEarnings
        return earnings > 0 && abs(state.settings.monthlyNetIncome - earnings) < 1
    }

    // MARK: - Import

    /// Parses and merges (or replaces) HoursTracker sessions. Returns the
    /// summary on success; failures surface as a localized notice.
    @discardableResult
    func importHoursTracker(data: Data, replace: Bool) -> HoursTrackerImportSummary? {
        do {
            let document = try HoursTrackerImporter.parse(data: data)
            let result = HoursTrackerMerger.merge(
                existing: state.shifts,
                incoming: document.shifts,
                skipped: document.skippedSessions,
                mode: replace ? .replace : .merge
            )

            state.shifts = result.shifts
            apply(document.settings)
            guard persist() else { return nil }
            return result.summary
        } catch let error {
            notice = Notice(kind: .error, message: hoursErrorMessage(error))
            return nil
        }
    }

    @discardableResult
    func importHoursTrackerFromBridge(replace: Bool) -> HoursTrackerImportSummary? {
        do {
            let data = try hoursBridge.read()
            return importHoursTracker(data: data, replace: replace)
        } catch let error {
            notice = Notice(kind: .error, message: hoursErrorMessage(error))
            return nil
        }
    }

    /// Applies income as the active pay period's imported earnings. Manual
    /// monthly income remains editable in Settings and takes over afterwards.
    func syncHoursIncome() {
        let earnings = currentPeriodEarnings
        guard earnings > 0 else {
            notice = Notice(kind: .error, message: t("hours.income.empty"))
            return
        }
        state.settings.monthlyNetIncome = earnings
        state.settings.lastImportAt = currentDate
        state.settings.lastImportSource = "HoursTracker"
        guard persist() else { return }
        notice = Notice(kind: .info, message: t("hours.income.synced"))
    }

    // MARK: - Helpers

    private func apply(_ settings: HoursTrackerSettings) {
        state.hoursSettings = settings
        if settings.hourlyRate > 0 {
            state.settings.netHourlyRate = settings.hourlyRate.rounded()
        }
        if let code = settings.currencyCode, CurrencyCatalog.isValid(code) {
            state.settings.currencyCode = code.uppercased()
            state.ensurePresetBills(region: region, now: currentDate)
        }
    }

    private func hoursErrorMessage(_ error: Error) -> String {
        guard let importError = error as? HoursTrackerImportError else {
            return error.localizedDescription
        }
        switch importError {
        case .invalidJSON:
            return t("error.hours.invalidJSON")
        case .noSessions:
            return t("error.hours.noSessions")
        case .noUsableSessions:
            return t("error.hours.noUsableSessions")
        case .readFailed:
            return t("error.hours.readFailed")
        case .containerUnavailable:
            return t("error.hours.containerUnavailable")
        case .noPayload:
            return t("error.hours.noPayload")
        }
    }
}
