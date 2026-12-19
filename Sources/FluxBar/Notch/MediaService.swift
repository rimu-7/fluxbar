import AppKit
import SwiftUI
import Combine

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
    var canSeek: Bool { duration > 0 }
    private var isYouTube: Bool {
        guard let host = browserURL.flatMap(URL.init(string:))?.host?.lowercased() else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
    }
    var canSkipNext: Bool { browserWindow == nil || isYouTube }
    var canSkipPrevious: Bool { browserWindow == nil || (firefoxBridge && isYouTube) }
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
    @Published var enabled = UserDefaults.standard.bool(forKey: "notch.media.enabled") {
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
    var selected: NotchMediaSession? { sessions.first { $0.id == selectedID } ?? sessions.first }
    var isPlaying: Bool { sessions.contains { $0.playing } }

    func setupFirefox() {
        guard let executable = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("auvylet-browser-host"),
              FileManager.default.isExecutableFile(atPath: executable.path),
              let manifest = Bundle.main.resourceURL?.appendingPathComponent("BrowserMedia/firefox/manifest.json"), FileManager.default.fileExists(atPath: manifest.path) else {
            error = "Open the packaged Auvylet app to set up Firefox playback."; return
        }
        do {
            let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Mozilla/NativeMessagingHosts", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let host: [String: Any] = ["name": "com.auvylet.media", "description": "Auvylet local browser media bridge", "path": executable.path, "type": "stdio", "allowed_extensions": ["auvylet-media@auvylet.local"]]
            try JSONSerialization.data(withJSONObject: host, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("com.auvylet.media.json"), options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([manifest])
            browserSetupMessage = "In Firefox open about:debugging → This Firefox → Load Temporary Add-on, then choose the revealed manifest.json. Allow its media/tab permissions. Firefox removes temporary add-ons when it restarts."
            error = nil
        } catch { self.error = "Could not set up Firefox: \(error.localizedDescription)" }
    }
    func start() {
        guard timer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        timer.tolerance = 0.8
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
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
        // Throttle heavy multi-tab browser JS scans when the notch is collapsed and nothing is playing.
        let scanBrowsers = browserEnabled && (NotchController.shared.expanded || isPlaying || refreshTick % 3 == 0)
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
            if scanBrowsers {
                for (id, name) in [("com.google.Chrome", "Chrome"), ("com.apple.Safari", "Safari"), ("company.thebrowser.Browser", "Arc")] where running.contains(id) {
                    let response = Self.run(Self.browserScript(id: id))
                    if let text = response.value { result.append(contentsOf: Self.parseBrowser(text, id: id, name: name)) }
                    if let failure = response.error { failures.append("\(name): \(failure)") }
                }
            }
            if scanBrowsers && running.contains("org.mozilla.firefox") {
                let firefox = NotchFirefoxBridge.read()
                result.append(contentsOf: firefox)
                if firefox.isEmpty && result.isEmpty && !NotchFirefoxBridge.isConnected {
                    failures.append("Firefox needs the browser add-on. Choose Set up Firefox to connect its tabs.")
                }
            }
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
                self.sessions = final
                self.error = failure
                if !final.contains(where: { $0.id == self.selectedID }) { self.selectedID = final.first?.id }
            }
        }
    }
    func control(_ action: String, position: Double? = nil) {
        guard let session = selected else {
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
            let execute = session.bundleID == "com.apple.Safari" ? "do JavaScript \(Self.quote(js)) in tab \(tab) of window id \(window)" : "execute tab \(tab) of window id \(window) javascript \(Self.quote(js))"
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
        JSON.stringify((()=>{const v=\(browserMediaSelection);if(!v)return null;const m=navigator.mediaSession?.metadata;return {url:location.href,title:m?.title||document.title,artist:m?.artist||location.hostname,art:m?.artwork?.slice(-1)[0]?.src||'',duration:Number.isFinite(v.duration)?v.duration:0,position:v.currentTime||0,playing:!v.paused&&!v.ended}})())
        """
        let execute = id == "com.apple.Safari" ? "do JavaScript \(quote(js)) in tab ti of w" : "execute tab ti of w javascript \(quote(js))"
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
                        if errorCode is -10000 then error "Enable Allow JavaScript from Apple Events in the browser's developer menu." number errorCode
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
            guard fields.count == 3, let window = Int(fields[0]), let tab = Int(fields[1]), let data = fields[2].data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let title = json["title"] as? String else { return nil }
            return NotchMediaSession(id: "\(id):\(window):\(tab)", bundleID: id, appName: name, title: title, artist: json["artist"] as? String ?? "", artworkURL: (json["art"] as? String).flatMap(URL.init(string:)), duration: json["duration"] as? Double ?? 0, position: json["position"] as? Double ?? 0, playing: json["playing"] as? Bool ?? false, browserWindow: window, browserTab: tab, browserURL: json["url"] as? String)
        }
    }
}

/// Explicit browser-extension integration. All snapshots and commands stay local.
enum NotchFirefoxBridge {
    static var directory: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FluxBar/BrowserMedia", isDirectory: true) }
    static var isConnected: Bool { snapshot().map { timestamp($0).map { (-5...8).contains(Date().timeIntervalSince($0)) } ?? false } ?? false }
    private static func timestamp(_ state: [String: Any]) -> Date? {
        if let seconds = state["updatedAt"] as? Double, seconds.isFinite { return Date(timeIntervalSince1970: seconds) }
        if let text = state["updatedAt"] as? String {
            let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
        }
        return nil
    }
    private static func snapshot() -> [String: Any]? {
        let url = directory.appendingPathComponent("firefox.json")
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= 1_000_000,
              let data = try? Data(contentsOf: url), let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return state
    }
    static func read() -> [NotchMediaSession] { snapshot().map { parse($0, now: Date()) } ?? [] }
    static func parse(_ state: [String: Any], now: Date) -> [NotchMediaSession] {
        guard let date = timestamp(state), (-5...8).contains(now.timeIntervalSince(date)), let items = state["sessions"] as? [[String: Any]] else { return [] }
        return items.prefix(100).compactMap { item in
            guard let window = item["window"] as? Int, let tab = item["tab"] as? Int, tab >= 0,
                  let title = item["title"] as? String, !title.isEmpty, let page = item["url"] as? String,
                  let url = URL(string: page), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            func number(_ name: String) -> Double { let value = (item[name] as? NSNumber)?.doubleValue ?? 0; return value.isFinite ? max(0, value) : 0 }
            return NotchMediaSession(id: "org.mozilla.firefox:\(window):\(tab):\(item["frame"] as? Int ?? 0)", bundleID: "org.mozilla.firefox", appName: "Firefox", title: String(title.prefix(4000)),
                artist: (item["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (url.host ?? "Firefox"), artworkURL: (item["art"] as? String).flatMap(URL.init(string:)),
                duration: number("duration"), position: number("position"), playing: item["playing"] as? Bool ?? false,
                sampledAt: date, browserWindow: window, browserTab: tab, browserURL: page, browserFrame: item["frame"] as? Int ?? 0, firefoxBridge: true)
        }
    }
    static func control(_ action: String, session: NotchMediaSession, position: Double?) -> String? {
        guard ["playpause", "next", "previous", "seek"].contains(action), let window = session.browserWindow, let tab = session.browserTab,
              let url = session.browserURL, read().contains(where: { $0.id == session.id && $0.browserURL == url }) else {
            return "Firefox disconnected or this tab moved. Refresh and try again."
        }
        var command: [String: Any] = ["id": UUID().uuidString, "window": window, "tab": tab, "frame": session.browserFrame ?? 0, "url": url, "action": action, "createdAt": Date().timeIntervalSince1970]
        if let position, position.isFinite { command["position"] = min(max(0, position), max(0, session.duration)) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent("command.json")
            try JSONSerialization.data(withJSONObject: command).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return nil
        } catch { return "Could not send the Firefox control: \(error.localizedDescription)" }
    }
}
