import AppKit
import Testing
import ClipCore
@testable import Auvylet

struct MenuBarPresentationTests {
    @Test func onlyNetworkRemainsInTheMenuBar() {
        var settings = AppSettings.default
        settings.isSpeedMeterEnabled = false
        #expect(MenuBarPresentation.isVisible(.speedMeter, settings: settings, caffeineActive: false))
        for tab in [FluxBarTab.clipboard, .battery, .caffeine] {
            #expect(!MenuBarPresentation.isVisible(tab, settings: settings, caffeineActive: true))
        }
        settings.showNetworkModule = false
        #expect(!MenuBarPresentation.isVisible(.speedMeter, settings: settings, caffeineActive: true))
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
