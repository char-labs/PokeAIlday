import Foundation

enum HGSSBattlePanelMetrics {
    static let canvas = CGSize(width: 512, height: 768)
    static func scale(visibleSize: CGSize) -> CGFloat {
        visibleSize.width >= 548 && visibleSize.height >= 832 ? 1 : 0.5
    }
    static func size(scale: CGFloat) -> CGSize {
        CGSize(width: 532 * scale, height: 816 * scale)
    }
}
