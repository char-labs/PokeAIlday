import Foundation

enum HGSSBattlePanelMetrics {
    static let canvas = CGSize(width: 512, height: 768)
    static func scale(visibleSize: CGSize) -> CGFloat {
        // v0.1.0: one DS pixel per point, also on large displays (half the former large battle window).
        0.5
    }
    static func size(scale: CGFloat) -> CGSize {
        CGSize(width: 532 * scale, height: 816 * scale)
    }
}
