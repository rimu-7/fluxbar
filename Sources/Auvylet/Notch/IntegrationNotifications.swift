import AppKit
import SwiftUI
import SQLite3

struct NotchNotification: Identifiable, Equatable, Sendable {
    let id: String
    let bundleID: String
    let title: String
    let message: String
    let date: Date
    var isRead = false
    var appName: String { bundleID.split(separator: ".").last.map(String.init) ?? "Auvylet" }
}

/// Only reads the system database. Dismissal is private to FluxBar.
enum NotchNotificationReader {
    static func decode(id: String, app: String, data: Data, date: Date) -> NotchNotification? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let request = plist["req"] as? [String: Any] else { return nil }
        func string(_ key: String) -> String { (request[key] as? String) ?? (request[key] as? [String])?.first ?? "" }
        let title = string("titl")
        let message = [string("subt"), string("body")].filter { !$0.isEmpty }.joined(separator: "\n")
        guard !title.isEmpty || !message.isEmpty else { return nil }
        return NotchNotification(id: id, bundleID: app, title: title, message: message, date: date)
    }
    static func read(paths suppliedPaths: [String]? = nil) throws -> [NotchNotification] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var paths = [home.appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db").path]
        var buffer = [CChar](repeating: 0, count: 4096)
        if confstr(_CS_DARWIN_USER_DIR, &buffer, buffer.count) > 0 {
            paths.append(String(cString: buffer) + "com.apple.notificationcenter/db2/db")
        }
        var lastError: Error?
        for path in suppliedPaths ?? paths {
            var database: OpaquePointer?
            guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let database else {
                if let database { sqlite3_close(database) }
                continue
            }
            defer { sqlite3_close(database) }
            sqlite3_busy_timeout(database, 250)
            var statement: OpaquePointer?
            let query = "SELECT hex(r.uuid), COALESCE(a.identifier, ''), r.data, r.delivered_date FROM record r LEFT JOIN app a ON a.app_id = r.app_id ORDER BY r.delivered_date DESC LIMIT 100"
            guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else {
                lastError = NSError(domain: "FluxBarNotifications", code: 2, userInfo: [NSLocalizedDescriptionKey: "This Notification Center database format is not supported. macOS can change its private schema."])
                continue
            }
            defer { sqlite3_finalize(statement) }
            var items: [NotchNotification] = []
            var step = sqlite3_step(statement)
            while step == SQLITE_ROW {
                defer { step = sqlite3_step(statement) }
                guard let identity = sqlite3_column_text(statement, 0),
                      let bytes = sqlite3_column_blob(statement, 2) else { continue }
                let app = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
                let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 2)))
                if let item = decode(id: String(cString: identity), app: app.isEmpty ? "com.apple.system" : app, data: data,
                                     date: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, 3))) { items.append(item) }
            }
            if step == SQLITE_DONE {
                return items
            }
            lastError = NSError(domain: "FluxBarNotifications", code: Int(step), userInfo: [NSLocalizedDescriptionKey: "Notification Center could not be read (SQLite \(step)). Retry in a moment; if it persists, check Full Disk Access and restart Auvylet."])
        }
        throw lastError ?? NSError(domain: "FluxBarNotifications", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot read Notification Center. Enable Full Disk Access for Auvylet, then retry. This macOS version may use a different database location."])
    }
}

@MainActor
final class NotchNotificationStore: ObservableObject {
    static let shared = NotchNotificationStore()
    @Published private(set) var notifications: [NotchNotification] = []
    @Published private(set) var banner: NotchNotification?
    @Published private(set) var error: String?
    @Published var enabled = UserDefaults.standard.bool(forKey: "notch.notifications.enabled") {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "notch.notifications.enabled")
            if enabled { refresh() }
            else {
                queue.removeAll { !$0.id.hasPrefix("flux:") }
                if let banner, !banner.id.hasPrefix("flux:") { dismissBanner() }
                error = nil
            }
        }
    }
    var unreadCount: Int { notifications.filter { !$0.isRead }.count }
    private var seen = Set<String>()
    private var dismissedOrder: [String] = UserDefaults.standard.stringArray(forKey: "notch.notifications.dismissed") ?? []
    private var readOrder: [String] = UserDefaults.standard.stringArray(forKey: "notch.notifications.read") ?? []
    private lazy var dismissed = Set(dismissedOrder)
    private lazy var readIDs = Set(readOrder)
    private var queue: [NotchNotification] = []
    private var polling: Timer?
    private var bannerTask: Task<Void, Never>?
    private var fetching = false
    private var primed = false
    func start() {
        guard polling == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        timer.tolerance = 1.5
        polling = timer
        refresh()
    }
    func refresh() {
        guard enabled, !fetching else { return }
        fetching = true
        Task {
            let result = await Task.detached(priority: .utility) { Result { try NotchNotificationReader.read() } }.value
            fetching = false
            guard enabled else { return }
            switch result {
            case .success(let items):
                error = nil
                let fresh = items.filter { !seen.contains($0.id) && !dismissed.contains($0.id) }
                let local = notifications.filter { $0.id.hasPrefix("flux:") }
                notifications = (items.filter { !dismissed.contains($0.id) }.map { item in
                    var item = item; item.isRead = readIDs.contains(item.id); return item
                } + local).sorted { $0.date > $1.date }
                if primed { fresh.reversed().forEach(enqueue) }
                seen.formUnion(items.map(\.id)); primed = true
            case .failure(let issue): error = issue.localizedDescription
            }
        }
    }
    func post(id: String, title: String, message: String, bundleID: String = "com.fluxbar.FluxBar") {
        let id = "flux:" + id
        guard !seen.contains(id) else { return }
        seen.insert(id)
        let item = NotchNotification(id: id, bundleID: bundleID, title: title, message: message, date: Date())
        notifications.insert(item, at: 0); notifications = Array(notifications.prefix(100)); enqueue(item)
    }
    private func enqueue(_ item: NotchNotification) { queue.append(item); showNext() }
    private func showNext() {
        guard banner == nil, !queue.isEmpty else { return }
        banner = queue.removeFirst()
        bannerTask = Task { try? await Task.sleep(nanoseconds: 5_000_000_000); guard !Task.isCancelled else { return }; banner = nil; showNext() }
    }
    func dismissBanner() { bannerTask?.cancel(); banner = nil; showNext() }
    func markRead() {
        var added = false
        for index in notifications.indices {
            notifications[index].isRead = true
            let id = notifications[index].id
            if readIDs.insert(id).inserted {
                readOrder.append(id)
                added = true
            }
        }
        if added {
            if readOrder.count > 500 {
                readOrder = Array(readOrder.suffix(500))
                readIDs = Set(readOrder)
            }
            UserDefaults.standard.set(readOrder, forKey: "notch.notifications.read")
        }
    }
    func remove(_ item: NotchNotification) {
        if dismissed.insert(item.id).inserted {
            dismissedOrder.append(item.id)
            if dismissedOrder.count > 500 {
                dismissedOrder = Array(dismissedOrder.suffix(500))
                dismissed = Set(dismissedOrder)
            }
            UserDefaults.standard.set(dismissedOrder, forKey: "notch.notifications.dismissed")
        }
        notifications.removeAll { $0.id == item.id }; queue.removeAll { $0.id == item.id }
        if banner?.id == item.id { dismissBanner() }
    }
    func clearAll() {
        guard !notifications.isEmpty else { return }
        for item in notifications {
            if dismissed.insert(item.id).inserted { dismissedOrder.append(item.id) }
        }
        if dismissedOrder.count > 500 {
            dismissedOrder = Array(dismissedOrder.suffix(500))
            dismissed = Set(dismissedOrder)
        }
        UserDefaults.standard.set(dismissedOrder, forKey: "notch.notifications.dismissed")
        notifications.removeAll()
        queue.removeAll()
        dismissBanner()
    }
    func open(_ item: NotchNotification) {
        dismissBanner()
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
    func copy(_ item: NotchNotification) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.title + "\n" + item.message, forType: .string) }
}

struct NotchNotificationsView: View {
    @ObservedObject private var store = NotchNotificationStore.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Notifications", systemImage: "bell").font(.headline)
                Text("\(store.unreadCount) new").foregroundStyle(.secondary)
                Spacer()
                Button("Clear all", action: store.clearAll).disabled(store.notifications.isEmpty)
            }
            Toggle("Read Notification Center on this Mac", isOn: $store.enabled)
            if let error = store.error {
                Text(error).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Full Disk Access…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!) }
                    Button("Retry", action: store.refresh)
                }
            }
            if store.notifications.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bell.slash").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("All caught up").font(.headline)
                    Text("New alerts appear here when local notification access is enabled.").foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, minHeight: 125)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.notifications) { item in
                            HStack(alignment: .top, spacing: 12) {
                                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 30, height: 30)
                                } else { Image(systemName: "bell.fill").frame(width: 30, height: 30) }
                                Button { store.open(item) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack { Text(item.title.isEmpty ? item.appName : item.title).fontWeight(.semibold); Spacer(); Text(item.date, style: .time).font(.caption).foregroundStyle(.secondary) }
                                        Text(item.message).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Menu { Button("Copy text") { store.copy(item) }; Button("Remove") { store.remove(item) } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).frame(width: 24)
                            }.padding(12).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }
            Text("Read locally; nothing is uploaded. Clear and Remove dismiss only Auvylet’s copies. For notch-only alerts, set an app’s alert style to None and keep Show in Notification Center enabled.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(18).onAppear { store.start(); store.markRead() }.onChange(of: store.notifications.count) { _ in store.markRead() }
    }
}
