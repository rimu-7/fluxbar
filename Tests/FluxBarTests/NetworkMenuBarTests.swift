import AppKit
import Testing
@testable import FluxBar

@Suite(.serialized)
struct NetworkMenuBarTests {
    @Test
    func testRateFormattingAndUnitRounding() {
        #expect(FluxSpeedMenuBarRenderer.formatRate(1024).value == "1.0")
        #expect(FluxSpeedMenuBarRenderer.formatRate(1024).unit == "KB/s")
        #expect(FluxSpeedMenuBarRenderer.formatRate(1_000_000, useBits: true).value == "8.0")
        #expect(FluxSpeedMenuBarRenderer.formatRate(1_000_000, useBits: true).unit == "Mb/s")
        #expect(FluxSpeedMenuBarRenderer.formatRate(1024 * 999.99).unit == "MB/s")
        for value in [0.0, -1, Double.nan, Double.infinity] {
            #expect(FluxSpeedMenuBarRenderer.formatRate(value).value == "0.0")
        }
    }
    @Test @MainActor
    func testBothRowsHaveVisiblePixelsAtIdleAndDuringTraffic() throws {
        for speed in [0.0, 1024.0, 999.9 * 1024, 9_000_000] {
            let state = FluxSpeedMenuBarRenderer.format(uploadBytes: speed, downloadBytes: speed)
            let image = FluxSpeedMenuBarRenderer.renderImage(for: state)
            #expect(image.isTemplate)
            #expect(image.size == NSSize(width: 72, height: 22))
            let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            for band in [0..<(bitmap.pixelsHigh / 2), (bitmap.pixelsHigh / 2)..<bitmap.pixelsHigh] {
                let pixels = band.reduce(0) { count, y in
                    count + (0..<bitmap.pixelsWide).filter { x in (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 }.count
                }
                #expect(pixels > 20)
            }
        }
    }
}
