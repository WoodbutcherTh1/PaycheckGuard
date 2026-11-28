import Foundation
import XCTest

@testable import PaycheckGuard

final class IncomeImportParserTests: XCTestCase {
    private func url(_ string: String) throws -> URL {
        try XCTUnwrap(URL(string: string))
    }

    func testParsesCompleteDeepLink() throws {
        let payload = try IncomeImportParser.parse(
            url: url("paycheckguard://import-income?net=14500.50&hourly=92.5&currency=ils")
        )

        XCTAssertEqual(payload.monthlyNetIncome, try XCTUnwrap(Decimal(string: "14500.5")))
        XCTAssertEqual(payload.netHourlyRate, try XCTUnwrap(Decimal(string: "92.5")))
        XCTAssertEqual(payload.currencyCode, "ILS")
        XCTAssertEqual(payload.sourceLabel, "deep-link")
    }

    func testOptionalParametersMayBeOmitted() throws {
        let payload = try IncomeImportParser.parse(url: url("paycheckguard://import-income?net=9000"))

        XCTAssertEqual(payload.monthlyNetIncome, 9_000)
        XCTAssertNil(payload.netHourlyRate)
        XCTAssertNil(payload.currencyCode)
    }

    func testDecimalCommaIsAccepted() throws {
        let payload = try IncomeImportParser.parse(url: url("paycheckguard://import-income?net=14500,75"))
        XCTAssertEqual(payload.monthlyNetIncome, try XCTUnwrap(Decimal(string: "14500.75")))
    }

    func testPercentEncodedValuesAreDecoded() throws {
        let payload = try IncomeImportParser.parse(url: url("paycheckguard://import-income?net=14%2C500"))
        XCTAssertEqual(payload.monthlyNetIncome, 14_500)
    }

    func testThousandsCommaIsNotMistakenForADecimal() throws {
        let payload = try IncomeImportParser.parse(url: url("paycheckguard://import-income?net=14,500"))
        XCTAssertEqual(payload.monthlyNetIncome, 14_500)
    }

    func testUnknownParametersAreIgnored() throws {
        let payload = try IncomeImportParser.parse(
            url: url("paycheckguard://import-income?net=100&utm_source=hours&currency=AED")
        )
        XCTAssertEqual(payload.monthlyNetIncome, 100)
        XCTAssertEqual(payload.currencyCode, "AED")
    }

    func testMissingNetIncomeIsRejected() {
        XCTAssertThrowsError(try IncomeImportParser.parse(url: url("paycheckguard://import-income?hourly=50"))) {
            XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.missingIncome)
        }
    }

    func testInvalidAmountsAreRejected() throws {
        let invalid = [
            "paycheckguard://import-income?net=abc",
            "paycheckguard://import-income?net=-10",
            "paycheckguard://import-income?net=0",
            "paycheckguard://import-income?net=1,234.56",
            "paycheckguard://import-income?net=1.2.3"
        ]

        for link in invalid {
            XCTAssertThrowsError(try IncomeImportParser.parse(url: try url(link)), link) {
                XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.invalidAmount, link)
            }
        }
    }

    func testInvalidCurrencyIsRejected() throws {
        for link in [
            "paycheckguard://import-income?net=10&currency=US",
            "paycheckguard://import-income?net=10&currency=U1D",
            "paycheckguard://import-income?net=10&currency=US$"
        ] {
            XCTAssertThrowsError(try IncomeImportParser.parse(url: try url(link)), link) {
                XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.invalidCurrency, link)
            }
        }
    }

    func testUnsupportedLinksAreRejected() throws {
        for link in [
            "https://import-income?net=10",
            "paycheckguard://other-host?net=10",
            "paycheckguard://"
        ] {
            XCTAssertThrowsError(try IncomeImportParser.parse(url: try url(link)), link) {
                XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.unsupportedLink, link)
            }
        }
    }

    func testNegativeHourlyRateIsRejected() throws {
        XCTAssertThrowsError(
            try IncomeImportParser.parse(url: url("paycheckguard://import-income?net=10&hourly=-1"))
        ) {
            XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.invalidAmount)
        }
    }
}

final class SharedIncomeBridgeTests: XCTestCase {
    private func writeEnvelope(_ json: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(SharedIncomeBridge.envelopeFileName)
        try Data(json.utf8).write(to: url)
        return url
    }

    func testReadsNumericEnvelope() throws {
        let directory = try makeTemporaryDirectory(self)
        _ = try writeEnvelope(
            #"{"source":"HoursTracker","monthlyNet":14500.5,"hourly":92.5,"currency":"ILS"}"#,
            in: directory
        )

        let payload = try SharedIncomeBridge(containerURL: directory).read()

        XCTAssertEqual(payload.monthlyNetIncome, try XCTUnwrap(Decimal(string: "14500.5")))
        XCTAssertEqual(payload.netHourlyRate, try XCTUnwrap(Decimal(string: "92.5")))
        XCTAssertEqual(payload.currencyCode, "ILS")
        XCTAssertEqual(payload.sourceLabel, "HoursTracker")
    }

    func testReadsAliasKeysAndStringAmounts() throws {
        let directory = try makeTemporaryDirectory(self)
        _ = try writeEnvelope(
            #"{"monthlyNetIncome":"9000.25","netHourlyRate":"60","currencyCode":"eur"}"#,
            in: directory
        )

        let payload = try SharedIncomeBridge(containerURL: directory).read()

        XCTAssertEqual(payload.monthlyNetIncome, try XCTUnwrap(Decimal(string: "9000.25")))
        XCTAssertEqual(payload.netHourlyRate, 60)
        XCTAssertEqual(payload.currencyCode, "EUR")
        XCTAssertEqual(payload.sourceLabel, "HoursTracker")
    }

    func testMissingFileReportsNoPayload() throws {
        let directory = try makeTemporaryDirectory(self)

        XCTAssertThrowsError(try SharedIncomeBridge(containerURL: directory).read()) {
            XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.noPayload)
        }
    }

    func testUnavailableContainerIsReported() {
        XCTAssertThrowsError(try SharedIncomeBridge(containerURL: nil).read()) {
            XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.containerUnavailable)
        }
    }

    func testMalformedEnvelopeIsReported() throws {
        let directory = try makeTemporaryDirectory(self)
        _ = try writeEnvelope("{not json", in: directory)

        XCTAssertThrowsError(try SharedIncomeBridge(containerURL: directory).read()) { error in
            guard let importError = error as? IncomeImportError else {
                return XCTFail("Expected IncomeImportError, got \(error)")
            }
            switch importError {
            case .readFailed:
                XCTAssertNotNil(importError.errorDescription)
            default:
                XCTFail("Expected readFailed, got \(importError)")
            }
        }
    }

    func testZeroIncomeIsReported() throws {
        let directory = try makeTemporaryDirectory(self)
        _ = try writeEnvelope(#"{"monthlyNet":0}"#, in: directory)

        XCTAssertThrowsError(try SharedIncomeBridge(containerURL: directory).read()) {
            XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.missingIncome)
        }
    }

    func testInvalidCurrencyInEnvelopeIsReported() throws {
        let directory = try makeTemporaryDirectory(self)
        _ = try writeEnvelope(#"{"monthlyNet":100,"currency":"dollars"}"#, in: directory)

        XCTAssertThrowsError(try SharedIncomeBridge(containerURL: directory).read()) {
            XCTAssertEqual($0 as? IncomeImportError, IncomeImportError.invalidCurrency)
        }
    }

    func testAppGroupIdentifierIsStable() {
        XCTAssertEqual(SharedIncomeBridge.appGroupIdentifier, "group.com.haminstudio.finance")
        XCTAssertEqual(SharedIncomeBridge.envelopeFileName, "monthly-net-pay.json")
    }
}
