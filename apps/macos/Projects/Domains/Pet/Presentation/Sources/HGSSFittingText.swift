import SwiftUI

/// A block of text in a fixed-size panel: tries each lettering size in turn, then scrolls at the smallest,
/// so a longer translation or more lines never push a title or button out of the panel.
struct HGSSFittingText<Content: View>: View {
    var sizes: [CGFloat] = [16, 14, 12]
    @ViewBuilder let content: (_ size: CGFloat, _ spacing: CGFloat) -> Content

    var body: some View {
        let smallest = sizes.last ?? 12
        ViewThatFits(in: .vertical) {
            ForEach(sizes, id: \.self) { size in content(size, Self.spacing(for: size)) }
            ScrollView { content(smallest, Self.spacing(for: smallest)) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Line gaps tighten with the lettering (16 → 8, 14 → 4, 12 → 2).
    static func spacing(for size: CGFloat) -> CGFloat { max(2, (size - 12) * 2) }
}
