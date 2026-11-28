import Foundation

/// The only way app state moves in or out of storage. Everything above this
/// protocol is unit-testable with an in-memory store.
protocol PersistableStore {
    /// Loads the document. Throws `.fileNotFound` for a fresh install and
    /// `.corruptData` after quarantining a damaged file.
    func load() throws -> AppState
    func save(_ state: AppState) throws
}

enum PersistenceError: LocalizedError, Equatable {
    case fileNotFound
    case readFailed(String)
    case encodingFailed(String)
    case writeFailed(String)
    /// The bad file is preserved at `quarantinedAt` and never overwritten.
    case corruptData(quarantinedAt: URL?, reason: String)

    var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return String(localized: "error.persistence.fileNotFound")
        case .readFailed:
            return String(localized: "error.persistence.readFailed")
        case .encodingFailed:
            return String(localized: "error.persistence.encodingFailed")
        case .writeFailed:
            return String(localized: "error.persistence.writeFailed")
        case .corruptData:
            return String(localized: "error.persistence.corruptData")
        }
    }

    /// Technical detail for the UI's secondary line. Never contains amounts.
    var diagnostic: String {
        switch self {
        case .fileNotFound:
            return "no-data-file"
        case let .readFailed(message), let .encodingFailed(message), let .writeFailed(message):
            return message
        case let .corruptData(_, reason):
            return reason
        }
    }
}
