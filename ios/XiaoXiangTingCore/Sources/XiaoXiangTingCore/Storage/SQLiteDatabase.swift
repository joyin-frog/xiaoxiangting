import Foundation
import SQLite3

// MARK: - SQLite Types & Errors

public enum SQLiteError: Error, Sendable, Equatable, CustomStringConvertible {
    case openFailed(path: String, code: Int32, message: String)
    case prepareFailed(sql: String, code: Int32, message: String)
    case stepFailed(sql: String, code: Int32, message: String)
    case executeFailed(sql: String, code: Int32, message: String)
    case bindFailed(index: Int32, code: Int32, message: String)
    case closed

    public var description: String {
        switch self {
        case .openFailed(let path, let code, let msg):
            return "SQLite open failed (\(path), code \(code)): \(msg)"
        case .prepareFailed(let sql, let code, let msg):
            return "SQLite prepare failed (code \(code)): \(msg) | SQL: \(sql)"
        case .stepFailed(let sql, let code, let msg):
            return "SQLite step failed (code \(code)): \(msg) | SQL: \(sql)"
        case .executeFailed(let sql, let code, let msg):
            return "SQLite execute failed (code \(code)): \(msg) | SQL: \(sql)"
        case .bindFailed(let index, let code, let msg):
            return "SQLite bind failed at index \(index) (code \(code)): \(msg)"
        case .closed:
            return "SQLite database is closed"
        }
    }
}

public enum SQLiteValue: Sendable, Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    public static func int(_ value: Int) -> SQLiteValue {
        .integer(Int64(value))
    }

    public static func optionalInt(_ value: Int?) -> SQLiteValue {
        value.map { .integer(Int64($0)) } ?? .null
    }

    public static func optionalInt64(_ value: Int64?) -> SQLiteValue {
        value.map { .integer($0) } ?? .null
    }

    public static func optionalText(_ value: String?) -> SQLiteValue {
        value.map { .text($0) } ?? .null
    }

    public static func bool(_ value: Bool) -> SQLiteValue {
        .integer(value ? 1 : 0)
    }
}

public struct SQLiteRow: Sendable, Equatable {
    private let valuesByName: [String: SQLiteValue]
    private let orderedValues: [SQLiteValue]

    public init(valuesByName: [String: SQLiteValue], orderedValues: [SQLiteValue]) {
        self.valuesByName = valuesByName
        self.orderedValues = orderedValues
    }

    public subscript(_ column: String) -> SQLiteValue? {
        valuesByName[column]
    }

    public subscript(_ index: Int) -> SQLiteValue? {
        guard index >= 0 && index < orderedValues.count else { return nil }
        return orderedValues[index]
    }

    public func string(_ column: String, default defaultValue: String = "") -> String {
        optionalString(column) ?? defaultValue
    }

    public func optionalString(_ column: String) -> String? {
        switch valuesByName[column] {
        case .text(let s): return s
        case .integer(let i): return String(i)
        case .real(let r): return String(r)
        default: return nil
        }
    }

    public func int(_ column: String, default defaultValue: Int = 0) -> Int {
        optionalInt(column) ?? defaultValue
    }

    public func optionalInt(_ column: String) -> Int? {
        optionalInt64(column).map(Int.init)
    }

    public func int64(_ column: String, default defaultValue: Int64 = 0) -> Int64 {
        optionalInt64(column) ?? defaultValue
    }

    public func optionalInt64(_ column: String) -> Int64? {
        switch valuesByName[column] {
        case .integer(let i): return i
        case .real(let r): return Int64(r)
        case .text(let s): return Int64(s)
        default: return nil
        }
    }

    public func double(_ column: String, default defaultValue: Double = 0) -> Double {
        optionalDouble(column) ?? defaultValue
    }

    public func optionalDouble(_ column: String) -> Double? {
        switch valuesByName[column] {
        case .real(let r): return r
        case .integer(let i): return Double(i)
        case .text(let s): return Double(s)
        default: return nil
        }
    }

    public func bool(_ column: String, default defaultValue: Bool = false) -> Bool {
        guard let v = optionalInt64(column) else { return defaultValue }
        return v != 0
    }
}

// MARK: - SQLite Database Wrapper

/// Lightweight, thread-safe SQLite3 wrapper supporting WAL mode, parameterized queries, and nested transactions.
public final class SQLiteDatabase: @unchecked Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public let path: String
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private var transactionDepth: Int = 0

    public init(path: String) throws {
        self.path = path

        if path != ":memory:" && !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            let parentDir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let message = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error"
            if let handle { sqlite3_close(handle) }
            throw SQLiteError.openFailed(path: path, code: rc, message: message)
        }
        self.db = opened

        // Configure pragmas
        if path != ":memory:" {
            try executeScript("PRAGMA journal_mode=WAL;")
        }
        try executeScript("PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;")
    }

    public static func inMemory() throws -> SQLiteDatabase {
        try SQLiteDatabase(path: ":memory:")
    }

    deinit {
        close()
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if let db {
            sqlite3_close_v2(db)
            self.db = nil
        }
    }

    /// Executes a multi-statement SQL script (e.g., schema migrations / DDL).
    public func executeScript(_ sql: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw SQLiteError.closed }

        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let message = errMsg.map { String(cString: $0) } ?? currentErrorMessage(db)
            if let errMsg { sqlite3_free(errMsg) }
            throw SQLiteError.executeFailed(sql: sql, code: rc, message: message)
        }
    }

    /// Executes a parameterized write statement (INSERT, UPDATE, DELETE) and returns rows affected.
    @discardableResult
    public func execute(_ sql: String, bindings: [SQLiteValue] = []) throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw SQLiteError.closed }

        var stmt: OpaquePointer?
        let prepRC = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard prepRC == SQLITE_OK, let statement = stmt else {
            throw SQLiteError.prepareFailed(sql: sql, code: prepRC, message: currentErrorMessage(db))
        }
        defer { sqlite3_finalize(statement) }

        try bindAll(bindings, to: statement, db: db)

        let stepRC = sqlite3_step(statement)
        guard stepRC == SQLITE_DONE || stepRC == SQLITE_ROW else {
            throw SQLiteError.stepFailed(sql: sql, code: stepRC, message: currentErrorMessage(db))
        }
        return Int(sqlite3_changes(db))
    }

    /// Executes a parameterized SELECT query and returns all rows.
    public func query(_ sql: String, bindings: [SQLiteValue] = []) throws -> [SQLiteRow] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw SQLiteError.closed }

        var stmt: OpaquePointer?
        let prepRC = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard prepRC == SQLITE_OK, let statement = stmt else {
            throw SQLiteError.prepareFailed(sql: sql, code: prepRC, message: currentErrorMessage(db))
        }
        defer { sqlite3_finalize(statement) }

        try bindAll(bindings, to: statement, db: db)

        let colCount = Int(sqlite3_column_count(statement))
        let colNames: [String] = (0..<colCount).map { idx in
            guard let cName = sqlite3_column_name(statement, Int32(idx)) else {
                return "col_\(idx)"
            }
            return String(cString: cName)
        }

        var rows: [SQLiteRow] = []
        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                var byName: [String: SQLiteValue] = [:]
                byName.reserveCapacity(colCount)
                var ordered: [SQLiteValue] = []
                ordered.reserveCapacity(colCount)

                for i in 0..<colCount {
                    let val = extractValue(statement: statement, column: Int32(i))
                    byName[colNames[i]] = val
                    ordered.append(val)
                }
                rows.append(SQLiteRow(valuesByName: byName, orderedValues: ordered))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteError.stepFailed(sql: sql, code: rc, message: currentErrorMessage(db))
            }
        }
        return rows
    }

    /// Executes a closure atomically inside a SQLite transaction (supporting nested transactions via SAVEPOINT).
    public func inTransaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        guard db != nil else { throw SQLiteError.closed }

        let depth = transactionDepth
        let savepointName = "sp_\(depth)"
        if depth == 0 {
            try execute("BEGIN IMMEDIATE;")
        } else {
            try execute("SAVEPOINT \(savepointName);")
        }
        transactionDepth += 1

        do {
            let result = try body()
            transactionDepth -= 1
            if depth == 0 {
                try execute("COMMIT;")
            } else {
                try execute("RELEASE SAVEPOINT \(savepointName);")
            }
            return result
        } catch {
            transactionDepth -= 1
            if depth == 0 {
                _ = try? execute("ROLLBACK;")
            } else {
                _ = try? execute("ROLLBACK TO SAVEPOINT \(savepointName);")
                _ = try? execute("RELEASE SAVEPOINT \(savepointName);")
            }
            throw error
        }
    }

    // MARK: - Private Helpers

    private func currentErrorMessage(_ db: OpaquePointer) -> String {
        sqlite3_errmsg(db).map { String(cString: $0) } ?? "Unknown SQLite error"
    }

    private func bindAll(_ bindings: [SQLiteValue], to stmt: OpaquePointer, db: OpaquePointer) throws {
        for (offset, value) in bindings.enumerated() {
            let index = Int32(offset + 1)
            let rc: Int32
            switch value {
            case .null:
                rc = sqlite3_bind_null(stmt, index)
            case .integer(let v):
                rc = sqlite3_bind_int64(stmt, index, v)
            case .real(let v):
                rc = sqlite3_bind_double(stmt, index, v)
            case .text(let s):
                rc = s.withCString { cStr in
                    sqlite3_bind_text(stmt, index, cStr, -1, Self.sqliteTransient)
                }
            case .blob(let data):
                rc = data.withUnsafeBytes { rawBuf in
                    sqlite3_bind_blob(stmt, index, rawBuf.baseAddress, Int32(data.count), Self.sqliteTransient)
                }
            }
            if rc != SQLITE_OK {
                throw SQLiteError.bindFailed(index: index, code: rc, message: currentErrorMessage(db))
            }
        }
    }

    private func extractValue(statement: OpaquePointer, column: Int32) -> SQLiteValue {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_NULL:
            return .null
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(statement, column))
        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(statement, column))
        case SQLITE_TEXT:
            if let ptr = sqlite3_column_text(statement, column) {
                return .text(String(cString: ptr))
            }
            return .text("")
        case SQLITE_BLOB:
            let count = Int(sqlite3_column_bytes(statement, column))
            if count > 0, let ptr = sqlite3_column_blob(statement, column) {
                return .blob(Data(bytes: ptr, count: count))
            }
            return .blob(Data())
        default:
            return .null
        }
    }
}
