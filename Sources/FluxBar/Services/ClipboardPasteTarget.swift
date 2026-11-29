import AppKit
import ApplicationServices

/// Remembers the user's last destination app without reading its contents.
@MainActor
final class ClipboardPasteTarget {
    static let shared = ClipboardPasteTarget()
    private var target: NSRunningApplication?
    private var observer: NSObjectProtocol?
    private init() {}
    func start() {
        rememberFrontmost()
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.target = app }
            }
        }
    }
    func rememberFrontmost() {
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier { target = app }
    }
    func paste() -> String? {
        guard AXIsProcessTrusted() else { return "Clip copied. To paste with Return, allow FluxBar in System Settings → Privacy & Security → Accessibility." }
        guard let target, !target.isTerminated else { return "Clip copied. Open a destination app before using Return to paste." }
        StatusBarManager.shared.closePopover()
        target.activate(options: [.activateIgnoringOtherApps])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            // Paste only if activation actually reached the intended app.
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else { return }
            let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true)
            let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false)
            down?.flags = .maskCommand; up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap); up?.post(tap: .cghidEventTap)
        }
        return nil
    }
    static func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }
}
