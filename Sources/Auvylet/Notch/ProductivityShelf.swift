import SwiftUI
import AppKit
import UniformTypeIdentifiers
import QuickLookThumbnailing
import Quartz

extension Notification.Name {
    static let notchShelfDragDidBegin = Notification.Name("FluxBar.NotchShelfDragDidBegin")
    static let notchShelfDragDidEnd = Notification.Name("FluxBar.NotchShelfDragDidEnd")
}

struct NotchShelfItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var path: String
    var bookmark: Data?
    var group: UUID?
    var added = Date()
    var url: URL {
        if let bookmark {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) { return resolved }
        }
        return URL(fileURLWithPath: path)
    }
}
struct NotchShelfFolder: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var color = "Blue"
}

@MainActor
final class NotchShelfStore: ObservableObject {
    static let shared = NotchShelfStore()
    @Published private(set) var items: [NotchShelfItem] = []
    @Published private(set) var folders: [NotchShelfFolder] = []
    @Published var selection = Set<UUID>()
    @Published var error: String?
    @Published private(set) var screenshotStatus: String?
    @Published var watchScreenshots = UserDefaults.standard.object(forKey: "notch.shelf.watch") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(watchScreenshots, forKey: "notch.shelf.watch")
            if watchScreenshots { scanCaptures(initial: true) }
        }
    }
    private var anchor: UUID?
    private var screenshotTimer: Timer?
    private var knownCaptures = Set<String>()
    private var scanningCaptures = false
    private let airDropDelegate = ShelfAirDropDelegate()
    private let storageKey: String
    init(storageKey: String = "notch.shelf", watch: Bool = true) {
        self.storageKey = storageKey
        if let data = UserDefaults.standard.data(forKey: storageKey + ".items"), let decoded = try? JSONDecoder().decode([NotchShelfItem].self, from: data) { items = decoded }
        if let data = UserDefaults.standard.data(forKey: storageKey + ".folders"), let decoded = try? JSONDecoder().decode([NotchShelfFolder].self, from: data) { folders = decoded }
        if watch {
            scanCaptures(initial: true)
            let timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in Task { @MainActor in self?.scanCaptures(initial: false) } }
            timer.tolerance = 1.0
            screenshotTimer = timer
        }
    }
    func add(urls: [URL]) { add(urls) }
    var selectedURLs: [URL] { items.filter { selection.contains($0.id) }.map(\.url) }
    func add(_ urls: [URL], group: UUID? = nil) {
        for url in urls where url.isFileURL && FileManager.default.fileExists(atPath: url.path) {
            if let existing = items.firstIndex(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
                items[existing].group = group; continue
            }
            items.insert(NotchShelfItem(path: url.path, bookmark: try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil), group: group), at: 0)
        }
        save()
    }
    @discardableResult func receive(_ providers: [NSItemProvider], group: UUID? = nil) -> Bool {
        let supported = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        for provider in supported {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { value, _ in
                let url: URL?
                if let data = value as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let raw = value as? URL { url = raw }
                else if let raw = value as? String { url = URL(string: raw) }
                else { url = nil }
                if let url { Task { @MainActor in self.add([url], group: group) } }
            }
        }
        return !supported.isEmpty
    }
    func select(_ id: UUID, visible: [NotchShelfItem]) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift), let anchor, let a = visible.firstIndex(where: { $0.id == anchor }), let b = visible.firstIndex(where: { $0.id == id }) {
            selection.formUnion(visible[min(a,b)...max(a,b)].map(\.id))
        } else if flags.contains(.command) { if !selection.insert(id).inserted { selection.remove(id) }; anchor = id }
        else { selection = [id]; anchor = id }
    }
    func removeSelection() { items.removeAll { selection.contains($0.id) }; selection.removeAll(); save() }
    func remove(_ id: UUID) { items.removeAll { $0.id == id }; selection.remove(id); save() }
    func makeFolder(_ name: String = "New folder") { folders.append(NotchShelfFolder(name: name)); save() }
    func updateFolder(_ folder: NotchShelfFolder) { if let index = folders.firstIndex(where: { $0.id == folder.id }) { folders[index] = folder; save() } }
    func removeFolder(_ id: UUID) { for i in items.indices where items[i].group == id { items[i].group = nil }; folders.removeAll { $0.id == id }; save() }
    func moveSelection(to folder: UUID?) { for i in items.indices where selection.contains(items[i].id) { items[i].group = folder }; save() }
    func sortIntoFolders() {
        for index in items.indices where items[index].group == nil {
            let type = (try? items[index].url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            let name = type?.conforms(to: .image) == true ? "Images" : type?.conforms(to: .movie) == true ? "Videos" : type?.conforms(to: .audio) == true ? "Audio" : type?.conforms(to: .folder) == true ? "Folders" : "Documents"
            if !folders.contains(where: { $0.name == name }) { folders.append(NotchShelfFolder(name: name)) }
            items[index].group = folders.first(where: { $0.name == name })?.id
        }
        save()
    }
    func copySelection() { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects(selectedURLs as [NSURL]) }
    func airDropSelection() {
        let urls = selectedURLs
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        service.delegate = airDropDelegate
        let label = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
        NotchProgressStore.shared.setTransient(id: "airdrop:shelf", title: "AirDrop · \(label)", detail: "Sending via AirDrop", kind: "airdrop", fraction: nil, status: "running")
        service.perform(withItems: urls)
    }
    func moveToDiskFolder() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.prompt = "Move here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        for id in selection {
            guard let index = items.firstIndex(where: { $0.id == id }) else { continue }
            let old = items[index].url, new = folder.appendingPathComponent(old.lastPathComponent)
            if old.standardizedFileURL == new.standardizedFileURL { continue }
            if FileManager.default.fileExists(atPath: new.path) {
                self.error = "Could not move \(old.lastPathComponent): a file with that name already exists in \(folder.lastPathComponent)."
                continue
            }
            do {
                try FileManager.default.moveItem(at: old, to: new)
                items[index].path = new.path; items[index].bookmark = try? new.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            } catch { self.error = "Could not move \(old.lastPathComponent): \(error.localizedDescription)" }
        }
        save()
    }
    func open(_ url: URL) {
        if !NSWorkspace.shared.open(url) { error = "Could not open \(url.lastPathComponent). The file may have moved or been deleted. Remove it and add it again." }
    }
    func addFromPicker() {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = true; panel.canChooseDirectories = true; panel.canChooseFiles = true
        if panel.runModal() == .OK { add(panel.urls) }
    }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: storageKey + ".items"); UserDefaults.standard.set(try? JSONEncoder().encode(folders), forKey: storageKey + ".folders") }
    private func scanCaptures(initial: Bool) {
        guard watchScreenshots, !scanningCaptures else { return }
        scanningCaptures = true
        let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        let directory = custom.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        Task.detached(priority: .utility) {
            let result = Self.captureFiles(in: directory)
            await MainActor.run {
                self.scanningCaptures = false
                guard self.watchScreenshots else { return }
                guard let result else {
                    self.screenshotStatus = "Screenshot collection needs access to \(directory.lastPathComponent). Check System Settings → Privacy & Security → Files and Folders."
                    return
                }
                self.screenshotStatus = result.truncated ? "Screenshot folder has over 4,096 entries. Choose a smaller screenshot folder for complete collection." : nil
                let paths = Set(result.urls.map(\.path))
                if !initial { self.add(result.urls.filter { !self.knownCaptures.contains($0.path) }) }
                self.knownCaptures = paths
            }
        }
    }
    nonisolated private static func captureFiles(in directory: URL) -> (urls: [URL], truncated: Bool)? {
        guard FileManager.default.isReadableFile(atPath: directory.path),
              let iterator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]) else { return nil }
        var captures: [URL] = []
        var scanned = 0
        for case let url as URL in iterator {
            scanned += 1
            if scanned > 4096 { return (captures, true) }
            let name = url.lastPathComponent.lowercased()
            let mediaExtensions = ["png", "jpg", "jpeg", "heic", "tiff", "mov", "mp4", "m4v"]
            guard mediaExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if name.hasPrefix("screenshot") || name.hasPrefix("screen shot") || name.hasPrefix("screen recording") || (try? URLResourceValuesMarker.isScreenshot(url)) == true { captures.append(url) }
        }
        return (captures, false)
    }
}

private final class ShelfAirDropDelegate: NSObject, NSSharingServiceDelegate {
    func sharingService(_ sharingService: NSSharingService, willShareItems items: [Any]) {
        Task { @MainActor in
            NotchProgressStore.shared.setTransient(id: "airdrop:shelf", title: "AirDrop", detail: "Transferring \(items.count) item(s)", kind: "airdrop", fraction: nil, status: "running")
        }
    }
    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        Task { @MainActor in
            NotchProgressStore.shared.setTransient(id: "airdrop:shelf", title: "AirDrop sent", detail: "Delivered \(items.count) item(s)", kind: "airdrop", fraction: 1.0, status: "completed")
        }
    }
    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        Task { @MainActor in
            NotchProgressStore.shared.setTransient(id: "airdrop:shelf", title: "AirDrop failed", detail: error.localizedDescription, kind: "airdrop", fraction: nil, status: "failed")
        }
    }
}

private enum URLResourceValuesMarker {
    static func isScreenshot(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey])
        guard values.isRegularFile == true else { return false }
        return url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
        }
    }
}

@MainActor
private final class ShelfPreview: NSObject, @preconcurrency QLPreviewPanelDataSource {
    static let shared = ShelfPreview()
    var urls: [URL] = []
    func show(_ urls: [URL]) { self.urls = urls; guard let panel = QLPreviewPanel.shared() else { return }; panel.dataSource = self; panel.reloadData(); panel.makeKeyAndOrderFront(nil) }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { urls[index] as NSURL }
}

private struct ShelfThumbnail: View {
    let url: URL
    @State private var image: NSImage?
    var body: some View {
        Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit().frame(width: 48, height: 48)
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 96, height: 96), scale: 2, representationTypes: .thumbnail)
                if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request), !Task.isCancelled { image = representation.nsImage }
            }
    }
}

/// AppKit exports one file URL per selected item, so Finder and other apps receive the whole selection.
private struct ShelfFileDragSource: NSViewRepresentable {
    let store: NotchShelfStore
    let item: NotchShelfItem
    let visible: [NotchShelfItem]
    func makeNSView(context: Context) -> DragView { let view = DragView(); configure(view); return view }
    func updateNSView(_ view: DragView, context: Context) { configure(view) }
    private func configure(_ view: DragView) {
        view.select = { store.select(item.id, visible: visible) }
        view.open = { store.open(item.url) }
        view.isSelected = { store.selection.contains(item.id) }
        view.urls = { store.selectedURLs }
        view.preview = { ShelfPreview.shared.show([item.url]) }
        view.reveal = { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        view.remove = { store.remove(item.id) }
        view.setAccessibilityLabel(item.url.lastPathComponent)
    }
    final class DragView: NSView, NSDraggingSource {
        var select: () -> Void = {}
        var open: () -> Void = {}
        var isSelected: () -> Bool = { false }
        var urls: () -> [URL] = { [] }
        var preview: () -> Void = {}
        var reveal: () -> Void = {}
        var remove: () -> Void = {}
        private var downEvent: NSEvent?
        private var deferredSelection = false
        private var dragged = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            downEvent = event; dragged = false
            if event.clickCount == 2 { open(); deferredSelection = false; return }
            deferredSelection = isSelected() && !event.modifierFlags.contains(.command) && !event.modifierFlags.contains(.shift)
            if !deferredSelection { select() }
        }
        override func mouseUp(with event: NSEvent) {
            if deferredSelection && !dragged { select() }
            downEvent = nil
        }
        override func mouseDragged(with event: NSEvent) {
            guard !dragged, let downEvent else { return }
            guard hypot(event.locationInWindow.x - downEvent.locationInWindow.x, event.locationInWindow.y - downEvent.locationInWindow.y) > 3 else { return }
            dragged = true
            let point = convert(downEvent.locationInWindow, from: nil)
            let draggingItems = urls().enumerated().map { index, url in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                item.setDraggingFrame(NSRect(x: point.x + CGFloat(index % 4) * 5, y: point.y - 24 - CGFloat(index % 4) * 5, width: 48, height: 48), contents: NSWorkspace.shared.icon(forFile: url.path))
                return item
            }
            if !draggingItems.isEmpty {
                NotificationCenter.default.post(name: .notchShelfDragDidBegin, object: nil)
                beginDraggingSession(with: draggingItems, event: downEvent, source: self)
            }
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            NotificationCenter.default.post(name: .notchShelfDragDidEnd, object: nil)
        }
        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            for (title, selector) in [("Open", #selector(openFile)), ("Quick Look", #selector(previewFile)), ("Show in Finder", #selector(revealFile)), ("Remove from Shelf", #selector(removeFile))] {
                let item = NSMenuItem(title: title, action: selector, keyEquivalent: ""); item.target = self; menu.addItem(item)
            }
            return menu
        }
        @objc private func openFile() { open() }
        @objc private func previewFile() { preview() }
        @objc private func revealFile() { reveal() }
        @objc private func removeFile() { remove() }
    }
}

struct NotchShelfView: View {
    @ObservedObject private var store = NotchShelfStore.shared
    @State private var folder: UUID?
    @State private var isTargeted = false
    private var visible: [NotchShelfItem] { store.items.filter { $0.group == folder } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Shelf", systemImage: "tray.full").font(.headline)
                if folder != nil { Button("All folders") { folder = nil; store.selection.removeAll() } }
                Spacer()
                Button("Add…", action: store.addFromPicker)
                Button("New folder") { store.makeFolder() }
                Button("Sort", action: store.sortIntoFolders)
            }
            HStack {
                Toggle("Collect screenshots & recordings", isOn: $store.watchScreenshots).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Text("\(store.selection.count) selected").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12)], spacing: 16) {
                    if folder == nil {
                        ForEach(store.folders) { group in folderTile(group) }
                    }
                    ForEach(visible) { item in fileTile(item) }
                }.padding(8)
                if visible.isEmpty && (folder != nil || store.folders.isEmpty) {
                    VStack(spacing: 10) {
                        Image(systemName: "tray.and.arrow.down").font(.system(size: 32)).foregroundStyle(.secondary)
                        Text("Drop files here to keep them handy").font(.headline)
                        Text("Drag a file back into any app. Shelf folders organize references; your files stay in place.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).padding(30)
                }
            }.background(isTargeted ? Color.white.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                .onDrop(of: [.fileURL], isTargeted: $isTargeted) { store.receive($0, group: folder) }
            if !store.selection.isEmpty {
                HStack {
                    Button("Quick Look") { ShelfPreview.shared.show(store.selectedURLs) }
                    Button("Copy", action: store.copySelection)
                    Button("AirDrop", action: store.airDropSelection)
                    Menu("Move") {
                        Button("Folder on Mac…", action: store.moveToDiskFolder)
                        Button("Loose files") { store.moveSelection(to: nil) }
                        ForEach(store.folders) { group in Button(group.name) { store.moveSelection(to: group.id) } }
                    }
                    Spacer()
                    Button("Remove", action: store.removeSelection).help("Remove references from Shelf; original files are kept")
                }.controlSize(.small)
            }
            Text("Click to select · ⌘-click to add · Shift-click for a range · Drag files into any app").font(.caption2).foregroundStyle(.secondary)
            if store.watchScreenshots, let status = store.screenshotStatus { Text(status).font(.caption).foregroundStyle(.orange) }
            if let error = store.error { HStack { Text(error).font(.caption).foregroundStyle(.orange); Button("Dismiss") { store.error = nil } } }
        }.padding(18)
    }
    private func fileTile(_ item: NotchShelfItem) -> some View {
        VStack(spacing: 8) {
            ShelfThumbnail(url: item.url)
            Text(item.url.lastPathComponent).font(.caption).lineLimit(2).frame(height: 30)
        }.padding(10).frame(maxWidth: .infinity).background(store.selection.contains(item.id) ? Color.accentColor.opacity(0.3) : Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            .overlay(ShelfFileDragSource(store: store, item: item, visible: visible))
            .contextMenu {
                Button("Open") { store.open(item.url) }
                Button("Quick Look") { ShelfPreview.shared.show([item.url]) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                Button("Remove from Shelf") { store.remove(item.id) }
            }
            .accessibilityLabel(item.url.lastPathComponent).accessibilityAddTraits(.isButton)
    }
    private func folderTile(_ group: NotchShelfFolder) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "folder.fill").font(.system(size: 42)).foregroundStyle(folderColor(group.color))
            Text(group.name).font(.caption).lineLimit(1)
            Text("\(store.items.filter { $0.group == group.id }.count) files").font(.caption2).foregroundStyle(.secondary)
        }.padding(10).frame(maxWidth: .infinity).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle()).onTapGesture { folder = group.id; store.selection.removeAll() }
            .onDrop(of: [.fileURL], isTargeted: nil) { store.receive($0, group: group.id) }
            .contextMenu {
                Button("Rename…") {
                    let alert = NSAlert(); alert.messageText = "Rename folder"; alert.addButton(withTitle: "Rename"); alert.addButton(withTitle: "Cancel")
                    let field = NSTextField(string: group.name); field.frame = NSRect(x: 0, y: 0, width: 240, height: 24); alert.accessoryView = field
                    if alert.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty { var updated = group; updated.name = field.stringValue; store.updateFolder(updated) }
                }
                Menu("Color") { ForEach(["Blue", "Green", "Orange", "Purple", "Red"], id: \.self) { color in Button(color) { var updated = group; updated.color = color; store.updateFolder(updated) } } }
                Button("Remove folder") { store.removeFolder(group.id) }
            }
    }
    private func folderColor(_ value: String) -> Color { switch value { case "Green": return .green; case "Orange": return .orange; case "Purple": return .purple; case "Red": return .red; default: return .blue } }
}

struct NotchFavoritesView: View {
    @StateObject private var favorites = NotchShelfStore(storageKey: "notch.favorites", watch: false)
    @State private var targeted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Label("Favorites", systemImage: "star").font(.headline); Spacer(); Button("Add…", action: favorites.addFromPicker) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 18) {
                    ForEach(favorites.items) { item in
                        Button { favorites.open(item.url) } label: {
                            VStack(spacing: 9) { ShelfThumbnail(url: item.url); Text(item.url.deletingPathExtension().lastPathComponent).font(.caption).lineLimit(2) }.frame(maxWidth: .infinity).padding(12)
                        }.buttonStyle(.plain).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                            .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }; Button("Remove favorite") { favorites.remove(item.id) } }
                    }
                }
                if favorites.items.isEmpty { VStack(spacing: 10) { Image(systemName: "star").font(.largeTitle); Text("Your everyday apps, one click away").font(.headline); Text("Drop apps, folders or files here.").foregroundStyle(.secondary) }.frame(maxWidth: .infinity).padding(40) }
            }.background(targeted ? Color.white.opacity(0.08) : .clear).onDrop(of: [.fileURL], isTargeted: $targeted) { favorites.receive($0) }
            if let error = favorites.error { Text(error).font(.caption).foregroundStyle(.orange) }
        }.padding(20)
    }
}
