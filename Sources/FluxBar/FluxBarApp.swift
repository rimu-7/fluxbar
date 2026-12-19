import SwiftUI
import AppKit
import ClipCore
import NetCore
import PowerCore

@main
struct FluxBarApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var commandObservers: [NSObjectProtocol] = []
    private var completedRequests: [String: (message: String, failed: Bool)] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Exercise the actual distributed executable without starting monitors, changing
        // login items or installing a privileged helper. Used after copying out of a DMG.
        if CommandLine.arguments.contains("--check-installation") {
            do {
                try AppInstallation.checkBundle()
                print("Auvylet app bundle is complete.")
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }

        #if DEBUG
        // Review the development UI alongside an installed copy without recording
        // the clipboard, registering shortcuts or changing login-item registration.
        if let index = CommandLine.arguments.firstIndex(of: "--notch-snapshot-dir"), CommandLine.arguments.indices.contains(index + 1) {
            NSApp.setActivationPolicy(.accessory)
            NotchController.shared.start()
            NotchController.shared.capture(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]), terminateAfter: true)
            return
        }
        #endif

        // Only one FluxBar at a time (e.g. login item + manual launch).
        if let bundleID = Bundle.main.bundleIdentifier {
            let me = NSRunningApplication.current
            if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains(where: { $0 != me }) {
                _ = try? AppCommandBridge.send("open")
                NSApp.terminate(nil)
                return
            }
        }

        installApplicationMenu()

        // Accessory until a Control Center window requests a Dock icon.
        NSApp.setActivationPolicy(.accessory)

        if AppInstallation.explainDiskImageIfNeeded() { return }

        ClipboardPasteTarget.shared.start()
        LaunchAtLoginHelper.migrateLegacyEntries()
        PasteboardService.shared.startMonitoring()

        StatusBarManager.shared.setup(
            clipViewModel: ClipBarViewModel.shared,
            speedViewModel: SpeedMeterViewModel.shared,
            batteryViewModel: BatteryViewModel.shared
        )

        let firstInstalledLaunch = Bundle.main.bundleURL.pathExtension == "app"
            && !UserDefaults.standard.bool(forKey: "installation.didShowMenuBar")
        if firstInstalledLaunch { UserDefaults.standard.set(true, forKey: "installation.didShowMenuBar") }
        if ProcessInfo.processInfo.arguments.contains("--preview") || firstInstalledLaunch {
            DispatchQueue.main.async {
                NotchController.shared.open(.home, keyboard: true)
                if let name = ProcessInfo.processInfo.environment["FLUXBAR_PREVIEW_TAB"],
                   let tab = FluxBarTab(rawValue: name) {
                    StatusBarManager.shared.selectedTab = tab
                }
            }
        }

        setupCommands()
        if CommandLine.arguments.contains("--control-center") {
            NotchController.shared.open(.home, keyboard: true)
        }

        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot-dir"), CommandLine.arguments.indices.contains(index + 1) {
            ControlCenterController.shared.show()
            ControlCenterController.shared.captureReview(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
        }
        #endif

        // Daily, silent update check (only interrupts when a new version exists).
        GitHubUpdater.shared.start()

        // `flux update` asks us to quit so it can replace the app (it relaunches us afterwards).
        DistributedNotificationCenter.default().addObserver(
            forName: UpdateEngine.quitForUpdateNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    /// Finder and Spotlight bring the notch forward even when the speed meter is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotchController.shared.open(.home, keyboard: true)
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            _ = NotchProgressStore.shared.handle(url: url)
        }
    }

    private func installApplicationMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem(); menu.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        let show = NSMenuItem(title: "Open Auvylet", action: #selector(openNotch), keyEquivalent: "0")
        show.target = self; appMenu.addItem(show)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Auvylet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: ""); menu.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let windowItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: ""); menu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window"); windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.mainMenu = menu
        NSApp.windowsMenu = windowMenu
    }
    @objc private func openNotch() { NotchController.shared.open(.home, keyboard: true) }

    private func setupCommands() {
        let center = DistributedNotificationCenter.default()
        commandObservers.append(center.addObserver(forName: AppCommandBridge.request, object: nil, queue: .main) { [weak self] notification in
            guard let id = notification.object as? String,
                  let action = notification.userInfo?["action"] as? String else { return }
            let value = notification.userInfo?["value"] as? String ?? ""
            Task { @MainActor [weak self] in
                guard let self else { return }
                let result: String
                var failed = false
                if let previous = self.completedRequests[id] { result = previous.message; failed = previous.failed }
                else {
                    switch action {
                    case "open", "ui": NotchController.shared.open(.home, keyboard: true); result = "Opened Auvylet in the notch."
                    case "menubar":
                        if value == "show" || value == "hide" {
                            var settings = ClipBarViewModel.shared.settings
                            settings.showInMenuBar = value == "show"
                            ClipBarViewModel.shared.updateSettings(settings)
                        }
                        result = ClipBarViewModel.shared.settings.showInMenuBar ? "shown" : "hidden"
                        if value == "show" || value == "hide" { failed = ClipBarViewModel.shared.settings.showInMenuBar != (value == "show") }
                    case "network":
                        if value == "enable" || value == "disable" {
                            var settings = ClipBarViewModel.shared.settings
                            settings.isSpeedMeterEnabled = value == "enable"
                            if value == "enable" { settings.showInMenuBar = true; settings.showNetworkModule = true }
                            ClipBarViewModel.shared.updateSettings(settings)
                            failed = ClipBarViewModel.shared.settings.isSpeedMeterEnabled != (value == "enable")
                            result = failed ? "Could not save network settings."
                                : (value == "enable" ? "Network speed enabled and shown in the menu bar." : "Network monitoring paused. The menu bar item shows Off.")
                        } else {
                            do {
                                let data = try JSONSerialization.data(withJSONObject: StatusBarManager.shared.networkStatus, options: [.prettyPrinted, .sortedKeys])
                                result = String(decoding: data, as: UTF8.self)
                            } catch { result = error.localizedDescription; failed = true }
                        }
                    case "autostart":
                        if value == "on" { result = LaunchAtLoginHelper.setEnabled(true) }
                        else if value == "off" { result = LaunchAtLoginHelper.setEnabled(false) }
                        else if value == "fallback" {
                            do { try LaunchAtLoginHelper.installFallback(); result = LaunchAtLoginHelper.statusDescription }
                            catch { result = error.localizedDescription }
                        } else { result = LaunchAtLoginHelper.statusDescription }
                        if value == "on" { failed = !LaunchAtLoginHelper.isEnabled && LaunchAtLoginHelper.nativeStatus != .requiresApproval }
                        if value == "off" { failed = LaunchAtLoginHelper.isEnabled }
                        if value == "fallback" { failed = !LaunchAtLoginHelper.hasFallback }
                    case "update": GitHubUpdater.shared.checkForUpdates(userInitiated: true); result = "Checking for updates in Auvylet."
                    default: result = "Unknown Auvylet command: \(action)"
                    }
                    if self.completedRequests.count > 100 { self.completedRequests.removeAll() }
                    self.completedRequests[id] = (result, failed)
                }
                center.postNotificationName(AppCommandBridge.response, object: id, userInfo: ["result": result, "failed": failed], deliverImmediately: true)
            }
        })
        commandObservers.append(center.addObserver(forName: AppCommandBridge.dataChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in ClipBarViewModel.shared.refreshClips() }
        })
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Never leave the Mac stuck awake after quit (also covers `flux update` relaunches).
        NotchController.shared.stop()
        CaffeineManager.shared.releaseAssertion()
        PasteboardService.shared.stopMonitoring()
        NetworkSpeedMonitor.shared.stopMonitoring()
        BatteryMonitor.shared.stopMonitoring()
        BandwidthStore.shared.flushToDisk()
    }
}
