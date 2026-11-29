import Foundation
import GRDB

public struct AppSettings: Codable, FetchableRecord, PersistableRecord, TableRecord, Identifiable, Sendable, Equatable {
    public static let databaseTableName = "app_settings"
    public static let primaryKeyId: Int64 = 1

    public var id: Int64
    /// Capacity limit (0 = Unlimited)
    public var maxHistory: Int
    /// Time-based retention in days (0 = Never auto-delete)
    public var retentionDays: Int
    public var isPaused: Bool
    public var ignoreConcealed: Bool
    /// Tool visibility toggles
    public var isSpeedMeterEnabled: Bool
    public var isClipboardEnabled: Bool
    public var isBatteryLimiterEnabled: Bool
    /// Battery charge threshold limit (e.g. 80%)
    public var batteryChargeLimit: Int

    public var showInMenuBar: Bool = true
    public var showDockWhenOpen: Bool = true
    public var showClipboardModule: Bool = true
    public var showNetworkModule: Bool = true
    public var showBatteryModule: Bool = true
    public var showCaffeineModule: Bool = true
    public var moduleOrder: String = "Clipboard,Battery,Speed,Caffeine"
    public var networkRefreshSeconds: Double = 1
    public var networkUseBits: Bool = false
    public var isCaffeineEnabled: Bool = true
    public var caffeineMinutes: Int = 60
    public var caffeineLowBattery: Int = 20
    public var maxClipMegabytes: Int = 0
    public var ignoredBundleIDs: String = "com.apple.keychainaccess,com.1password.1password,com.agilebits.onepassword7,com.bitwarden.desktop,org.keepassxc.keepassxc"
    public var shortcutKeyCode: Int = 49
    public var shortcutModifiers: Int = 2304

    public init(
        id: Int64 = primaryKeyId,
        maxHistory: Int = 1000,
        retentionDays: Int = 0,
        isPaused: Bool = false,
        ignoreConcealed: Bool = true,
        isSpeedMeterEnabled: Bool = true,
        isClipboardEnabled: Bool = true,
        isBatteryLimiterEnabled: Bool = true,
        batteryChargeLimit: Int = 80
    ) {
        self.id = id
        self.maxHistory = maxHistory
        self.retentionDays = retentionDays
        self.isPaused = isPaused
        self.ignoreConcealed = ignoreConcealed
        self.isSpeedMeterEnabled = isSpeedMeterEnabled
        self.isClipboardEnabled = isClipboardEnabled
        self.isBatteryLimiterEnabled = isBatteryLimiterEnabled
        self.batteryChargeLimit = batteryChargeLimit
    }

    public static let `default` = AppSettings()

    public enum Columns {
        public static let id = Column(CodingKeys.id)
        public static let maxHistory = Column(CodingKeys.maxHistory)
        public static let retentionDays = Column(CodingKeys.retentionDays)
        public static let isPaused = Column(CodingKeys.isPaused)
        public static let ignoreConcealed = Column(CodingKeys.ignoreConcealed)
        public static let isSpeedMeterEnabled = Column(CodingKeys.isSpeedMeterEnabled)
        public static let isClipboardEnabled = Column(CodingKeys.isClipboardEnabled)
        public static let isBatteryLimiterEnabled = Column(CodingKeys.isBatteryLimiterEnabled)
        public static let batteryChargeLimit = Column(CodingKeys.batteryChargeLimit)
    }
}
