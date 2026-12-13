import Foundation
import Testing
import ClipCore
@testable import FluxBar

@Suite(.serialized)
@MainActor
struct MenuBarClipboardTests {
    @Test func compactHistoryExpandsThroughEveryPageAndSeparatesPins() async throws {
        let db = try makeDatabase(count: 126)
        let pin = try db.recordClip(content: "Pinned clip")
        try db.setPinned(ids: [pin.id!], pinned: true)
        let history = makeHistory(db)

        await history.refresh(pinned: false, expanded: false)
        #expect(history.clips.count == 5)
        #expect(!history.hasMorePages)
        await history.loadMore()
        #expect(history.clips.count == 5)

        await history.refresh(pinned: false, expanded: true)
        #expect(history.clips.count == 50)
        await history.loadMore()
        #expect(history.clips.count == 100)
        await history.loadMore()
        #expect(history.clips.count == 126)
        #expect(!history.hasMorePages)
        #expect(history.clips == (try db.listClips(ClipQuery(), limit: 200)))
        #expect(Set(history.clips.map(\.stableId)).count == 126)

        await history.refresh(pinned: true, expanded: true)
        #expect(history.clips.map(\.id) == [pin.id])
        #expect(!history.hasMorePages)

        await history.refresh(pinned: false, expanded: false)
        #expect(history.clips.count == 5)
        #expect(history.clips.allSatisfy { !$0.isPinned })
    }

    @Test func aNewCapturePreservesLoadedHistoryAndAllowsFurtherPaging() async throws {
        let db = try makeDatabase(count: 126)
        let history = makeHistory(db)
        await history.refresh(pinned: false, expanded: true)
        await history.loadMore()
        let latest = try db.recordClip(content: "New capture")

        await history.refresh(pinned: false, expanded: true)
        #expect(history.clips.count == 100)
        #expect(history.clips.first?.id == latest.id)
        await history.loadMore()
        #expect(history.clips.count == 127)
        #expect(Set(history.clips.map(\.stableId)).count == 127)
    }

    @Test func duplicatePageRequestsAndOldFilterResultsAreIgnored() async {
        let gate = SuspendedPage()
        let firstPage = (1...50).map { ClipListSummary(id: Int64($0), previewText: "Clip \($0)") }
        let pin = ClipListSummary(id: 200, previewText: "Pinned", isPinned: true)
        let history = MenuBarClipboardViewModel { query, cursor, _ in
            if query.pinned { return [pin] }
            if cursor == nil { return firstPage }
            return await gate.load()
        }
        await history.refresh(pinned: false, expanded: true)
        let pending = Task { await history.loadMore() }
        await gate.waitForRequest()
        await history.loadMore()
        #expect(await gate.requestCount == 1)

        await history.refresh(pinned: true, expanded: true)
        await gate.finish([ClipListSummary(id: 51, previewText: "Old result")])
        await pending.value
        #expect(history.clips == [pin])
        #expect(!history.isLoading)
    }

    @Test func closingDiscardsAnInflightQuery() async {
        let gate = SuspendedPage()
        let history = MenuBarClipboardViewModel { _, _, _ in await gate.load() }
        let pending = Task { await history.refresh(pinned: false, expanded: true) }
        await gate.waitForRequest()
        history.cancel()
        await gate.finish([ClipListSummary(id: 1, previewText: "Late result")])
        await pending.value
        #expect(history.clips.isEmpty)
        #expect(!history.isLoading)
    }

    @Test func failedPagesPreserveRowsAndCanBeRetried() async throws {
        let db = try makeDatabase(count: 75)
        let loader = RetryLoader(db: db)
        let history = MenuBarClipboardViewModel { query, cursor, limit in
            try await loader.load(query, cursor: cursor, limit: limit)
        }
        await history.refresh(pinned: false, expanded: true)
        await history.loadMore()
        #expect(history.clips.count == 50)
        #expect(history.errorMessage != nil)
        #expect(history.hasMorePages)

        await history.loadMore()
        #expect(history.clips.count == 75)
        #expect(history.errorMessage == nil)
        #expect(!history.hasMorePages)
    }

    private func makeDatabase(count: Int) throws -> DatabaseManager {
        let db = try DatabaseManager(inMemory: true)
        for index in 0..<count { _ = try db.recordClip(content: "History clip \(index)") }
        return db
    }

    private func makeHistory(_ db: DatabaseManager) -> MenuBarClipboardViewModel {
        MenuBarClipboardViewModel { query, cursor, limit in
            try await Task.detached { try db.listClips(query, after: cursor, limit: limit) }.value
        }
    }
}

private actor SuspendedPage {
    private var continuation: CheckedContinuation<[ClipListSummary], Never>?
    private var requestWaiter: CheckedContinuation<Void, Never>?
    private(set) var requestCount = 0

    func load() async -> [ClipListSummary] {
        requestCount += 1
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            requestWaiter?.resume()
            requestWaiter = nil
        }
    }

    func waitForRequest() async {
        if continuation != nil { return }
        await withCheckedContinuation { requestWaiter = $0 }
    }

    func finish(_ clips: [ClipListSummary]) {
        continuation?.resume(returning: clips)
        continuation = nil
    }
}

private actor RetryLoader {
    let db: DatabaseManager
    private var shouldFail = true
    init(db: DatabaseManager) { self.db = db }

    func load(_ query: ClipQuery, cursor: ClipListSummary?, limit: Int) throws -> [ClipListSummary] {
        if cursor != nil && shouldFail {
            shouldFail = false
            throw Failure.pageUnavailable
        }
        return try db.listClips(query, after: cursor, limit: limit)
    }

    private enum Failure: Error { case pageUnavailable }
}
