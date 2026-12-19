import SwiftUI
import AppKit
import AVFoundation

struct NotchTimerConfiguration: Codable, Equatable {
    var focusMinutes = 25
    var breakMinutes = 5
    var longBreakMinutes = 15
    var sessions = 4
    func minutes(for phase: String, session: Int) -> Int {
        phase == "Focus" ? max(1, focusMinutes) : (session % max(1, sessions) == 0 ? max(1, longBreakMinutes) : max(1, breakMinutes))
    }
}

@MainActor
final class NotchTimerService: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = NotchTimerService()
    @Published var label = "" { didSet { persist() } }
    @Published var configuration = NotchTimerConfiguration() { didSet { persist() } }
    @Published var soundName = "Glass" { didSet { persist() } }
    @Published private(set) var deadline: Date?
    @Published private(set) var isRinging = false
    @Published private(set) var phase = "Timer"
    @Published private(set) var session = 1
    @Published private(set) var remaining: TimeInterval = 0
    @Published var error: String?
    private var ticker: Timer?
    private var restoring = true
    private var player: AVAudioPlayer?
    private var systemSound: NSSound?
    private var customSound: URL?
    var compactText: String? {
        guard deadline != nil || isRinging else { return nil }
        return isRinging ? (label.isEmpty ? "Time’s up" : label) : Self.formatted(remaining)
    }
    static func formatted(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) : String(format: "%02d:%02d", total / 60, total % 60)
    }
    override init() {
        super.init()
        let defaults = UserDefaults.standard
        label = defaults.string(forKey: "notch.timer.label") ?? ""
        soundName = defaults.string(forKey: "notch.timer.sound") ?? "Glass"
        if let data = defaults.data(forKey: "notch.timer.configuration"), let decoded = try? JSONDecoder().decode(NotchTimerConfiguration.self, from: data) { configuration = decoded }
        if let path = defaults.string(forKey: "notch.timer.customSound") { customSound = URL(fileURLWithPath: path) }
        phase = defaults.string(forKey: "notch.timer.phase") ?? "Timer"
        session = max(1, defaults.integer(forKey: "notch.timer.session"))
        deadline = defaults.object(forKey: "notch.timer.deadline") as? Date
        isRinging = defaults.bool(forKey: "notch.timer.ringing")
        restoring = false
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        tick()
        if isRinging { ring() }
    }
    func start(minutes: Int) { stopAudio(); isRinging = false; phase = "Timer"; session = 1; schedule(seconds: Double(max(1, minutes)) * 60) }
    func startPomodoro() { stopAudio(); isRinging = false; phase = "Focus"; session = 1; schedule(seconds: Double(configuration.minutes(for: phase, session: session)) * 60) }
    func stop() { stopAudio(); deadline = nil; remaining = 0; isRinging = false; phase = "Timer"; persist() }
    func acknowledge() {
        stopAudio(); isRinging = false
        if phase == "Timer" { stop(); return }
        if phase == "Focus" { phase = "Break" } else { session += 1; phase = "Focus" }
        schedule(seconds: Double(configuration.minutes(for: phase, session: session)) * 60)
    }
    func snooze() { stopAudio(); isRinging = false; schedule(seconds: 300) }
    func pickSound() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.audio]; panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { customSound = url; soundName = "Custom audio"; UserDefaults.standard.set(url.path, forKey: "notch.timer.customSound") }
    }
    private func schedule(seconds: Double) { deadline = Date().addingTimeInterval(seconds); tick(); persist() }
    private func tick() {
        guard let deadline else { return }
        remaining = max(0, deadline.timeIntervalSinceNow)
        if remaining <= 0 { self.deadline = nil; isRinging = true; persist(); ring() }
    }
    private func ring() {
        error = nil
        if soundName == "Custom audio", let url = customSound {
            do { player = try AVAudioPlayer(contentsOf: url); player?.numberOfLoops = -1; player?.play() }
            catch { self.error = "Could not play your alarm file. Choose another sound."; fallbackSound() }
        } else { fallbackSound() }
    }
    private func fallbackSound() {
        systemSound = NSSound(named: NSSound.Name(soundName)) ?? NSSound(named: NSSound.Name("Glass"))
        systemSound?.loops = true; systemSound?.play()
    }
    private func stopAudio() { player?.stop(); player = nil; systemSound?.stop(); systemSound = nil }
    private func persist() {
        guard !restoring else { return }
        let d = UserDefaults.standard
        d.set(label, forKey: "notch.timer.label"); d.set(soundName, forKey: "notch.timer.sound")
        d.set(try? JSONEncoder().encode(configuration), forKey: "notch.timer.configuration")
        d.set(deadline, forKey: "notch.timer.deadline"); d.set(isRinging, forKey: "notch.timer.ringing")
        d.set(phase, forKey: "notch.timer.phase"); d.set(session, forKey: "notch.timer.session")
    }
}

struct NotchTimerView: View {
    @ObservedObject private var timer = NotchTimerService.shared
    @State private var hours = 0
    @State private var minutes = 5
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label(timer.phase == "Timer" ? "Timer" : "\(timer.phase) · Session \(timer.session)", systemImage: "timer").font(.headline)
                    Spacer()
                    if timer.deadline != nil || timer.isRinging { Button("Cancel", action: timer.stop) }
                }
                if timer.deadline != nil || timer.isRinging {
                    Text(timer.isRinging ? "Time’s up" : NotchTimerService.formatted(timer.remaining)).font(.system(size: 44, weight: .medium, design: .rounded)).monospacedDigit()
                    Text(timer.label.isEmpty ? timer.phase : timer.label).foregroundStyle(.secondary)
                    if timer.isRinging {
                        HStack { Button(timer.phase == "Timer" ? "Stop alarm" : "Stop alarm & start next session", action: timer.acknowledge).tint(.green); Button("Snooze 5 min", action: timer.snooze) }
                    }
                }
                TextField("What is this timer for?", text: $timer.label).textFieldStyle(.roundedBorder)
                HStack { ForEach([1, 5, 10, 15, 30, 60], id: \.self) { n in Button(n == 60 ? "1 hour" : "\(n) min") { timer.start(minutes: n) } } }
                HStack {
                    Stepper("\(hours) h", value: $hours, in: 0...23)
                    Stepper("\(minutes) min", value: $minutes, in: 0...59)
                    Button("Start timer") { timer.start(minutes: hours * 60 + minutes) }.disabled(hours + minutes == 0)
                }
                Divider()
                Text("Pomodoro").font(.headline)
                HStack {
                    Stepper("Focus: \(timer.configuration.focusMinutes) min", value: $timer.configuration.focusMinutes, in: 1...180)
                    Stepper("Break: \(timer.configuration.breakMinutes) min", value: $timer.configuration.breakMinutes, in: 1...60)
                }
                HStack {
                    Stepper("Long break: \(timer.configuration.longBreakMinutes) min", value: $timer.configuration.longBreakMinutes, in: 1...120)
                    Stepper("Every \(timer.configuration.sessions) sessions", value: $timer.configuration.sessions, in: 1...12)
                }
                Button("Start focus session", action: timer.startPomodoro)
                Divider()
                HStack {
                    Picker("Alarm", selection: $timer.soundName) {
                        ForEach(["Glass", "Basso", "Blow", "Bottle", "Frog", "Funk", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink", "Custom audio"], id: \.self) { Text($0) }
                    }
                    Button("Choose audio…", action: timer.pickSound)
                }
                Text("The alarm repeats until you stop or snooze it. Pomodoro waits for your confirmation before starting the next session.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let error = timer.error { Text(error).foregroundStyle(.orange) }
            }.padding(20)
        }
    }
}
