import AppKit
import SwiftUI
import ClipCore
import NetCore
import PowerCore
import Combine

@MainActor
public final class StatusBarManager: NSObject, ObservableObject, NSPopoverDelegate {
    public static let shared = StatusBarManager()
    var isPopoverShown: Bool { unifiedPopover?.isShown == true }

    private var clipStatusItem: NSStatusItem?
    private var speedStatusItem: NSStatusItem?
    private var moduleItems: [FluxBarTab: NSStatusItem] = [:]
    private var currentOrder = ""

    private var unifiedPopover: NSPopover?
    @Published public var selectedTab: FluxBarTab = .clipboard

    private var cancellables = Set<AnyCancellable>()
    private var clipViewModel: ClipBarViewModel?
    private var speedViewModel: SpeedMeterViewModel?
    private var batteryViewModel: BatteryViewModel?
    private var keyMonitor: Any?

    private var lastSpeedState: FluxSpeedMenuBarRenderer.FormattedSpeedState?
    private var lastSpeedPresentation: String?

    public func setup(
        clipViewModel: ClipBarViewModel,
        speedViewModel: SpeedMeterViewModel,
        batteryViewModel: BatteryViewModel
    ) {
        self.clipViewModel = clipViewModel
        self.speedViewModel = speedViewModel
        self.batteryViewModel = batteryViewModel

        setupUnifiedPopover()

        rebuildItems(clipViewModel.settings)

        observeSettings()
        observeSpeedUpdates()
        setupEscapeKeyMonitor()
    }

    // MARK: - Unified Popover Lifecycle

    private func setupUnifiedPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        // Keep contentViewController empty initially to avoid allocating Metal textures at launch
        popover.contentViewController = NSViewController()
        self.unifiedPopover = popover
    }

    private func presentPopover(relativeTo rect: NSRect, of view: NSView, edge: NSRectEdge) {
        guard let popover = unifiedPopover,
              let clipVM = clipViewModel,
              let speedVM = speedViewModel,
              let batteryVM = batteryViewModel else { return }

        ClipboardPasteTarget.shared.rememberFrontmost()
        TransientUIResources.cancelCleanup()

        // 1. Activate high-frequency telemetry & fetch initial data
        batteryVM.setPopoverVisible(true)
        speedVM.setPopoverVisible(true)
        clipVM.setPopoverVisible(true)

        // 2. Recreate the fresh SwiftUI hierarchy
        let rootView = FluxBarMainPopoverView(
            clipVM: clipVM,
            speedVM: speedVM,
            batteryVM: batteryVM,
            statusManager: self,
            maximumHeight: max(1, (view.window?.screen?.visibleFrame.height ?? 800) - 32)
        )
        MenuBarPresentation.setPopoverContent(rootView, in: popover)

        // 3. Show popover
        popover.show(relativeTo: rect, of: view, preferredEdge: edge)
        popover.contentViewController?.view.window?.makeKey()
        // NSPopover handles its own input. Activating NSApp here also raises the
        // Control Center, even when the user is working in another application.
    }

    /// Opens the popover from whichever menu bar icon is visible.
    public func showPopover() {
        if unifiedPopover?.isShown == true { return }
        if let button = clipStatusItem?.button, clipStatusItem?.isVisible == true {
            selectedTab = .clipboard
            presentPopover(relativeTo: button.bounds, of: button, edge: .minY)
        } else if let button = speedStatusItem?.button, speedStatusItem?.isVisible == true {
            selectedTab = .speedMeter
            presentPopover(relativeTo: button.bounds, of: button, edge: .minY)
        } else if let entry = moduleItems.first(where: { $0.value.isVisible }), let button = entry.value.button {
            selectedTab = entry.key
            presentPopover(relativeTo: button.bounds, of: button, edge: .minY)
        }
    }

    public func closePopover() {
        unifiedPopover?.close()
    }

    // MARK: - NSPopoverDelegate (Destroy SwiftUI View Tree on Popover Close)

    public func popoverDidClose(_ notification: Notification) {
        // 1. Pause expensive high-frequency telemetry (USB-PD profiles, deep AppleSmartBattery, 24h charts)
        batteryViewModel?.setPopoverVisible(ControlCenterController.shared.isVisible)
        speedViewModel?.setPopoverVisible(ControlCenterController.shared.isVisible)
        clipViewModel?.setPopoverVisible(false)

        // 2. Replace the heavy SwiftUI hierarchy with an empty controller
        // This immediately frees 20-35 MB of Metal backing textures & SwiftUI view graph!
        unifiedPopover?.contentViewController = NSViewController()

        // 3. Reclaim any transient SQLite memory
        ThumbnailCache.shared.clear()
        TransientUIResources.scheduleCleanup()
    }

    #if DEBUG
    func captureOverview(to url: URL) {
        guard let view = unifiedPopover?.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        if let png = FluxUICapture.png(window: view.window, view: view) { try? png.write(to: url) }
    }
    #endif

    // MARK: - Status Items (Only Copy Icon & Speed Meter in Menu Bar)

    private func setupClipStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let copyImage = NSImage(systemSymbolName: "doc.on.doc.fill", accessibilityDescription: "FluxBar Clipboard")
                ?? NSImage(systemSymbolName: "doc.on.clipboard.fill", accessibilityDescription: "FluxBar Clipboard")
            button.image = copyImage
            button.target = self
            button.action = #selector(handleClipButtonClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        item.autosaveName = "FluxBarClipboard"
        item.isVisible = clipViewModel?.settings.isClipboardEnabled ?? true
        self.clipStatusItem = item
    }

    private func setupSpeedStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.speedStatusItem = item
        lastSpeedState = nil
        lastSpeedPresentation = nil
        if let button = item.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(handleSpeedButtonClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            updateSpeedMeter(upload: 0.0, download: 0.0)
        }
        item.autosaveName = "FluxBarSpeed"
        let settings = clipViewModel?.settings ?? .default
        item.isVisible = settings.showInMenuBar && settings.showNetworkModule
    }

    private func rebuildItems(_ settings: AppSettings) {
        for item in [clipStatusItem, speedStatusItem].compactMap({ $0 }) + Array(moduleItems.values) { NSStatusBar.system.removeStatusItem(item) }
        clipStatusItem = nil; speedStatusItem = nil; moduleItems = [:]
        if !currentOrder.isEmpty && currentOrder != settings.moduleOrder {
            for name in ["FluxBarClipboard", "FluxBarSpeed", "FluxBarBattery", "FluxBarCaffeine"] {
                UserDefaults.standard.removeObject(forKey: "NSStatusItem Preferred Position " + name)
            }
        }
        currentOrder = settings.moduleOrder
        let names = settings.moduleOrder.split(separator: ",").map(String.init)
        let tabs = names.compactMap(FluxBarTab.init(rawValue:))
        for tab in (tabs + FluxBarTab.allCases.filter({ !tabs.contains($0) })).reversed() {
            switch tab {
            case .clipboard: setupClipStatusItem()
            case .speedMeter: setupSpeedStatusItem()
            case .battery, .caffeine:
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "FluxBar" + tab.rawValue
                if let button = item.button {
                    button.image = tab == .caffeine ? (CaffeineManager.shared.isActive ? MenuBarPresentation.caffeineImage : nil)
                        : NSImage(systemSymbolName: tab.iconName, accessibilityDescription: "FluxBar " + tab.rawValue)
                    if tab == .caffeine {
                        button.contentTintColor = .systemOrange
                        button.toolTip = "Caffeine is keeping your Mac awake"
                        button.setAccessibilityLabel("FluxBar Caffeine is active")
                    }
                    button.target = self; button.action = #selector(handleModuleButton(_:))
                }
                item.isVisible = MenuBarPresentation.isVisible(tab, settings: settings, caffeineActive: CaffeineManager.shared.isActive)
                moduleItems[tab] = item
            }
        }
        lastSpeedState = nil
    }
    @objc private func handleModuleButton(_ sender: NSStatusBarButton) {
        guard let tab = moduleItems.first(where: { $0.value.button === sender })?.key else { return }
        if unifiedPopover?.isShown == true { closePopover(); if selectedTab == tab { return } }
        selectedTab = tab
        presentPopover(relativeTo: sender.bounds, of: sender, edge: .minY)
    }

    // MARK: - Button Actions

    @objc private func handleClipButtonClicked() {
        guard let button = clipStatusItem?.button else { return }

        if let popover = unifiedPopover, popover.isShown {
            let wasClipboard = (selectedTab == .clipboard)
            popover.close()
            if wasClipboard { return }
        }

        selectedTab = .clipboard
        presentPopover(relativeTo: button.bounds, of: button, edge: .minY)
    }

    @objc private func handleSpeedButtonClicked() {
        guard let button = speedStatusItem?.button else { return }

        if let popover = unifiedPopover, popover.isShown {
            let wasSpeed = (selectedTab == .speedMeter)
            popover.close()
            if wasSpeed { return }
        }

        selectedTab = .speedMeter
        presentPopover(relativeTo: button.bounds, of: button, edge: .minY)
    }

    // MARK: - Escape Key to Close

    private func setupEscapeKeyMonitor() {
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 && ClipBarViewModel.shared.selectedIDs.isEmpty { // ESC key
                    if let popover = self?.unifiedPopover, popover.isShown {
                        popover.close()
                        return nil
                    }
                }
                return event
            }
        }
    }

    // MARK: - Observers

    private func observeSpeedUpdates() {
        guard let speedVM = speedViewModel else { return }
        Publishers.CombineLatest4(speedVM.$currentSpeed, speedVM.$interfaceInfo,
                                  speedVM.$isSpeedMeterEnabled, speedVM.$samplingError)
            .receive(on: RunLoop.main)
            .sink { [weak self] speed, _, _, _ in
                self?.updateSpeedMeter(upload: Double(speed.bytesOutPerSec), download: Double(speed.bytesInPerSec))
            }
            .store(in: &cancellables)
    }

    private func updateSpeedMeter(upload: Double, download: Double) {
        // Do not cache a frame until there is a real button to receive it.
        guard let button = speedStatusItem?.button, let vm = speedViewModel else { return }
        let bits = clipViewModel?.settings.networkUseBits ?? false
        let state = FluxSpeedMenuBarRenderer.format(uploadBytes: upload, downloadBytes: download, useBits: bits)
        let presentation: String
        if !vm.isSpeedMeterEnabled { presentation = "Paused" }
        else if let error = vm.samplingError { presentation = error }
        else if !vm.interfaceInfo.isConnected { presentation = "Offline" }
        else { presentation = "Live" }

        let downloadText = "Download \(state.downloadValue) \(state.downloadUnit)"
        let uploadText = "Upload \(state.uploadValue) \(state.uploadUnit)"
        let description = presentation == "Live"
            ? "FluxBar Network Speed · \(vm.interfaceInfo.displayName)\n\(downloadText)\n\(uploadText)"
            : "FluxBar Network Speed · \(presentation)\nClick to open network controls."
        button.toolTip = description
        button.setAccessibilityLabel("FluxBar Network Speed")
        button.setAccessibilityValue(description)
        guard state != lastSpeedState || presentation != lastSpeedPresentation else { return }
        if presentation == "Live" {
            button.title = ""
            button.imagePosition = .imageOnly
            button.image = FluxSpeedMenuBarRenderer.renderImage(for: state)
            speedStatusItem?.length = FluxSpeedMenuBarRenderer.canvasSize.width + 12
        } else {
            button.imagePosition = .imageLeading
            button.image = NSImage(systemSymbolName: "network", accessibilityDescription: "Network")
            button.title = presentation == "Paused" ? "Off" : "—"
            speedStatusItem?.length = NSStatusItem.variableLength
        }
        lastSpeedState = state
        lastSpeedPresentation = presentation
    }

    /// Reports the running app's real sampling and rendered status-item state.
    var networkStatus: [String: Any] {
        let settings = clipViewModel?.settings ?? .default
        let vm = speedViewModel
        let speed = vm?.currentSpeed
        let state = FluxSpeedMenuBarRenderer.format(uploadBytes: Double(speed?.bytesOutPerSec ?? 0),
            downloadBytes: Double(speed?.bytesInPerSec ?? 0), useBits: settings.networkUseBits)
        return [
            "enabled": vm?.isSpeedMeterEnabled ?? false,
            "menuBarEnabled": settings.showInMenuBar,
            "networkItemEnabled": settings.showNetworkModule,
            "itemVisible": speedStatusItem?.isVisible ?? false,
            "imagePresent": speedStatusItem?.button?.image != nil,
            "itemWidth": Double(speedStatusItem?.button?.bounds.width ?? 0),
            "interface": vm?.interfaceInfo.name ?? "",
            "connected": vm?.interfaceInfo.isConnected ?? false,
            "downloadBytesPerSecond": speed?.bytesInPerSec ?? 0,
            "uploadBytesPerSecond": speed?.bytesOutPerSec ?? 0,
            "renderedDownload": "\(state.downloadValue) \(state.downloadUnit)",
            "renderedUpload": "\(state.uploadValue) \(state.uploadUnit)",
            "state": lastSpeedPresentation ?? "Starting",
            "sampleAgeSeconds": speed.map { max(0, Date().timeIntervalSince($0.timestamp)) } ?? 0
        ]
    }

    private func observeSettings() {
        guard let clipVM = clipViewModel else { return }
        clipVM.$settings.removeDuplicates()
            .combineLatest(CaffeineManager.shared.$isActive.removeDuplicates())
            .receive(on: RunLoop.main)
            .sink { [weak self] settings, caffeineActive in
                guard let self else { return }
                if self.currentOrder != settings.moduleOrder { self.rebuildItems(settings) }
                if !settings.showInMenuBar && self.unifiedPopover?.isShown == true { ControlCenterController.shared.show() }
                let allowed = FluxBarTab.allCases.filter { MenuBarPresentation.isVisible($0, settings: settings, caffeineActive: caffeineActive) }
                if !allowed.contains(self.selectedTab), let first = allowed.first { self.selectedTab = first }
                self.clipStatusItem?.isVisible = allowed.contains(.clipboard)
                self.speedStatusItem?.isVisible = allowed.contains(.speedMeter)
                self.moduleItems[.battery]?.isVisible = allowed.contains(.battery)
                self.moduleItems[.caffeine]?.isVisible = allowed.contains(.caffeine)
                if allowed.contains(.caffeine) { self.moduleItems[.caffeine]?.button?.image = MenuBarPresentation.caffeineImage }
                if let message = GlobalShortcut.shared.configure(settings) { ClipBarViewModel.shared.errorMessage = message }
                self.lastSpeedState = nil
                let speed = self.speedViewModel?.currentSpeed
                self.updateSpeedMeter(upload: Double(speed?.bytesOutPerSec ?? 0), download: Double(speed?.bytesInPerSec ?? 0))
            }
            .store(in: &cancellables)
    }
}
