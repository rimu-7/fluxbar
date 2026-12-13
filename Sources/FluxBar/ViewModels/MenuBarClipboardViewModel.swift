import Foundation
import Combine
import ClipCore

/// An independent, metadata-only history for the disposable menu bar popover.
@MainActor
final class MenuBarClipboardViewModel: ObservableObject {
    typealias PageLoader = @Sendable (ClipQuery, ClipListSummary?, Int) async throws -> [ClipListSummary]

    @Published private(set) var clips: [ClipListSummary] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasMorePages = false
    @Published private(set) var errorMessage: String?

    private let loadPage: PageLoader
    private let pageSize = 50
    private var generation = 0
    private var pinned = false
    private var expanded = false

    init(loadPage: @escaping PageLoader = { query, cursor, limit in
        try await Task.detached(priority: .userInitiated) {
            try DatabaseManager.shared.listClips(query, after: cursor, limit: limit)
        }.value
    }) {
        self.loadPage = loadPage
    }

    func refresh(pinned: Bool, expanded: Bool) async {
        generation += 1
        let token = generation
        // Preserve loaded rows on a new capture so browsing older clips does not
        // collapse back to the first page. The database caps one read at 10,000.
        let limit = expanded ? min(10_000, max(pageSize, clips.count)) : 5
        if self.pinned != pinned { clips = [] }
        else if !expanded { clips = Array(clips.prefix(5)) }
        self.pinned = pinned
        self.expanded = expanded
        isLoading = true
        hasMorePages = false
        errorMessage = nil
        defer { if generation == token { isLoading = false } }

        do {
            let items = try await loadPage(ClipQuery(pinned: pinned), nil, limit)
            guard generation == token, !Task.isCancelled else { return }
            clips = items
            hasMorePages = expanded && items.count == limit
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    func loadMore() async {
        guard expanded, hasMorePages, !isLoading, let cursor = clips.last else { return }
        let token = generation
        isLoading = true
        errorMessage = nil
        defer { if generation == token { isLoading = false } }

        do {
            let items = try await loadPage(ClipQuery(pinned: pinned), cursor, pageSize)
            guard generation == token, !Task.isCancelled else { return }
            let existingIDs = Set(clips.map(\.stableId))
            clips.append(contentsOf: items.filter { !existingIDs.contains($0.stableId) })
            hasMorePages = items.count == pageSize
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    func cancel() {
        generation += 1
        isLoading = false
    }
}
