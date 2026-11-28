import Foundation
import XCTest

@testable import PaycheckGuard

final class ProtectedFileWriterTests: XCTestCase {
    func testRoundTripPreservesState() throws {
        let directory = try makeTemporaryDirectory(self)
        let writer = ProtectedFileWriter(directory: directory)

        var state = AppState.makeDefault(now: TestDates.date(2026, 3, 1), region: .israel)
        state.settings.monthlyNetIncome = 14_500
        state.settings.netHourlyRate = 92.5
        state.settings.savingsTarget = 1_000
        state.entries = [
            ExpenseEntry(date: TestDates.date(2026, 3, 2), category: .coffeeDrinks, amount: 18.5),
            ExpenseEntry(date: TestDates.date(2026, 3, 3), category: .groceries, amount: 240)
        ]

        try writer.save(state)
        let loaded = try writer.load()

        XCTAssertEqual(loaded, state)
        XCTAssertTrue(FileManager.default.fileExists(atPath: writer.dataFileURL.path))
    }

    func testSaveReplacesPreviousDocument() throws {
        let directory = try makeTemporaryDirectory(self)
        let writer = ProtectedFileWriter(directory: directory)

        try writer.save(AppState(settings: AppSettings(monthlyNetIncome: 1_000)))
        try writer.save(AppState(settings: AppSettings(monthlyNetIncome: 2_000)))

        XCTAssertEqual(try writer.load().settings.monthlyNetIncome, 2_000)
    }

    func testMissingFileReportsNotFound() throws {
        let directory = try makeTemporaryDirectory(self)
        let writer = ProtectedFileWriter(directory: directory)

        XCTAssertThrowsError(try writer.load()) { error in
            XCTAssertEqual(error as? PersistenceError, PersistenceError.fileNotFound)
        }
    }

    func testCorruptFileIsQuarantinedAndPreserved() throws {
        let directory = try makeTemporaryDirectory(self)
        let writer = ProtectedFileWriter(directory: directory)
        let garbage = Data("{ this is not JSON".utf8)
        try garbage.write(to: writer.dataFileURL)

        var quarantinedURL: URL?
        XCTAssertThrowsError(try writer.load()) { error in
            guard case let PersistenceError.corruptData(location, _) = error else {
                return XCTFail("Expected corruptData, got \(error)")
            }
            XCTAssertNotNil(location)
            quarantinedURL = location
        }

        // The bad file is gone from the live path but never destroyed.
        XCTAssertFalse(FileManager.default.fileExists(atPath: writer.dataFileURL.path))
        let preserved = try Data(contentsOf: XCTUnwrap(quarantinedURL))
        XCTAssertEqual(preserved, garbage)
        XCTAssertEqual(writer.quarantinedFiles().count, 1)
    }

    func testQuarantinePreservesEveryDamagedFile() throws {
        let directory = try makeTemporaryDirectory(self)
        let writer = ProtectedFileWriter(directory: directory)

        let first = Data("first-corrupt".utf8)
        let second = Data("second-corrupt".utf8)

        try first.write(to: writer.dataFileURL)
        XCTAssertThrowsError(try writer.load())
        try second.write(to: writer.dataFileURL)
        XCTAssertThrowsError(try writer.load())

        let files = writer.quarantinedFiles()
        XCTAssertEqual(files.count, 2)
        let contents = try files.map { try Data(contentsOf: $0) }
        XCTAssertTrue(contents.contains(first))
        XCTAssertTrue(contents.contains(second))
    }

    func testStateCanBeSavedAfterQuarantine() throws {
        let directory = try makeTemporaryDirectory(self)
        let writer = ProtectedFileWriter(directory: directory)
        try Data("corrupt".utf8).write(to: writer.dataFileURL)
        XCTAssertThrowsError(try writer.load())

        let fresh = AppState(settings: AppSettings(monthlyNetIncome: 3_000))
        try writer.save(fresh)

        XCTAssertEqual(try writer.load(), fresh)
        XCTAssertEqual(writer.quarantinedFiles().count, 1)
    }

    func testSaveFailureIsSurfacedWithProtection() throws {
        let directory = try makeTemporaryDirectory(self)
        // A file in place of the directory makes directory creation fail.
        let blocker = directory.appendingPathComponent("blocker")
        try Data("x".utf8).write(to: blocker)

        let writer = ProtectedFileWriter(directory: blocker)

        XCTAssertThrowsError(try writer.save(AppState())) { error in
            guard let persistenceError = error as? PersistenceError else {
                return XCTFail("Expected PersistenceError, got \(error)")
            }
            guard case .writeFailed = persistenceError else {
                return XCTFail("Expected writeFailed, got \(persistenceError)")
            }
        }
    }

    func testDocumentsDirectoryConvenienceInitializer() {
        let writer = ProtectedFileWriter()
        XCTAssertFalse(writer.dataFileURL.path.isEmpty)
        XCTAssertEqual(writer.dataFileURL.lastPathComponent, ProtectedFileWriter.fileName)
        XCTAssertEqual(writer.quarantineDirectoryURL.lastPathComponent, ProtectedFileWriter.quarantineFolderName)
    }

    func testTimestampIsFilesystemSafe() {
        let stamp = ProtectedFileWriter.timestamp(from: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(stamp, "19700101-000000")
    }

    func testBackupExportWritesDecodableJSON() throws {
        let directory = try makeTemporaryDirectory(self)
        let exporter = BackupExporter(directory: directory)
        let state = AppState(settings: AppSettings(monthlyNetIncome: 9_000))

        let url = try exporter.export(state, now: TestDates.date(2026, 3, 4))
        let data = try Data(contentsOf: url)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(AppState.self, from: data), state)
        XCTAssertEqual(url.pathExtension, "json")
        XCTAssertTrue(url.path.contains(ProtectedFileWriter.exportFolderName))
    }
}
