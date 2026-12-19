import AppKit
import SwiftUI

/// Atomic JSON writes to ~/Library/Application Support/FluxBar/Progress/<id>.json.
/// fraction=null means indeterminate. status is running, completed, failed, or cancelled.
struct NotchProgressRecord: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var fraction: Double?
    var detail: String?
    var status: String
    var updatedAt: Date?
    var filePath: String?
    static func decode(_ data: Data) throws -> NotchProgressRecord {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let item = try decoder.decode(Self.self, from: data)
        guard !item.id.isEmpty, !item.title.isEmpty, ["running", "completed", "failed", "cancelled"].contains(item.status),
              item.fraction.map({ $0.isFinite && (0...1).contains($0) }) ?? true else {
            throw NSError(domain: "FluxBarProgress", code: 1, userInfo: [NSLocalizedDescriptionKey: "Progress requires id, title, a valid status and a fraction between 0 and 1 (or null)."])
        }
        return item
    }
}

enum NotchProgressURLAction: Equatable, Sendable {
    case upsert(NotchProgressRecord)
    case remove(id: String)
}

enum NotchProgressURLParser {
    static func parse(_ url: URL, existingTitle: ((String) -> String?)? = nil) -> NotchProgressURLAction? {
        guard let scheme = url.scheme?.lowercased(), ["auvylet", "notchall"].contains(scheme),
              url.host?.lowercased() == "progress",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var params: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value { params[item.name] = value }
        }
        guard let id = params["id"]?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { return nil }
        if isTruthy(params["remove"]) || isTruthy(params["clear"]) { return .remove(id: id) }

        let done = isTruthy(params["done"])
        let rawStatus = params["status"]?.lowercased()
        let status: String
        if let rawStatus, ["running", "completed", "failed", "cancelled"].contains(rawStatus) {
            status = rawStatus
        } else {
            status = done ? "completed" : "running"
        }

        var fraction: Double?
        if let rawFraction = params["fraction"], let parsed = Double(rawFraction), parsed.isFinite {
            fraction = min(1, max(0, parsed))
        } else if let rawValue = params["value"] ?? params["percent"], let parsed = Double(rawValue), parsed.isFinite {
            fraction = min(1, max(0, parsed / 100.0))
        } else if done || status == "completed" {
            fraction = 1.0
        }

        let title = params["title"]?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? existingTitle?(id)
            ?? id

        return .upsert(NotchProgressRecord(
            id: id,
            title: title,
            fraction: fraction,
            detail: params["detail"]?.nonEmpty,
            status: status,
            updatedAt: Date(),
            filePath: (params["filePath"] ?? params["file"])?.nonEmpty
        ))
    }

    static func safeFilename(for id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let result = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return result.isEmpty ? "task" : String(result.prefix(80))
    }

    private static func isTruthy(_ value: String?) -> Bool {
        guard let value = value?.lowercased() else { return false }
        return ["1", "true", "yes"].contains(value)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

@MainActor
final class NotchProgressStore: ObservableObject {
    static let shared = NotchProgressStore()
    @Published private(set) var items: [NotchProgressRecord] = []
    @Published private(set) var error: String?
    @Published var watchDownloads = (UserDefaults.standard.object(forKey: "notch.downloads.watch") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(watchDownloads, forKey: "notch.downloads.watch"); refresh() }
    }
    let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FluxBar/Progress", isDirectory: true)
    private var timer: Timer?
    private var refreshing = false
    private var hidden = Set<String>()
    func start() {
        guard timer == nil else { return }
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) } catch { self.error = error.localizedDescription }
        let timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        timer.tolerance = 1.0
        self.timer = timer
        refresh()
    }
    func dismiss(_ id: String) { hidden.insert(id); items.removeAll { $0.id == id } }
    func clearFinished() {
        let finished = items.filter { $0.status != "running" }
        for item in finished { hidden.insert(item.id) }
        items.removeAll { $0.status != "running" }
    }

    @discardableResult
    func handle(url: URL) -> Bool {
        guard let action = NotchProgressURLParser.parse(url, existingTitle: { id in
            self.items.first(where: { $0.id == id })?.title
        }) else { return false }
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) } catch { self.error = error.localizedDescription }
        switch action {
        case .remove(let id):
            let fileURL = directory.appendingPathComponent("\(NotchProgressURLParser.safeFilename(for: id)).json")
            try? FileManager.default.removeItem(at: fileURL)
            hidden.remove(id)
            items.removeAll { $0.id == id }
        case .upsert(let record):
            hidden.remove(record.id)
            let fileURL = directory.appendingPathComponent("\(NotchProgressURLParser.safeFilename(for: record.id)).json")
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(record) {
                try? data.write(to: fileURL, options: .atomic)
            }
            if let index = items.firstIndex(where: { $0.id == record.id }) {
                items[index] = record
            } else {
                items.insert(record, at: 0)
            }
            items.sort { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
        }
        return true
    }

    nonisolated static func scanBrowserDownloads(in downloadsURL: URL) throws -> [NotchProgressRecord] {
        let files = try FileManager.default.contentsOfDirectory(
            at: downloadsURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey],
            options: .skipsHiddenFiles
        )
        var records: [NotchProgressRecord] = []
        for file in files {
            let ext = file.pathExtension.lowercased()
            guard ["crdownload", "download", "part"].contains(ext) else { continue }
            guard let attributes = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]),
                  let modified = attributes.contentModificationDate,
                  Date().timeIntervalSince(modified) < 3600 else { continue }

            let browserLabel: String
            switch ext {
            case "crdownload": browserLabel = "Chrome download"
            case "download": browserLabel = "Safari download"
            case "part": browserLabel = "Firefox download"
            default: browserLabel = "Browser download"
            }

            var fraction: Double?
            var bytesOnDisk = Int64(attributes.fileSize ?? 0)
            var detailTotal: Int64?

            if ext == "download", attributes.isDirectory == true {
                let plistURL = file.appendingPathComponent("Info.plist")
                if let data = try? Data(contentsOf: plistURL),
                   let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    if let soFar = (plist["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value,
                       let total = (plist["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value,
                       total > 0 {
                        bytesOnDisk = max(0, soFar)
                        detailTotal = total
                        fraction = min(1, max(0, Double(soFar) / Double(total)))
                    }
                }
                if detailTotal == nil,
                   let inner = try? FileManager.default.contentsOfDirectory(at: file, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: .skipsHiddenFiles) {
                    var sum: Int64 = 0
                    for entry in inner where entry.lastPathComponent != "Info.plist" {
                        if let values = try? entry.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                           values.isRegularFile == true {
                            sum += Int64(values.fileSize ?? 0)
                        }
                    }
                    if sum > 0 { bytesOnDisk = sum }
                }
            }

            let sizeText = ByteCountFormatter.string(fromByteCount: bytesOnDisk, countStyle: .file)
            let detail: String
            if let total = detailTotal {
                let totalText = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                detail = "\(sizeText) of \(totalText) · \(browserLabel)"
            } else {
                detail = "\(sizeText) on disk · \(browserLabel)"
            }

            records.append(NotchProgressRecord(
                id: "download:" + file.path,
                title: file.deletingPathExtension().lastPathComponent,
                fraction: fraction,
                detail: detail,
                status: "running",
                updatedAt: modified,
                filePath: file.path
            ))
        }
        return records
    }

    func refresh() {
        guard !refreshing else { return }; refreshing = true
        let directory = directory; let downloads = watchDownloads
        Task {
            let result = await Task.detached(priority: .utility) { () -> ([NotchProgressRecord], String?) in
                var records: [NotchProgressRecord] = []; var issue: String?
                do {
                    let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: .skipsHiddenFiles)
                    for url in urls.prefix(100) where url.pathExtension == "json" {
                        guard let attributes = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
                        guard (attributes.fileSize ?? 0) < 64_000 else { continue }
                        if let modified = attributes.contentModificationDate, Date().timeIntervalSince(modified) > 86_400 { continue }
                        do { records.append(try NotchProgressRecord.decode(Data(contentsOf: url))) }
                        catch { issue = "\(url.lastPathComponent): \(error.localizedDescription)" }
                    }
                } catch { issue = error.localizedDescription }
                if downloads {
                    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
                    do {
                        records.append(contentsOf: try Self.scanBrowserDownloads(in: url))
                    } catch { issue = "Downloads access: \(error.localizedDescription)" }
                }
                return (records, issue)
            }.value
            var identities = Set<String>()
            let nextItems = result.0.filter { !hidden.contains($0.id) && identities.insert($0.id).inserted }.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
            if items != nextItems { items = nextItems }
            if error != result.1 { error = result.1 }
            refreshing = false
        }
    }
}

struct NotchProgressView: View {
    @ObservedObject private var store = NotchProgressStore.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Progress & downloads", systemImage: "arrow.down.circle").font(.headline)
                Spacer()
                if store.items.contains(where: { $0.status != "running" }) {
                    Button("Clear finished", action: store.clearFinished)
                }
                Button("Refresh", action: store.refresh)
            }
            Toggle("Watch browser downloads in Downloads", isOn: $store.watchDownloads)
            if let error = store.error { Text(error).foregroundStyle(.orange).font(.caption) }
            if store.items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.to.line").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("Nothing in progress").font(.headline)
                    Text("Downloads and progress reported by your scripts will appear here.").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, minHeight: 115)
            } else {
                ScrollView {
                    LazyVStack(spacing: 18) {
                        ForEach(store.items) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(item.title).fontWeight(.medium).lineLimit(1); Spacer()
                                    if let fraction = item.fraction { Text("\(Int(fraction * 100))%").monospacedDigit() }
                                    if item.status != "running" { Text(item.status.capitalized).foregroundStyle(item.status == "failed" ? .orange : .mint) }
                                    Button { store.dismiss(item.id) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("Hide from Auvylet")
                                }
                                if item.status == "running" {
                                    if let fraction = item.fraction { ProgressView(value: fraction).tint(.mint) }
                                    else { ProgressView().controlSize(.small) }
                                }
                                if let detail = item.detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                if let path = item.filePath { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }.font(.caption) }
                            }
                        }
                    }.padding(.vertical, 8)
                }
            }
            Text("Detects active .crdownload, .download and .part files in Downloads. Other locations, totals and paused browser downloads may be unavailable.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("Scripts: write JSON into FluxBar/Progress. See docs/NOTCH_INTEGRATIONS.md.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Open progress folder") { NSWorkspace.shared.open(store.directory) }
            }
        }.padding(18).onAppear { store.start() }
    }
}
