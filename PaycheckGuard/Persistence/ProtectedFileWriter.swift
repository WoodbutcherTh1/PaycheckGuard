import Foundation

/// Durable, privacy-first JSON storage.
///
/// Guarantees:
/// 1. Atomic writes — a crash never leaves a truncated document behind.
/// 2. File protection — on iOS the document is encrypted at rest until first
///    unlock (`NSFileProtectionComplete`).
/// 3. Corruption quarantine — a file that fails to decode is *moved aside*,
///    never overwritten, so the user's data can still be recovered by hand.
struct ProtectedFileWriter: PersistableStore {
    static let fileName = "paycheckguard-data.json"
    static let quarantineFolderName = "Quarantine"
    static let exportFolderName = "Exports"

    let directory: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.directory = directory ?? documents
        self.fileManager = fileManager

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    var dataFileURL: URL {
        directory.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    var quarantineDirectoryURL: URL {
        directory.appendingPathComponent(Self.quarantineFolderName, isDirectory: true)
    }

    // MARK: - PersistableStore

    func load() throws -> AppState {
        guard fileManager.fileExists(atPath: dataFileURL.path) else {
            throw PersistenceError.fileNotFound
        }

        let data: Data
        do {
            data = try Data(contentsOf: dataFileURL)
        } catch let error {
            throw PersistenceError.readFailed(error.localizedDescription)
        }

        do {
            return try decoder.decode(AppState.self, from: data)
        } catch let error {
            // Never silently overwrite a file we do not understand.
            let quarantined = try? quarantineCorruptFile()
            throw PersistenceError.corruptData(
                quarantinedAt: quarantined,
                reason: error.localizedDescription
            )
        }
    }

    func save(_ state: AppState) throws {
        try createDirectoryIfNeeded(directory)

        let data: Data
        do {
            data = try encoder.encode(state)
        } catch let error {
            throw PersistenceError.encodingFailed(error.localizedDescription)
        }

        do {
            try data.write(to: dataFileURL, options: writingOptions)
        } catch let error {
            throw PersistenceError.writeFailed(error.localizedDescription)
        }

        applyFileProtection(to: dataFileURL)
    }

    // MARK: - Quarantine

    /// Moves the unreadable document into `Documents/Quarantine/` and returns
    /// its new location. The original path is left empty so the next save can
    /// start clean without destroying evidence.
    @discardableResult
    func quarantineCorruptFile(now: Date = Date()) throws -> URL {
        try createDirectoryIfNeeded(quarantineDirectoryURL)

        let destination = uniqueQuarantineURL(now: now)

        do {
            try fileManager.moveItem(at: dataFileURL, to: destination)
        } catch let error {
            throw PersistenceError.writeFailed(error.localizedDescription)
        }

        applyFileProtection(to: destination)
        return destination
    }

    /// Corrupt files kept for manual recovery, newest first.
    func quarantinedFiles() -> [URL] {
        let contents = (try? fileManager.contentsOfDirectory(
            at: quarantineDirectoryURL,
            includingPropertiesForKeys: nil
        )) ?? []
        return contents
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    // MARK: - Helpers

    private var writingOptions: Data.WritingOptions {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        return [.atomic, .completeFileProtection]
        #else
        return [.atomic]
        #endif
    }

    /// Never collide with an earlier quarantine entry: two damaged files saved
    /// within the same second must both survive.
    private func uniqueQuarantineURL(now: Date) -> URL {
        let base = "paycheckguard-data-corrupt-\(Self.timestamp(from: now))"
        var candidate = quarantineDirectoryURL.appendingPathComponent("\(base).json")
        var index = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = quarantineDirectoryURL.appendingPathComponent("\(base)-\(index).json")
            index += 1
        }
        return candidate
    }

    private func createDirectoryIfNeeded(_ url: URL) throws {
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        } catch let error {
            throw PersistenceError.writeFailed(error.localizedDescription)
        }
    }

    private func applyFileProtection(to url: URL) {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        try? fileManager.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: url.path
        )
        #endif
    }

    /// Filesystem-safe UTC stamp: `20261128-143512`.
    static func timestamp(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
