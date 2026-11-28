import Foundation

enum HoursTrackerImportError: LocalizedError, Equatable {
    case invalidJSON
    case noSessions
    case noUsableSessions
    case readFailed(String)
    case containerUnavailable
    case noPayload

    var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return String(localized: "error.hours.invalidJSON")
        case .noSessions:
            return String(localized: "error.hours.noSessions")
        case .noUsableSessions:
            return String(localized: "error.hours.noUsableSessions")
        case .readFailed:
            return String(localized: "error.hours.readFailed")
        case .containerUnavailable:
            return String(localized: "error.hours.containerUnavailable")
        case .noPayload:
            return String(localized: "error.hours.noPayload")
        }
    }
}

/// Earnings math used when a session has no matching computed breakdown.
/// Overtime follows the usual daily model: 8 regular hours, then 125% up to the
/// configured cap, then 150% for the rest. Gas is added when known.
enum HoursTrackerEarnings {
    static let regularHoursPerShift: Money = 8

    struct Estimate: Equatable {
        var netPay: Money
        var regularHours: Money
        var ot125Hours: Money
        var ot150Hours: Money
        var gasAllowance: Money
    }

    static func estimate(
        hours: Money,
        settings: HoursTrackerSettings,
        gasAllowance: Money
    ) -> Estimate {
        let worked = max(hours, 0)
        let regular = min(worked, regularHoursPerShift)
        let overtime = max(worked - regular, 0)
        let cap = settings.ot125HoursCap > 0 ? settings.ot125HoursCap : overtime
        let ot125 = min(overtime, cap)
        let ot150 = max(overtime - ot125, 0)
        let rate = max(settings.hourlyRate, 0)
        let gas = max(gasAllowance, 0)

        let pay = regular * rate
            + ot125 * rate * Decimal(125) / 100
            + ot150 * rate * Decimal(150) / 100
            + gas

        return Estimate(
            netPay: pay.rounded(),
            regularHours: regular.rounded(scale: 4),
            ot125Hours: ot125.rounded(scale: 4),
            ot150Hours: ot150.rounded(scale: 4),
            gasAllowance: gas.rounded()
        )
    }
}

/// Tolerant parser for a HoursTracker JSON export. Unknown fields are ignored;
/// individual unusable sessions are skipped and counted. Structurally broken or
/// truncated files fail with a clear error instead of importing partial garbage.
enum HoursTrackerImporter {
    static func parse(data: Data) throws -> HoursTrackerDocument {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            // Truncated or malformed files are rejected outright; partially
            // parsed sessions would silently distort pay-period income.
            throw HoursTrackerImportError.invalidJSON
        }
        guard let dictionary = object as? [String: Any] else {
            throw HoursTrackerImportError.invalidJSON
        }
        let root = wrappedRoot(dictionary)

        guard let rawSessions = root["sessions"] as? [[String: Any]] else {
            throw HoursTrackerImportError.noSessions
        }
        guard !rawSessions.isEmpty else {
            throw HoursTrackerImportError.noSessions
        }

        let settings = parsedSettings(root["settings"])
        let breakdowns = parsedBreakdowns(root["computedBreakdowns"])

        var shifts: [ImportedShift] = []
        var skipped = 0
        for raw in rawSessions {
            if let shift = parsedShift(raw, breakdowns: breakdowns, settings: settings) {
                shifts.append(shift)
            } else {
                skipped += 1
            }
        }

        guard !shifts.isEmpty else {
            throw HoursTrackerImportError.noUsableSessions
        }

        return HoursTrackerDocument(shifts: shifts, settings: settings, skippedSessions: skipped)
    }

    // MARK: - Document

    private static func wrappedRoot(_ root: [String: Any]) -> [String: Any] {
        for key in ["data", "export"] {
            guard let nested = root[key] as? [String: Any], nested["sessions"] != nil else {
                continue
            }
            return nested
        }
        return root
    }

    // MARK: - Sessions

    private static func parsedShift(
        _ raw: [String: Any],
        breakdowns: [String: RawBreakdown],
        settings: HoursTrackerSettings
    ) -> ImportedShift? {
        guard let id = identifier(raw["id"]),
              let clockIn = date(raw["clockIn"]),
              let clockOut = date(raw["clockOut"]),
              clockOut >= clockIn else {
            return nil
        }

        let durationMinutes = Int(clockOut.timeIntervalSince(clockIn) / 60)
        let breakMinutes = min(max(rawBreakMinutes(raw), 0), max(durationMinutes, 0))
        let breakdown = breakdowns[id]

        var shift = ImportedShift(
            id: id,
            clockIn: clockIn,
            clockOut: clockOut,
            breakMinutes: breakMinutes,
            dayType: dayType(raw["dayType"]),
            isManualEntry: boolean(raw["isManualEntry"]),
            isNightShift: boolean(raw["isNightShift"]),
            modifiedAt: date(raw["modifiedAt"]) ?? clockOut,
            netPay: 0,
            grossPay: breakdown?.grossPay,
            regularHours: 0,
            ot125Hours: 0,
            ot150Hours: 0,
            gasAllowance: 0,
            isEstimated: false
        )

        let worked = shift.workedHours
        let estimate = HoursTrackerEarnings.estimate(
            hours: worked,
            settings: settings,
            gasAllowance: breakdown?.gasAllowance ?? settings.dailyGasAllowance
        )

        shift.regularHours = breakdown?.regularHours ?? estimate.regularHours
        shift.ot125Hours = breakdown?.ot125Hours ?? estimate.ot125Hours
        shift.ot150Hours = breakdown?.ot150Hours ?? estimate.ot150Hours
        shift.gasAllowance = breakdown?.gasAllowance ?? estimate.gasAllowance
        shift.netPay = breakdown?.netPay ?? estimate.netPay
        shift.isEstimated = breakdown?.netPay == nil
        return shift
    }

    private static func rawBreakMinutes(_ session: [String: Any]) -> Int {
        if let explicit = integer(session["breakMinutes"]), explicit > 0 {
            return explicit
        }
        return detailBreakMinutes(session["breaks"])
    }

    private static func detailBreakMinutes(_ raw: Any?) -> Int {
        if let items = raw as? [Any] {
            return items.reduce(0) { total, item in
                total + breakItemMinutes(item)
            }
        }
        return integer(raw) ?? 0
    }

    private static func breakItemMinutes(_ item: Any) -> Int {
        if let minutes = integer(item) {
            return minutes
        }
        guard let dictionary = item as? [String: Any] else { return 0 }
        if let minutes = integer(dictionary["minutes"]) ?? integer(dictionary["durationMinutes"]) {
            return minutes
        }
        let startKeys = ["start", "startTime", "breakStart", "clockIn"]
        let endKeys = ["end", "endTime", "breakEnd", "clockOut"]
        for startKey in startKeys {
            for endKey in endKeys {
                guard let start = date(dictionary[startKey]),
                      let end = date(dictionary[endKey]),
                      end > start else {
                    continue
                }
                return Int(end.timeIntervalSince(start) / 60)
            }
        }
        return 0
    }

    // MARK: - Settings

    private static func parsedSettings(_ raw: Any?) -> HoursTrackerSettings {
        guard let dictionary = raw as? [String: Any] else {
            return HoursTrackerSettings()
        }
        let startDay = integer(dictionary["payrollStartDay"]) ?? 1
        let currency = (dictionary["currencyCode"] as? String)
            .flatMap(IncomeImportParser.normalizeCurrency)
        return HoursTrackerSettings(
            hourlyRate: max(money(dictionary["hourlyRate"]) ?? 0, 0),
            dailyGasAllowance: max(money(dictionary["dailyGasAllowance"]) ?? 0, 0),
            currencyCode: currency,
            payrollStartDay: min(max(startDay, 1), 28),
            pensionEnabled: boolean(dictionary["pensionEnabled"]),
            ot125HoursCap: max(money(dictionary["ot125HoursCap"]) ?? 0, 0)
        )
    }

    // MARK: - Computed breakdowns

    private struct RawBreakdown {
        var netPay: Money?
        var grossPay: Money?
        var regularHours: Money?
        var ot125Hours: Money?
        var ot150Hours: Money?
        var gasAllowance: Money?
    }

    private static func parsedBreakdowns(_ raw: Any?) -> [String: RawBreakdown] {
        var result: [String: RawBreakdown] = [:]

        if let items = raw as? [[String: Any]] {
            for item in items {
                guard let id = identifier(item["sessionId"]) ?? identifier(item["id"]) else { continue }
                result[id] = breakdown(from: item)
            }
        } else if let dictionary = raw as? [String: Any] {
            for (key, value) in dictionary {
                guard let item = value as? [String: Any] else { continue }
                result[key] = breakdown(from: item)
            }
        }

        return result
    }

    private static func breakdown(from dictionary: [String: Any]) -> RawBreakdown {
        RawBreakdown(
            netPay: money(dictionary["netPay"]),
            grossPay: money(dictionary["grossPay"]),
            regularHours: money(dictionary["regularHours"]),
            ot125Hours: money(dictionary["ot125Hours"]),
            ot150Hours: money(dictionary["ot150Hours"]),
            gasAllowance: money(dictionary["gasAllowance"])
        )
    }

    // MARK: - Flexible primitives

    private static func identifier(_ raw: Any?) -> String? {
        if let string = raw as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = raw as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private static func dayType(_ raw: Any?) -> String? {
        if let string = raw as? String, !string.isEmpty {
            return string
        }
        return nil
    }

    private static func integer(_ raw: Any?) -> Int? {
        if let number = raw as? NSNumber {
            return number.intValue
        }
        if let string = raw as? String {
            return Int(string.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func boolean(_ raw: Any?) -> Bool {
        if let number = raw as? NSNumber {
            return number.boolValue
        }
        if let string = raw as? String {
            return ["true", "1", "yes"].contains(string.lowercased())
        }
        return false
    }

    private static func money(_ raw: Any?) -> Money? {
        if let number = raw as? NSNumber {
            return Decimal(number.doubleValue).rounded(scale: 4)
        }
        guard let string = raw as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let posix = Locale(identifier: "en_US_POSIX")
        if let value = Decimal(string: trimmed, locale: posix) {
            return value
        }
        return IncomeImportParser.parseAmount(trimmed)
    }

    private static func date(_ raw: Any?) -> Date? {
        if let number = raw as? NSNumber {
            let value = number.doubleValue
            guard value > 0 else { return nil }
            return Date(timeIntervalSince1970: value > 100_000_000_000 ? value / 1_000 : value)
        }
        guard let string = raw as? String, !string.isEmpty else { return nil }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = fractional.date(from: string) {
            return parsed
        }

        let standard = ISO8601DateFormatter()
        if let parsed = standard.date(from: string) {
            return parsed
        }

        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss"] {
            fallback.dateFormat = format
            if let parsed = fallback.date(from: string) {
                return parsed
            }
        }
        return nil
    }
}

/// Optional App Group sync: a HoursTracker export dropped into the shared
/// container can be imported without the file picker.
struct HoursTrackerBridge {
    static let fileName = "hourstracker-export.json"

    let containerURL: URL?
    private let fileManager: FileManager

    init(
        containerURL: URL? = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: SharedIncomeBridge.appGroupIdentifier),
        fileManager: FileManager = .default
    ) {
        self.containerURL = containerURL
        self.fileManager = fileManager
    }

    var isAvailable: Bool { containerURL != nil }

    func read() throws -> Data {
        guard let containerURL else {
            throw HoursTrackerImportError.containerUnavailable
        }
        let url = containerURL.appendingPathComponent(Self.fileName, isDirectory: false)
        guard fileManager.fileExists(atPath: url.path) else {
            throw HoursTrackerImportError.noPayload
        }
        do {
            return try Data(contentsOf: url)
        } catch let error {
            throw HoursTrackerImportError.readFailed(error.localizedDescription)
        }
    }
}
