import Foundation
import Testing
@testable import FluxBar

struct NotchProductivityTests {
    @Test func notesTreatHTMLAndAppleScriptSyntaxAsLiteralText() {
        #expect(NotchNotesStore.htmlBody("<b>A&B</b>\r\nnext") == "&lt;b&gt;A&amp;B&lt;/b&gt;<br>next")
        #expect(NotchNotesStore.appleScriptString("a\"b\\c\nnext") == "\"a\\\"b\\\\c\\nnext\"")
    }

    @Test func pomodoroUsesLongBreakAfterConfiguredSessionCount() {
        var config = NotchTimerConfiguration()
        config.focusMinutes = 42; config.breakMinutes = 7; config.longBreakMinutes = 21; config.sessions = 3
        #expect(config.minutes(for: "Focus", session: 3) == 42)
        #expect(config.minutes(for: "Break", session: 2) == 7)
        #expect(config.minutes(for: "Break", session: 3) == 21)
        #expect(config.minutes(for: "Break", session: 6) == 21)
        config.sessions = 0; config.longBreakMinutes = -1
        #expect(config.minutes(for: "Break", session: 1) == 1)
    }
    @Test @MainActor func countdownRoundsUpAndDoesNotBecomeNegative() {
        #expect(NotchTimerService.formatted(60.1) == "01:01")
        #expect(NotchTimerService.formatted(-1) == "00:00")
        #expect(NotchTimerService.formatted(3661) == "1:01:01")
    }
    @Test @MainActor func shelfDeduplicatesPersistsAndNeverDeletesOriginals() throws {
        let key = "notch.test.\(UUID().uuidString)"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root); UserDefaults.standard.removeObject(forKey: key + ".items"); UserDefaults.standard.removeObject(forKey: key + ".folders") }
        let file = root.appendingPathComponent("photo.png")
        try Data([1,2,3]).write(to: file)
        let store = NotchShelfStore(storageKey: key, watch: false)
        store.add([file, file])
        #expect(store.items.count == 1)
        store.makeFolder("Client")
        let group = try #require(store.folders.first)
        store.selection = Set(store.items.map(\.id))
        store.moveSelection(to: group.id)
        let restored = NotchShelfStore(storageKey: key, watch: false)
        #expect(restored.items.first?.group == group.id)
        restored.removeFolder(group.id)
        #expect(restored.items.first?.group == nil)
        restored.selection = Set(restored.items.map(\.id)); restored.removeSelection()
        #expect(restored.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }
}
