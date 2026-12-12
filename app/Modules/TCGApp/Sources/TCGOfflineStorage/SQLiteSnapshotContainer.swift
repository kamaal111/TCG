import Foundation
import SQLite3
import TCGCache

package struct SQLiteSnapshotContainer: CacheContainer, Sendable {
    package enum Failure: Error {
        case database
    }

    private let database: URL
    private let files = FileCacheContainer.protectedFiles(excludesFromBackup: true)

    package init(database: URL) {
        self.database = database
    }

    package func read(_ key: Int32) throws -> Data? {
        guard files.contains(database) else { return nil }
        return try withStatement("SELECT payload FROM snapshots WHERE slot = ?") { statement in
            try Self.bind(key, at: 1, to: statement)
            switch sqlite3_step(statement) {
            case SQLITE_DONE:
                return nil
            case SQLITE_ROW:
                guard sqlite3_column_type(statement, 0) == SQLITE_BLOB else { throw Failure.database }
                let count = Int(sqlite3_column_bytes(statement, 0))
                guard count > 0 else { return Data() }
                guard let bytes = sqlite3_column_blob(statement, 0) else { throw Failure.database }
                return Data(bytes: bytes, count: count)
            default:
                throw Failure.database
            }
        }
    }

    package func write(_ data: Data, for key: Int32) throws {
        guard let count = Int32(exactly: data.count) else { throw Failure.database }
        try withStatement("INSERT OR REPLACE INTO snapshots (slot, payload) VALUES (?, ?)") { statement in
            try Self.bind(key, at: 1, to: statement)
            let result = data.withUnsafeBytes { bytes in
                guard let address = bytes.baseAddress, count > 0 else {
                    return sqlite3_bind_zeroblob(statement, 2, 0)
                }
                let copyBytes = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                return sqlite3_bind_blob(statement, 2, address, count, copyBytes)
            }
            guard result == SQLITE_OK, sqlite3_step(statement) == SQLITE_DONE else { throw Failure.database }
        }
    }

    package func remove(_ key: Int32) throws {
        guard files.contains(database) else { return }
        try withStatement("DELETE FROM snapshots WHERE slot = ?") { statement in
            try Self.bind(key, at: 1, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else { throw Failure.database }
        }
    }

    private static func bind(_ key: Int32, at index: Int32, to statement: OpaquePointer) throws {
        guard sqlite3_bind_int(statement, index, key) == SQLITE_OK else { throw Failure.database }
    }

    private func withStatement<Value>(_ sql: String, perform: (OpaquePointer) throws -> Value) throws -> Value {
        let directory = database.deletingLastPathComponent()
        try files.prepareDirectory(directory)
        #if os(iOS)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: directory.path
            )
        #endif

        var connection: OpaquePointer?
        let opened = sqlite3_open(database.path, &connection)
        defer { sqlite3_close(connection) }
        guard opened == SQLITE_OK, let connection,
            sqlite3_exec(
                connection,
                """
                PRAGMA secure_delete = ON;
                CREATE TABLE IF NOT EXISTS snapshots (slot INTEGER PRIMARY KEY, payload BLOB NOT NULL);
                """,
                nil,
                nil,
                nil
            ) == SQLITE_OK
        else { throw Failure.database }

        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK, let statement else { throw Failure.database }
        return try perform(statement)
    }
}
