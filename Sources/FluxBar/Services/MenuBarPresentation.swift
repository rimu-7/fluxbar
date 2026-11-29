import AppKit
import ClipCore

/// Icon preferences do not enable or disable the underlying modules.
enum MenuBarPresentation {
    static func isVisible(_ tab: FluxBarTab, settings: AppSettings, caffeineActive: Bool) -> Bool {
        guard settings.showInMenuBar else { return false }
        switch tab {
        case .clipboard: return settings.showClipboardModule
        case .battery: return settings.showBatteryModule
        case .speedMeter: return settings.showNetworkModule
        case .caffeine: return settings.showCaffeineModule && settings.isCaffeineEnabled && caffeineActive
        }
    }

    // A non-template palette image keeps the active indicator orange in either menu bar appearance.
    @MainActor static let caffeineImage: NSImage? = {
        let image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: "FluxBar Caffeine is active")?
            .withSymbolConfiguration(.init(paletteColors: [.systemOrange]))
        image?.isTemplate = false
        image?.size = NSSize(width: 18, height: 18)
        return image
    }()
}
