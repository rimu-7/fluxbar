import Foundation
import Combine
import SwiftUI
import AppKit
import ClipCore
import GRDB

public enum FilterMode: String, CaseIterable, Identifiable, Sendable {
    case all = "Recent"
    case pinned = "Pinned"

    public var id: String { rawValue }
}

@MainActor
public final class ClipBarViewModel: ObservableObject {
    public static let shared = ClipBarViewModel()

    // Ultra-lightweight metadata-only projection for SwiftUI (~200 bytes per row instead of 50KB+)
    @Published public var clips: [ClipListSummary] = []
    @Published public var searchQuery: String = ""
    @Published public var filterMode: FilterMode = .all
    @Published public var typeFilter: ClipType?
    @Published public var sizeFilter: ClipSizeFilter = .all
    @Published public var selectionMode = false
    @Published public var selectedClips: [Int64: Int64] = [:] {
        didSet { selectedIDs = Set(selectedClips.keys); selectedBytes = selectedClips.values.reduce(0, +) }
    }
    @Published public private(set) var selectedIDs: Set<Int64> = []
    @Published public private(set) var selectedBytes: Int64 = 0
    @Published public var aggregates: [ClipAggregate] = []
    @Published public var errorMessage: String?
    @Published public var selectedIndex: Int = 0
    @Published public var settings: AppSettings = .default
    @Published public var databaseStats: DatabaseStats?
    @Published public var copiedClipId: Int64?
    @Published public var showingSettings: Bool = false

    public private(set) var hasMorePages: Bool = true
    public private(set) var isPopoverVisible: Bool = false

    public var dbPath: String? { dbManager.dbPath }

    private let dbManager: DatabaseManager
    private let pasteboardService: PasteboardService
    private var settingsCancellable: AnyDatabaseCancellable?
    private var searchDebounce: AnyCancellable?
    private var clipRecordedSub: AnyCancellable?
    private var isLoadingNextPage: Bool = false
    private let queryQueue = DispatchQueue(label: "com.fluxbar.clipQueries", qos: .userInitiated)
    private var generation = 0
    private var selectionAnchor: Int?
    private var controlVisible = false
    public var query: ClipQuery {
        ClipQuery(pinned: filterMode == .pinned, search: searchQuery, type: typeFilter,
                  minimumBytes: sizeFilter.range.minimum, maximumBytes: sizeFilter.range.maximum)
    }
    public func tabCount(pinned: Bool) -> Int { aggregates.filter { $0.pinned == pinned }.reduce(0) { $0 + $1.count } }
    public func typeCount(_ type: ClipType) -> Int { aggregates.filter { $0.pinned == (filterMode == .pinned) && $0.type == type.rawValue }.reduce(0) { $0 + $1.count } }
    public func setControlVisible(_ value: Bool) {
        controlVisible = value
        if value { refreshClips() } else if !isPopoverVisible { releaseCachedSearchResults() }
    }

    public init(
        databaseManager: DatabaseManager = .shared,
        pasteboardService: PasteboardService? = nil
    ) {
        self.dbManager = databaseManager
        let service = pasteboardService ?? PasteboardService.shared
        self.pasteboardService = service

        settings = (try? databaseManager.fetchSettings()) ?? .default
        setupObservations()
        // Lists are loaded when the workspace opens, not in a menu-bar-only launch.

        // One refresh per capture notification, only while a surface is visible.
        clipRecordedSub = NotificationCenter.default.publisher(for: .clipSuiteDidRecordClip)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self, (self.isPopoverVisible || self.controlVisible) else { return }
                self.refreshClips()
            }
    }

    public func setPopoverVisible(_ visible: Bool) {
        self.isPopoverVisible = visible
        if visible {
            // The menu HUD owns its own compact/paged history query.
            refreshStats()
        } else {
            if !controlVisible { releaseCachedSearchResults() }
        }
    }

    public func setupObservations() {
        // Observe settings reactively
        settingsCancellable = dbManager.makeSettingsObservation().start(
            in: dbManager.dbWriter,
            onError: { error in
                print("Settings observation error: \(error)")
            },
            onChange: { [weak self] newSettings in
                Task { @MainActor [weak self] in
                    self?.settings = newSettings
                }
            }
        )

        // Debounce search input and refresh first page
        searchDebounce = Publishers.CombineLatest4($searchQuery, $filterMode, $typeFilter, $sizeFilter)
            .dropFirst()
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.selectedClips = [:]
                self?.selectedIndex = 0
                self?.selectionAnchor = nil
                self?.refreshClips()
            }
    }

    // MARK: - Keyset Pagination (Page 1)

    public func refreshClips() {
        generation += 1
        let token = generation
        let request = query
        let db = dbManager
        isLoadingNextPage = false
        queryQueue.async { [weak self] in
            do {
                let items = try db.listClips(request, limit: 50)
                let aggregates = try db.clipAggregates()
                let stats = try db.getDatabaseStats(aggregates: aggregates)
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.clips = items
                    if self.aggregates != aggregates { self.aggregates = aggregates }
                    if self.databaseStats != stats { self.databaseStats = stats }
                    self.hasMorePages = items.count == 50
                    self.selectedIndex = min(self.selectedIndex, max(0, items.count - 1))
                }
            } catch {
                Task { @MainActor [weak self] in self?.errorMessage = error.localizedDescription }
            }
        }
    }

    public func fetchNextPageIfNeeded() {
        guard isPopoverVisible || controlVisible, !isLoadingNextPage, hasMorePages, let last = clips.last else { return }
        isLoadingNextPage = true
        let token = generation
        let request = query
        let db = dbManager
        queryQueue.async { [weak self] in
            do {
                let items = try db.listClips(request, after: last, limit: 50)
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.clips.append(contentsOf: items)
                    self.hasMorePages = items.count == 50
                    self.isLoadingNextPage = false
                }
            } catch {
                Task { @MainActor [weak self] in self?.isLoadingNextPage = false; self?.errorMessage = error.localizedDescription }
            }
        }
    }

    public func click(_ item: ClipListSummary, index: Int, modifiers: NSEvent.ModifierFlags) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        if modifiers.contains(.shift), let anchor = selectionAnchor,
           clips.indices.contains(anchor), clips.indices.contains(index) {
            var selection = selectedClips
            for clip in clips[min(anchor, index)...max(anchor, index)] { selection[clip.stableId] = clip.byteSize }
            selectedClips = selection
        } else if selectionMode || modifiers.contains(.command) {
            if selectedClips.removeValue(forKey: item.stableId) == nil { selectedClips[item.stableId] = item.byteSize }
            selectionAnchor = index
        } else { copyClip(item); selectionAnchor = index }
        selectedIndex = index
    }
    public func selectMatching(type: ClipType? = nil, largerThan: Int64? = nil, largest: Int? = nil) {
        var request = query
        if let type { request.type = type }
        let db = dbManager
        let token = generation
        queryQueue.async { [weak self] in
            do {
                let selection = try db.selectClips(request, largerThan: largerThan, largest: largest)
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.selectedClips = selection
                    self.selectionMode = true
                    NSApp.keyWindow?.makeFirstResponder(nil)
                }
            } catch { Task { @MainActor [weak self] in self?.errorMessage = error.localizedDescription } }
        }
    }
    public func bulkPin() {
        let ids = selectedIDs
        let pinned = filterMode != .pinned
        mutate { try $0.setPinned(ids: ids, pinned: pinned) }
    }
    public func bulkDelete() {
        let ids = selectedIDs
        mutate { _ = try $0.deleteClips(ids: ids) }
    }
    private func mutate(_ action: @escaping @Sendable (DatabaseManager) throws -> Void) {
        let db = dbManager
        queryQueue.async { [weak self] in
            do {
                try action(db)
                Task { @MainActor [weak self] in self?.selectedClips = [:]; self?.refreshClips() }
            } catch { Task { @MainActor [weak self] in self?.errorMessage = error.localizedDescription } }
        }
    }

    /// Releases cached search results when popover closes to keep memory <15 MB
    public func releaseCachedSearchResults() {
        generation += 1
        clips = []
        selectedClips = [:]
        selectionAnchor = nil
        selectionMode = false
        ThumbnailCache.shared.clear()
    }

    public func refreshStats() {
        let db = dbManager
        queryQueue.async { [weak self] in
            do {
                let aggregates = try db.clipAggregates()
                let stats = try db.getDatabaseStats(aggregates: aggregates)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.aggregates != aggregates { self.aggregates = aggregates }
                    if self.databaseStats != stats { self.databaseStats = stats }
                }
            } catch { Task { @MainActor [weak self] in self?.errorMessage = error.localizedDescription } }
        }
    }

    // MARK: - Actions (Lazy Full Fetch)

    /// Lazy fetch: only query the full content or blob column for a single ID at the exact millisecond user clicks Copy
    public func copyClip(_ item: ClipListSummary, paste: Bool = false) {
        guard let id = item.id else { return }
        let db = dbManager
        queryQueue.async { [weak self] in
            do {
                guard var clip = try db.fetchClip(id: id) else { return }
                clip.rtfData = clip.resolvedRtfData
                let ready = clip
                Task { @MainActor [weak self] in
                    self?.copyClip(ready)
                    if paste, let message = ClipboardPasteTarget.shared.paste() { self?.errorMessage = message }
                }
            } catch { Task { @MainActor [weak self] in self?.errorMessage = error.localizedDescription } }
        }
    }

    public func copyClip(_ item: ClipItem) {
        pasteboardService.copyToPasteboard(item: item)
        copiedClipId = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.copiedClipId == item.id {
                self?.copiedClipId = nil
            }
        }
    }

    public func pasteSelected() {
        guard clips.indices.contains(selectedIndex) else { return }
        copyClip(clips[selectedIndex], paste: true)
    }

    public func copySelected() {
        guard !clips.isEmpty, selectedIndex >= 0, selectedIndex < clips.count else { return }
        copyClip(clips[selectedIndex])
    }

    public func copyQuick(index: Int) {
        guard index >= 0, index < clips.count else { return }
        copyClip(clips[index])
    }

    public func togglePin(_ item: ClipListSummary) {
        guard let id = item.id else { return }
        mutate { _ = try $0.togglePin(id: id) }
    }

    public func togglePin(_ item: ClipItem) {
        guard let id = item.id else { return }
        mutate { _ = try $0.togglePin(id: id) }
    }

    public func togglePinSelected() {
        guard !clips.isEmpty, selectedIndex >= 0, selectedIndex < clips.count else { return }
        togglePin(clips[selectedIndex])
    }

    public func deleteClip(_ item: ClipListSummary) {
        guard let id = item.id else { return }
        mutate { _ = try $0.deleteClips(ids: [id]) }
    }

    public func deleteClip(_ item: ClipItem) {
        guard let id = item.id else { return }
        mutate { _ = try $0.deleteClips(ids: [id]) }
    }

    public func deleteSelected() {
        guard !clips.isEmpty, selectedIndex >= 0, selectedIndex < clips.count else { return }
        deleteClip(clips[selectedIndex])
    }

    public func clearUnpinned() {
        mutate { try $0.clearUnpinned() }
    }

    public func deleteAllClips() {
        mutate { try $0.deleteAllClips() }
    }

    public func optimizeStorage() {
        mutate { try $0.optimizeDatabase() }
    }

    public func updateSettings(_ newSettings: AppSettings) {
        do {
            try dbManager.updateSettings(newSettings)
            self.settings = newSettings
        } catch { errorMessage = error.localizedDescription }
    }

    public func togglePause() {
        var updated = settings
        updated.isPaused.toggle()
        updateSettings(updated)
    }

    // MARK: - Keyboard Navigation

    public func selectPrevious() {
        if selectedIndex > 0 {
            selectedIndex -= 1
        }
    }

    public func selectNext() {
        if selectedIndex < clips.count - 1 {
            selectedIndex += 1
        }
    }
}
