import Foundation
import SQLite3

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Cơ sở dữ liệu SQLite3 thuần (không phụ thuộc thư viện ngoài) lưu cache SHA-256 và trạng thái sao lưu.
actor SyncDatabase {
    static let shared = SyncDatabase()

    private var db: OpaquePointer?

    init() {
        let url = Self.resolveDatabaseURL()
        var handle: OpaquePointer?
        if sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            self.db = handle
            Self.createSchema(db: handle)
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private static func resolveDatabaseURL() -> URL {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroupId) {
            return groupURL.appendingPathComponent("mit_sync.sqlite")
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("mit_sync.sqlite")
    }

    private static func createSchema(db: OpaquePointer?) {
        let sql = """
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS synced_media (
            asset_id TEXT PRIMARY KEY NOT NULL,
            source_type TEXT NOT NULL DEFAULT 'photos',
            bucket_id TEXT NOT NULL,
            bucket_name TEXT NOT NULL,
            file_name TEXT NOT NULL,
            mime_type TEXT NOT NULL,
            size_bytes INTEGER NOT NULL DEFAULT 0,
            taken_ms INTEGER NOT NULL DEFAULT 0,
            sha256 TEXT NOT NULL DEFAULT '',
            status TEXT NOT NULL DEFAULT 'PENDING',
            last_error TEXT NOT NULL DEFAULT '',
            updated_at INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS idx_synced_media_sha256 ON synced_media(sha256);
        CREATE INDEX IF NOT EXISTS idx_synced_media_status ON synced_media(status);
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    func fetchAll() -> [SyncedMediaRecord] {
        guard let db else { return [] }
        let sql = """
        SELECT asset_id, source_type, bucket_id, bucket_name, file_name, mime_type,
               size_bytes, taken_ms, sha256, status, last_error, updated_at
        FROM synced_media
        ORDER BY taken_ms DESC
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var rows: [SyncedMediaRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let assetId = Self.columnText(stmt, 0)
            let sourceType = Self.columnText(stmt, 1)
            let bucketId = Self.columnText(stmt, 2)
            let bucketName = Self.columnText(stmt, 3)
            let fileName = Self.columnText(stmt, 4)
            let mimeType = Self.columnText(stmt, 5)
            let sizeBytes = sqlite3_column_int64(stmt, 6)
            let takenMillis = sqlite3_column_int64(stmt, 7)
            let sha256 = Self.columnText(stmt, 8)
            let statusRaw = Self.columnText(stmt, 9)
            let lastError = Self.columnText(stmt, 10)
            let updatedAt = sqlite3_column_int64(stmt, 11)
            rows.append(
                SyncedMediaRecord(
                    assetId: assetId,
                    sourceType: sourceType,
                    bucketId: bucketId,
                    bucketName: bucketName,
                    fileName: fileName,
                    mimeType: mimeType,
                    sizeBytes: sizeBytes,
                    takenMillis: takenMillis,
                    sha256: sha256,
                    status: SyncStatus(rawValue: statusRaw) ?? .pending,
                    lastError: lastError,
                    updatedAt: updatedAt
                )
            )
        }
        return rows
    }

    func fetchStatusMap() -> [String: SyncStatus] {
        guard let db else { return [:] }
        let sql = "SELECT asset_id, status FROM synced_media"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }

        var map: [String: SyncStatus] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = Self.columnText(stmt, 0)
            let raw = Self.columnText(stmt, 1)
            map[id] = SyncStatus(rawValue: raw) ?? .pending
        }
        return map
    }

    func upsertBatch(_ items: [SyncedMediaRecord]) {
        guard let db, !items.isEmpty else { return }
        sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION", nil, nil, nil)
        let sql = """
        INSERT INTO synced_media (
            asset_id, source_type, bucket_id, bucket_name, file_name, mime_type,
            size_bytes, taken_ms, sha256, status, last_error, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(asset_id) DO UPDATE SET
            source_type = excluded.source_type,
            bucket_id = excluded.bucket_id,
            bucket_name = excluded.bucket_name,
            file_name = excluded.file_name,
            mime_type = excluded.mime_type,
            size_bytes = excluded.size_bytes,
            taken_ms = excluded.taken_ms,
            sha256 = CASE WHEN excluded.sha256 != '' THEN excluded.sha256 ELSE synced_media.sha256 END,
            status = excluded.status,
            last_error = excluded.last_error,
            updated_at = excluded.updated_at
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            for item in items {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                Self.bindText(stmt, 1, item.assetId)
                Self.bindText(stmt, 2, item.sourceType)
                Self.bindText(stmt, 3, item.bucketId)
                Self.bindText(stmt, 4, item.bucketName)
                Self.bindText(stmt, 5, item.fileName)
                Self.bindText(stmt, 6, item.mimeType)
                sqlite3_bind_int64(stmt, 7, item.sizeBytes)
                sqlite3_bind_int64(stmt, 8, item.takenMillis)
                Self.bindText(stmt, 9, item.sha256)
                Self.bindText(stmt, 10, item.status.rawValue)
                Self.bindText(stmt, 11, item.lastError)
                sqlite3_bind_int64(stmt, 12, item.updatedAt)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        sqlite3_exec(db, "COMMIT", nil, nil, nil)
    }

    func updateHash(assetId: String, sha256: String) {
        guard let db else { return }
        let sql = "UPDATE synced_media SET sha256 = ?, updated_at = ? WHERE asset_id = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, 1, sha256)
        sqlite3_bind_int64(stmt, 2, Self.nowMillis())
        Self.bindText(stmt, 3, assetId)
        sqlite3_step(stmt)
    }

    func updateStatus(assetId: String, status: SyncStatus, error: String = "") {
        guard let db else { return }
        let sql = "UPDATE synced_media SET status = ?, last_error = ?, updated_at = ? WHERE asset_id = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, 1, status.rawValue)
        Self.bindText(stmt, 2, error)
        sqlite3_bind_int64(stmt, 3, Self.nowMillis())
        Self.bindText(stmt, 4, assetId)
        sqlite3_step(stmt)
    }

    func markSyncedByHashes(_ hashes: Set<String>) {
        guard let db, !hashes.isEmpty else { return }
        sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION", nil, nil, nil)
        let sql = "UPDATE synced_media SET status = 'SYNCED', last_error = '', updated_at = ? WHERE sha256 = ?"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            let now = Self.nowMillis()
            for sha in hashes {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                sqlite3_bind_int64(stmt, 1, now)
                Self.bindText(stmt, 2, sha.lowercased())
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        sqlite3_exec(db, "COMMIT", nil, nil, nil)
    }

    func clearAll() {
        guard let db else { return }
        sqlite3_exec(db, "DELETE FROM synced_media", nil, nil, nil)
    }

    private static func nowMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private static func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT_DESTRUCTOR)
    }

    private static func columnText(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }
}
