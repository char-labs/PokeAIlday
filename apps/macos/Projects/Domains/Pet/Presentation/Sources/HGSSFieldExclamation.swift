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
    /// How far the frame reaches past the sprite's visible right edge, and the clear space kept
    /// between the bubble's tail and the visible pixels under it.
    static let overhang: CGFloat = 12
    static let gap: CGFloat = 15

    /// Frame origin that follows the sprite: over its visible right edge, `gap` above whatever is under
    /// the bubble. `silhouette` holds each visible column's left edge and top row in surface points.
    /// Wide, tall sprites push it into the top-trailing inset; small sprites pull it in and down.
    static func origin(silhouette: [CGPoint], columnWidth: CGFloat, surfaceWidth: CGFloat, gap: CGFloat = HGSSFieldExclamation.gap) -> CGPoint {
        let limit = surfaceWidth - inset.trailing
        guard let right = silhouette.map(\.x).max() else { return CGPoint(x: limit - side, y: inset.top) }
        let maxX = min(right + columnWidth + overhang, limit)
        let minX = maxX - side
        let under = silhouette.filter { $0.x + columnWidth > minX + margin && $0.x < maxX - margin }.map(\.y).min()
        let y = under.map { ($0 - gap - (side - margin)).rounded(.down) } ?? inset.top
        return CGPoint(x: minX, y: max(inset.top, y))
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
