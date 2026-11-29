import Foundation
import Testing
import GRDB
@testable import ClipCore

@Suite(.serialized)
final class ClipQueryTests {
    @Test
    func testStrictPartitionAcrossSearchPagingAndBulkPin() throws {
        let db = try DatabaseManager(inMemory: true)
        let a = try db.recordClip(content: "searchable alpha")
        let b = try db.recordClip(content: "searchable beta")
        try db.setPinned(ids: [a.id!], pinned: true)
        #expect((try db.listClips(ClipQuery()).map(\.id)) == ([b.id]))
        #expect((try db.listClips(ClipQuery(pinned: true, search: "searchable")).map(\.id)) == ([a.id]))
        #expect((try db.queryClips(searchQuery: "searchable").map(\.id)) == ([b.id]))
        let time = try db.fetchClip(id: a.id!)!.updatedAt
        try db.setPinned(ids: [a.id!], pinned: false)
        #expect((try db.fetchClip(id: a.id!)!.updatedAt) == (time))
        #expect((try db.listClips(ClipQuery()).count) == (2))
    }
    @Test
    func testExactUTF8SizeTypesAndIntersectedSelectors() throws {
        let db = try DatabaseManager(inMemory: true)
        let unicode = "  hello 🦊\n"
        let text = try db.recordClip(content: unicode)
        #expect((text.byteSize) == (Int64(unicode.utf8.count)))
        #expect((text.content) == (unicode))
        let image = try db.recordClip(content: "image", formatType: "image", rtfData: Data(repeating: 3, count: 9000))
        let link = try db.recordClip(content: "https://example.com")
        #expect((link.formatType) == ("link"))
        #expect((try db.recordClip(content: "#f0a").formatType) == ("color"))
        #expect((try db.listClips(ClipQuery(type: .image, minimumBytes: 1000, maximumBytes: 10_000)).map(\.id)) == ([image.id]))
        #expect((try db.selectClips(ClipQuery(type: .image), largerThan: 5000)) == ([image.id!: 9000]))
        #expect((try db.selectClips(ClipQuery(type: .text), largerThan: 5000).count) == (0))
        #expect((try db.selectClips(ClipQuery(), largest: 1).keys.first) == (image.id))
        #expect((ClipType.classify("func test() {\n return 1\n}")) == (.code))
    }
    @Test
    func testFileSizeAndEqualSizedImagesDoNotCollide() throws {
        let db = try DatabaseManager(inMemory: true)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(repeating: 0, count: 142).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect((try db.recordClip(content: "file", fileURL: file.absoluteString).byteSize) == (142))
        let a = try db.recordClip(content: "Image (100 B)", formatType: "image", rtfData: Data(repeating: 1, count: 100))
        let b = try db.recordClip(content: "Image (100 B)", formatType: "image", rtfData: Data(repeating: 2, count: 100))
        #expect((a.id) != (b.id))
    }
    @Test
    func testAggregateAndLargeBatches() throws {
        let db = try DatabaseManager(inMemory: true)
        var settings = try db.fetchSettings(); settings.maxHistory = 0; try db.updateSettings(settings)
        var ids = Set<Int64>()
        for i in 0..<850 { ids.insert(try db.recordClip(content: "clip \(i)").id!) }
        try db.setPinned(ids: ids, pinned: true)
        let groups = try db.clipAggregates()
        #expect((groups.count) == (1))
        #expect((groups.first?.count) == (850))
        #expect((groups.first?.pinned) == (true))
        #expect((try db.listClips(ClipQuery()).count) == (0))
        let total = groups.reduce(Int64(0)) { $0 + $1.bytes }
        #expect((try db.deleteClips(ids: ids)) == (total))
        #expect((try db.clipAggregates().count) == (0))
    }
    @Test
    func testPrunePreservesPinsAndAppliesType() throws {
        let db = try DatabaseManager(inMemory: true)
        let pinned = try db.recordClip(content: "pinned", byteSize: 1000)
        try db.setPinned(ids: [pinned.id!], pinned: true)
        _ = try db.recordClip(content: "https://example.com", byteSize: 1000)
        let text = try db.recordClip(content: "plain text", byteSize: 1000)
        #expect((try db.pruneClips(largerThan: 999, type: .link)) == (1))
        #expect((try db.fetchClip(id: pinned.id!)) != nil)
        #expect((try db.fetchClip(id: text.id!)) != nil)
    }
    @Test
    func testConstantSQLStatementCounts() throws {
        let db = try DatabaseManager(inMemory: true)
        var settings = try db.fetchSettings(); settings.maxHistory = 0; try db.updateSettings(settings)
        var ids = Set<Int64>()
        for i in 0..<850 { ids.insert(try db.recordClip(content: "counted \(i)").id!) }
        var statements: [String] = []
        db.dbWriter.writeWithoutTransaction { connection in
            connection.trace { event in
                if case .statement(let statement) = event { statements.append(statement.sql) }
            }
        }
        _ = try db.clipAggregates()
        let aggregates = statements.filter { $0.hasPrefix("SELECT") }
        #expect(aggregates.count == 1)
        #expect(aggregates[0].contains("GROUP BY isPinned, formatType"))
        statements = []
        _ = try db.listClips(ClipQuery(), limit: 50)
        #expect(statements.filter { $0.hasPrefix("SELECT") }.count == 1)
        statements = []
        try db.setPinned(ids: ids, pinned: true)
        #expect(statements.filter { $0.hasPrefix("UPDATE clip_items") }.count == 3)
        statements = []
        _ = try db.deleteClips(ids: ids)
        let deletes = statements.filter { $0.hasPrefix("DELETE FROM clip_items WHERE") }
        #expect(deletes.count == 3)
        #expect(deletes.allSatisfy { $0.contains(" IN (") })
        db.dbWriter.writeWithoutTransaction { $0.trace(options: []) }
    }
    @Test
    func testMigratesExistingHistoryWithoutLosingPinsOrRichData() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v8_recent_first_keyset")
        let now = Date()
        try queue.write { db in
            try db.execute(sql: "INSERT INTO clip_items(content, contentHash, charCount, lineCount, isPinned, formatType, rtfData, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", arguments: ["https://example.com", "legacy", 19, 1, true, "html", Data("rich".utf8), now, now])
        }
        try Migrations.migrator.migrate(queue)
        try queue.read { db in
            let clip = try ClipItem.fetchOne(db)!
            #expect(clip.isPinned)
            #expect(clip.byteSize == Int64("https://example.com".utf8.count))
            #expect(clip.formatType == "link")
            #expect(clip.rtfData == Data("rich".utf8))
            #expect(try AppSettings.fetchOne(db)!.showInMenuBar)
        }
    }

}
