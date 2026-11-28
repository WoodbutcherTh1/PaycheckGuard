import Foundation

/// Writes a portable JSON copy the user owns. Exports are explicit user
/// actions, written to a separate folder with the same atomic + protected
/// guarantees as the primary store.
struct BackupExporter {
    private let directory: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.directory = directory ?? documents
        self.fileManager = fileManager

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
    }

    var exportDirectoryURL: URL {
        directory.appendingPathComponent(ProtectedFileWriter.exportFolderName, isDirectory: true)
    }

    /// Saves `state` and returns the file URL for sharing/export.
    func export(_ state: AppState, now: Date = Date()) throws -> URL {
        do {
            try fileManager.createDirectory(at: exportDirectoryURL, withIntermediateDirectories: true)
        } catch let error {
            throw PersistenceError.writeFailed(error.localizedDescription)
        }

        let data: Data
        do {
            data = try encoder.encode(state)
        } catch let error {
            throw PersistenceError.encodingFailed(error.localizedDescription)
        }

        let url = exportDirectoryURL
            .appendingPathComponent("paycheckguard-backup-\(ProtectedFileWriter.timestamp(from: now)).json")

        do {
            #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: url, options: [.atomic])
            #endif
        } catch let error {
            throw PersistenceError.writeFailed(error.localizedDescription)
        }
        return url
    }
}

/// Test/preview double. Keeps behaviour honest: it can be seeded with load
/// results, including failures, so the view model is fully testable.
final class InMemoryStore: PersistableStore {
    private(set) var savedStates: [AppState] = []
    var loadResult: Result<AppState, PersistenceError>
    var saveResult: PersistenceError?

    init(
        state: AppState = AppState(),
        loadResult: Result<AppState, PersistenceError>? = nil,
        saveResult: PersistenceError? = nil
    ) {
        self.loadResult = loadResult ?? .success(state)
        self.saveResult = saveResult
    }

    var lastSavedState: AppState? { savedStates.last }

    func load() throws -> AppState {
        try loadResult.get()
    }

    func save(_ state: AppState) throws {
        if let saveResult {
            throw saveResult
        }
        savedStates.append(state)
    }
}
