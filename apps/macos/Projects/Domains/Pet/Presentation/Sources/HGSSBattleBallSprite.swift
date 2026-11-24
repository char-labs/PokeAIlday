import AppKit
import PetDomain
import SwiftUI

/// A capture animation cell, rendered at two screen pixels per sprite pixel.
struct HGSSBattleBallSprite: View {
    let ball: InventoryItem
    let cell: Int
    let bundle: Bundle
    var darkened = false
    /// Palette fade toward white (0…1).
    var whitened = 0.0
    var body: some View {
        if let url = bundle.url(forResource: String(format: "capture-%@-%02d", ball.rawValue, cell), withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: image.size.width * 2, height: image.size.height * 2)
                .overlay { if darkened { Color.black.opacity(0.35).mask(Image(nsImage: image).resizable().interpolation(.none)) } }
                .overlay { if whitened > 0 { Color.white.opacity(whitened).mask(Image(nsImage: image).resizable().interpolation(.none)) } }
        }
    }
}
