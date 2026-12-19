import AppKit
import SwiftUI
import Combine
import CoreAudio

enum NotchBrowserEngine: String, Sendable {
    case webkit
    case chromium
    case gecko
}

struct NotchSupportedBrowser: Identifiable, Hashable, Sendable {
    let bundleID: String
    let name: String
    let engine: NotchBrowserEngine
    var id: String { bundleID }

    static let all: [NotchSupportedBrowser] = [
        NotchSupportedBrowser(bundleID: "com.apple.Safari", name: "Safari", engine: .webkit),
        NotchSupportedBrowser(bundleID: "com.apple.SafariTechnologyPreview", name: "Safari TP", engine: .webkit),
        NotchSupportedBrowser(bundleID: "com.kagi.kagimacOS", name: "Orion", engine: .webkit),
        NotchSupportedBrowser(bundleID: "com.google.Chrome", name: "Chrome", engine: .chromium),
        NotchSupportedBrowser(bundleID: "company.thebrowser.Browser", name: "Arc", engine: .chromium),
        NotchSupportedBrowser(bundleID: "com.brave.Browser", name: "Brave", engine: .chromium),
        NotchSupportedBrowser(bundleID: "com.microsoft.edgemac", name: "Edge", engine: .chromium),
        NotchSupportedBrowser(bundleID: "com.vivaldi.Vivaldi", name: "Vivaldi", engine: .chromium),
        NotchSupportedBrowser(bundleID: "com.operasoftware.Opera", name: "Opera", engine: .chromium),
        NotchSupportedBrowser(bundleID: "org.chromium.Chromium", name: "Chromium", engine: .chromium),
        NotchSupportedBrowser(bundleID: "org.mozilla.firefox", name: "Firefox", engine: .gecko),
        NotchSupportedBrowser(bundleID: "org.mozilla.firefoxdeveloperedition", name: "Firefox Dev", engine: .gecko),
        NotchSupportedBrowser(bundleID: "org.mozilla.nightly", name: "Firefox Nightly", engine: .gecko),
        NotchSupportedBrowser(bundleID: "app.zen-browser.zen", name: "Zen", engine: .gecko)
    ]

    static func isWebKit(_ bundleID: String) -> Bool {
        all.first(where: { $0.bundleID == bundleID })?.engine == .webkit
    }
}

struct NotchMediaSession: Identifiable, Equatable {
    let id: String
    let bundleID: String
    let appName: String
    var title: String
    var artist: String
    var artworkURL: URL?
    var duration: Double
    var position: Double
    var playing: Bool
    var sampledAt = Date()
    var browserWindow: Int?
    var browserTab: Int?
    var browserURL: String?
    var browserFrame: Int?
    var firefoxBridge = false
    var systemAudioFallback = false
    var canSeek: Bool { duration > 0 }
    private var isYouTube: Bool {
        guard let host = browserURL.flatMap(URL.init(string:))?.host?.lowercased() else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
    }
    var canSkipNext: Bool { systemAudioFallback || browserWindow == nil || isYouTube }
    var canSkipPrevious: Bool { systemAudioFallback || browserWindow == nil || (firefoxBridge && isYouTube) }
    func position(at date: Date) -> Double {
        min(max(0, duration), max(0, position + (playing ? date.timeIntervalSince(sampledAt) : 0)))
    }
}

/// Automation is opt-in. We query only running applications and never launch a player.
/// Other players without a scripting interface cannot be read using a public macOS API.
@MainActor
final class NotchMediaService: ObservableObject {
    static let shared = NotchMediaService()
    @Published private(set) var sessions: [NotchMediaSession] = []
    @Published private(set) var artwork: [String: Data] = [:]
    private var artworkTrack: String?
    @Published var selectedID: String?
    @Published private(set) var error: String?
    @Published private(set) var browserSetupMessage: String?
    @Published private(set) var browserStatus: [String: String] = [:]
    @Published var enabled = (UserDefaults.standard.object(forKey: "notch.media.enabled") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "notch.media.enabled"); if enabled { start(); refresh() } else { sessions = [] } }
    }
    @Published var browserEnabled = (UserDefaults.standard.object(forKey: "notch.media.browserEnabled") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(browserEnabled, forKey: "notch.media.browserEnabled"); refresh() }
    }
    init() {
        let defaults = UserDefaults.standard
        // Existing installations accidentally excluded browser playback behind a
        // second, unchecked switch. Migrate once; later user choices are retained.
        if enabled && !defaults.bool(forKey: "notch.media.browserSetupV2") {
            browserEnabled = true
            defaults.set(true, forKey: "notch.media.browserEnabled")
        }
        defaults.set(true, forKey: "notch.media.browserSetupV2")
    }
    private let queue = DispatchQueue(label: "com.fluxbar.notch.media", qos: .utility)
    private var timer: Timer?
    private var refreshing = false
    private var generation = 0
    private var refreshTick = 0
    private var lastAudioFallback: (session: NotchMediaSession, seenAt: Date)?
    var selected: NotchMediaSession? { sessions.first { $0.id == selectedID } ?? sessions.first }
    var isPlaying: Bool { sessions.contains { $0.playing } }

    var installedBrowsers: [NotchSupportedBrowser] {
        NotchSupportedBrowser.all.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    func connectBrowser(_ browser: NotchSupportedBrowser) {
        if browser.engine == .gecko {
            setupFirefox()
            return
        }
        enabled = true
        browserEnabled = true
        let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == browser.bundleID }
        guard running else {
            browserStatus[browser.bundleID] = "Open \(browser.name) first, then click Connect."
            return
        }
        browserStatus[browser.bundleID] = "Testing…"
        let bundleID = browser.bundleID
        let name = browser.name
        let engine = browser.engine
        queue.async { [weak self] in
            let ping = Self.run("tell application id \"\(bundleID)\" to count windows")
            let statusText: String
            if let err = ping.error {
                statusText = err
            } else {
                let jsHint = engine == .webkit
                    ? "Ready. If tabs don't appear, enable Develop → Allow JavaScript from Apple Events in \(name)."
                    : "Ready. If tabs don't appear, enable View → Developer → Allow JavaScript from Apple Events in \(name)."
                statusText = jsHint
            }
            Task { @MainActor [weak self] in
                self?.browserStatus[bundleID] = statusText
                self?.refresh()
            }
        }
    }

    func setupFirefox() {
        guard let executable = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("auvylet-browser-host"),
              FileManager.default.isExecutableFile(atPath: executable.path),
              let manifest = Bundle.main.resourceURL?.appendingPathComponent("BrowserMedia/firefox/manifest.json"), FileManager.default.fileExists(atPath: manifest.path) else {
            error = "Open the packaged Auvylet app to set up Firefox/Zen playback."; return
        }
        do {
            let appSupport = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            var targets = [appSupport.appendingPathComponent("Mozilla/NativeMessagingHosts", isDirectory: true)]
            let zenDir = appSupport.appendingPathComponent("zen", isDirectory: true)
            if FileManager.default.fileExists(atPath: zenDir.path) {
                targets.append(zenDir.appendingPathComponent("NativeMessagingHosts", isDirectory: true))
            }
            let host: [String: Any] = ["name": "com.auvylet.media", "description": "Auvylet local browser media bridge", "path": executable.path, "type": "stdio", "allowed_extensions": ["auvylet-media@auvylet.local"]]
            let data = try JSONSerialization.data(withJSONObject: host, options: [.prettyPrinted, .sortedKeys])
            for directory in targets {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try data.write(to: directory.appendingPathComponent("com.auvylet.media.json"), options: .atomic)
            }
            NSWorkspace.shared.activateFileViewerSelecting([manifest])
            browserSetupMessage = "Open about:debugging#/runtime/this-firefox, click Load Temporary Add-on, and select the revealed manifest.json."
            error = nil
        } catch { self.error = "Could not set up Firefox/Zen: \(error.localizedDescription)" }
    }
    func start() {
        guard timer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        timer.tolerance = 0.8
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        ensureBrowserHostsInstalled()
        refresh()
    }

    private func ensureBrowserHostsInstalled() {
        guard let executable = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("auvylet-browser-host"),
              FileManager.default.isExecutableFile(atPath: executable.path) else { return }
        let appSupport = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)

        var geckoTargets = [appSupport.appendingPathComponent("Mozilla/NativeMessagingHosts", isDirectory: true)]
        let zenDir = appSupport.appendingPathComponent("zen", isDirectory: true)
        if FileManager.default.fileExists(atPath: zenDir.path) {
            geckoTargets.append(zenDir.appendingPathComponent("NativeMessagingHosts", isDirectory: true))
        }
        let geckoHost: [String: Any] = ["name": "com.auvylet.media", "description": "Auvylet local browser media bridge", "path": executable.path, "type": "stdio", "allowed_extensions": ["auvylet-media@auvylet.local"]]
        writeHostManifest(geckoHost, to: geckoTargets)

        let chromiumRoots = [
            "Google/Chrome",
            "BraveSoftware/Brave-Browser",
            "Microsoft Edge",
            "Arc/User Data",
            "Vivaldi",
            "Chromium",
            "com.operasoftware.Opera"
        ]
        let chromiumTargets = chromiumRoots.compactMap { rel -> URL? in
            let parent = appSupport.appendingPathComponent(rel, isDirectory: true)
            guard FileManager.default.fileExists(atPath: parent.path) else { return nil }
            return parent.appendingPathComponent("NativeMessagingHosts", isDirectory: true)
        }
        let chromiumHost: [String: Any] = [
            "name": "com.auvylet.media",
            "description": "Auvylet local browser media bridge",
            "path": executable.path,
            "type": "stdio",
            "allowed_origins": ["chrome-extension://pjalkfhoheepiahooflfbepcecgkpijf/"]
        ]
        writeHostManifest(chromiumHost, to: chromiumTargets)
    }

    private func writeHostManifest(_ host: [String: Any], to directories: [URL]) {
        guard !directories.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: host, options: [.prettyPrinted, .sortedKeys]) else { return }
        for directory in directories {
            let file = directory.appendingPathComponent("com.auvylet.media.json")
            if (try? Data(contentsOf: file)) == data { continue }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }
    func stop() { timer?.invalidate(); timer = nil; generation += 1 }
    func advance(_ amount: Int) {
        guard !sessions.isEmpty else { return }
        let index = sessions.firstIndex { $0.id == selected?.id } ?? 0
        selectedID = sessions[(index + amount + sessions.count) % sessions.count].id
    }
    func refresh() {
        guard enabled, !refreshing else { return }
        refreshing = true
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        // Scan browsers every 2s when expanded or playing, and every 4s when collapsed & idle.
        let scanBrowsers = browserEnabled && (NotchController.shared.expanded || isPlaying || refreshTick % 2 == 0)
        refreshTick &+= 1
        let currentGeneration = generation
        let knownArtworkTrack = artworkTrack
        queue.async { [weak self] in
            var result: [NotchMediaSession] = []
            var failures: [String] = []
            var musicArtwork: Data?
            var musicArtworkTrack: String?
            for (id, name) in [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music"), ("org.videolan.vlc", "VLC")] where running.contains(id) {
                let script = Self.playerScript(id: id)
                let response = Self.run(script)
                if let text = response.value, let session = Self.parsePlayer(text, id: id, name: name) {
                    result.append(session)
                    if id == "com.apple.Music" {
                        musicArtworkTrack = session.title + "\u{1f}" + session.artist
                        if musicArtworkTrack != knownArtworkTrack {
                            var artworkError: NSDictionary?
                            let script = NSAppleScript(source: "with timeout of 3 seconds\ntell application id \"com.apple.Music\" to get raw data of artwork 1 of current track\nend timeout")
                            musicArtwork = script?.executeAndReturnError(&artworkError).data
                        }
                    }
                }
                if let failure = response.error { failures.append("\(name): \(failure)") }
            }
            let chromiumSessions = scanBrowsers ? NotchFirefoxBridge.read(kind: "chromium") : []
            let chromiumActive = !chromiumSessions.isEmpty
            if scanBrowsers {
                result.append(contentsOf: chromiumSessions)
                for browser in NotchSupportedBrowser.all where browser.engine != .gecko && running.contains(browser.bundleID) {
                    if chromiumActive && browser.engine == .chromium { continue }
                    let response = Self.run(Self.browserScript(id: browser.bundleID))
                    if let text = response.value { result.append(contentsOf: Self.parseBrowser(text, id: browser.bundleID, name: browser.name)) }
                    if let failure = response.error { failures.append("\(browser.name): \(failure)") }
                }
            }
            if scanBrowsers && NotchSupportedBrowser.all.contains(where: { $0.engine == .gecko && running.contains($0.bundleID) }) {
                let firefox = NotchFirefoxBridge.read(kind: "firefox")
                result.append(contentsOf: firefox)
            }
            let coveredBundles = Set(result.map(\.bundleID))
            let audioSessions = Self.detectActiveAudioSessions(excludingBundleIDs: coveredBundles)
            result.append(contentsOf: audioSessions)
            let final = result.sorted { $0.playing && !$1.playing }
            let failure = failures.isEmpty ? nil : failures.joined(separator: "\n")
            let receivedArtwork = musicArtwork
            let receivedArtworkTrack = musicArtworkTrack
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshing = false
                guard self.enabled, currentGeneration == self.generation else { return }
                if receivedArtworkTrack != self.artworkTrack {
                    self.artworkTrack = receivedArtworkTrack
                    self.artwork["com.apple.Music"] = receivedArtwork
                }
                var merged = final
                if let activeAudio = audioSessions.first {
                    self.lastAudioFallback = (activeAudio, Date())
                } else if merged.isEmpty, let cached = self.lastAudioFallback, Date().timeIntervalSince(cached.seenAt) < 15 {
                    var paused = cached.session
                    paused.playing = false
                    merged = [paused]
                }
                self.sessions = merged
                self.error = failure
                let currentSelected = merged.first(where: { $0.id == self.selectedID })
                if currentSelected == nil {
                    self.selectedID = merged.first?.id
                } else if currentSelected?.playing == false, let activePlaying = merged.first(where: { $0.playing }) {
                    // Auto-switch from a paused player (e.g. Spotify) to an actively playing session (e.g. Safari/Firefox).
                    self.selectedID = activePlaying.id
                }
            }
        }
    }
    func control(_ action: String, position: Double? = nil) {
        guard let session = selected else {
            Self.sendSystemMediaControl(action)
            return
        }
        if session.systemAudioFallback || (session.browserWindow != nil && !session.firefoxBridge && session.duration == 0 && !session.canSeek && action != "seek") {
            // Zero-setup playback control via macOS system media keys.
            Self.sendSystemMediaControl(action)
            return
        }
        if session.firefoxBridge {
            let issue = NotchFirefoxBridge.control(action, session: session, position: position)
            error = issue
            return
        }
        let command: String
        if let window = session.browserWindow, let tab = session.browserTab {
            let js: String
            switch action {
            case "playpause": js = "(()=>{const v=\(Self.browserMediaSelection);if(v){v.paused?v.play():v.pause();}})()"
            case "next": js = "document.querySelector('.ytp-next-button')?.click()"
            case "previous": js = "document.querySelector('.ytp-prev-button')?.click()"
            case "seek": js = "(()=>{const v=\(Self.browserMediaSelection);if(v)v.currentTime=\(max(0, position ?? 0));})()"
            default: return
            }
            let execute = NotchSupportedBrowser.isWebKit(session.bundleID) ? "do JavaScript \(Self.quote(js)) in tab \(tab) of window id \(window)" : "execute tab \(tab) of window id \(window) javascript \(Self.quote(js))"
            if let expectedURL = session.browserURL {
                command = "tell application id \(Self.quote(session.bundleID))\nif URL of tab \(tab) of window id \(window) is not \(Self.quote(expectedURL)) then error \"This tab moved. Please try again.\"\n\(execute)\nend tell"
            } else {
                command = "tell application id \(Self.quote(session.bundleID)) to \(execute)"
            }
        } else {
            let verb: String
            switch action {
            case "playpause": verb = session.bundleID == "org.videolan.vlc" ? "play" : "playpause"
            case "next": verb = session.bundleID == "org.videolan.vlc" ? "next" : "next track"
            case "previous": verb = session.bundleID == "org.videolan.vlc" ? "previous" : "previous track"
            case "seek": verb = session.bundleID == "org.videolan.vlc" ? "set current time to \(Int(max(0, position ?? 0)))" : "set player position to \(max(0, position ?? 0))"
            default: return
            }
            command = "tell application id \(Self.quote(session.bundleID)) to \(verb)"
        }
        queue.async { [weak self] in
            let response = Self.run(command)
            Task { @MainActor in self?.error = response.error; self?.refresh() }
        }
    }

    static func sendSystemMediaControl(_ action: String) {
        let key: Int32
        switch action {
        case "playpause": key = 16 // NX_KEYTYPE_PLAY
        case "next": key = 17      // NX_KEYTYPE_NEXT
        case "previous": key = 18  // NX_KEYTYPE_PREVIOUS
        default: return
        }
        func post(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = Int((key << 16) | (down ? 0xA00 : 0xB00))
            guard let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1) else { return }
            event.cgEvent?.post(tap: .cghidEventTap)
        }
        post(down: true)
        post(down: false)
    }

    nonisolated private static func detectActiveAudioSessions(excludingBundleIDs excluded: Set<String>) -> [NotchMediaSession] {
        guard #available(macOS 14.2, *) else { return [] }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioObjectID>.size else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let status = objects.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, $0.baseAddress!)
        }
        guard status == noErr else { return [] }

        let ignoredBundles: Set<String> = [
            "com.fluxbar.FluxBar", "com.apple.controlcenter", "com.apple.systemuiserver",
            "com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.notificationcenterui",
            "com.apple.WebKit.GPU", "com.apple.WebKit.WebContent", "com.apple.WebKit.Networking"
        ]
        let windowTitles = activeWindowTitlesByPID()
        var sessions: [NotchMediaSession] = []
        var seenBundles = Set<String>()

        for object in objects {
            let runningOutput: UInt32 = readAudioProperty(object, kAudioProcessPropertyIsRunningOutput) ?? 0
            guard runningOutput != 0 else { continue }
            let pid: pid_t = readAudioProperty(object, kAudioProcessPropertyPID) ?? 0
            guard pid > 0, let app = NSRunningApplication(processIdentifier: pid),
                  let bundleID = app.bundleIdentifier,
                  !excluded.contains(bundleID),
                  !ignoredBundles.contains(bundleID),
                  !bundleID.contains(".WebKit."),
                  !bundleID.hasSuffix(".helper"),
                  seenBundles.insert(bundleID).inserted else { continue }

            let appName = app.localizedName ?? bundleID.split(separator: ".").last.map(String.init) ?? "Audio"
            let rawTitle = windowTitles[pid]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanedTitle = cleanWindowTitle(rawTitle, appName: appName)
            sessions.append(NotchMediaSession(
                id: "audio:\(bundleID)",
                bundleID: bundleID,
                appName: appName,
                title: cleanedTitle ?? "Playing in \(appName)",
                artist: cleanedTitle == nil ? "System audio" : appName,
                artworkURL: nil,
                duration: 0,
                position: 0,
                playing: true,
                systemAudioFallback: true
            ))
        }
        return sessions
    }

    nonisolated private static func readAudioProperty<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        return withUnsafeTemporaryAllocation(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment) { buffer in
            var size = UInt32(MemoryLayout<T>.size)
            guard let base = buffer.baseAddress,
                  AudioObjectGetPropertyData(object, &address, 0, nil, &size, base) == noErr else { return nil }
            return base.load(as: T.self)
        }
    }

    nonisolated private static func activeWindowTitlesByPID() -> [pid_t: String] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }
        var titles: [pid_t: String] = [:]
        for info in list {
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  titles[pid] == nil,
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let name = info[kCGWindowName as String] as? String, !name.isEmpty else { continue }
            titles[pid] = name
        }
        return titles
    }

    nonisolated private static func cleanWindowTitle(_ raw: String?, appName: String) -> String? {
        guard var title = raw, !title.isEmpty else { return nil }
        for suffix in [" — Mozilla Firefox", " - Mozilla Firefox", " - Google Chrome", " - Microsoft Edge", " - Brave", " - Vivaldi", " — Zen Browser"] {
            if title.hasSuffix(suffix) {
                title = String(title.dropLast(suffix.count))
                break
            }
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == appName ? nil : trimmed
    }
    nonisolated private static func quote(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    nonisolated private static func run(_ source: String) -> (value: String?, error: String?) {
        var error: NSDictionary?
        let script = NSAppleScript(source: "with timeout of 3 seconds\n\(source)\nend timeout")
        let result = script?.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int
            if code == -1743 { return (nil, "Allow Auvylet in System Settings → Privacy & Security → Automation.") }
            return (nil, (error[NSAppleScript.errorMessage] as? String) ?? "Could not read media. Try again.")
        }
        return (result?.stringValue, nil)
    }
    nonisolated private static func playerScript(id: String) -> String {
        if id == "org.videolan.vlc" {
            // Verified against VLC's shipped vlc.scriptSuite and scriptTerminology.
            return """
            tell application id "org.videolan.vlc"
                set itemName to name of current item
                if itemName is missing value then return ""
                if itemName is "" then return ""
                set sep to ASCII character 31
                set playbackState to "paused"
                if playing then set playbackState to "playing"
                return itemName & sep & "VLC" & sep & (duration of current item as text) & sep & (current time as text) & sep & playbackState & sep & ""
            end tell
            """
        }
        let artwork = id == "com.spotify.client" ? "set artURL to artwork url of t" : "set artURL to \"\""
        return """
        tell application id "\(id)"
            if player state is stopped then return ""
            set t to current track
            set sep to ASCII character 31
            \(artwork)
            return (name of t as text) & sep & (artist of t as text) & sep & (duration of t as text) & sep & (player position as text) & sep & (player state as text) & sep & artURL
        end tell
        """
    }
    nonisolated private static func finiteNumber(_ value: String) -> Double {
        guard let number = Double(value), number.isFinite else { return 0 }
        return max(0, number)
    }
    nonisolated static func parsePlayer(_ value: String, id: String, name: String) -> NotchMediaSession? {
        let fields = value.components(separatedBy: "\u{1f}")
        guard fields.count == 6, !fields[0].isEmpty else { return nil }
        let duration = (Double(fields[2]) ?? 0) / (id == "com.spotify.client" ? 1000 : 1)
        return NotchMediaSession(id: id, bundleID: id, appName: name, title: fields[0], artist: fields[1], artworkURL: URL(string: fields[5]), duration: duration.isFinite ? max(0, duration) : 0, position: finiteNumber(fields[3]), playing: fields[4] == "playing")
    }
    nonisolated static let browserMediaSelection = """
    (()=>{const all=[];const visit=d=>{all.push(...d.querySelectorAll('video,audio'));for(const f of d.querySelectorAll('iframe')){try{if(f.contentDocument)visit(f.contentDocument)}catch{}}};visit(document);return all.filter(v=>v.currentSrc||v.readyState>0).sort((a,b)=>Number(!b.paused&&!b.ended)-Number(!a.paused&&!a.ended)||(b.duration||0)-(a.duration||0))[0]})()
    """
    nonisolated private static func browserScript(id: String) -> String {
        let js = """
        JSON.stringify((()=>{const v=\(browserMediaSelection);if(!v)return null;const m=navigator.mediaSession?.metadata;let art=m?.artwork?.slice(-1)[0]?.src||'';if(!art){try{const u=new URL(location.href);const vid=u.searchParams.get('v')||u.pathname.match(/^\\/(?:shorts|embed|live)\\/([^/?]+)/)?.[1];if((u.hostname.endsWith('youtube.com')||u.hostname==='youtu.be')&&vid)art='https://i.ytimg.com/vi/'+vid+'/hqdefault.jpg';}catch{}}if(!art){const og=document.querySelector("meta[property='og:image'],meta[name='twitter:image']")?.getAttribute('content');if(og&&og.startsWith('https://'))art=og;}if(!art&&v.poster&&v.poster.startsWith('https://'))art=v.poster;return {url:location.href,title:m?.title||document.title,artist:m?.artist||location.hostname,art,duration:Number.isFinite(v.duration)?v.duration:0,position:v.currentTime||0,playing:!v.paused&&!v.ended}})())
        """
        let execute = NotchSupportedBrowser.isWebKit(id) ? "do JavaScript \(quote(js)) in tab ti of w" : "execute tab ti of w javascript \(quote(js))"
        return """
        set output to ""
        tell application id "\(id)"
            repeat with w in windows
                repeat with ti from 1 to count of tabs of w
                    try
                        set pageURL to URL of tab ti of w
                        if pageURL starts with "https://" or pageURL starts with "http://" then
                            set payload to \(execute)
                            if payload is not "null" then set output to output & (id of w as text) & (ASCII character 31) & (ti as text) & (ASCII character 31) & payload & (ASCII character 30)
                        end if
                    on error errorText number errorCode
                        if errorCode is -1743 or errorCode is -1712 then error errorText number errorCode
                        if errorCode is -10000 then
                            set tabTitle to ""
                            try
                                set tabTitle to \(NotchSupportedBrowser.isWebKit(id) ? "name of tab ti of w" : "title of tab ti of w")
                            end try
                            if tabTitle is not "" and (pageURL contains "youtube.com" or pageURL contains "youtu.be" or pageURL contains "music.apple.com" or pageURL contains "open.spotify.com" or pageURL contains "soundcloud.com" or pageURL contains "twitch.tv") then
                                set gs to ASCII character 29
                                set fallbackPayload to "TAB" & gs & pageURL & gs & tabTitle
                                set output to output & (id of w as text) & (ASCII character 31) & (ti as text) & (ASCII character 31) & fallbackPayload & (ASCII character 30)
                            end if
                        end if
                    end try
                end repeat
            end repeat
        end tell
        return output
        """
    }
    nonisolated static func parseBrowser(_ value: String, id: String, name: String) -> [NotchMediaSession] {
        value.components(separatedBy: "\u{1e}").compactMap { record in
            let fields = record.components(separatedBy: "\u{1f}")
            guard fields.count == 3, let window = Int(fields[0]), let tab = Int(fields[1]) else { return nil }
            if fields[2].hasPrefix("TAB\u{1d}") {
                let parts = fields[2].components(separatedBy: "\u{1d}")
                guard parts.count >= 3, !parts[2].isEmpty else { return nil }
                let host = URL(string: parts[1])?.host ?? name
                return NotchMediaSession(id: "\(id):\(window):\(tab)", bundleID: id, appName: name, title: parts[2], artist: host, artworkURL: youtubeThumbnailURL(for: parts[1]), duration: 0, position: 0, playing: false, browserWindow: window, browserTab: tab, browserURL: parts[1])
            }
            guard let data = fields[2].data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let title = json["title"] as? String else { return nil }
            let pageURL = json["url"] as? String
            let artURL = (json["art"] as? String).flatMap(URL.init(string:)) ?? pageURL.flatMap(youtubeThumbnailURL(for:))
            return NotchMediaSession(id: "\(id):\(window):\(tab)", bundleID: id, appName: name, title: title, artist: json["artist"] as? String ?? "", artworkURL: artURL, duration: json["duration"] as? Double ?? 0, position: json["position"] as? Double ?? 0, playing: json["playing"] as? Bool ?? false, browserWindow: window, browserTab: tab, browserURL: pageURL)
        }
    }

    nonisolated static func youtubeThumbnailURL(for pageURL: String) -> URL? {
        guard let url = URL(string: pageURL), let host = url.host?.lowercased() else { return nil }
        if host == "youtu.be", let id = url.pathComponents.dropFirst().first, !id.isEmpty {
            return URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
        }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if let v = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value, !v.isEmpty {
                return URL(string: "https://i.ytimg.com/vi/\(v)/hqdefault.jpg")
            }
            let parts = url.pathComponents
            if parts.count >= 3, ["shorts", "embed", "live"].contains(parts[1]), !parts[2].isEmpty {
                return URL(string: "https://i.ytimg.com/vi/\(parts[2])/hqdefault.jpg")
            }
        }
        return nil
    }
}

/// Explicit browser-extension integration. All snapshots and commands stay local.
enum NotchFirefoxBridge {
    static var directory: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FluxBar/BrowserMedia", isDirectory: true) }
    static var isConnected: Bool { isConnected(kind: "firefox") }
    static func isConnected(kind: String) -> Bool {
        snapshot(kind: kind).map { timestamp($0).map { (-5...8).contains(Date().timeIntervalSince($0)) } ?? false } ?? false
    }
    private static func timestamp(_ state: [String: Any]) -> Date? {
        if let seconds = state["updatedAt"] as? Double, seconds.isFinite { return Date(timeIntervalSince1970: seconds) }
        if let text = state["updatedAt"] as? String {
            let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
        }
        return nil
    }
    private static func snapshot(kind: String = "firefox") -> [String: Any]? {
        let filename = kind == "chromium" ? "chromium.json" : "firefox.json"
        let url = directory.appendingPathComponent(filename)
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= 1_000_000,
              let data = try? Data(contentsOf: url), let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return state
    }
    static func read(kind: String = "firefox") -> [NotchMediaSession] {
        snapshot(kind: kind).map { parse($0, now: Date(), kind: kind) } ?? []
    }
    static func parse(_ state: [String: Any], now: Date, kind: String = "firefox") -> [NotchMediaSession] {
        guard let date = timestamp(state), (-5...8).contains(now.timeIntervalSince(date)), let items = state["sessions"] as? [[String: Any]] else { return [] }
        let isChromium = kind == "chromium"
        let bundleID = isChromium ? "com.google.Chrome" : "org.mozilla.firefox"
        let appName = isChromium ? "Browser" : "Firefox"
        return items.prefix(100).compactMap { item in
            guard let window = item["window"] as? Int, let tab = item["tab"] as? Int, tab >= 0,
                  let title = item["title"] as? String, !title.isEmpty, let page = item["url"] as? String,
                  let url = URL(string: page), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            func number(_ name: String) -> Double { let value = (item[name] as? NSNumber)?.doubleValue ?? 0; return value.isFinite ? max(0, value) : 0 }
            let artURL = (item["art"] as? String).flatMap(URL.init(string:)) ?? NotchMediaService.youtubeThumbnailURL(for: page)
            return NotchMediaSession(id: "\(bundleID):\(window):\(tab):\(item["frame"] as? Int ?? 0)", bundleID: bundleID, appName: appName, title: String(title.prefix(4000)),
                artist: (item["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (url.host ?? appName), artworkURL: artURL,
                duration: number("duration"), position: number("position"), playing: item["playing"] as? Bool ?? false,
                sampledAt: date, browserWindow: window, browserTab: tab, browserURL: page, browserFrame: item["frame"] as? Int ?? 0, firefoxBridge: true)
        }
    }
    static func control(_ action: String, session: NotchMediaSession, position: Double?) -> String? {
        let isChromium = session.id.hasPrefix("com.google.Chrome:")
        let kind = isChromium ? "chromium" : "firefox"
        let commandFilename = isChromium ? "chromium-command.json" : "command.json"
        guard ["playpause", "next", "previous", "seek"].contains(action), let window = session.browserWindow, let tab = session.browserTab,
              let url = session.browserURL, read(kind: kind).contains(where: { $0.id == session.id && $0.browserURL == url }) else {
            return "Browser extension disconnected or this tab moved. Refresh and try again."
        }
        var command: [String: Any] = ["id": UUID().uuidString, "window": window, "tab": tab, "frame": session.browserFrame ?? 0, "url": url, "action": action, "createdAt": Date().timeIntervalSince1970]
        if let position, position.isFinite { command["position"] = min(max(0, position), max(0, session.duration)) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent(commandFilename)
            try JSONSerialization.data(withJSONObject: command).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return nil
        } catch { return "Could not send the browser control: \(error.localizedDescription)" }
    }
}
