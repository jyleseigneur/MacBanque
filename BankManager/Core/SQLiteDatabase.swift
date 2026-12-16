import Foundation
import SQLite3

/// Minimal wrapper around the SQLite C API.
///
/// RealBank files (.rbk) were written by REALbasic 2010 (SQLite 3.6 era), so this wrapper
/// deliberately stays conservative: rollback journal (never WAL), no VACUUM, no modern
/// SQL features. Rowids must stay stable because sub-operations reference their parent by rowid.
final class SQLiteDatabase {
    enum SQLiteError: Error, CustomStringConvertible {
        case open(String)
        case prepare(String, sql: String)
        case step(String, sql: String)

        var description: String {
            switch self {
            case .open(let msg): return String(localized: "Ouverture impossible : \(msg)")
            case .prepare(let msg, let sql): return String(localized: "Requête invalide (\(msg)) : \(sql)")
            case .step(let msg, let sql): return String(localized: "Échec d'exécution (\(msg)) : \(sql)")
            }
        }
    }

    enum Value: Equatable {
        case null
        case integer(Int64)
        case real(Double)
        case text(String)

        var string: String {
            switch self {
            case .null: return ""
            case .integer(let i): return String(i)
            case .real(let d): return String(d)
            case .text(let s): return s
            }
        }

        var double: Double {
            switch self {
            case .null: return 0
            case .integer(let i): return Double(i)
            case .real(let d): return d
            case .text(let s): return Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0
            }
        }

        var int: Int {
            switch self {
            case .null: return 0
            case .integer(let i): return Int(i)
            case .real(let d): return Int(d)
            case .text(let s): return Int(s) ?? 0
            }
        }

        var bool: Bool { int != 0 }
    }

    typealias Row = [String: Value]

    private var handle: OpaquePointer?
    let url: URL
    let readOnly: Bool

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL, readOnly: Bool = false, create: Bool = false) throws {
        self.url = url
        self.readOnly = readOnly
        var flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE
        if create { flags |= SQLITE_OPEN_CREATE }
        if sqlite3_open_v2(url.path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? String(localized: "inconnue")
            sqlite3_close(handle)
            handle = nil
            throw SQLiteError.open(msg)
        }
        sqlite3_busy_timeout(handle, 2000)
        if !readOnly {
            // Stay on the legacy rollback journal so REALbasic's SQLite can always read the file.
            try? execute("PRAGMA journal_mode = DELETE")
        }
    }

    deinit {
        sqlite3_close(handle)
    }

    private var errorMessage: String {
        handle.map { String(cString: sqlite3_errmsg($0)) } ?? String(localized: "base fermée")
    }

    private func prepare(_ sql: String, _ params: [Value]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepare(errorMessage, sql: sql)
        }
        for (index, param) in params.enumerated() {
            let i = Int32(index + 1)
            switch param {
            case .null: sqlite3_bind_null(stmt, i)
            case .integer(let v): sqlite3_bind_int64(stmt, i, v)
            case .real(let v): sqlite3_bind_double(stmt, i, v)
            case .text(let v): sqlite3_bind_text(stmt, i, v, -1, Self.transient)
            }
        }
        return stmt
    }

    /// Runs a statement that returns no rows.
    func execute(_ sql: String, _ params: [Value] = []) throws {
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw SQLiteError.step(errorMessage, sql: sql)
        }
    }

    /// Runs a query and returns every row, keyed by lower-cased column name.
    func query(_ sql: String, _ params: [Value] = []) throws -> [Row] {
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        var rows: [Row] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw SQLiteError.step(errorMessage, sql: sql) }
            var row: Row = [:]
            for c in 0..<sqlite3_column_count(stmt) {
                let name = String(cString: sqlite3_column_name(stmt, c)).lowercased()
                switch sqlite3_column_type(stmt, c) {
                case SQLITE_INTEGER: row[name] = .integer(sqlite3_column_int64(stmt, c))
                case SQLITE_FLOAT: row[name] = .real(sqlite3_column_double(stmt, c))
                case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(stmt, c)))
                case SQLITE_BLOB:
                    let n = Int(sqlite3_column_bytes(stmt, c))
                    if let p = sqlite3_column_blob(stmt, c) {
                        let data = Data(bytes: p, count: n)
                        row[name] = .text(String(decoding: data, as: UTF8.self))
                    } else {
                        row[name] = .null
                    }
                default: row[name] = .null
                }
            }
            rows.append(row)
        }
        return rows
    }

    var lastInsertRowID: Int64 { sqlite3_last_insert_rowid(handle) }

    func tableExists(_ name: String) -> Bool {
        (try? query("SELECT name FROM sqlite_master WHERE type='table' AND name=?", [.text(name)]).isEmpty == false) ?? false
    }

    /// Runs `body` inside a transaction, rolling back on error.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}
