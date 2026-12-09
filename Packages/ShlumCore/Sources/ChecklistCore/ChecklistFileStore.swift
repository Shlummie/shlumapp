import Foundation

public enum ChecklistStoreError: Error, Equatable, Sendable, LocalizedError {
    /// The file exists but is not a readable checklist. It is left untouched.
    case corrupt(file: String, reason: String)
    /// The file was written by a newer version of the app. It is left untouched.
    case newerVersion(found: Int, supported: Int)
    case readFailed(file: String, reason: String)
    case writeFailed(file: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .corrupt(let file, let reason):
            "The checklist file \(file) can't be read (\(reason)). It was left as it is."
        case .newerVersion(let found, let supported):
            "The checklist was saved by a newer version of shlumapp (format \(found); this version reads up to \(supported)). Update the app to open it."
        case .readFailed(let file, let reason):
            "The checklist file \(file) couldn't be opened: \(reason)"
        case .writeFailed(let file, let reason):
            "The checklist couldn't be saved to \(file): \(reason)"
        }
    }
}

/// Saves the checklist as one JSON file with a schema version. Writes are atomic (a crash mid-save
/// leaves the previous file intact), and an unreadable file raises an error instead of being
/// replaced, so data is never silently wiped.
public struct ChecklistFileStore: Sendable {
    public static let fileName = "checklist.json"

    public let fileURL: URL

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public var fileExists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    /// The saved checklist, or an empty one when no file exists yet.
    public func load() throws -> Checklist {
        guard fileExists else { return Checklist() }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw ChecklistStoreError.readFailed(file: fileURL.lastPathComponent, reason: error.localizedDescription)
        }
        return try Self.decode(data, fileName: fileURL.lastPathComponent)
    }

    public func save(_ checklist: Checklist) throws {
        let data = try Self.encode(checklist)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw ChecklistStoreError.writeFailed(file: fileURL.lastPathComponent, reason: error.localizedDescription)
        }
    }

    /// Renames an unreadable file to `checklist.unreadable-<timestamp>.json` beside it, so a fresh
    /// checklist can start while the old data stays available. Returns the new location.
    @discardableResult
    public func moveAside(now: Date) throws -> URL {
        let stamp = Int(now.timeIntervalSince1970)
        let folder = fileURL.deletingLastPathComponent()
        var target = folder.appendingPathComponent("checklist.unreadable-\(stamp).json")
        var suffix = 1
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("checklist.unreadable-\(stamp)-\(suffix).json")
            suffix += 1
        }
        do {
            try FileManager.default.moveItem(at: fileURL, to: target)
        } catch {
            throw ChecklistStoreError.writeFailed(file: target.lastPathComponent, reason: error.localizedDescription)
        }
        return target
    }

    public static func encode(_ checklist: Checklist) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Dates as seconds since the reference date: exact round trips, no precision loss.
        encoder.dateEncodingStrategy = .deferredToDate
        return try encoder.encode(checklist)
    }

    public static func decode(_ data: Data, fileName: String = fileName) throws -> Checklist {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        do {
            return try decoder.decode(Checklist.self, from: data)
        } catch let error as ChecklistStoreError {
            throw error
        } catch let error as DecodingError {
            throw ChecklistStoreError.corrupt(file: fileName, reason: describe(error))
        } catch {
            throw ChecklistStoreError.corrupt(file: fileName, reason: error.localizedDescription)
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context) -> String {
            let keys = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }
            return keys.isEmpty ? "" : " at \(keys.joined(separator: "."))"
        }
        switch error {
        case .dataCorrupted(let context):
            return context.codingPath.isEmpty ? "not valid JSON" : "invalid value\(path(context))"
        case .keyNotFound(let key, let context):
            return "missing \(key.stringValue)\(path(context))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "unexpected value\(path(context))"
        @unknown default:
            return "unreadable data"
        }
    }
}
