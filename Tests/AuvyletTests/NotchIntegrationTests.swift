import Foundation
import Testing
import SQLite3
@testable import Auvylet

struct NotchIntegrationTests {
    @Test func notificationDatabaseReaderSupportsExpectedSchemaAndRejectsUnknownSchema() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fluxbar-notifications-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        var database: OpaquePointer?
        #expect(sqlite3_open(url.path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        #expect(sqlite3_exec(database, "CREATE TABLE app(app_id INTEGER PRIMARY KEY, identifier TEXT); CREATE TABLE record(uuid BLOB, app_id INTEGER, data BLOB, delivered_date REAL); INSERT INTO app VALUES(1, 'com.example.chat');", nil, nil, nil) == SQLITE_OK)
        let data = try PropertyListSerialization.data(fromPropertyList: ["req": ["titl": "Hi", "body": "Hello"]], format: .binary, options: 0)
        let hex = data.map { String(format: "%02x", $0) }.joined()
        let query = "INSERT INTO record VALUES(X'1234', 1, X'\(hex)', 100.0)"
        #expect(sqlite3_exec(database, query, nil, nil, nil) == SQLITE_OK)
        let result = try NotchNotificationReader.read(paths: [url.path])
        #expect(result.count == 1)
        #expect(result.first?.title == "Hi")
        #expect(result.first?.date == Date(timeIntervalSinceReferenceDate: 100))
        #expect(sqlite3_exec(database, "DROP TABLE record", nil, nil, nil) == SQLITE_OK)
        #expect(throws: (any Error).self) { try NotchNotificationReader.read(paths: [url.path]) }
    }
    @Test func notificationDecoderCombinesSubtitleAndBodyWithoutLosingLineBreaks() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["req": ["titl": "Meeting", "subt": "Team", "body": "Line one\nLine two"]], format: .binary, options: 0)
        let date = Date(timeIntervalSince1970: 100)
        let item = try #require(NotchNotificationReader.decode(id: "1", app: "com.example.app", data: data, date: date))
        #expect(item.title == "Meeting")
        #expect(item.message == "Team\nLine one\nLine two")
        #expect(item.date == date)
        #expect(item.bundleID == "com.example.app")
    }
    @Test func notificationDecoderRejectsUnknownSchemaAndEmptyRecords() throws {
        for payload: [String: Any] in [["req": [:]], ["unrecognized": "schema"]] {
            let data = try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0)
            #expect(NotchNotificationReader.decode(id: "1", app: "com.example.app", data: data, date: .now) == nil)
        }
        #expect(NotchNotificationReader.decode(id: "1", app: "com.example.app", data: Data([0, 1, 2]), date: .now) == nil)
    }
    @Test func meetingLinksRequireAnExactHostOrSubdomain() {
        #expect(NotchMeetingLink.find(in: "Join https://us02web.zoom.us/j/123")?.host == "us02web.zoom.us")
        #expect(NotchMeetingLink.find(in: "https://meet.google.com/abc-defg-hij") != nil)
        #expect(NotchMeetingLink.find(in: "https://teams.microsoft.com/l/meetup-join/example") != nil)
        #expect(NotchMeetingLink.find(in: "https://zoom.us.evil.example/steal") == nil)
        #expect(NotchMeetingLink.find(in: "https://fakezoom.us/meeting") == nil)
        #expect(NotchMeetingLink.find(in: "file://zoom.us/local") == nil)
    }
    @Test func progressProtocolAcceptsDeterminateAndIndeterminateUpdates() throws {
        let data = Data(#"{"id":"export","title":"Export video","fraction":0.42,"status":"running","updatedAt":"2026-12-19T10:00:00Z"}"#.utf8)
        let item = try NotchProgressRecord.decode(data)
        #expect(item.fraction == 0.42)
        #expect(item.updatedAt != nil)
        let indeterminate = try NotchProgressRecord.decode(Data(#"{"id":"job","title":"Waiting","fraction":null,"status":"running"}"#.utf8))
        #expect(indeterminate.fraction == nil)
    }
    @Test func progressProtocolRejectsInvalidFractionsIdentitiesAndStatuses() {
        let payloads = [
            #"{"id":"job","title":"Job","fraction":1.5,"status":"running"}"#,
            #"{"id":"job","title":"Job","fraction":-0.1,"status":"running"}"#,
            #"{"id":"","title":"Job","status":"running"}"#,
            #"{"id":"job","title":"","status":"running"}"#,
            #"{"id":"job","title":"Job","status":"unknown"}"#,
            #"{"id":"job","title":"Job"}"#
        ]
        for payload in payloads {
            #expect(throws: (any Error).self) { try NotchProgressRecord.decode(Data(payload.utf8)) }
        }
    }

    @Test func progressURLParserSupportsAuvyletAndNotchallSchemes() throws {
        let startURL = try #require(URL(string: "auvylet://progress?id=export&title=Video%20export&value=42"))
        guard case .upsert(let start)? = NotchProgressURLParser.parse(startURL) else {
            Issue.record("Expected upsert action"); return
        }
        #expect(start.id == "export")
        #expect(start.title == "Video export")
        #expect(start.fraction == 0.42)
        #expect(start.status == "running")

        let doneURL = try #require(URL(string: "notchall://progress?id=export&done=1"))
        guard case .upsert(let done)? = NotchProgressURLParser.parse(doneURL, existingTitle: { $0 == "export" ? "Video export" : nil }) else {
            Issue.record("Expected done upsert action"); return
        }
        #expect(done.title == "Video export")
        #expect(done.status == "completed")
        #expect(done.fraction == 1.0)

        let removeURL = try #require(URL(string: "auvylet://progress?id=export&remove=1"))
        #expect(NotchProgressURLParser.parse(removeURL) == .remove(id: "export"))
        #expect(NotchProgressURLParser.safeFilename(for: "../bad/id") == "_bad_id")
    }

    @Test func browserDownloadScannerReadsSafariBundleProgressAndChromePartFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("auvylet-downloads-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let chrome = root.appendingPathComponent("archive.zip.crdownload")
        try Data(repeating: 0xAA, count: 2048).write(to: chrome)

        let safariBundle = root.appendingPathComponent("movie.mp4.download", isDirectory: true)
        try FileManager.default.createDirectory(at: safariBundle, withIntermediateDirectories: true)
        let plist: [String: Any] = ["DownloadEntryProgressBytesSoFar": 250, "DownloadEntryProgressTotalToLoad": 1000]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try plistData.write(to: safariBundle.appendingPathComponent("Info.plist"))

        let items = try NotchProgressStore.scanBrowserDownloads(in: root)
        #expect(items.count == 2)
        let safariItem = try #require(items.first { $0.title == "movie.mp4" })
        #expect(safariItem.fraction == 0.25)
        #expect(safariItem.detail?.contains("Safari download") == true)
        let chromeItem = try #require(items.first { $0.title == "archive.zip" })
        #expect(chromeItem.fraction == nil)
        #expect(chromeItem.detail?.contains("Chrome download") == true)
    }
}
