import Foundation
import XCTest

@testable import PaycheckGuard

final class ReceiptAmountParserTests: XCTestCase {
    func testPrefersTheLineLabelledTotal() throws {
        let result = try XCTUnwrap(
            ReceiptAmountParser.parse(lines: ["Coffee beans 89.90", "TOTAL 54.30", "Card 54.30"])
        )

        XCTAssertEqual(result.amount, try XCTUnwrap(Decimal(string: "54.3")))
        XCTAssertTrue(result.matchedTotalKeyword)
        XCTAssertGreaterThan(result.confidence, Decimal(string: "0.8") ?? 0)
    }

    func testFallsBackToLargestAmountWithoutATotalKeyword() throws {
        let result = try XCTUnwrap(ReceiptAmountParser.parse(lines: ["Bread 12.40", "Milk 7.90"]))

        XCTAssertEqual(result.amount, try XCTUnwrap(Decimal(string: "12.4")))
        XCTAssertFalse(result.matchedTotalKeyword)
    }

    func testThousandsSeparatorParsing() throws {
        let result = try XCTUnwrap(ReceiptAmountParser.parse(lines: ["GRAND TOTAL 1,234.56"]))
        XCTAssertEqual(result.amount, try XCTUnwrap(Decimal(string: "1234.56")))
    }

    func testEuropeanSeparators() throws {
        let result = try XCTUnwrap(ReceiptAmountParser.parse(lines: ["Summe 1.234,56"]))
        XCTAssertEqual(result.amount, try XCTUnwrap(Decimal(string: "1234.56")))
    }

    func testSingleDecimalComma() throws {
        let result = try XCTUnwrap(ReceiptAmountParser.parse(lines: ["Coffee 12,50"]))
        XCTAssertEqual(result.amount, try XCTUnwrap(Decimal(string: "12.5")))
    }

    func testHebrewReceipt() throws {
        let result = try XCTUnwrap(ReceiptAmountParser.parse(lines: ["קפה 12.00", "סה\"כ 45.90"]))
        XCTAssertEqual(result.amount, try XCTUnwrap(Decimal(string: "45.9")))
        XCTAssertTrue(result.matchedTotalKeyword)
    }

    func testArabicIndicDigitsAndSeparators() throws {
        let result = try XCTUnwrap(ReceiptAmountParser.parse(lines: ["المجموع ٩٨٫٥٠"]))
        XCTAssertEqual(result.amount, try XCTUnwrap(Decimal(string: "98.5")))
        XCTAssertTrue(result.matchedTotalKeyword)
    }

    func testExtendedArabicIndicDigitsAreNormalized() {
        let normalized = ReceiptAmountParser.normalizeDigits("۱۲۳")
        XCTAssertEqual(normalized, "123")
    }

    func testNoAmountReturnsNil() {
        XCTAssertNil(ReceiptAmountParser.parse(lines: ["Thank you for your visit"]))
        XCTAssertNil(ReceiptAmountParser.parse(lines: []))
    }

    func testZeroAmountsAreIgnored() {
        XCTAssertNil(ReceiptAmountParser.parse(lines: ["TOTAL 0.00"]))
    }

    func testReturnsEveryAmountInALine() {
        let amounts = ReceiptAmountParser.amounts(in: "2 x 12.50 = 25.00")
        XCTAssertEqual(amounts, [2, 12.5, 25])
    }
}
