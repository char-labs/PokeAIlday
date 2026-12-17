import AppKit
import SwiftUI

struct HGSSMenuIcon: View {
    let resource: String
    /// A 32×32 party icon drawn in place of the menu sprite (the pet entry), at the same one-to-one pixel scale.
    var image: NSImage? = nil
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        if let image {
            // Party icons fill their 32 rows, so they overhang the 26-row slot instead of being cut. Their art sits
            // low in the canvas, so the drawn pixels, not the canvas, are centred on the slot (and the title beside it).
            let ink = HGSSBattleSpriteStore.drawnBounds(image)
                ?? CGRect(origin: .zero, size: image.size)
            Image(nsImage: image).interpolation(.none)
                .offset(x: image.size.width / 2 - ink.midX, y: image.size.height / 2 - ink.midY)
                .frame(width: 40, height: 26).accessibilityHidden(true)
        } else { sprite }
    }

    private var sprite: some View {
        Group {
            if let url = bundle.url(forResource: resource, withExtension: "png"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none)
            } else { Color.clear }
        }
        // The 40×32 menu sprites draw only rows 0–25; dropping the 6 empty rows centres the art itself, not the canvas.
        .frame(width: 40, height: 32)
        .frame(height: 26, alignment: .top)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The panel's top-left heading: menu sprite and the current menu title.
struct HGSSMenuHeading: View {
    let title: String
    let icon: String
    var image: NSImage? = nil

    var body: some View {
        HStack(spacing: HGSS.Metrics.menuSpacing) {
            HGSSMenuIcon(resource: icon, image: image)
            // The dialogue font's line box sits its Hangul ink about 1pt high of the sprite's centre.
            Text(title).hgssDialogue().hgssFit().offset(y: 1)
        }
    }
}

struct HGSSMenuButtonLabel: View {
    let title: String
    let icon: String
    var image: NSImage? = nil
    var notices: [String] = []

    var body: some View {
        HStack(spacing: 0) {
            HGSSMenuIcon(resource: icon, image: image)
                .padding(.trailing, HGSS.Metrics.menuSpacing)
            Text(title).hgssDialogue(ink: .white, compact: true)
                .hgssFit()
                .frame(maxWidth: .infinity, alignment: .leading)
            if !notices.isEmpty {
                HStack(spacing: 4) {
                    ForEach(notices, id: \.self) { notice in
                        Text(notice).hgssMediumText(size: HGSS.ds(7), ink: HGSS.ink).fixedSize()
                            .padding(.horizontal, 5).padding(.vertical, 3)
                            .background(HGSSFrame().fill(Color(red: 1, green: 0.88, blue: 0.42)))
                            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 1) }
                    }
                }
                .padding(.leading, HGSS.Metrics.menuSpacing)
                .layoutPriority(1)
            }
        }
        // pixelPanel already pads 6pt; this brings both edges to menuSpacing, the same step as icon → title → badges.
        .padding(.horizontal, HGSS.Metrics.menuSpacing - 6)
        .frame(maxWidth: .infinity, minHeight: HGSS.ds(19), alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([title] + notices).joined(separator: "、"))
    }
}
