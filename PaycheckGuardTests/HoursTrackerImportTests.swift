import Foundation
import XCTest

@testable import PaycheckGuard

@MainActor
final class HoursTrackerImportTests: XCTestCase {
    private let referenceDate = TestDates.date(2026, 3, 10)

    // MARK: - Import: earnings

    func testComputedNetPayIsPreferredOverEstimate() throws {
        let breakdown = #"{"sessionId":"a","netPay":512.5,"grossPay":600,"regularHours":8,"#
            + #""ot125Hours":0,"ot150Hours":0,"gasAllowance":25}"#
        let data = makeJSON(
            sessions: [sessionJSON(clockOut: "2026-03-01T16:00:00Z", modifiedAt: "2026-03-01T16:00:00Z")],
            breakdowns: [breakdown]
        )

        let document = try HoursTrackerImporter.parse(data: data)
        let shift = try XCTUnwrap(document.shifts.first)

        XCTAssertEqual(shift.netPay, try XCTUnwrap(Decimal(string: "512.5")))
        XCTAssertEqual(shift.grossPay, 600)
        XCTAssertEqual(shift.gasAllowance, 25)
        XCTAssertEqual(shift.regularHours, 8)
        XCTAssertFalse(shift.isEstimated)
    }

    func testFallbackAppliesOvertimeCapAndGasAllowance() throws {
        let settings = settingsJSON(
            hourlyRate: "100",
            dailyGasAllowance: "20",
            ot125HoursCap: "2"
        )
        let data = makeJSON(
            sessions: [sessionJSON(clockOut: "2026-03-01T19:00:00Z", modifiedAt: "2026-03-01T19:00:00Z")],
            settings: settings
        )

        let document = try HoursTrackerImporter.parse(data: data)
        let shift = try XCTUnwrap(document.shifts.first)

        XCTAssertTrue(shift.isEstimated)
        XCTAssertEqual(shift.workedHours, 11)
        XCTAssertEqual(shift.regularHours, 8)
        XCTAssertEqual(shift.ot125Hours, 2)
        XCTAssertEqual(shift.ot150Hours, 1)
        XCTAssertEqual(shift.gasAllowance, 20)
        // 8 × 100 + 2 × 125 + 1 × 150 + 20 gas.
        XCTAssertEqual(shift.netPay, 1_220)
    }

    func testBreakDetailsReduceWorkedHours() throws {
        let breaks = #"[{"start":"2026-03-01T12:00:00Z","end":"2026-03-01T12:30:00Z"}]"#
        let data = makeJSON(
            sessions: [
                sessionJSON(
                    clockOut: "2026-03-01T17:00:00Z",
                    modifiedAt: "2026-03-01T17:00:00Z",
                    breaks: breaks
                )
            ]
        )

        let document = try HoursTrackerImporter.parse(data: data)
        let shift = try XCTUnwrap(document.shifts.first)

        XCTAssertEqual(shift.breakMinutes, 30)
        XCTAssertEqual(shift.workedHours, try XCTUnwrap(Decimal(string: "8.5")))
        // 8 regular hours plus half an overtime hour at 125%, rate 100.
        XCTAssertEqual(shift.netPay, try XCTUnwrap(Decimal(string: "862.5")))
    }

    func testSkippedSessionsAreCountedNotSilentlyDropped() throws {
        let invalid = #"{"id":"b","clockIn":"2026-03-02T08:00:00Z"}"#
        let data = makeJSON(sessions: [sessionJSON(), invalid])

        let document = try HoursTrackerImporter.parse(data: data)

        XCTAssertEqual(document.shifts.count, 1)
        XCTAssertEqual(document.skippedSessions, 1)
    }

    // MARK: - Import: failures

    func testTruncatedJSONIsRejected() {
        let truncated = Data(#"{"sessions":[{"id":"a""#.utf8)

        XCTAssertThrowsError(try HoursTrackerImporter.parse(data: truncated)) { error in
            XCTAssertEqual(error as? HoursTrackerImportError, HoursTrackerImportError.invalidJSON)
        }
    }

    func testEmptySessionListIsRejected() {
        XCTAssertThrowsError(try HoursTrackerImporter.parse(data: makeJSON(sessions: []))) { error in
            XCTAssertEqual(error as? HoursTrackerImportError, HoursTrackerImportError.noSessions)
        }
    }

    func testFileWithNoUsableSessionsIsRejected() {
        let unusable = #"{"id":"b","clockIn":"not a date","clockOut":"also not a date"}"#

        XCTAssertThrowsError(try HoursTrackerImporter.parse(data: makeJSON(sessions: [unusable]))) { error in
            XCTAssertEqual(
                error as? HoursTrackerImportError,
                HoursTrackerImportError.noUsableSessions
            )
        }
    }

    func testBridgeReportsMissingExport() throws {
        let directory = try makeTemporaryDirectory(self)
        let bridge = HoursTrackerBridge(containerURL: directory)

        XCTAssertThrowsError(try bridge.read()) { error in
            XCTAssertEqual(error as? HoursTrackerImportError, HoursTrackerImportError.noPayload)
        }

        let payload = Data("{}".utf8)
        try payload.write(to: directory.appendingPathComponent(HoursTrackerBridge.fileName))
        XCTAssertEqual(try bridge.read(), payload)
    }

    // MARK: - Merge

    func testMergeUpdatesNewerSessionsAndKeepsExistingOnOlder() throws {
        let clockIn = TestDates.date(2026, 3, 1, hour: 8)
        let stored = makeShift(
            id: "a",
            clockIn: clockIn,
            netPay: 100,
            modifiedAt: TestDates.date(2026, 3, 1, hour: 18)
        )
        let older = makeShift(
            id: "a",
            clockIn: clockIn,
            netPay: 200,
            modifiedAt: TestDates.date(2026, 3, 1, hour: 17)
        )
        let new = makeShift(
            id: "b",
            clockIn: clockIn.addingTimeInterval(86_400),
            netPay: 300,
            modifiedAt: clockIn.addingTimeInterval(86_400)
        )

        let result = HoursTrackerMerger.merge(
            existing: [stored],
            incoming: [older, new],
            skipped: 2,
            mode: .merge
        )

        XCTAssertEqual(result.shifts.count, 2)
        XCTAssertEqual(result.summary.added, 1)
        XCTAssertEqual(result.summary.updated, 0)
        XCTAssertEqual(result.summary.unchanged, 1)
        XCTAssertEqual(result.summary.skipped, 2)
        let mergedA = try XCTUnwrap(result.shifts.first { $0.id == "a" })
        XCTAssertEqual(mergedA.netPay, 100)
    }

    func testNewerDuplicateWithinOneFileWins() throws {
        let clockIn = TestDates.date(2026, 3, 2, hour: 8)
        let older = makeShift(
            id: "a",
            clockIn: clockIn,
            netPay: 100,
            modifiedAt: TestDates.date(2026, 3, 2, hour: 18)
        )
        let newer = makeShift(
            id: "a",
            clockIn: clockIn,
            netPay: 250,
            modifiedAt: TestDates.date(2026, 3, 2, hour: 20)
        )

        let result = HoursTrackerMerger.merge(
            existing: [],
            incoming: [newer, older],
            skipped: 0,
            mode: .merge
        )

        let shift = try XCTUnwrap(result.shifts.first)
        XCTAssertEqual(result.shifts.count, 1)
        XCTAssertEqual(shift.netPay, 250)
        XCTAssertEqual(result.summary.added, 1)
    }

    func testReplaceRewritesSetAndReportsPreviousIDsAsUpdated() throws {
        let clockIn = TestDates.date(2026, 3, 1, hour: 8)
        let existing = [
            makeShift(id: "a", clockIn: clockIn, netPay: 100),
            makeShift(id: "b", clockIn: clockIn.addingTimeInterval(86_400), netPay: 200)
        ]
        let incoming = [
            makeShift(
                id: "a",
                clockIn: clockIn,
                netPay: 500,
                modifiedAt: clockIn.addingTimeInterval(7_200)
            ),
            makeShift(id: "c", clockIn: clockIn.addingTimeInterval(172_800), netPay: 300)
        ]

        let result = HoursTrackerMerger.merge(
            existing: existing,
            incoming: incoming,
            skipped: 0,
            mode: .replace
        )

        XCTAssertEqual(Set(result.shifts.map(\.id)), Set(["a", "c"]))
        XCTAssertEqual(result.summary.updated, 1)
        XCTAssertEqual(result.summary.added, 1)
        XCTAssertEqual(result.summary.totalNet, 800)
        let replacedA = try XCTUnwrap(result.shifts.first { $0.id == "a" })
        XCTAssertEqual(replacedA.netPay, 500)
    }

    // MARK: - Pay period and income

    func testPayPeriodUsesPayrollStartDayAcrossMonths() throws {
        let state = AppState(hoursSettings: HoursTrackerSettings(payrollStartDay: 10))
        let store = InMemoryStore(state: state)
        let earlyMarch = TestDates.date(2026, 3, 5)
        let model = AppViewModel(
            store: store,
            hoursBridge: HoursTrackerBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { earlyMarch }
        )

        let period = model.activePayPeriod

        XCTAssertEqual(period.start, TestDates.date(2026, 2, 10, hour: 0))
        XCTAssertEqual(period.end, TestDates.date(2026, 3, 10, hour: 0))
    }

    func testPayPeriodStartsOnPayrollDay() throws {
        let state = AppState(hoursSettings: HoursTrackerSettings(payrollStartDay: 10))
        let store = InMemoryStore(state: state)
        let payday = TestDates.date(2026, 3, 10)
        let model = AppViewModel(
            store: store,
            hoursBridge: HoursTrackerBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { payday }
        )

        let period = model.activePayPeriod

        XCTAssertEqual(period.start, TestDates.date(2026, 3, 10, hour: 0))
        XCTAssertEqual(period.end, TestDates.date(2026, 4, 10, hour: 0))
    }

    func testSyncIncomeUsesOnlyActivePeriodEarnings() {
        let inside = makeShift(
            id: "a",
            clockIn: TestDates.date(2026, 3, 12),
            netPay: 400,
            isEstimated: true
        )
        let outside = makeShift(
            id: "b",
            clockIn: TestDates.date(2026, 2, 20),
            netPay: 900
        )
        let state = AppState(
            settings: AppSettings(monthlyNetIncome: 1_000),
            shifts: [inside, outside],
            hoursSettings: HoursTrackerSettings(payrollStartDay: 10)
        )
        let store = InMemoryStore(state: state)
        let model = AppViewModel(
            store: store,
            hoursBridge: HoursTrackerBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { TestDates.date(2026, 3, 20) }
        )

        XCTAssertEqual(model.currentPeriodEarnings, 400)
        XCTAssertEqual(model.currentPeriodEstimatedNet, 400)
        XCTAssertEqual(model.currentPeriodShiftCount, 1)

        model.syncHoursIncome()

        XCTAssertEqual(model.state.settings.monthlyNetIncome, 400)
        XCTAssertTrue(model.isIncomeSyncedToPayPeriod)
        XCTAssertEqual(store.lastSavedState?.settings.monthlyNetIncome, 400)
        XCTAssertEqual(model.notice?.kind, AppViewModel.Notice.Kind.info)
    }

    func testImportPersistsShiftsAndAppliesImportedSettings() throws {
        let settings = settingsJSON(
            hourlyRate: "90",
            dailyGasAllowance: "15",
            ot125HoursCap: "2",
            payrollStartDay: 15,
            currencyCode: "ILS"
        )
        let data = makeJSON(
            sessions: [sessionJSON(clockOut: "2026-03-01T19:00:00Z", modifiedAt: "2026-03-01T19:00:00Z")],
            settings: settings
        )
        let store = InMemoryStore(state: AppState())
        let now = referenceDate
        let model = AppViewModel(
            store: store,
            hoursBridge: HoursTrackerBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { now }
        )

        let summary = try XCTUnwrap(model.importHoursTracker(data: data, replace: false))

        XCTAssertEqual(summary.added, 1)
        XCTAssertEqual(summary.fallbackCount, 1)
        XCTAssertEqual(summary.totalNet, try XCTUnwrap(Decimal(string: "1095")))
        XCTAssertEqual(model.state.shifts.count, 1)
        XCTAssertEqual(model.state.hoursSettings.payrollStartDay, 15)
        XCTAssertEqual(model.state.hoursSettings.hourlyRate, 90)
        XCTAssertEqual(model.state.settings.netHourlyRate, 90)
        XCTAssertEqual(model.effectiveCurrencyCode, "ILS")
        XCTAssertEqual(store.lastSavedState?.shifts.count, 1)
    }

    // MARK: - Summary highlight

    func testTopCategoryExcludesSavings() throws {
        let state = AppState(
            entries: [
                ExpenseEntry(date: referenceDate, category: .savingsGoal, amount: 900),
                ExpenseEntry(date: referenceDate, category: .groceries, amount: 300),
                ExpenseEntry(date: referenceDate, category: .coffeeDrinks, amount: 100)
            ]
        )
        let store = InMemoryStore(state: state)
        let now = referenceDate
        let model = AppViewModel(
            store: store,
            hoursBridge: HoursTrackerBridge(containerURL: nil),
            calendar: TestDates.calendar,
            now: { now }
        )

        let top = try XCTUnwrap(model.topCategoryThisMonth)

        XCTAssertEqual(top.category, .groceries)
        XCTAssertEqual(top.amount, 300)
    }

    // MARK: - Helpers

    private func sessionJSON(
        id: String = "a",
        clockIn: String = "2026-03-01T08:00:00Z",
        clockOut: String = "2026-03-01T16:00:00Z",
        modifiedAt: String = "2026-03-01T16:00:00Z",
        breakMinutes: Int = 0,
        breaks: String? = nil
    ) -> String {
        var parts = [
            "\"id\":\"\(id)\"",
            "\"clockIn\":\"\(clockIn)\"",
            "\"clockOut\":\"\(clockOut)\"",
            "\"breakMinutes\":\(breakMinutes)",
            "\"modifiedAt\":\"\(modifiedAt)\"",
            "\"dayType\":\"work\"",
            "\"isManualEntry\":false",
            "\"isNightShift\":false"
        ]
        if let breaks {
            parts.append("\"breaks\":\(breaks)")
        }
        return "{" + parts.joined(separator: ",") + "}"
    }

    private func settingsJSON(
        hourlyRate: String = "100",
        dailyGasAllowance: String = "0",
        ot125HoursCap: String = "0",
        payrollStartDay: Int = 1,
        currencyCode: String? = nil
    ) -> String {
        var parts = [
            "\"hourlyRate\":\(hourlyRate)",
            "\"dailyGasAllowance\":\(dailyGasAllowance)",
            "\"ot125HoursCap\":\(ot125HoursCap)",
            "\"payrollStartDay\":\(payrollStartDay)",
            "\"pensionEnabled\":false"
        ]
        if let currencyCode {
            parts.append("\"currencyCode\":\"\(currencyCode)\"")
        }
        return "{" + parts.joined(separator: ",") + "}"
    }

    private func makeJSON(
        sessions: [String],
        breakdowns: [String] = [],
        settings: String? = nil
    ) -> Data {
        let json = "{\"sessions\":[" + sessions.joined(separator: ",")
            + "],\"computedBreakdowns\":[" + breakdowns.joined(separator: ",")
            + "],\"settings\":" + (settings ?? settingsJSON()) + "}"
        return Data(json.utf8)
    }

    private func makeShift(
        id: String,
        clockIn: Date,
        netPay: Money,
        modifiedAt: Date? = nil,
        isEstimated: Bool = false
    ) -> ImportedShift {
        ImportedShift(
            id: id,
            clockIn: clockIn,
            clockOut: clockIn.addingTimeInterval(TimeInterval(8 * 3_600)),
            breakMinutes: 0,
            dayType: "work",
            isManualEntry: false,
            isNightShift: false,
            modifiedAt: modifiedAt ?? clockIn,
            netPay: netPay,
            grossPay: nil,
            regularHours: 8,
            ot125Hours: 0,
            ot150Hours: 0,
            gasAllowance: 0,
            isEstimated: isEstimated
        )
    }
}
