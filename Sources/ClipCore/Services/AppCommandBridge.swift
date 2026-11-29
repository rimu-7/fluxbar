import AppKit
import Foundation

public enum AppCommandBridge {
    public static let request = Notification.Name("com.fluxbar.FluxBar.command")
    public static let response = Notification.Name("com.fluxbar.FluxBar.commandResult")
    public static let dataChanged = Notification.Name("com.fluxbar.FluxBar.dataChanged")

    /// Request/reply avoids reading a CLI executable's unrelated SMAppService state.
    public static func send(_ action: String, value: String = "") throws -> String {
        let center = DistributedNotificationCenter.default()
        let requestID = UUID().uuidString
        var result: String?
        var failed = false
        let observer = center.addObserver(forName: response, object: requestID, queue: .main) { note in
            result = note.userInfo?["result"] as? String
            failed = note.userInfo?["failed"] as? Bool ?? false
        }
        defer { center.removeObserver(observer) }
        let appURL = UpdateEngine.installedAppURL() ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: FluxBarInfo.bundleIdentifier)
        if NSRunningApplication.runningApplications(withBundleIdentifier: FluxBarInfo.bundleIdentifier).isEmpty {
            guard let appURL else { throw DatabaseError(message: "FluxBar.app was not found. Start the development app or install FluxBar first.") }
            let configuration = NSWorkspace.OpenConfiguration(); configuration.activates = false
            NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, _ in }
        }
        let deadline = Date().addingTimeInterval(8)
        var lastSent = Date.distantPast
        while result == nil && Date() < deadline {
            if Date().timeIntervalSince(lastSent) > 0.5 {
                center.postNotificationName(request, object: requestID, userInfo: ["action": action, "value": value], deliverImmediately: true)
                lastSent = Date()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        guard let result else { throw DatabaseError(message: "FluxBar did not respond. Open FluxBar.app and try again.") }
        if failed { throw DatabaseError(message: result) }
        return result
    }
    public static func notifyDataChanged() {
        DistributedNotificationCenter.default().postNotificationName(dataChanged, object: nil, userInfo: nil, deliverImmediately: true)
    }
}
