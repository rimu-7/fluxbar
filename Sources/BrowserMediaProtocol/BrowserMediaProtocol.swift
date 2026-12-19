import Foundation

public enum BrowserMediaProtocolError: Error { case invalidFrame, invalidState }

/// Firefox native messages are UTF-8 JSON preceded by a little-endian byte count.
public enum BrowserMediaProtocol {
    public static let maximumMessageBytes = 256 * 1024

    public static func messageLength(_ header: Data) throws -> Int {
        guard header.count == 4 else { throw BrowserMediaProtocolError.invalidFrame }
        let length = header.enumerated().reduce(UInt32(0)) { $0 | (UInt32($1.element) << ($1.offset * 8)) }
        guard length > 0, length <= maximumMessageBytes else { throw BrowserMediaProtocolError.invalidFrame }
        return Int(length)
    }

    public static func frame(_ message: Data) throws -> Data {
        guard !message.isEmpty, message.count <= maximumMessageBytes else { throw BrowserMediaProtocolError.invalidFrame }
        let length = UInt32(message.count)
        return Data((0..<4).map { UInt8((length >> ($0 * 8)) & 0xff) }) + message
    }

    public static func normalizedState(_ data: Data, now: Date = Date()) throws -> Data {
        guard data.count <= maximumMessageBytes else { throw BrowserMediaProtocolError.invalidState }
        var state = try JSONDecoder().decode(State.self, from: data)
        guard state.type == "state", state.sessions.count <= 64 else { throw BrowserMediaProtocolError.invalidState }
        for item in state.sessions {
            guard item.window >= 0, item.tab >= 0, item.frame >= 0,
                  validURL(item.url), item.url.utf8.count <= 8192,
                  item.title.utf8.count <= 4096, item.artist.utf8.count <= 4096,
                  item.art.utf8.count <= 8192,
                  item.duration.isFinite, item.duration >= 0, item.duration <= 31_536_000,
                  item.position.isFinite, item.position >= 0, item.position <= 31_536_000 else {
                throw BrowserMediaProtocolError.invalidState
            }
        }
        state.updatedAt = ISO8601DateFormatter().string(from: now)
        return try JSONEncoder().encode(state)
    }

    /// Commands are only relayed. The extension validates the target again before acting.
    public static func pendingCommand(_ data: Data, now: Date = Date()) -> [String: Any]? {
        guard data.count <= 32_768, let command = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = command["id"] as? String, UUID(uuidString: id) != nil,
              let url = command["url"] as? String, url.utf8.count <= 8192, validURL(url),
              let action = command["action"] as? String, ["playpause", "play", "pause", "next", "previous", "seek"].contains(action),
              let created = command["createdAt"] as? Double, created.isFinite,
              abs(now.timeIntervalSince1970 - created) <= 30 else { return nil }
        for key in ["window", "tab", "frame"] {
            guard let value = command[key] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite,
                  value.doubleValue >= 0, value.doubleValue <= Double(Int32.max), value.doubleValue.rounded() == value.doubleValue else { return nil }
        }
        if action == "seek" {
            guard let position = command["position"] as? Double, position.isFinite, (0...31_536_000).contains(position) else { return nil }
        }
        // Drop unknown fields rather than echoing arbitrary extension input back.
        return command.filter { ["id", "window", "tab", "frame", "url", "action", "position", "createdAt"].contains($0.key) }
    }

    private static func validURL(_ text: String) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else { return false }
        return true
    }
    private struct State: Codable {
        var type: String
        var sessions: [Session]
        var updatedAt: String?
    }
    private struct Session: Codable {
        var window: Int
        var tab: Int
        var frame: Int
        var url: String
        var title: String
        var artist: String
        var art: String
        var duration: Double
        var position: Double
        var playing: Bool
    }
}
