import Foundation

struct PixelPanelPlacement {
    static func frame(anchor: CGRect, size: CGSize, visibleFrame: CGRect) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        let right = anchor.maxX + 12
        let left = anchor.minX - 12 - size.width
        let preferredX = right + size.width <= bounds.maxX ? right : left
        let x = max(bounds.minX, min(preferredX, bounds.maxX - size.width))
        let y = max(bounds.minY, min(anchor.midY - size.height / 2, bounds.maxY - size.height))
        return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
    }
}
