import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

struct HGSSGameShellMetricsTests {
    @Test func normalAndBattleCanvasIncludeTheSameChromeGutters() {
        for dualScreen in [false, true] {
            let metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 0.5)
            let bounds = CGRect(origin: .zero, size: metrics.unscaledSize)
            #expect(bounds.contains(metrics.contentRect))
            #expect(metrics.contentRect.minX == 8 && metrics.contentRect.minY == 36)
            #expect(bounds.maxX - metrics.contentRect.maxX == 12)
            #expect(bounds.maxY - metrics.contentRect.maxY == 12)
            #expect(metrics.canvas == CGSize(width: 512, height: dualScreen ? 768 : 384))
        }
    }

    @Test func renderedShellDimensionsAlwaysUseTheActualScale() {
        let normal = HGSSGameShellMetrics(dualScreen: false)
        #expect(normal.size == CGSize(width: 332.5, height: 270))
        #expect(HGSSGameShellMetrics(dualScreen: false, displayScale: 1).size == CGSize(width: 532, height: 432))
        for scale in [CGFloat(0.5), 1] {
            #expect(HGSSGameShellMetrics(dualScreen: true, displayScale: scale).size == HGSSBattlePanelMetrics.size(scale: scale))
        }
    }

    @MainActor @Test func hostingIdealTracksNormalBattleNormalTransitions() {
        func shell(dualScreen: Bool) -> AnyView {
            AnyView(HGSSGameShell(onClose: {}, dualScreen: dualScreen, displayScale: dualScreen ? 0.5 : 0.625) {
                Color.clear.frame(width: 512, height: dualScreen ? 768 : 384)
            })
        }
        let host = NSHostingView(rootView: shell(dualScreen: false))
        for dualScreen in [false, true, false] {
            host.rootView = shell(dualScreen: dualScreen)
            let metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: dualScreen ? 0.5 : 0.625)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width == ceil(metrics.size.width))
            #expect(host.fittingSize.height == ceil(metrics.size.height))
        }
    }
}
