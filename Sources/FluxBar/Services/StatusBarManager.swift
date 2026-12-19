import AppKit
import SwiftUI
import ClipCore
import Combine

/// The network meter is the sole status item. All module interaction lives in the notch.
@MainActor
public final class StatusBarManager: NSObject, ObservableObject {
    public static let shared = StatusBarManager()
    var isPopoverShown: Bool { NotchController.shared.isVisible }
    @Published public var selectedTab: FluxBarTab = .clipboard {
        didSet {
            switch selectedTab {
            case .clipboard: NotchController.shared.selectedTab = .clipboard
            case .battery: NotchController.shared.selectedTab = .battery
            case .speedMeter: NotchController.shared.open(.home, keyboard: true)
            case .caffeine: NotchController.shared.selectedTab = .caffeine
            }
        }
    }
    private var speedStatusItem: NSStatusItem?
    private var clipViewModel: ClipBarViewModel?
    private var speedViewModel: SpeedMeterViewModel?
    private var lastSpeedState: FluxSpeedMenuBarRenderer.FormattedSpeedState?
    private var lastSpeedPresentation: String?
    private var cancellables = Set<AnyCancellable>()

    public func setup(clipViewModel: ClipBarViewModel, speedViewModel: SpeedMeterViewModel, batteryViewModel: BatteryViewModel) {
        self.clipViewModel = clipViewModel
        self.speedViewModel = speedViewModel
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "FluxBarSpeed"
        item.button?.target = self
        item.button?.action = #selector(openNetwork)
        speedStatusItem = item
        NotchController.shared.start()
        observeSettings()
        observeSpeedUpdates()
    }

    @objc private func openNetwork() { NotchController.shared.open(.home, keyboard: true) }
    public func showPopover() { NotchController.shared.open(.clipboard, keyboard: true) }
    public func closePopover() { NotchController.shared.close() }

    #if DEBUG
    func captureOverview(to url: URL) { NotchController.shared.capture(to: url.deletingLastPathComponent().appendingPathComponent("notch")) }
    #endif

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
            ? "Auvylet Network Speed · \(vm.interfaceInfo.displayName)\n\(downloadText)\n\(uploadText)"
            : "Auvylet Network Speed · \(presentation)\nClick to open network controls."
        button.toolTip = description
        button.setAccessibilityLabel("Auvylet Network Speed")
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
        clipVM.$settings.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] settings in
            guard let self else { return }
            self.speedStatusItem?.isVisible = MenuBarPresentation.isVisible(.speedMeter, settings: settings, caffeineActive: false)
            if let error = GlobalShortcut.shared.configure(settings) { clipVM.errorMessage = error }
            self.lastSpeedState = nil
            let speed = self.speedViewModel?.currentSpeed
            self.updateSpeedMeter(upload: Double(speed?.bytesOutPerSec ?? 0), download: Double(speed?.bytesInPerSec ?? 0))
        }.store(in: &cancellables)
    }
}
