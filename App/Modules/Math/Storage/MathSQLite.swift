import Foundation
import SQLite3

/// A failed SQLite call, with SQLite's own message.
struct MathSQLiteError: Error, CustomStringConvertible {
    let code: Int32
    let message: String

    var description: String { "SQLite error \(code): \(message)" }
}

/// One value bound to a statement parameter or read from a column.
enum MathSQLValue: Sendable, Equatable {
    case integer(Int64)
    case text(String)
    case null

    static func int(_ value: Int) -> MathSQLValue { .integer(Int64(value)) }

    static func optionalText(_ value: String?) -> MathSQLValue { value.map(MathSQLValue.text) ?? .null }

    static func optionalInt(_ value: Int?) -> MathSQLValue { value.map { .integer(Int64($0)) } ?? .null }
}

/// SQLite copies bound text before `sqlite3_bind_text` returns.
private var sqliteTransient: sqlite3_destructor_type {
    unsafeBitCast(-1, to: sqlite3_destructor_type.self)
}

/// One open database connection. Not thread-safe: its owner confines it to one serial queue.
final class MathSQLiteConnection {
    private var handle: OpaquePointer?

    init(path: String) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let code = sqlite3_open_v2(path, &db, flags, nil)
        guard code == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "Cannot open the database."
            sqlite3_close_v2(db)
            throw MathSQLiteError(code: code, message: message)
        }
        handle = db
        sqlite3_busy_timeout(db, 3000)
        try execute("PRAGMA foreign_keys=ON; PRAGMA synchronous=NORMAL;")
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    /// Runs one or more statements that return no rows.
    func execute(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(handle, sql, nil, nil, &error)
        if code != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? lastMessage
            sqlite3_free(error)
            throw MathSQLiteError(code: code, message: message)
        }
    }

    /// Runs one statement with named parameters (`$name`) that returns no rows.
    func run(_ sql: String, _ parameters: [String: MathSQLValue] = [:]) throws {
        let statement = try prepare(sql, parameters)
        while try statement.step() {}
    }

    /// Runs one statement and maps every row.
    func query<T>(_ sql: String, _ parameters: [String: MathSQLValue] = [:], map: (MathSQLiteRow) throws -> T) throws -> [T] {
        let statement = try prepare(sql, parameters)
        var rows: [T] = []
        while try statement.step() {
            rows.append(try map(MathSQLiteRow(statement: statement)))
        }
        return rows
    }

    /// The first column of the first row, or nil when there is no row or it is NULL.
    func scalar(_ sql: String, _ parameters: [String: MathSQLValue] = [:]) throws -> MathSQLValue? {
        try query(sql, parameters) { $0.value(0) }.first.flatMap { $0 == .null ? nil : $0 }
    }

    /// Runs `body` in one IMMEDIATE transaction; any thrown error rolls everything back.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE;")
        do {
            let result = try body()
            try execute("COMMIT;")
            return result
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func prepare(_ sql: String, _ parameters: [String: MathSQLValue]) throws -> MathSQLiteStatement {
        var raw: OpaquePointer?
        let code = sqlite3_prepare_v2(handle, sql, -1, &raw, nil)
        guard code == SQLITE_OK, let raw else {
            throw MathSQLiteError(code: code, message: lastMessage)
        }
        let statement = MathSQLiteStatement(raw: raw, connection: self)
        for (name, value) in parameters {
            let index = sqlite3_bind_parameter_index(raw, name)
            guard index > 0 else {
                throw MathSQLiteError(code: SQLITE_RANGE, message: "No parameter \(name) in: \(sql)")
            }
            try statement.bind(value, at: index)
        }
        return statement
    }

    var lastMessage: String {
        handle.map { String(cString: sqlite3_errmsg($0)) } ?? "The database is closed."
    }
}

/// A prepared statement. Finalized when released.
final class MathSQLiteStatement {
    fileprivate let raw: OpaquePointer
    private let connection: MathSQLiteConnection

    fileprivate init(raw: OpaquePointer, connection: MathSQLiteConnection) {
        self.raw = raw
        self.connection = connection
    }

    deinit {
        sqlite3_finalize(raw)
    }

    fileprivate func bind(_ value: MathSQLValue, at index: Int32) throws {
        let code: Int32
        switch value {
        case .integer(let number):
            code = sqlite3_bind_int64(raw, index, number)
        case .text(let text):
            code = sqlite3_bind_text(raw, index, text, -1, sqliteTransient)
        case .null:
            code = sqlite3_bind_null(raw, index)
        }
        if code != SQLITE_OK {
            throw MathSQLiteError(code: code, message: connection.lastMessage)
        }
    }

    /// True when a row is ready; false when the statement is done.
    fileprivate func step() throws -> Bool {
        let code = sqlite3_step(raw)
        switch code {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw MathSQLiteError(code: code, message: connection.lastMessage)
        }
    }
}

/// Column access for the current row of a statement.
struct MathSQLiteRow {
    fileprivate let statement: MathSQLiteStatement

    func isNull(_ column: Int32) -> Bool {
        sqlite3_column_type(statement.raw, column) == SQLITE_NULL
    }

    func int64(_ column: Int32) -> Int64 {
        sqlite3_column_int64(statement.raw, column)
    }

    func int(_ column: Int32) -> Int {
        Int(int64(column))
    }

    func optionalInt(_ column: Int32) -> Int? {
        isNull(column) ? nil : int(column)
    }

    func bool(_ column: Int32) -> Bool {
        int64(column) != 0
    }

    func text(_ column: Int32) throws -> String {
        guard let pointer = sqlite3_column_text(statement.raw, column) else {
            throw MathSQLiteError(code: SQLITE_MISMATCH, message: "Column \(column) is NULL.")
        }
        return String(cString: pointer)
    }

    func optionalText(_ column: Int32) throws -> String? {
        isNull(column) ? nil : try text(column)
    }

    func value(_ column: Int32) -> MathSQLValue {
        switch sqlite3_column_type(statement.raw, column) {
        case SQLITE_NULL:
            return .null
        case SQLITE_INTEGER:
            return .integer(int64(column))
        default:
            return sqlite3_column_text(statement.raw, column).map { .text(String(cString: $0)) } ?? .null
        }
    }
}
