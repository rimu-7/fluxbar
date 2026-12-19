import Foundation
import BrowserMediaProtocol

/// One sendNativeMessage request per process. No network access or command execution.
private enum BrowserMediaHost {
    static func readExactly(_ count: Int) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let chunk = try FileHandle.standardInput.read(upToCount: count - data.count), !chunk.isEmpty else { throw BrowserMediaProtocolError.invalidFrame }
            data.append(chunk)
        }
        return data
    }

    static func run() throws {
        let length = try BrowserMediaProtocol.messageLength(readExactly(4))
        let state = try BrowserMediaProtocol.normalizedState(readExactly(length))
        let manager = FileManager.default
        let directory = manager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FluxBar/BrowserMedia", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let stateFile = directory.appendingPathComponent("firefox.json")
        // The temporary file has its final permissions before the atomic rename.
        let temporary = directory.appendingPathComponent(".firefox-\(UUID().uuidString).json")
        defer { try? manager.removeItem(at: temporary) }
        guard manager.createFile(atPath: temporary.path, contents: state, attributes: [.posixPermissions: 0o600]) else { throw BrowserMediaProtocolError.invalidState }
        guard rename(temporary.path, stateFile.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

        var command: [String: Any]?
        let commandFile = directory.appendingPathComponent("command.json")
        let claimed = directory.appendingPathComponent(".command-\(UUID().uuidString).json")
        // moveItem is atomic on this volume: simultaneous hosts cannot claim twice.
        if (try? manager.moveItem(at: commandFile, to: claimed)) != nil {
            defer { try? manager.removeItem(at: claimed) }
            let attributes = try? manager.attributesOfItem(atPath: claimed.path)
            if (attributes?[.size] as? NSNumber)?.intValue ?? Int.max <= 32_768,
               let data = try? Data(contentsOf: claimed) { command = BrowserMediaProtocol.pendingCommand(data) }
        }
        let response = try JSONSerialization.data(withJSONObject: ["command": command as Any? ?? NSNull()])
        try FileHandle.standardOutput.write(contentsOf: BrowserMediaProtocol.frame(response))
    }
}

do {
    try BrowserMediaHost.run()
} catch {
    let response = Data("{\"command\":null,\"error\":\"Invalid browser media request\"}".utf8)
    if let framed = try? BrowserMediaProtocol.frame(response) { try? FileHandle.standardOutput.write(contentsOf: framed) }
    exit(1)
}
