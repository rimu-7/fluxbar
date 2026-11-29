import Foundation
import AppKit
import Network
import Combine

/// Serializes configuration, path changes, timers and baselines on one queue.
/// Published state is delivered on the main queue for the menu bar and window.
public final class NetworkSpeedMonitor: ObservableObject, @unchecked Sendable {
    public static let shared = NetworkSpeedMonitor()
    @Published public private(set) var currentSpeed = NetworkSpeed()
    @Published public private(set) var monthUsage: BandwidthUsage
    @Published public private(set) var todayUsage: BandwidthUsage
    @Published public private(set) var sessionUsage: BandwidthUsage
    @Published public private(set) var interfaceInfo = NetworkInterfaceInfo()
    @Published public private(set) var samplingError: String?

    private let pathMonitor = NWPathMonitor()
    private let samplerQueue = DispatchQueue(label: "com.fluxbar.network-sampler", qos: .utility)
    private let queueKey = DispatchSpecificKey<Bool>()
    private let sampler = NetworkByteSampler()
    private let bandwidthStore: BandwidthStore
    private var timer: DispatchSourceTimer?
    private var observers: [NSObjectProtocol] = []
    // The following state belongs exclusively to samplerQueue.
    private var tracker = NetworkRateTracker()
    private var interfaceName: String?
    private var isConnected = false
    private var enabled = true
    private var meterVisible = true
    private var detailVisible = false
    private var systemSleeping = false
    private var screenSleeping = false
    private var stopped = false
    private var refreshSeconds: TimeInterval = 1
    private var currentInterval: TimeInterval = 0

    public init(bandwidthStore: BandwidthStore = .shared) {
        self.bandwidthStore = bandwidthStore
        monthUsage = bandwidthStore.getCurrentMonthUsage()
        todayUsage = bandwidthStore.getTodayUsage()
        sessionUsage = bandwidthStore.getSessionUsage()
        samplerQueue.setSpecific(key: queueKey, value: true)
        setupObservers()
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            // availableInterfaces is not an active-interface ordering. Prefer an
            // interface type actually used by this path, then its physical link
            // to avoid counting both a VPN tunnel and its underlying traffic.
            let used = path.availableInterfaces.filter { path.usesInterfaceType($0.type) }
            let chosen = used.first { $0.type == .wiredEthernet || $0.type == .wifi || $0.type == .cellular }
                ?? used.first ?? path.availableInterfaces.first
            let name = chosen?.name
            let connected = path.status == .satisfied && name != nil
            let type: String
            switch chosen?.type {
            case .wifi: type = "Wi-Fi"
            case .wiredEthernet: type = "Ethernet"
            case .cellular: type = "Cellular"
            default: type = "Network"
            }
            self.samplerQueue.async { [weak self] in
                guard let self, !self.stopped else { return }
                if self.interfaceName != name || self.isConnected != connected {
                    self.tracker.reset()
                    self.publishSpeed(NetworkSpeed())
                }
                self.interfaceName = name
                self.isConnected = connected
                let info = NetworkInterfaceInfo(name: name ?? "", isConnected: connected, typeName: type)
                DispatchQueue.main.async { [weak self] in self?.interfaceInfo = info }
                self.reconcileTimer()
            }
        }
        pathMonitor.start(queue: samplerQueue)
    }

    deinit {
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        stopMonitoring()
    }

    public func configure(enabled: Bool, interval: TimeInterval, meterVisible: Bool? = nil) {
        samplerQueue.async { [weak self] in
            guard let self, !self.stopped else { return }
            if self.enabled != enabled {
                self.tracker.reset()
                self.publishSpeed(NetworkSpeed())
            }
            self.enabled = enabled
            self.refreshSeconds = interval.isFinite ? max(1, min(interval, 30)) : 1
            if let meterVisible { self.meterVisible = meterVisible }
            self.reconcileTimer()
        }
    }
    public func setMeterVisible(_ visible: Bool) {
        samplerQueue.async { [weak self] in self?.meterVisible = visible; self?.reconcileTimer() }
    }
    public func setDetailVisible(_ visible: Bool) {
        samplerQueue.async { [weak self] in
            guard let self else { return }
            self.detailVisible = visible
            if visible { self.publishUsage() }
            self.reconcileTimer()
        }
    }

    private func setupObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for (name, system, sleeping) in [
            (NSWorkspace.willSleepNotification, true, true),
            (NSWorkspace.didWakeNotification, true, false),
            (NSWorkspace.screensDidSleepNotification, false, true),
            (NSWorkspace.screensDidWakeNotification, false, false)
        ] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.samplerQueue.async { [weak self] in
                    guard let self else { return }
                    if system { self.systemSleeping = sleeping } else { self.screenSleeping = sleeping }
                    if !sleeping && !self.systemSleeping && !self.screenSleeping {
                        // Keep usage accumulated with the display asleep, but do
                        // not display that long interval as a fresh live speed.
                        if self.enabled, self.isConnected, let name = self.interfaceName,
                           let bytes = self.sampler.readBytes(forInterface: name),
                           let sample = self.tracker.record(interface: name, bytesIn: bytes.bytesIn,
                               bytesOut: bytes.bytesOut, uptime: ProcessInfo.processInfo.systemUptime) {
                            self.bandwidthStore.recordTransfer(bytesIn: sample.transferredIn, bytesOut: sample.transferredOut)
                        }
                        self.tracker.reset()
                        self.publishSpeed(NetworkSpeed())
                    }
                    self.reconcileTimer()
                    if sleeping { self.bandwidthStore.flushToDisk() }
                }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: nil) { [weak self] _ in
            self?.samplerQueue.async { [weak self] in self?.reconcileTimer() }
        })
    }

    private func reconcileTimer() {
        guard !stopped, enabled, isConnected, !systemSleeping, !screenSleeping else {
            timer?.cancel(); timer = nil; currentInterval = 0
            return
        }
        let live = meterVisible || detailVisible
        let interval = live ? max(refreshSeconds, ProcessInfo.processInfo.isLowPowerModeEnabled ? 2 : 1) : 30
        guard timer == nil || interval != currentInterval else { return }
        timer?.cancel()
        currentInterval = interval
        // The first sample establishes a baseline immediately; subsequent samples
        // update even while the popover and Control Center are both closed.
        sampleNetworkSpeed()
        let timer = DispatchSource.makeTimerSource(queue: samplerQueue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(Int(interval * 100)))
        timer.setEventHandler { [weak self] in self?.sampleNetworkSpeed() }
        self.timer = timer
        timer.resume()
    }

    private func sampleNetworkSpeed() {
        guard enabled, isConnected, let interfaceName else { return }
        guard let bytes = sampler.readBytes(forInterface: interfaceName) else {
            tracker.reset()
            publishSpeed(NetworkSpeed(), error: "Could not read network counters for \(interfaceName).")
            return
        }
        if let sample = tracker.record(interface: interfaceName, bytesIn: bytes.bytesIn, bytesOut: bytes.bytesOut,
                                       uptime: ProcessInfo.processInfo.systemUptime) {
            bandwidthStore.recordTransfer(bytesIn: sample.transferredIn, bytesOut: sample.transferredOut)
            publishSpeed(sample.speed)
            if detailVisible { publishUsage() }
        }
    }
    private func publishSpeed(_ speed: NetworkSpeed, error: String? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Timestamp is useful to consumers that need to distinguish idle from a stale sample.
            self.currentSpeed = speed
            self.samplingError = error
        }
    }
    private func publishUsage() {
        let month = bandwidthStore.getCurrentMonthUsage()
        let today = bandwidthStore.getTodayUsage()
        let session = bandwidthStore.getSessionUsage()
        DispatchQueue.main.async { [weak self] in
            self?.monthUsage = month; self?.todayUsage = today; self?.sessionUsage = session
        }
    }
    public func stopMonitoring() {
        let stop = {
            self.stopped = true
            self.timer?.cancel(); self.timer = nil
            self.tracker.reset()
        }
        if DispatchQueue.getSpecific(key: queueKey) == true { stop() } else { samplerQueue.sync(execute: stop) }
        pathMonitor.cancel()
    }
    public func resetCurrentMonthUsage() {
        bandwidthStore.resetCurrentMonthUsage()
        samplerQueue.async { [weak self] in self?.publishUsage() }
    }
    public func resetAllStatistics() {
        bandwidthStore.resetAllStatistics()
        samplerQueue.async { [weak self] in self?.publishUsage() }
    }
}
