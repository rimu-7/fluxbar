import AppKit
import SwiftUI
import Combine
import ClipCore

@MainActor
final class ControlCenterController: NSObject, NSWindowDelegate {
    static let shared = ControlCenterController()
    private var window: NSWindow?
    private var settingsSubscription: AnyCancellable?
    private var suspensionTask: Task<Void, Never>?
    var isVisible: Bool {
        window?.isVisible == true && window?.isMiniaturized == false
            && window?.occlusionState.contains(.visible) == true && window?.contentViewController != nil
    }
    func show(section: ControlSection? = nil) {
        if let section { ControlNavigation.shared.section = section }
        ClipboardPasteTarget.shared.rememberFrontmost()
        StatusBarManager.shared.closePopover()
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
            window.title = "FluxBar Control Center"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.setContentSize(NSSize(width: 1180, height: 820))
            window.minSize = NSSize(width: 960, height: 680)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setFrameAutosaveName("FluxBarControlCenter")
            window.center()
            self.window = window
            settingsSubscription = ClipBarViewModel.shared.$settings.sink { [weak self] settings in
                guard self?.isVisible == true else { return }
                NSApp.setActivationPolicy(settings.showDockWhenOpen ? .regular : .accessory)
            }
        }
        NSApp.setActivationPolicy(ClipBarViewModel.shared.settings.showDockWhenOpen ? .regular : .accessory)
        resumeContent()
        NSApp.activate(ignoringOtherApps: true)
        if let window, window.frame.width < 960 || window.frame.height < 680 { window.setContentSize(NSSize(width: 1180, height: 820)) }
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }
    private func resumeContent() {
        TransientUIResources.cancelCleanup()
        suspensionTask?.cancel(); suspensionTask = nil
        guard let window, window.contentViewController == nil else { return }
        ClipBarViewModel.shared.setControlVisible(true)
        SpeedMeterViewModel.shared.setPopoverVisible(true)
        BatteryViewModel.shared.setPopoverVisible(true)
        let frame = window.frame
        window.contentViewController = NSHostingController(rootView: ControlCenterView())
        window.setFrame(frame, display: false)
    }
    private func suspendContent() {
        // Explicitly break the NSWindow → hosting controller → SwiftUI graph chain.
        // Releasing only our NSWindow reference leaves AppKit/preview state alive.
        window?.contentViewController = nil
        window?.contentView = nil
        ClipBarViewModel.shared.setControlVisible(false)
        SpeedMeterViewModel.shared.setPopoverVisible(StatusBarManager.shared.isPopoverShown)
        BatteryViewModel.shared.setPopoverVisible(StatusBarManager.shared.isPopoverShown)
        ThumbnailCache.shared.clear()
        TransientUIResources.scheduleCleanup()
    }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        if window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible) {
            resumeContent()
        } else {
            suspensionTask?.cancel()
            suspensionTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
                guard let self, !self.isVisible else { return }
                self.suspendContent()
            }
        }
    }
    #if DEBUG
    /// App-owned render capture for local visual QA; does not require desktop recording access.
    func captureReview(to directory: URL) {
        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let originalAppearance = NSApp.appearance
                let originalFrame = window?.frame
                defer {
                    NSApp.appearance = originalAppearance
                    if let originalFrame { window?.setFrame(originalFrame, display: false) }
                    ControlNavigation.shared.section = .overview
                }
                for (name, appearance, size) in [
                    ("dark-compact", NSAppearance.Name.darkAqua, NSSize(width: 960, height: 650)),
                    ("dark-regular", NSAppearance.Name.darkAqua, NSSize(width: 1180, height: 820)),
                    ("dark-wide", NSAppearance.Name.darkAqua, NSSize(width: 1480, height: 900)),
                    ("light-compact", NSAppearance.Name.aqua, NSSize(width: 960, height: 650)),
                    ("light-regular", NSAppearance.Name.aqua, NSSize(width: 1180, height: 820)),
                    ("light-wide", NSAppearance.Name.aqua, NSSize(width: 1480, height: 900))
                ] {
                    NSApp.appearance = NSAppearance(named: appearance)
                    window?.setContentSize(size)
                    for section in ControlSection.allCases {
                        ControlNavigation.shared.section = section
                        try await Task.sleep(nanoseconds: 800_000_000)
                        guard let view = window?.contentView else { continue }
                        view.layoutSubtreeIfNeeded()
                        if let png = FluxUICapture.png(window: window, view: view) {
                            try png.write(to: directory.appendingPathComponent(name + "-" + section.id + ".png"))
                        }
                    }
                }
                NSApp.appearance = originalAppearance
                if let originalFrame { window?.setFrame(originalFrame, display: false) }
                StatusBarManager.shared.showPopover()
                try await Task.sleep(nanoseconds: 900_000_000)
                StatusBarManager.shared.captureOverview(to: directory.appendingPathComponent("menu-overview.png"))
                StatusBarManager.shared.closePopover()
                ControlNavigation.shared.section = .overview
            } catch { NSLog("FluxBar visual capture: %@", error.localizedDescription) }
        }
    }
    #endif
    func windowDidMiniaturize(_ notification: Notification) {
        suspensionTask?.cancel(); suspensionTask = nil
        suspendContent()
    }
    func windowDidDeminiaturize(_ notification: Notification) {
        resumeContent()
    }
    func windowWillClose(_ notification: Notification) {
        suspensionTask?.cancel(); suspensionTask = nil
        window?.delegate = nil
        suspendContent()
        window = nil
        settingsSubscription = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
