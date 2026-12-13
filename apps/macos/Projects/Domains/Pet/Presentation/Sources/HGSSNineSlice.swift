import AppKit
import SwiftUI

/// Nine-slice DS-pixel art filling its frame at 2×, with `inset` DS pixels of each edge kept (`HGSS.nineSlice`).
struct HGSSNineSlice: View {
    let art: NSImage
    let inset: Int

    var body: some View {
        GeometryReader { geometry in
            if let image = HGSS.nineSlice(art, size: geometry.size, inset: inset) {
                Image(nsImage: image).resizable().interpolation(.none)
            }
        }
    }
}
