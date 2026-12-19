import AppKit
import SwiftUI
import SQLite3

/// Atomic JSON writes to ~/Library/Application Support/FluxBar/Progress/<id>.json.
/// fraction=null means indeterminate. status is running, completed, failed, or cancelled.
struct NotchProgressRecord: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var fraction: Double?
    var detail: String?
    var status: String
    var kind: String?
    var bytesCompleted: Int64?
    var bytesTotal: Int64?
    var speedBytesPerSec: Double?
    var updatedAt: Date?
    var filePath: String?
    var resolvedKind: String { kind ?? "task" }
    var symbolName: String {
        switch resolvedKind {
        case "download": return "arrow.down.circle.fill"
        case "upload": return "arrow.up.circle.fill"
        case "airdrop": return "dot.radiowaves.left.and.right"
        default: return "arrow.triangle.2.circlepath.circle.fill"
        }
    }

    var formattedDetailLine: String? {
        var parts: [String] = []
        if let done = bytesCompleted, let total = bytesTotal, total > 0 {
            let doneStr = ByteCountFormatter.string(fromByteCount: done, countStyle: .file)
            let totalStr = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            parts.append("\(doneStr) / \(totalStr)")
        } else if let done = bytesCompleted, done > 0 {
            parts.append("\(ByteCountFormatter.string(fromByteCount: done, countStyle: .file)) transferred")
        }
        if let speed = speedBytesPerSec, speed >= 1024, status == "running" {
            let speedStr = ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file)
            parts.append("\(speedStr)/s")
            if let done = bytesCompleted, let total = bytesTotal, total > done {
                let eta = Double(total - done) / speed
                if eta.isFinite && eta > 1 && eta < 86_400 {
                    parts.append(Self.formatETA(eta))
                }
            }
        }
        if let detail, !detail.isEmpty {
            parts.append(detail)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var formattedCompactRight: String {
        let speedStr: String? = {
            guard let speed = speedBytesPerSec, speed >= 1024, status == "running" else { return nil }
            return "\(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file))/s"
        }()
        if let fraction {
            let pct = "\(Int(fraction * 100))%"
            return speedStr.map { "\(pct) · \($0)" } ?? pct
        }
        if let done = bytesCompleted, done > 0 {
            let size = ByteCountFormatter.string(fromByteCount: done, countStyle: .file)
            return speedStr.map { "\(size) · \($0)" } ?? size
        }
        return speedStr ?? resolvedKind.capitalized
    }

    private static func formatETA(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s left" }
        let m = s / 60
        let remS = s % 60
        if m < 60 { return remS > 0 ? "\(m)m \(remS)s left" : "\(m)m left" }
        return "\(m / 60)h \(m % 60)m left"
    }

    static func decode(_ data: Data) throws -> NotchProgressRecord {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let item = try decoder.decode(Self.self, from: data)
        guard !item.id.isEmpty, !item.title.isEmpty, ["running", "paused", "completed", "failed", "cancelled"].contains(item.status),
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
        if let rawStatus, ["running", "paused", "completed", "failed", "cancelled"].contains(rawStatus) {
            status = rawStatus
        } else {
            status = done ? "completed" : "running"
        }

        let bytesCompleted = (params["received"] ?? params["loaded"]).flatMap(Int64.init).map { max(0, $0) }
        let bytesTotal = params["total"].flatMap(Int64.init).map { max(0, $0) }
        let speedBytes = params["speed"].flatMap(Double.init).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }

        var fraction: Double?
        if let rawFraction = params["fraction"], let parsed = Double(rawFraction), parsed.isFinite {
            fraction = min(1, max(0, parsed))
        } else if let rawValue = params["value"] ?? params["percent"], let parsed = Double(rawValue), parsed.isFinite {
            fraction = min(1, max(0, parsed / 100.0))
        } else if let doneBytes = bytesCompleted, let totalBytes = bytesTotal, totalBytes > 0 {
            fraction = min(1, max(0, Double(doneBytes) / Double(totalBytes)))
        } else if done || status == "completed" {
            fraction = 1.0
        }

        let title = params["title"]?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? existingTitle?(id)
            ?? id

        let rawKind = params["kind"]?.lowercased()
        let kind: String?
        if let rawKind, ["download", "upload", "airdrop", "task"].contains(rawKind) {
            kind = rawKind
        } else if title.localizedCaseInsensitiveContains("airdrop") {
            kind = "airdrop"
        } else if title.localizedCaseInsensitiveContains("upload") {
            kind = "upload"
        } else if title.localizedCaseInsensitiveContains("download") {
            kind = "download"
        } else {
            kind = nil
        }

        return .upsert(NotchProgressRecord(
            id: id,
            title: title,
            fraction: fraction,
            detail: params["detail"]?.nonEmpty,
            status: status,
            kind: kind,
            bytesCompleted: bytesCompleted,
            bytesTotal: bytesTotal,
            speedBytesPerSec: speedBytes,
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
    private var transientItems: [String: NotchProgressRecord] = [:]
    private var rateHistory: [String: (bytes: Int64, date: Date, smoothed: Double)] = [:]
    func start() {
        guard timer == nil else { return }
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) } catch { self.error = error.localizedDescription }
        let timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        timer.tolerance = 1.0
        self.timer = timer
        refresh()
    }
    func dismiss(_ id: String) { hidden.insert(id); transientItems.removeValue(forKey: id); items.removeAll { $0.id == id } }
    func togglePause(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), !id.hasPrefix("download:") else { return }
        var item = items[index]
        item.status = item.status == "paused" ? "running" : "paused"
        item.updatedAt = Date()
        items[index] = item
        if transientItems[id] != nil { transientItems[id] = item }
        let fileURL = directory.appendingPathComponent("\(NotchProgressURLParser.safeFilename(for: id)).json")
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(item) { try? data.write(to: fileURL, options: .atomic) }
    }
    func clearFinished() {
        let finished = items.filter { $0.status != "running" }
        for item in finished {
            hidden.insert(item.id)
            transientItems.removeValue(forKey: item.id)
        }
        items.removeAll { $0.status != "running" }
    }

    func setTransient(id: String, title: String, detail: String? = nil, kind: String, fraction: Double? = nil, status: String = "running") {
        hidden.remove(id)
        let record = NotchProgressRecord(id: id, title: title, fraction: fraction, detail: detail, status: status, kind: kind, updatedAt: Date(), filePath: nil)
        transientItems[id] = record
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index] = record
        } else {
            items.insert(record, at: 0)
        }
        items.sort { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
        if status != "running" {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self else { return }
                self.transientItems.removeValue(forKey: id)
                self.items.removeAll { $0.id == id && $0.status != "running" }
            }
        }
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
            guard ["crdownload", "download", "part", "opdownload", "partial", "aria2"].contains(ext) else { continue }
            guard let attributes = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]),
                  let modified = attributes.contentModificationDate,
                  Date().timeIntervalSince(modified) < 3600 else { continue }

            let browserLabel: String
            switch ext {
            case "crdownload": browserLabel = "Chrome download"
            case "download": browserLabel = "Safari download"
            case "part": browserLabel = "Firefox download"
            case "opdownload": browserLabel = "Opera download"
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
            } else if ext == "crdownload" {
                if let total = lookupChromiumTotalBytes(forPartialPath: file.path), total > 0 {
                    detailTotal = total
                    fraction = min(1, max(0, Double(bytesOnDisk) / Double(total)))
                }
            } else if ext == "part" {
                if let total = lookupFirefoxTotalBytes(forTargetPath: file.deletingPathExtension().path), total > 0 {
                    detailTotal = total
                    fraction = min(1, max(0, Double(bytesOnDisk) / Double(total)))
                }
            }

            records.append(NotchProgressRecord(
                id: "download:" + file.path,
                title: file.deletingPathExtension().lastPathComponent,
                fraction: fraction,
                detail: browserLabel,
                status: "running",
                kind: "download",
                bytesCompleted: bytesOnDisk,
                bytesTotal: detailTotal,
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
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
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
            let combined = Array(transientItems.values) + result.0
            let now = Date()
            let nextItems = combined
                .filter { !hidden.contains($0.id) && identities.insert($0.id).inserted }
                .map { applySpeed(to: $0, now: now) }
                .sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
            if items != nextItems { items = nextItems }
            if error != result.1 { error = result.1 }
            refreshing = false
        }
    }

    private func applySpeed(to record: NotchProgressRecord, now: Date) -> NotchProgressRecord {
        var updated = record
        guard record.status == "running",
              let bytes = record.bytesCompleted ?? (record.fraction.flatMap { f in record.bytesTotal.map { Int64(Double($0) * f) } }) else {
            return updated
        }
        if let prev = rateHistory[record.id] {
            let dt = now.timeIntervalSince(prev.date)
            if dt >= 0.4 {
                let delta = max(0, bytes - prev.bytes)
                let instant = Double(delta) / dt
                let smoothed = prev.smoothed > 0 ? (prev.smoothed * 0.6 + instant * 0.4) : instant
                rateHistory[record.id] = (bytes, now, smoothed)
                if updated.speedBytesPerSec == nil && smoothed >= 1024 {
                    updated.speedBytesPerSec = smoothed
                }
            } else if updated.speedBytesPerSec == nil && prev.smoothed >= 1024 {
                updated.speedBytesPerSec = prev.smoothed
            }
        } else {
            rateHistory[record.id] = (bytes, now, 0)
        }
        return updated
    }

    nonisolated private static func lookupChromiumTotalBytes(forPartialPath path: String) -> Int64? {
        let appSupport = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let candidates = [
            "Google/Chrome/Default/History",
            "BraveSoftware/Brave-Browser/Default/History",
            "Microsoft Edge/Default/History",
            "Arc/User Data/Default/History"
        ]
        for rel in candidates {
            let dbPath = appSupport.appendingPathComponent(rel).path
            guard FileManager.default.isReadableFile(atPath: dbPath) else { continue }
            var db: OpaquePointer?
            guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
                if let db { sqlite3_close(db) }
                continue
            }
            defer { sqlite3_close(db) }
            sqlite3_busy_timeout(db, 40)
            var stmt: OpaquePointer?
            let sql = "SELECT total_bytes FROM downloads WHERE current_path = ? AND total_bytes > 0 ORDER BY id DESC LIMIT 1"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { continue }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, path, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) == SQLITE_ROW {
                let total = sqlite3_column_int64(stmt, 0)
                if total > 0 { return total }
            }
        }
        return nil
    }

    nonisolated private static func lookupFirefoxTotalBytes(forTargetPath targetPath: String) -> Int64? {
        let profilesDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Firefox/Profiles")
        guard let profiles = try? FileManager.default.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return nil }
        let fileURI = URL(fileURLWithPath: targetPath).absoluteString
        for profile in profiles {
            let dbPath = profile.appendingPathComponent("places.sqlite").path
            guard FileManager.default.isReadableFile(atPath: dbPath) else { continue }
            var db: OpaquePointer?
            guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
                if let db { sqlite3_close(db) }
                continue
            }
            defer { sqlite3_close(db) }
            sqlite3_busy_timeout(db, 40)
            var stmt: OpaquePointer?
            let sql = """
            SELECT a.content FROM moz_annos a
            JOIN moz_places p ON p.id = a.place_id
            JOIN moz_anno_attributes n ON n.id = a.anno_attribute_id
            WHERE p.url = ? AND n.name = 'downloads/metaData'
            ORDER BY a.dateAdded DESC LIMIT 1
            """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { continue }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, fileURI, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) {
                let jsonStr = String(cString: cStr)
                if let data = jsonStr.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let size = (obj["fileSize"] as? NSNumber)?.int64Value, size > 0 {
                    return size
                }
            }
        }
        return nil
    }
}

struct NotchProgressRing: View {
    let fraction: Double?
    let kind: String
    var paused: Bool = false
    var size: CGFloat = 20

    @State private var spinning = false

    static func tint(for kind: String) -> Color {
        switch kind {
        case "upload": return Color(red: 0.28, green: 0.78, blue: 1.0)
        case "airdrop": return Color(red: 0.36, green: 0.62, blue: 1.0)
        default: return Color(red: 0.22, green: 0.90, blue: 0.72)
        }
    }

    private var iconName: String {
        if paused { return "pause.fill" }
        switch kind {
        case "upload": return "arrow.up"
        case "airdrop": return "dot.radiowaves.left.and.right"
        case "download": return "arrow.down"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    var body: some View {
        let color = paused ? Color.orange : Self.tint(for: kind)
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: 2.2)
            if let fraction {
                Circle()
                    .trim(from: 0, to: min(1, max(0.04, fraction)))
                    .stroke(
                        AngularGradient(colors: [color.opacity(0.75), color], center: .center),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.25), value: fraction)
            } else {
                Circle()
                    .trim(from: 0.1, to: 0.72)
                    .stroke(
                        AngularGradient(colors: [color.opacity(0.15), color], center: .center),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .animation(paused ? .none : .linear(duration: 1.0).repeatForever(autoreverses: false), value: spinning)
                    .onAppear { if !paused { spinning = true } }
            }
            Image(systemName: iconName)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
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
                                HStack(spacing: 10) {
                                    NotchProgressRing(
                                        fraction: item.fraction,
                                        kind: item.resolvedKind,
                                        paused: item.status == "paused",
                                        size: 24
                                    )
                                    Text(item.title).fontWeight(.medium).lineLimit(1); Spacer()
                                    if let fraction = item.fraction { Text("\(Int(fraction * 100))%").monospacedDigit().foregroundStyle(NotchProgressRing.tint(for: item.resolvedKind)) }
                                    if item.status != "running" { Text(item.status.capitalized).foregroundStyle(item.status == "failed" ? .orange : item.status == "paused" ? .yellow : .mint) }
                                    if !item.id.hasPrefix("download:"), ["running", "paused"].contains(item.status) {
                                        Button { store.togglePause(item.id) } label: {
                                            Image(systemName: item.status == "paused" ? "play.fill" : "pause.fill")
                                                .font(.system(size: 11))
                                        }.buttonStyle(.plain).help(item.status == "paused" ? "Resume" : "Pause")
                                    }
                                    Button { store.dismiss(item.id) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("Hide from Auvylet")
                                }
                                if item.status == "running" || item.status == "paused" {
                                    if let fraction = item.fraction {
                                        ProgressView(value: fraction).tint(NotchProgressRing.tint(for: item.resolvedKind))
                                    }
                                }
                                if let summary = item.formattedDetailLine { Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                if let path = item.filePath { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }.font(.caption) }
                            }
                        }
                    }.padding(.vertical, 8)
                }
            }
            Text("Detects active .crdownload, .download and .part files in Downloads. Other locations, totals and paused browser downloads may be unavailable.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Scripts: write JSON into FluxBar/Progress. See docs/NOTCH_INTEGRATIONS.md.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Open progress folder") { NSWorkspace.shared.open(store.directory) }
            }
        }.padding(18).onAppear { store.start() }
    }
}
