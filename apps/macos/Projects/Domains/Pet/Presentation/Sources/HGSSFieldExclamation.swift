import AppKit
import SwiftUI

/// The original16×16 HGSS field emote, including its outlined tail.
struct HGSSFieldExclamation: View {
    static let side: CGFloat = 24
    /// Closest the frame gets to the pet surface's top and trailing edges, in the unscaled surface.
    /// It sits inside the surface that the pet scale transforms, so it keeps its spot at every size.
    static let inset: (top: CGFloat, trailing: CGFloat) = (1, 10)
    /// The 16px texture keeps a transparent 1px (1.5pt) margin on every side.
    static let margin: CGFloat = 1.5
    static let gap: CGFloat = 15

    /// Anchor to the upper contour so low tails and wings don't pull the bubble sideways.
    /// Each silhouette point is the top visible pixel in one column, in surface points.
    static func origin(silhouette: [CGPoint], body: [CGPoint] = [], columnWidth: CGFloat, surfaceWidth: CGFloat, gap: CGFloat = HGSSFieldExclamation.gap) -> CGPoint {
        let rightLimit = max(0, surfaceWidth - inset.trailing - side)
        let anchor = body.isEmpty ? silhouette : body
        guard let top = anchor.map(\.y).min(),
              let upperRight = anchor.filter({ $0.y <= top + side / 3 }).map(\.x).max() else {
            return CGPoint(x: rightLimit, y: inset.top)
        }
        let x = min(max(0, upperRight + columnWidth - side / 2), rightLimit)
        let under = silhouette.filter { $0.x + columnWidth > x + margin && $0.x < x + side - margin }.map(\.y).min() ?? top
        let y = (min(top, under) - gap - (side - margin)).rounded(.down)
        return CGPoint(x: x, y: max(inset.top, y))
    }

    @Environment(\.hgssAssetBundle) private var bundle
    var body: some View {
        Group {
            if let url = bundle.url(forResource: "hgss-field-exclamation", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none)
            }
        }
        .frame(width: Self.side, height: Self.side)
    }
}
