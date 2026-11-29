import AppKit
import Testing
import ClipCore
@testable import FluxBar

struct MenuBarPresentationTests {
    @Test func iconPreferencesRemainIndependentFromModuleEnablement() {
        var settings = AppSettings.default
        settings.isClipboardEnabled = false
        settings.isSpeedMeterEnabled = false
        settings.isBatteryLimiterEnabled = false
        for tab in [FluxBarTab.clipboard, .speedMeter, .battery] {
            #expect(MenuBarPresentation.isVisible(tab, settings: settings, caffeineActive: false))
        }
        settings.showClipboardModule = false
        settings.showBatteryModule = false
        settings.showNetworkModule = false
        for tab in [FluxBarTab.clipboard, .speedMeter, .battery] {
            #expect(!MenuBarPresentation.isVisible(tab, settings: settings, caffeineActive: true))
        }
    }

    @Test func caffeineRequiresAnActiveSessionAndBothVisibilityPreferences() {
        for active in [true, false] {
            for enabled in [true, false] {
                for icon in [true, false] {
                    for menuBar in [true, false] {
                        var settings = AppSettings.default
                        settings.isCaffeineEnabled = enabled
                        settings.showCaffeineModule = icon
                        settings.showInMenuBar = menuBar
                        #expect(MenuBarPresentation.isVisible(.caffeine, settings: settings, caffeineActive: active)
                            == (active && enabled && icon && menuBar))
                    }
                }
            }
        }
    }

    @Test func hidingTheMenuBarHidesEveryIcon() {
        var settings = AppSettings.default
        settings.showInMenuBar = false
        for tab in FluxBarTab.allCases {
            #expect(!MenuBarPresentation.isVisible(tab, settings: settings, caffeineActive: true))
        }
    }

    @Test @MainActor func activeCaffeineImageContainsOrangePixels() throws {
        let image = try #require(MenuBarPresentation.caffeineImage)
        #expect(!image.isTemplate)
        let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        let orangePixels = (0..<bitmap.pixelsHigh).reduce(0) { count, y in
            count + (0..<bitmap.pixelsWide).filter { x in
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                return color.alphaComponent > 0.5 && color.redComponent > color.greenComponent * 1.2
                    && color.greenComponent > color.blueComponent * 1.2
            }.count
        }
        #expect(orangePixels > 20)
    }
}
