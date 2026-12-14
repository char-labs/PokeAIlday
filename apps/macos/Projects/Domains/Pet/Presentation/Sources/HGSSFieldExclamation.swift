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

    /// Pet box in the battle panel's wild-encounter question, and the room kept above it for the alert.
    /// One 80×80 HGSS front sprite at 2× DS pixels.
    static let panelPetSide: CGFloat = HGSS.ds(80)
    static let panelHeadroom: CGFloat = side + gap

    /// The alert over a pet drawn `scaledToFit` into the panel box and then scaled by `scale` about its centre.
    /// Surface y starts at the top of the headroom, so tall Pokémon keep the full gap instead of meeting the top limit.
    static func panelOrigin(image: NSImage, scale: CGFloat) -> CGPoint {
        let box = panelPetSide, size = image.size
        let tops = HGSSBattleSpriteStore.columnTops(image)
        guard size.width > 0, size.height > 0, !tops.isEmpty else { return origin(silhouette: [], columnWidth: 1, surfaceWidth: box) }
        let unit = min(box / size.width, box / size.height) * scale
        func place(_ point: CGPoint) -> CGPoint {
            CGPoint(x: box / 2 + (point.x - size.width / 2) * unit, y: panelHeadroom + box / 2 + (point.y - size.height / 2) * unit)
        }
        let pixel = tops.count > 1 ? tops[1].x - tops[0].x : 1
        return origin(silhouette: tops.map(place), body: HGSSBattleSpriteStore.encounterBodyColumns(image).map(place),
                      columnWidth: max(1, pixel) * unit, surfaceWidth: box)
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
