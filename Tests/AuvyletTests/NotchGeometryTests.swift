import Foundation
import Testing
@testable import Auvylet

struct NotchGeometryTests {
    @Test func panelRemainsAttachedToTopCenterOnOffsetDisplay() {
        let geometry = NotchGeometry(screenFrame: CGRect(x: -1728, y: 300, width: 1728, height: 1117), cameraWidth: 210, topInset: 38)
        for size in [geometry.restingSize, geometry.expandedSize] {
            let frame = geometry.frame(for: size)
            #expect(frame.midX == geometry.screenFrame.midX)
            #expect(frame.maxY == geometry.screenFrame.maxY)
            #expect(geometry.screenFrame.contains(frame))
        }
        #expect(geometry.restingSize.width > geometry.cameraWidth + 160)
        #expect(geometry.restingSize.height >= geometry.topInset)
    }

    @Test func panelFitsSmallDisplayAndWorksWithoutCameraHousing() {
        let geometry = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 800, height: 600), cameraWidth: 180, topInset: 0)
        #expect(geometry.expandedSize.width == 768)
        #expect(geometry.expandedSize.height < 600)
        #expect(geometry.restingSize.height >= 32)
        #expect(geometry.screenFrame.contains(geometry.frame(for: geometry.expandedSize)))
    }
}
