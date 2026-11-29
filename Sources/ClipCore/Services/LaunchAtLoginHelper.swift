import Foundation
import ServiceManagement

/// The app process owns SMAppService. CLI requests are routed to that process.
public enum LaunchAtLoginHelper {
    // Preserve the shipped identity: changing it invalidates existing login-item registrations.
    public static let launchAgentLabel = FluxBarInfo.bundleIdentifier
    public static var launchAgentPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }
    private static let legacyLabels = ["com.rimu.fluxbar", "com.notchkit.NotchKit", "com.clipsuite.ClipBar"]
    public static var isBundledApp: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    public static var nativeStatus: SMAppService.Status { SMAppService.mainApp.status }
    public static var hasFallback: Bool { FileManager.default.fileExists(atPath: launchAgentPlistURL.path) }
    public static var isEnabled: Bool { (isBundledApp && nativeStatus == .enabled) || hasFallback }
    public static var statusDescription: String {
        let fallback = hasFallback ? " · LaunchAgent fallback installed" : ""
        guard isBundledApp else { return hasFallback ? "Development LaunchAgent installed" : "Disabled (development build)" }
        switch nativeStatus {
        case .enabled: return "Enabled in macOS Login Items" + fallback
        case .requiresApproval: return "Requires approval in System Settings → General → Login Items" + fallback
        case .notRegistered: return "Not registered" + fallback
        case .notFound: return "macOS could not find the login item" + fallback
        @unknown default: return "Unknown macOS Login Items state" + fallback
        }
    }
    public static func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }

    /// Returns an actionable message; never reports pending approval as enabled.
    @discardableResult
    public static func setEnabled(_ enable: Bool) -> String {
        do {
            if !enable {
                var nativeError: Error?
                if isBundledApp && nativeStatus != .notRegistered {
                    do { try SMAppService.mainApp.unregister() } catch { nativeError = error }
                }
                try removeFallbacks()
                if let nativeError { throw nativeError }
            } else if isBundledApp {
                do {
                    if nativeStatus != .enabled { try SMAppService.mainApp.register() }
                    if nativeStatus == .enabled { try removeFallbacks() }
                    // Pending approval is surfaced with a separate explicit fallback action.
                } catch {
                    return "Native registration failed: \(error.localizedDescription). Use Install LaunchAgent Fallback or open Login Items."
                }
            } else {
                try installFallback()
            }
            return statusDescription
        } catch { return "Could not change Launch at Login: \(error.localizedDescription)" }
    }

    public static func installFallback() throws {
        if isBundledApp {
            guard nativeStatus != .enabled else { throw DatabaseError(message: "Native Launch at Login is already enabled; a fallback would create duplicate launches.") }
            if nativeStatus == .requiresApproval { try SMAppService.mainApp.unregister() }
        }
        guard let executable = Bundle.main.executableURL, FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw DatabaseError(message: "The FluxBar executable could not be found.")
        }
        let program = executable.resolvingSymlinksInPath().path
        let plist: [String: Any] = ["Label": launchAgentLabel, "ProgramArguments": [program, "--login"], "RunAtLoad": true, "KeepAlive": false, "ProcessType": "Interactive", "LimitLoadToSessionType": "Aqua"]
        try FileManager.default.createDirectory(at: launchAgentPlistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: launchAgentPlistURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: launchAgentPlistURL.path)
    }

    private static func removeFallbacks() throws {
        for label in [launchAgentLabel] + legacyLabels {
            let url = launchAgentPlistURL.deletingLastPathComponent().appendingPathComponent(label + ".plist")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            // Unload any previously bootstrapped entry so it cannot run again this session.
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            process.arguments = ["bootout", "gui/\(getuid())/\(label)"]
            process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
            if (try? process.run()) != nil { process.waitUntilExit() }
            try FileManager.default.removeItem(at: url)
        }
    }
    public static func migrateLegacyEntries() {
        guard isBundledApp, nativeStatus == .enabled else { return }
        try? removeFallbacks()
    }
}
