import SwiftUI

/// A small stepped corner in DS coordinates, shared by fill, stroke and mask.
struct HGSSFrame: InsettableShape {
    var radius: CGFloat = HGSS.Radius.control
    var insetAmount: CGFloat = 1

    func inset(by amount: CGFloat) -> HGSSFrame {
        var result = self
        result.insetAmount += amount
        return result
    }

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard bounds.width > 0, bounds.height > 0 else { return Path() }
        let r = floor(max(0, min(radius, bounds.width / 2, bounds.height / 2)) / 2) * 2
        guard r > 0 else { return Path(bounds) }
        let step: CGFloat = 2
        let x = bounds.minX, y = bounds.minY, w = bounds.maxX, h = bounds.maxY
        return Path { path in
            path.addLines([
                CGPoint(x: x + r, y: y), CGPoint(x: w - r, y: y),
                CGPoint(x: w - r, y: y + step), CGPoint(x: w - step, y: y + step),
                CGPoint(x: w - step, y: y + r), CGPoint(x: w, y: y + r),
                CGPoint(x: w, y: h - r), CGPoint(x: w - step, y: h - r),
                CGPoint(x: w - step, y: h - step), CGPoint(x: w - r, y: h - step),
                CGPoint(x: w - r, y: h), CGPoint(x: x + r, y: h),
                CGPoint(x: x + r, y: h - step), CGPoint(x: x + step, y: h - step),
                CGPoint(x: x + step, y: h - r), CGPoint(x: x, y: h - r),
                CGPoint(x: x, y: y + r), CGPoint(x: x + step, y: y + r),
                CGPoint(x: x + step, y: y + step), CGPoint(x: x + r, y: y + step),
            ])
            path.closeSubpath()
        }
    }
}
