import SwiftUI
import AppKit

@MainActor
final class NotchNotesStore: ObservableObject {
    static let shared = NotchNotesStore()
    @Published var text: String { didSet { UserDefaults.standard.set(text, forKey: "notch.notes.text"); scheduleSync() } }
    @Published var autoSync: Bool { didSet { UserDefaults.standard.set(autoSync, forKey: "notch.notes.autoSync"); syncTask?.cancel(); if autoSync { sync() } } }
    @Published private(set) var status = "Saved on this Mac"
    @Published private(set) var syncing = false
    private var noteID: String?
    private var syncTask: Task<Void, Never>?
    init() {
        text = UserDefaults.standard.string(forKey: "notch.notes.text") ?? ""
        autoSync = UserDefaults.standard.bool(forKey: "notch.notes.autoSync")
        noteID = UserDefaults.standard.string(forKey: "notch.notes.id")
        if autoSync { scheduleSync() }
    }
    func newNote() {
        guard !syncing else { return }
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sync(makeNewAfter: true)
        } else { reset() }
    }
    private func reset() { noteID = nil; UserDefaults.standard.removeObject(forKey: "notch.notes.id"); text = ""; status = "New note saved on this Mac" }
    private func scheduleSync() {
        syncTask?.cancel(); status = "Saved on this Mac"
        guard autoSync else { return }
        syncTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 1_500_000_000) } catch { return }
            guard !Task.isCancelled else { return }; self?.sync()
        }
    }
    nonisolated static func htmlBody(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }
    nonisolated static func appleScriptString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t") + "\""
    }
    func sync(makeNewAfter: Bool = false) {
        syncTask?.cancel()
        guard !syncing, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        syncing = true; status = "Saving to Apple Notes…"
        let content = text, existingID = noteID
        let title = String(content.split(separator: "\n").first.map(String.init)?.prefix(100) ?? "Quick note")
        let body = Self.htmlBody(content)
        Task.detached(priority: .utility) {
            let quote = Self.appleScriptString
            let source: String
            if let existingID {
                source = "tell application \"Notes\"\nset targetNote to first note whose id is \(quote(existingID))\nset body of targetNote to \(quote(body))\nreturn id of targetNote\nend tell"
            } else {
                source = "tell application \"Notes\"\nset targetNote to make new note at (default folder of default account) with properties {name:\(quote(title)), body:\(quote(body))}\nreturn id of targetNote\nend tell"
            }
            var error: NSDictionary?
            let result = NSAppleScript(source: "with timeout of 8 seconds\n" + source + "\nend timeout")?.executeAndReturnError(&error).stringValue
            let errorCode = error?[NSAppleScript.errorNumber] as? Int
            let message = error?[NSAppleScript.errorMessage] as? String
            await MainActor.run {
                self.syncing = false
                if let result, !result.isEmpty {
                    self.noteID = result; UserDefaults.standard.set(result, forKey: "notch.notes.id")
                    self.status = "Saved to Apple Notes"
                    if makeNewAfter && self.text == content { self.reset() }
                    else if makeNewAfter { self.status = "Saved to Notes. Your newer edits are still here; press New again to save them." }
                    else if self.autoSync && self.text != content { self.scheduleSync() }
                } else {
                    if existingID != nil && errorCode == -1728 {
                        // The linked note was deleted in Apple Notes; clear stale ID so the next save creates a new one.
                        self.noteID = nil
                        UserDefaults.standard.removeObject(forKey: "notch.notes.id")
                        self.status = "Previous note was removed in Apple Notes. Press Save to Notes to create a new one."
                    } else {
                        self.status = "Saved on this Mac. Apple Notes: \(message ?? "Could not save. Check Automation access in System Settings.")"
                    }
                }
            }
        }
    }
}

struct NotchNotesView: View {
    @ObservedObject private var notes = NotchNotesStore.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Quick note", systemImage: "note.text").font(.headline)
                    Spacer()
                    Button("New", action: notes.newNote).disabled(notes.syncing)
                    Button(notes.syncing ? "Saving…" : "Save to Notes") { notes.sync() }.disabled(notes.syncing || notes.text.isEmpty)
                }
                TextEditor(text: $notes.text)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    Toggle("Auto-save to Apple Notes", isOn: $notes.autoSync).toggleStyle(.switch).controlSize(.small)
                    Spacer()
                    Text("\(notes.text.count) characters").font(.caption).foregroundStyle(.secondary)
                }
                Text(notes.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text("Notes uses your default Apple Notes account. Enable iCloud Notes there to sync with your iPhone. New saves the current note to Notes before clearing the scratchpad.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
