import Foundation
import Testing
@testable import BrowserMediaProtocol

struct BrowserMediaProtocolTests {
    @Test func framingUsesLittleEndianAndRejectsInvalidLengths() throws {
        let payload = Data(repeating: 32, count: 513)
        let framed = try BrowserMediaProtocol.frame(payload)
        #expect(Array(framed.prefix(4)) == [1, 2, 0, 0])
        #expect(try BrowserMediaProtocol.messageLength(Data(framed.prefix(4))) == payload.count)
        #expect(Data(framed.dropFirst(4)) == payload)
        #expect(throws: (any Error).self) { try BrowserMediaProtocol.messageLength(Data([0, 0, 0, 0])) }
        #expect(throws: (any Error).self) { try BrowserMediaProtocol.messageLength(Data([255, 255, 255, 127])) }
        #expect(throws: (any Error).self) { try BrowserMediaProtocol.messageLength(Data([1])) }
    }

    @Test func stateIsValidatedAndHostProvidesTheTimestamp() throws {
        let input = Data(#"{"type":"state","updatedAt":"untrusted","sessions":[{"window":1,"tab":2,"frame":0,"url":"https://example.com/video","title":"A track","artist":"An artist","art":"","duration":180,"position":42,"playing":true}]}"#.utf8)
        let normalized = try BrowserMediaProtocol.normalizedState(input, now: Date(timeIntervalSince1970: 0))
        let decoded = try JSONSerialization.jsonObject(with: normalized)
        let json = try #require(decoded as? [String: Any])
        #expect(json["updatedAt"] as? String == "1970-01-01T00:00:00Z")
        for invalid in [String(decoding: input, as: UTF8.self).replacingOccurrences(of: "https://example.com/video", with: "file:///etc/passwd"), String(decoding: input, as: UTF8.self).replacingOccurrences(of: #""frame":0"#, with: #""frame":-1"#), #"{"type":"execute","sessions":[]}"#] {
            #expect(throws: (any Error).self) { try BrowserMediaProtocol.normalizedState(Data(invalid.utf8)) }
        }
    }

    @Test func onlyFreshCommandsWithValidTargetsAreRelayed() throws {
        let now = Date(timeIntervalSince1970: 100)
        var command: [String: Any] = ["id": UUID().uuidString, "window": 1, "tab": 2, "frame": 0, "url": "https://example.com/video", "action": "seek", "position": 50, "createdAt": 90]
        #expect(BrowserMediaProtocol.pendingCommand(try JSONSerialization.data(withJSONObject: command), now: now) != nil)
        command["createdAt"] = 1
        #expect(BrowserMediaProtocol.pendingCommand(try JSONSerialization.data(withJSONObject: command), now: now) == nil)
        command["createdAt"] = 90; command["action"] = "run-shell"
        #expect(BrowserMediaProtocol.pendingCommand(try JSONSerialization.data(withJSONObject: command), now: now) == nil)
        command["action"] = "seek"; command["tab"] = true
        #expect(BrowserMediaProtocol.pendingCommand(try JSONSerialization.data(withJSONObject: command), now: now) == nil)
    }
}
