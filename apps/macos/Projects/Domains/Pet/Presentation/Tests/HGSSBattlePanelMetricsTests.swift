import Foundation
import Testing
@testable import PetPresentation

struct HGSSBattlePanelMetricsTests {
    @Test func usesIntegerDSPixelScalesAndFitsLaptop() {
        #expect(HGSSBattlePanelMetrics.scale(visibleSize: CGSize(width: 1440, height: 900)) == 0.5)
        #expect(HGSSBattlePanelMetrics.scale(visibleSize: CGSize(width: 1280, height: 760)) == 0.5)
        #expect(HGSSBattlePanelMetrics.size(scale: 1) == CGSize(width: 532, height: 816))
        #expect(HGSSBattlePanelMetrics.size(scale: 0.5) == CGSize(width: 266, height: 408))
        #expect(HGSSBattlePanelMetrics.canvas.height == HGSS.Metrics.canvas.height * 2)
    }
}
