import Foundation

/// A validated monthly net-pay summary coming from an external, user-chosen
/// source (HoursTracker via App Group, or a deep link).
struct IncomeImportPayload: Equatable {
    let monthlyNetIncome: Money
    let netHourlyRate: Money?
    let currencyCode: String?
    let sourceLabel: String?

    init(
        monthlyNetIncome: Money,
        netHourlyRate: Money? = nil,
        currencyCode: String? = nil,
        sourceLabel: String? = nil
    ) {
        self.monthlyNetIncome = monthlyNetIncome
        self.netHourlyRate = netHourlyRate
        self.currencyCode = currencyCode
        self.sourceLabel = sourceLabel
    }
}

enum IncomeImportError: LocalizedError, Equatable {
    case unsupportedLink
    case missingIncome
    case invalidAmount
    case invalidCurrency
    case containerUnavailable
    case noPayload
    case readFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedLink:
            return String(localized: "error.import.unsupportedLink")
        case .missingIncome:
            return String(localized: "error.import.missingIncome")
        case .invalidAmount:
            return String(localized: "error.import.invalidAmount")
        case .invalidCurrency:
            return String(localized: "error.import.invalidCurrency")
        case .containerUnavailable:
            return String(localized: "error.import.containerUnavailable")
        case .noPayload:
            return String(localized: "error.import.noPayload")
        case .readFailed:
            return String(localized: "error.import.readFailed")
        }
    }
}

/// Strict deep-link parser:
/// `paycheckguard://import-income?net=14500&hourly=92.5&currency=ILS`
/// Unknown parameters are ignored; anything malformed is rejected, never
/// coerced into a surprising number.
enum IncomeImportParser {
    static let scheme = "paycheckguard"
    static let host = "import-income"

    static func parse(url: URL) throws -> IncomeImportPayload {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == scheme,
              components.host?.lowercased() == host else {
            throw IncomeImportError.unsupportedLink
        }

        var query: [String: String] = [:]
        for item in components.queryItems ?? [] {
            let key = item.name.lowercased()
            if query[key] == nil {
                query[key] = item.value ?? ""
            }
        }

        guard let netRaw = query["net"] else {
            throw IncomeImportError.missingIncome
        }
        guard let net = parseAmount(netRaw), net > 0 else {
            throw IncomeImportError.invalidAmount
        }

        var hourly: Money?
        if let hourlyRaw = query["hourly"], !hourlyRaw.isEmpty {
            guard let parsed = parseAmount(hourlyRaw), parsed > 0 else {
                throw IncomeImportError.invalidAmount
            }
            hourly = parsed
        }

        var currency: String?
        if let currencyRaw = query["currency"], !currencyRaw.isEmpty {
            guard let normalized = normalizeCurrency(currencyRaw) else {
                throw IncomeImportError.invalidCurrency
            }
            currency = normalized
        }

        return IncomeImportPayload(
            monthlyNetIncome: net,
            netHourlyRate: hourly,
            currencyCode: currency,
            sourceLabel: "deep-link"
        )
    }

    /// Non-negative decimal with at most one `.` or `,` separator.
    static func parseAmount(_ raw: String) -> Money? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let allowed = CharacterSet(charactersIn: "0123456789.,")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

        if trimmed.contains(".") && trimmed.contains(",") {
            return nil
        }

        // A single comma with exactly three trailing digits is a thousands
        // separator (14,500); otherwise it is a decimal comma (14,50).
        var normalized = trimmed
        if normalized.contains(",") {
            let parts = normalized.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            if parts[1].count == 3 {
                normalized = normalized.replacingOccurrences(of: ",", with: "")
            } else {
                normalized = normalized.replacingOccurrences(of: ",", with: ".")
            }
        }

        guard normalized.filter({ $0 == "." }).count <= 1 else { return nil }

        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func normalizeCurrency(_ raw: String) -> String? {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 3 else { return nil }
        guard code.unicodeScalars.allSatisfy({ CharacterSet.uppercaseLetters.contains($0) }) else {
            return nil
        }
        return code
    }
}

/// Optional bridge contract shared with a companion app. The app works fully
/// standalone without it.
struct SharedIncomeBridge {
    static let appGroupIdentifier = "group.com.haminstudio.finance"
    static let envelopeFileName = "monthly-net-pay.json"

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

    var envelopeURL: URL? {
        containerURL?.appendingPathComponent(Self.envelopeFileName, isDirectory: false)
    }

    func read() throws -> IncomeImportPayload {
        guard let envelopeURL else {
            throw IncomeImportError.containerUnavailable
        }
        guard fileManager.fileExists(atPath: envelopeURL.path) else {
            throw IncomeImportError.noPayload
        }

        let data: Data
        do {
            data = try Data(contentsOf: envelopeURL)
        } catch let error {
            throw IncomeImportError.readFailed(error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let envelope: IncomeEnvelope
        do {
            envelope = try decoder.decode(IncomeEnvelope.self, from: data)
        } catch let error {
            throw IncomeImportError.readFailed(error.localizedDescription)
        }

        guard let net = envelope.monthlyNetIncome, net > 0 else {
            throw IncomeImportError.missingIncome
        }

        var currency: String?
        if let raw = envelope.currencyCode, !raw.isEmpty {
            guard let normalized = IncomeImportParser.normalizeCurrency(raw) else {
                throw IncomeImportError.invalidCurrency
            }
            currency = normalized
        }

        let hourly: Money?
        if let rate = envelope.netHourlyRate, rate > 0 {
            hourly = rate
        } else {
            hourly = nil
        }

        return IncomeImportPayload(
            monthlyNetIncome: net,
            netHourlyRate: hourly,
            currencyCode: currency,
            sourceLabel: envelope.source ?? "HoursTracker"
        )
    }
}

/// Accepts `monthlyNet`/`monthlyNetIncome` and `hourly`/`netHourlyRate`, as a
/// number or a string, so the companion app can evolve without breaking us.
private struct IncomeEnvelope: Decodable {
    let monthlyNetIncome: Money?
    let netHourlyRate: Money?
    let currencyCode: String?
    let source: String?

    private enum CodingKeys: String, CodingKey {
        case monthlyNet
        case monthlyNetIncome
        case hourly
        case netHourlyRate
        case currency
        case currencyCode
        case source
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        monthlyNetIncome = container.flexibleDecimal(for: .monthlyNet, or: .monthlyNetIncome)
        netHourlyRate = container.flexibleDecimal(for: .hourly, or: .netHourlyRate)
        let currency = try container.decodeIfPresent(String.self, forKey: .currency)
        let alternativeCurrency = try container.decodeIfPresent(String.self, forKey: .currencyCode)
        currencyCode = currency ?? alternativeCurrency
        source = try container.decodeIfPresent(String.self, forKey: .source)
    }
}

private struct FlexibleDecimal: Decodable {
    let value: Money?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let decimal = try? container.decode(Money.self) {
            value = decimal
            return
        }
        if let string = try? container.decode(String.self) {
            value = IncomeImportParser.parseAmount(string)
            return
        }
        if let double = try? container.decode(Double.self) {
            value = Decimal(double).rounded()
            return
        }
        value = nil
    }
}

private extension KeyedDecodingContainer {
    func flexibleDecimal(for primary: Key, or fallback: Key) -> Money? {
        if let decoded = (try? decodeIfPresent(FlexibleDecimal.self, forKey: primary)) ?? nil {
            return decoded.value
        }
        if let decoded = (try? decodeIfPresent(FlexibleDecimal.self, forKey: fallback)) ?? nil {
            return decoded.value
        }
        return nil
    }
}
