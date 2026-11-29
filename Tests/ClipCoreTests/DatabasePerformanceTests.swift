import Foundation
import Testing
@testable import ClipCore
import GRDB

@Suite(.serialized)
final class DatabasePerformanceTests {
    var dbManager: DatabaseManager!

    init() throws {
        // Use an isolated in-memory database for speed and deterministic testing
        dbManager = try DatabaseManager(inMemory: true)
    }


    // MARK: - Test 1: Atomic Upsert Deduplication

    @Test
    func testAtomicUpsertDeduplication() throws {
        let content = "Hello World! This is a test clipboard content."
        let sourceApp = "Safari"

        // First copy
        let firstItem = try dbManager.recordClip(
            content: content,
            sourceAppBundleId: "com.apple.Safari",
            sourceAppName: sourceApp
        )
        #expect((firstItem.id) != nil)
        #expect((firstItem.copyCount) == (1))
        #expect((firstItem.content) == (content))

        // Wait a slight fraction to ensure distinct timestamp
        Thread.sleep(forTimeInterval: 0.05)

        // Second duplicate copy of identical content
        let secondItem = try dbManager.recordClip(
            content: content,
            sourceAppBundleId: "com.apple.Safari",
            sourceAppName: sourceApp
        )

        // Verifications:
        // 1. Same primary key ID
        #expect((secondItem.id) == (firstItem.id), Comment(rawValue: "Upsert should maintain identical primary key ID"))
        // 2. copyCount bumped to 2
        #expect((secondItem.copyCount) == (2), Comment(rawValue: "copyCount should increment on duplicate copy"))
        // 3. updatedAt updated to newer timestamp
        #expect((secondItem.updatedAt) >= (firstItem.updatedAt))

        // 4. Exact total row count in database must remain 1 (Zero duplicate rows)
        let allClips = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((allClips.count) == (1), Comment(rawValue: "There must only be 1 row in clip_items after duplicate copies"))

        // 5. Copy same text with leading/trailing whitespace & newlines (e.g. browser selection)
        let thirdItem = try dbManager.recordClip(content: "\n\n\(content)  \n")
        #expect((thirdItem.id) == (firstItem.id), Comment(rawValue: "Upsert should deduplicate whitespace/newline variations"))
        #expect((thirdItem.copyCount) == (3))
        #expect((try dbManager.queryClips(searchQuery: "", limit: 100).count) == (1))
    }

    // MARK: - Test 2: Native SQLite Prune Trigger

    @Test
    func testPruningTriggerPreservesPinnedAndEnforcesMaxHistory() throws {
        // Set maxHistory to 3 in app_settings
        var settings = try dbManager.fetchSettings()
        settings.maxHistory = 3
        try dbManager.updateSettings(settings)

        // Insert Item 1 (Unpinned)
        let item1 = try dbManager.recordClip(content: "Clip 1 (unpinned)")
        Thread.sleep(forTimeInterval: 0.02)

        // Insert Item 2 (Pinned)
        let item2 = try dbManager.recordClip(content: "Clip 2 (pinned)")
        try dbManager.togglePin(id: item2.id!)
        Thread.sleep(forTimeInterval: 0.02)

        // Insert Item 3 (Unpinned)
        _ = try dbManager.recordClip(content: "Clip 3 (unpinned)")
        Thread.sleep(forTimeInterval: 0.02)

        // Insert Item 4 (Unpinned) -> Now we have 3 unpinned items (1, 3, 4) + 1 pinned (2)
        _ = try dbManager.recordClip(content: "Clip 4 (unpinned)")
        Thread.sleep(forTimeInterval: 0.02)

        // At this point: exactly 3 unpinned items exist (maxHistory = 3). Total = 4.
        var clips = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((clips.count) == (3))

        // Now insert Item 5 (Unpinned) -> Trigger should prune the oldest unpinned item (Clip 1)
        _ = try dbManager.recordClip(content: "Clip 5 (unpinned)")

        clips = try dbManager.queryClips(searchQuery: "", limit: 100)

        // Verifications:
        // 1. Total clips should be 4 (3 unpinned + 1 pinned)
        #expect((clips.count) == (3), Comment(rawValue: "Recent contains only the 3 unpinned items"))

        // 2. The oldest unpinned item (Clip 1) must be deleted
        let clipIds = clips.compactMap(\.id)
        #expect(!(clipIds.contains(item1.id!)), Comment(rawValue: "Oldest unpinned clip should have been pruned by SQLite trigger"))

        // 3. Pinned item (Clip 2) MUST be preserved even though it is older
        #expect((try dbManager.fetchClip(id: item2.id!)) != nil, Comment(rawValue: "Pinned clip must NOT be pruned by SQLite trigger"))
    }

    // MARK: - Test 3: SQLite FTS5 Full-Text Search

    @Test
    func testFTS5FullTextSearch() throws {
        try dbManager.recordClip(content: "The quick brown fox jumps over the lazy dog", sourceAppName: "Safari")
        try dbManager.recordClip(content: "Swift Package Manager and zero N+1 database architecture", sourceAppName: "Xcode")
        try dbManager.recordClip(content: "SQLite FTS5 virtual table with sub-millisecond query execution", sourceAppName: "Terminal")

        // Match keyword 'fox'
        let foxMatches = try dbManager.queryClips(searchQuery: "fox")
        #expect((foxMatches.count) == (1))
        #expect(foxMatches.first?.content.contains("fox") == true)

        // Match keyword 'architecture'
        let archMatches = try dbManager.queryClips(searchQuery: "architecture")
        #expect((archMatches.count) == (1))
        #expect(archMatches.first?.content.contains("architecture") == true)

        // Match sourceAppName 'Terminal'
        let termMatches = try dbManager.queryClips(searchQuery: "Terminal")
        #expect((termMatches.count) == (1))
        #expect((termMatches.first?.sourceAppName) == ("Terminal"))

        // Match prefix token 'execut' -> should match 'execution'
        let prefixMatches = try dbManager.queryClips(searchQuery: "execut")
        #expect((prefixMatches.count) == (1))

        // Match non-existent word
        let noMatches = try dbManager.queryClips(searchQuery: "nonexistentkeywordxyz")
        #expect((noMatches.count) == (0))
    }

    // MARK: - Test 4: Delete Clip & Clear Unpinned

    @Test
    func testDeleteAndClearUnpinned() throws {
        let clip1 = try dbManager.recordClip(content: "To be pinned")
        try dbManager.togglePin(id: clip1.id!)

        _ = try dbManager.recordClip(content: "To be cleared")
        let clip3 = try dbManager.recordClip(content: "To be deleted")

        // Delete clip 3
        try dbManager.deleteClip(id: clip3.id!)
        var remaining = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((remaining.count) == (1))
        #expect(!(remaining.contains(where: { $0.id == clip3.id })))

        // Clear unpinned -> only pinned clip 1 should remain
        try dbManager.clearUnpinned()
        remaining = try dbManager.queryClips(searchQuery: "", limit: 100, pinnedOnly: true)
        #expect((remaining.count) == (1))
        #expect((remaining.first?.id) == (clip1.id))
    }

    // MARK: - Test 5: Rich Formatting & Format Preservation

    @Test
    func testRichFormatsAndFormatPreservation() throws {
        let rtfSample = Data("{\\rtf1\\ansi\\b Rich Document Text\\b0}".utf8)
        let htmlSample = "<strong>Rich Document Text</strong>"

        let docClip = try dbManager.recordClip(
            content: "Rich Document Text",
            sourceAppName: "Microsoft Word",
            formatType: "doc",
            rtfData: rtfSample,
            htmlContent: htmlSample
        )

        #expect((docClip.formatType) == ("text"))
        #expect((docClip.rtfData) == (rtfSample))
        #expect((docClip.htmlContent) == (htmlSample))
        #expect(docClip.isDocument)

        let codeClip = try dbManager.recordClip(
            content: "func calculateTotal() -> Int {\n    return 42\n}",
            sourceAppName: "Xcode",
            formatType: "code"
        )
        #expect((codeClip.formatType) == ("code"))
        #expect(codeClip.isCodeSnippet)
    }

    // MARK: - Test 6: Delete All Clips (Fresh Start)

    @Test
    func testDeleteAllClips() throws {
        _ = try dbManager.recordClip(content: "Clip A")
        let clipB = try dbManager.recordClip(content: "Clip B")
        try dbManager.togglePin(id: clipB.id!)

        var clips = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((clips.count) == (1))

        // Delete all clips wipes both pinned and unpinned
        try dbManager.deleteAllClips()
        clips = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((clips.count) == (0))
    }

    // MARK: - Test 7: Retention Days & Unlimited Capacity Cleanup

    @Test
    func testRetentionDaysAgePruningAndUnlimitedHistory() throws {
        // Initially set retention to 0 (Never), maxHistory to 0 (Unlimited)
        var settings = try dbManager.fetchSettings()
        settings.retentionDays = 0
        settings.maxHistory = 0
        try dbManager.updateSettings(settings)

        // Insert fresh clip
        let freshClip = try dbManager.recordClip(content: "Fresh clip from today")

        // Insert pinned clip
        let pinnedClip = try dbManager.recordClip(content: "Pinned old clip")
        try dbManager.togglePin(id: pinnedClip.id!)

        // Insert old unpinned clip (10 days old) while retention is 0
        let tenDaysAgo = Calendar.current.date(byAdding: .day, value: -10, to: Date())!
        try dbManager.dbWriter.write { db in
            try db.execute(
                sql: "INSERT INTO clip_items (content, contentHash, charCount, lineCount, isPinned, createdAt, updatedAt) VALUES (?, ?, ?, ?, 0, ?, ?);",
                arguments: ["Old clip", "oldhash123", 8, 1, tenDaysAgo, tenDaysAgo]
            )
        }

        // 1. Verify all 3 exist initially
        var clips = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((clips.count) == (2))

        // 2. Enable 7-day retention and run performCleanup()
        settings.retentionDays = 7
        try dbManager.updateSettings(settings)

        let deleted = try dbManager.performCleanup()
        #expect((deleted) == (1), Comment(rawValue: "Only the 10-day old unpinned clip should be pruned"))

        // Fresh clip and pinned clip must remain
        clips = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((clips.count) == (1))
        let remainingIds = clips.compactMap(\.id)
        #expect(remainingIds.contains(freshClip.id!))
        #expect((try dbManager.fetchClip(id: pinnedClip.id!)) != nil)

        // 3. Test that inserting an old clip while retentionDays=7 is immediately pruned by SQLite trigger
        try dbManager.dbWriter.write { db in
            try db.execute(
                sql: "INSERT INTO clip_items (content, contentHash, charCount, lineCount, isPinned, createdAt, updatedAt) VALUES (?, ?, ?, ?, 0, ?, ?);",
                arguments: ["Another old clip", "oldhash456", 16, 1, tenDaysAgo, tenDaysAgo]
            )
        }
        clips = try dbManager.queryClips(searchQuery: "", limit: 100)
        #expect((clips.count) == (1), Comment(rawValue: "Old clip should be pruned immediately by the SQLite trigger on insert"))
    }

    // MARK: - Test 8: CryptoKit AES-GCM Encryption & Decryption Roundtrip

    @Test
    func testCryptoKitAESGCMEncryptionAndKeychainKeyRoundtrip() throws {
        let manager = ClipEncryptionManager.shared
        let originalText = "Top-Secret-Database-Credential-Token-12345"
        let originalData = Data(originalText.utf8)

        // 1. Encrypt with AES-GCM
        let encrypted = try manager.encrypt(data: originalData)
        #expect(encrypted != originalData, Comment(rawValue: "Ciphertext must not match plaintext"))

        // 2. Decrypt with matching key
        let decrypted = try manager.decrypt(data: encrypted)
        #expect((decrypted) == (originalData), Comment(rawValue: "Decrypted data must match original plaintext"))
        #expect((String(data: decrypted, encoding: .utf8)) == (originalText))

        // 3. Tamper detection: corrupting one byte must fail authentication
        var corrupted = encrypted
        corrupted[corrupted.count / 2] ^= 0xFF
        var failed = false
        do {
            _ = try manager.decrypt(data: corrupted)
            failed = true
        } catch {
            // Expected authentication tag verification failure
        }
        #expect(!(failed), Comment(rawValue: "Tampered payload must fail GCM tag validation"))
    }

    // MARK: - Test 9: Externalized Blob Store with AES-GCM Encryption

    @Test
    func testClipBlobManagerExternalizationAndEncryption() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let blobManager = ClipBlobManager(customDirectoryURL: tempDir)

        // Generate synthetic payload > 100 KB
        let largeString = String(repeating: "A", count: 120 * 1024)
        let largeData = Data(largeString.utf8)

        // Store blob
        let ref = try blobManager.storeBlob(data: largeData)
        #expect(ref.hasPrefix("blob://"))

        // Verify disk file exists and is encrypted
        let hash = String(ref.dropFirst(7))
        let filePath = tempDir.appendingPathComponent("\(hash).bin")
        #expect(FileManager.default.fileExists(atPath: filePath.path))

        let rawDiskBytes = try Data(contentsOf: filePath)
        #expect(rawDiskBytes != largeData, Comment(rawValue: "Disk payload must be AES-GCM encrypted, not raw plaintext"))

        // Retrieve blob and verify transparent decryption
        let retrieved = blobManager.retrieveBlob(reference: ref)
        #expect((retrieved) == (largeData), Comment(rawValue: "Retrieved blob must match original data after decryption"))

        // Cleanup
        blobManager.deleteBlob(reference: ref)
        #expect(!(FileManager.default.fileExists(atPath: filePath.path)))
        try? FileManager.default.removeItem(at: tempDir)
    }

    // MARK: - Test 10: Zero Secret Leakage Concealed Types

    @Test
    func testConcealedTypeZeroSecretLeakageSanitizer() throws {
        let concealedTypes = PasteboardService.concealedPasteboardTypes.map(\.rawValue)
        #expect(concealedTypes.contains("org.nspasteboard.ConcealedType"))
        #expect(concealedTypes.contains("org.nspasteboard.TransientType"))
        #expect(concealedTypes.contains("org.nspasteboard.AutoGeneratedType"))
        #expect(concealedTypes.contains("com.agilebits.onepassword"))
        #expect(concealedTypes.contains("com.bitwarden.desktop"))
    }

    // MARK: - Test 11: Fetch Clip by ID and Hash

    @Test
    func testFetchClipByIdAndHash() throws {
        let item = try dbManager.recordClip(content: "Fetchable content item")
        #expect((item.id) != nil)

        let byId = try dbManager.fetchClip(id: item.id!)
        #expect((byId?.content) == ("Fetchable content item"))

        let byHash = try dbManager.fetchClip(hash: item.contentHash)
        #expect((byHash?.id) == (item.id))
    }

    @Test
    public func testPagingIsRecentFirstWithoutDuplicates() throws {
        var ids: [Int64] = []
        for i in 0..<30 {
            ids.append(try dbManager.recordClip(content: "clip number \(i)").id!)
            Thread.sleep(forTimeInterval: 0.002) // distinct timestamps
        }
        try dbManager.togglePin(id: ids[0])
        Thread.sleep(forTimeInterval: 0.002)
        // Re-using an old clip must move it to the top of the unpinned list.
        try dbManager.touchClip(id: ids[1])

        var seen: [Int64] = []
        var page = try dbManager.fetchNextPage(after: nil, limit: 7)
        while !page.isEmpty {
            seen.append(contentsOf: page.compactMap(\.id))
            page = try dbManager.fetchNextPage(after: page.last, limit: 7)
        }
        #expect((seen.count) == (29))
        #expect((Set(seen).count) == (29), Comment(rawValue: "Pages must not repeat rows"))
        #expect(!(seen.contains(ids[0])), Comment(rawValue: "Pinned rows are isolated"))
        #expect((seen.first) == (ids[1]), Comment(rawValue: "Most recently used first"))
    }
}
