import Foundation
import GRDB

/// Every scanned photo, stored in SQLite so a scan can cover the whole library, resume after
/// the app is closed, and skip photos it has already analysed.
///
/// Each row holds the shot as JSON without its feature print, and the print as a separate
/// blob. The edit date is stored as a number, not a GRDB date, because GRDB dates keep only
/// milliseconds and a shot is reused only when the edit date matches Photos exactly.
final class ScanDatabase: Sendable {
    private let queue: DatabaseQueue

    /// Opens or creates the database file.
    convenience init(url: URL) throws {
        try self.init(queue: DatabaseQueue(path: url.path))
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
    }

    /// An empty database in memory, for tests.
    static func inMemory() throws -> ScanDatabase {
        try ScanDatabase(queue: DatabaseQueue())
    }

    private init(queue: DatabaseQueue) throws {
        self.queue = queue
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(
                sql: """
                    CREATE TABLE shot (
                        id TEXT PRIMARY KEY NOT NULL,
                        modified REAL,
                        body BLOB NOT NULL,
                        print BLOB
                    )
                    """)
        }
        try migrator.migrate(queue)
    }

    var count: Int {
        (try? queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM shot") ?? 0 }) ?? 0
    }

    /// The edit date of every stored shot, so a scan can skip photos that have not changed.
    func editDates() throws -> [String: Double?] {
        try queue.read { db in
            var result: [String: Double?] = [:]
            let rows = try Row.fetchCursor(db, sql: "SELECT id, modified FROM shot")
            while let row = try rows.next() {
                result[row["id"] as String] = .some(row["modified"] as Double?)
            }
            return result
        }
    }

    /// Inserts or replaces shots in one transaction. A scan calls this every few dozen photos,
    /// which is also its checkpoint.
    func save(_ shots: [Shot]) throws {
        guard !shots.isEmpty else { return }
        let encoder = JSONEncoder()
        let rows = try shots.map { shot in
            (
                shot.id, shot.modified?.timeIntervalSinceReferenceDate, try encoder.encode(shot.withoutPrint),
                shot.features?.printData
            )
        }
        try queue.write { db in
            for (id, modified, body, print) in rows {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO shot (id, modified, body, print) VALUES (?, ?, ?, ?)",
                    arguments: [id, modified, body, print])
            }
        }
    }

    /// Removes shots whose photos are gone or no longer accessible.
    func remove(except kept: Set<String>) throws {
        try queue.write { db in
            let stored = try String.fetchAll(db, sql: "SELECT id FROM shot")
            for id in stored where !kept.contains(id) {
                try db.execute(sql: "DELETE FROM shot WHERE id = ?", arguments: [id])
            }
        }
    }

    /// Removes deleted photos.
    func remove(ids: Set<String>) throws {
        guard !ids.isEmpty else { return }
        try queue.write { db in
            for id in ids { try db.execute(sql: "DELETE FROM shot WHERE id = ?", arguments: [id]) }
        }
    }

    func removeAll() throws {
        try queue.write { try $0.execute(sql: "DELETE FROM shot") }
    }

    func allShots() throws -> [Shot] {
        let decoder = JSONDecoder()
        return try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT body, print FROM shot").map { row in
                var shot = try decoder.decode(Shot.self, from: row["body"] as Data)
                if let print = row["print"] as Data? {
                    var features = shot.features ?? ShotFeatures()
                    features.printData = print
                    shot.features = features
                }
                return shot
            }
        }
    }
}

extension Shot {
    /// The shot without its feature print, for places that only need the review details.
    var withoutPrint: Shot {
        var copy = self
        copy.features?.printData = nil
        return copy
    }
}
