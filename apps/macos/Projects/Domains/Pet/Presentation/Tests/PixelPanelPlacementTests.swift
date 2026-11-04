import Foundation
import Testing
@testable import PetPresentation

struct PixelPanelPlacementTests {
    private let size = CGSize(width: 532, height: 432)

    @Test func prefersRightThenFlipsAtTheRightEdge() {
        let screen = CGRect(x: 0, y: 24, width: 1440, height: 876)
        let left = PixelPanelPlacement.frame(anchor: CGRect(x: 100, y: 100, width: 112, height: 112), size: size, visibleFrame: screen)
        #expect(left.minX == 224)
        let right = PixelPanelPlacement.frame(anchor: CGRect(x: 1300, y: 700, width: 112, height: 112), size: size, visibleFrame: screen)
        #expect(right.maxX == 1288)
        #expect(screen.contains(left) && screen.contains(right))
    }

    @Test func clampsToVisibleFrameOnNegativeCoordinateDisplay() {
        let screen = CGRect(x: -1920, y: -400, width: 1920, height: 1080)
        for point in [CGPoint(x: -1910, y: -390), CGPoint(x: -120, y: 650)] {
            let frame = PixelPanelPlacement.frame(anchor: CGRect(origin: point, size: CGSize(width: 112, height: 112)),
                                                   size: size, visibleFrame: screen)
            #expect(screen.insetBy(dx: 8, dy: 8).contains(frame))
            #expect(frame.size == size)
        }
    }

    @Test func tinyVisibleAreaRetainsCanvasAndPinsAtInset() {
        let frame = PixelPanelPlacement.frame(anchor: .zero, size: size, visibleFrame: CGRect(x: 0, y: 0, width: 400, height: 300))
        #expect(frame.origin == CGPoint(x: 8, y: 8))
        #expect(frame.size == size)
    }
}
