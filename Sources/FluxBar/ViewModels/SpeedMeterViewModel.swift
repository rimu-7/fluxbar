import Foundation
import Combine
import SwiftUI
import NetCore
import ClipCore
import GRDB

@MainActor
public final class SpeedMeterViewModel: ObservableObject {
    public static let shared = SpeedMeterViewModel()

    @Published public var currentSpeed: NetworkSpeed = NetworkSpeed()
    @Published public var monthUsage: BandwidthUsage
    @Published public var todayUsage: BandwidthUsage
    @Published public var sessionUsage: BandwidthUsage
    @Published public var interfaceInfo: NetworkInterfaceInfo = NetworkInterfaceInfo()
    @Published public var isSpeedMeterEnabled: Bool = true
    @Published public var showingSettings: Bool = false
    @Published public private(set) var samplingError: String?

    private let monitor: NetworkSpeedMonitor
    private let dbManager: DatabaseManager
    private var cancellables = Set<AnyCancellable>()
    private var settingsCancellable: AnyDatabaseCancellable?

    public init(
        monitor: NetworkSpeedMonitor = .shared,
        databaseManager: DatabaseManager = .shared
    ) {
        self.monitor = monitor
        self.dbManager = databaseManager
        self.monthUsage = monitor.monthUsage
        self.todayUsage = monitor.todayUsage
        self.sessionUsage = monitor.sessionUsage
        self.interfaceInfo = monitor.interfaceInfo
        let settings = (try? databaseManager.fetchSettings()) ?? .default
        self.isSpeedMeterEnabled = settings.isSpeedMeterEnabled
        monitor.configure(enabled: settings.isSpeedMeterEnabled, interval: settings.networkRefreshSeconds,
                          meterVisible: settings.showInMenuBar && settings.showNetworkModule)

        // Forward monitor published updates
        monitor.$currentSpeed
            .receive(on: RunLoop.main)
            .assign(to: &$currentSpeed)

        monitor.$monthUsage
            .receive(on: RunLoop.main)
            .assign(to: &$monthUsage)

        monitor.$todayUsage
            .receive(on: RunLoop.main)
            .assign(to: &$todayUsage)

        monitor.$sessionUsage
            .receive(on: RunLoop.main)
            .assign(to: &$sessionUsage)

        monitor.$interfaceInfo
            .receive(on: RunLoop.main)
            .assign(to: &$interfaceInfo)

        monitor.$samplingError.receive(on: RunLoop.main).assign(to: &$samplingError)

        setupSettingsObservation()
    }

    private func setupSettingsObservation() {
        settingsCancellable = dbManager.makeSettingsObservation().start(
            in: dbManager.dbWriter,
            onError: { error in
                print("SpeedMeter settings observation error: \(error)")
            },
            onChange: { [weak self] newSettings in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.isSpeedMeterEnabled != newSettings.isSpeedMeterEnabled {
                        self.isSpeedMeterEnabled = newSettings.isSpeedMeterEnabled
                    }
                    self.monitor.configure(enabled: newSettings.isSpeedMeterEnabled, interval: newSettings.networkRefreshSeconds,
                                           meterVisible: newSettings.showInMenuBar && newSettings.showNetworkModule)
                }
            }
        )
    }

    public var menuBarLabel: String {
        currentSpeed.menuBarLabel
    }

    public func resetMonthUsage() {
        monitor.resetCurrentMonthUsage()
        monthUsage = monitor.monthUsage
    }

    public func resetAllUsage() {
        monitor.resetAllStatistics()
        monthUsage = monitor.monthUsage
        todayUsage = monitor.todayUsage
        sessionUsage = monitor.sessionUsage
    }

    public func toggleSpeedMeterEnabled() {
        var current = (try? dbManager.dbWriter.read { try AppSettings.fetchOne($0, key: 1) }) ?? .default
        current.isSpeedMeterEnabled.toggle()
        try? dbManager.dbWriter.write { db in
            try current.update(db)
        }
        isSpeedMeterEnabled = current.isSpeedMeterEnabled
    }

    public func setPopoverVisible(_ visible: Bool) {
        monitor.setDetailVisible(visible)
        if visible {
            self.monthUsage = monitor.monthUsage
            self.todayUsage = monitor.todayUsage
            self.sessionUsage = monitor.sessionUsage
            self.interfaceInfo = monitor.interfaceInfo
        }
    }
}
