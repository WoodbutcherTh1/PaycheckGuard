import Foundation

/// Settings imported from HoursTracker. They are persisted with the shifts so
/// pay periods and fallback earnings stay stable across launches.
struct HoursTrackerSettings: Codable, Equatable {
    var hourlyRate: Money
    var dailyGasAllowance: Money
    var currencyCode: String?
    var payrollStartDay: Int
    var pensionEnabled: Bool
    var ot125HoursCap: Money

    init(
        hourlyRate: Money = 0,
        dailyGasAllowance: Money = 0,
        currencyCode: String? = nil,
        payrollStartDay: Int = 1,
        pensionEnabled: Bool = false,
        ot125HoursCap: Money = 0
    ) {
        self.hourlyRate = hourlyRate
        self.dailyGasAllowance = dailyGasAllowance
        self.currencyCode = currencyCode
        self.payrollStartDay = payrollStartDay
        self.pensionEnabled = pensionEnabled
        self.ot125HoursCap = ot125HoursCap
    }

    private enum CodingKeys: String, CodingKey {
        case hourlyRate
        case dailyGasAllowance
        case currencyCode
        case payrollStartDay
        case pensionEnabled
        case ot125HoursCap
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hourlyRate = try container.decodeIfPresent(Money.self, forKey: .hourlyRate) ?? 0
        dailyGasAllowance = try container.decodeIfPresent(Money.self, forKey: .dailyGasAllowance) ?? 0
        currencyCode = try container.decodeIfPresent(String.self, forKey: .currencyCode)
        let startDay = try container.decodeIfPresent(Int.self, forKey: .payrollStartDay) ?? 1
        payrollStartDay = min(max(startDay, 1), 28)
        pensionEnabled = try container.decodeIfPresent(Bool.self, forKey: .pensionEnabled) ?? false
        ot125HoursCap = try container.decodeIfPresent(Money.self, forKey: .ot125HoursCap) ?? 0
    }
}

/// One imported HoursTracker session. `netPay` is the computed breakdown when
/// the export had one; otherwise it is the local estimate flagged by
/// `isEstimated`.
struct ImportedShift: Identifiable, Codable, Equatable {
    var id: String
    var clockIn: Date
    var clockOut: Date
    var breakMinutes: Int
    var dayType: String?
    var isManualEntry: Bool
    var isNightShift: Bool
    var modifiedAt: Date
    var netPay: Money
    var grossPay: Money?
    var regularHours: Money
    var ot125Hours: Money
    var ot150Hours: Money
    var gasAllowance: Money
    var isEstimated: Bool

    /// Paid hours after breaks. Used for totals and for fallback earnings.
    var workedHours: Money {
        let seconds = max(clockOut.timeIntervalSince(clockIn), 0)
        let hours = Decimal(seconds / 3600) - Decimal(breakMinutes) / 60
        return max(hours, 0).rounded(scale: 4)
    }

    var overtimeHours: Money {
        ot125Hours + ot150Hours
    }
}

enum HoursTrackerImportMode: String, Codable, Equatable {
    /// Add new sessions and update ones whose `modifiedAt` is newer.
    case merge
    /// Discard shifts previously imported from HoursTracker first.
    case replace
}

/// One parsed export. `skippedSessions` counts rows that lacked an id or valid
/// clock times, so the UI can be honest instead of silently dropping data.
struct HoursTrackerDocument: Equatable {
    var shifts: [ImportedShift]
    var settings: HoursTrackerSettings
    var skippedSessions: Int
}

/// Aggregates shown after an import.
struct HoursTrackerImportSummary: Identifiable, Equatable {
    let id = UUID()
    var added: Int
    var updated: Int
    var unchanged: Int
    var skipped: Int
    var totalHours: Money
    var totalNet: Money
    var estimatedNet: Money
    var fallbackCount: Int

    var affectedCount: Int { added + updated }
}

struct HoursTrackerMergeResult: Equatable {
    var shifts: [ImportedShift]
    var summary: HoursTrackerImportSummary
}

/// Merge incoming sessions into what is already stored, keyed by HoursTracker
/// session id. A session only replaces a stored one when its `modifiedAt` is
/// strictly newer, so repeated imports are idempotent and never lose edits.
enum HoursTrackerMerger {
    static func merge(
        existing: [ImportedShift],
        incoming: [ImportedShift],
        skipped: Int,
        mode: HoursTrackerImportMode
    ) -> HoursTrackerMergeResult {
        let normalizedIncoming = deduplicated(incoming)
        let existingByID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { _, newest in newest })

        var added: [ImportedShift] = []
        var updated: [ImportedShift] = []
        var unchanged = 0
        var mergedByID: [String: ImportedShift] = mode == .replace ? [:] : existingByID

        for shift in normalizedIncoming {
            guard let stored = mergedByID[shift.id] else {
                added.append(shift)
                mergedByID[shift.id] = shift
                continue
            }
            if shift.modifiedAt > stored.modifiedAt {
                updated.append(shift)
                mergedByID[shift.id] = shift
            } else {
                unchanged += 1
            }
        }

        if mode == .replace {
            // A replace import rewrites the whole set: ids seen before are
            // reported as updated, brand-new ids as added.
            let previousIDs = Set(existingByID.keys)
            added = normalizedIncoming.filter { !previousIDs.contains($0.id) }
            updated = normalizedIncoming.filter { previousIDs.contains($0.id) }
            unchanged = 0
        }

        let affected = added + updated
        let summary = HoursTrackerImportSummary(
            added: added.count,
            updated: updated.count,
            unchanged: unchanged,
            skipped: skipped,
            totalHours: affected.map(\.workedHours).total.rounded(),
            totalNet: affected.map(\.netPay).total.rounded(),
            estimatedNet: affected.filter(\.isEstimated).map(\.netPay).total.rounded(),
            fallbackCount: affected.filter(\.isEstimated).count
        )

        return HoursTrackerMergeResult(
            shifts: mergedByID.values.sorted { $0.clockIn < $1.clockIn },
            summary: summary
        )
    }

    /// The newest copy of each id within one file wins.
    private static func deduplicated(_ shifts: [ImportedShift]) -> [ImportedShift] {
        var byID: [String: ImportedShift] = [:]
        for shift in shifts {
            if let stored = byID[shift.id], stored.modifiedAt > shift.modifiedAt {
                continue
            }
            byID[shift.id] = shift
        }
        return byID.values.sorted { $0.clockIn < $1.clockIn }
    }
}
