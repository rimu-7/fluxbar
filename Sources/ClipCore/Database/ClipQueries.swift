import Foundation
import GRDB

extension DatabaseManager {
    private static let summaryColumns = """
        c.id, coalesce(c.previewText, substr(c.content, 1, 150)) AS previewText,
        c.formatType, c.sourceAppBundleId, c.sourceAppName, c.isPinned, c.copyCount,
        c.charCount, c.lineCount, c.createdAt, c.updatedAt, c.thumbnailFilename, c.fileURL, c.byte_size
        """

    private static func predicate(_ query: ClipQuery) -> (String, [DatabaseValue]) {
        var sql = "c.isPinned = ?"
        var args: [DatabaseValue] = [query.pinned.databaseValue]
        if let type = query.type { sql += " AND c.formatType = ?"; args.append(type.rawValue.databaseValue) }
        if let min = query.minimumBytes { sql += " AND c.byte_size >= ?"; args.append(min.databaseValue) }
        if let max = query.maximumBytes { sql += " AND c.byte_size < ?"; args.append(max.databaseValue) }
        let search = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !search.isEmpty {
            sql += " AND c.id IN (SELECT rowid FROM clip_items_fts WHERE clip_items_fts MATCH ?)"
            args.append(sanitizeFTS5Query(search).databaseValue)
        }
        return (sql, args)
    }

    public func listClips(_ query: ClipQuery, after: ClipListSummary? = nil, limit: Int = 50) throws -> [ClipListSummary] {
        let (predicate, values) = Self.predicate(query)
        return try dbWriter.read { db in
            var sql = "SELECT \(Self.summaryColumns) FROM clip_items c WHERE \(predicate)"
            var args = values
            if let after, let id = after.id {
                sql += " AND (c.updatedAt, c.id) < (?, ?)"
                args += [after.updatedAt.databaseValue, id.databaseValue]
            }
            sql += " ORDER BY c.updatedAt DESC, c.id DESC LIMIT ?"
            args.append(max(1, min(limit, 10_000)).databaseValue)
            return try ClipListSummary.fetchAll(db, sql: sql, arguments: StatementArguments(args))
        }
    }

    /// Exactly one aggregate statement for tabs, type pills and logical storage totals.
    public func clipAggregates() throws -> [ClipAggregate] {
        try dbWriter.read { db in
            try Row.fetchAll(db, sql: "SELECT isPinned, formatType, COUNT(*) AS count, SUM(byte_size) AS bytes FROM clip_items GROUP BY isPinned, formatType").map {
                ClipAggregate(pinned: $0["isPinned"], type: $0["formatType"], count: $0["count"], bytes: $0["bytes"])
            }
        }
    }

    /// Returns lightweight selection metadata in one statement, including rows outside the loaded page.
    public func selectClips(_ query: ClipQuery, largerThan: Int64? = nil, largest: Int? = nil) throws -> [Int64: Int64] {
        let (predicate, values) = Self.predicate(query)
        return try dbWriter.read { db in
            var sql = "SELECT c.id, c.byte_size FROM clip_items c WHERE \(predicate)"
            var args = values
            if let largerThan { sql += " AND c.byte_size > ?"; args.append(largerThan.databaseValue) }
            sql += " ORDER BY c.byte_size DESC, c.id DESC"
            if let largest { sql += " LIMIT ?"; args.append(max(0, largest).databaseValue) }
            return Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args)).map { ($0["id"] as Int64, $0["byte_size"] as Int64) })
        }
    }

    /// Chunking stays below SQLite's variable limit; all chunks share one transaction.
    public func setPinned(ids: Set<Int64>, pinned: Bool) throws {
        try dbWriter.write { db in
            let values = Array(ids)
            for start in stride(from: 0, to: values.count, by: 400) {
                let batch = Array(values[start..<min(start + 400, values.count)])
                try db.execute(sql: "UPDATE clip_items SET isPinned = ? WHERE id IN (\(batch.map { _ in "?" }.joined(separator: ",")))", arguments: StatementArguments([pinned.databaseValue] + batch.map(\.databaseValue)))
            }
        }
    }

    @discardableResult
    public func deleteClips(ids: Set<Int64>) throws -> Int64 {
        let freed: Int64 = try dbWriter.write { db in
            var bytes: Int64 = 0
            let values = Array(ids)
            for start in stride(from: 0, to: values.count, by: 400) {
                let batch = Array(values[start..<min(start + 400, values.count)])
                let slots = batch.map { _ in "?" }.joined(separator: ",")
                let args = StatementArguments(batch)
                bytes += try Int64.fetchOne(db, sql: "SELECT coalesce(SUM(byte_size), 0) FROM clip_items WHERE id IN (\(slots))", arguments: args) ?? 0
                try db.execute(sql: "DELETE FROM clip_items WHERE id IN (\(slots))", arguments: args)
            }
            return bytes
        }
        if freed >= 5_000_000 {
            try dbWriter.writeWithoutTransaction { db in
                try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
                try db.execute(sql: "VACUUM")
            }
        }
        sweepOrphanedFiles()
        return freed
    }

    @discardableResult
    public func pruneClips(largerThan: Int64, type: ClipType? = nil) throws -> Int {
        let ids = try selectClips(ClipQuery(type: type), largerThan: largerThan)
        try deleteClips(ids: Set(ids.keys))
        return ids.count
    }
}
