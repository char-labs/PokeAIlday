import AppKit
import PetDomain
import SwiftUI

/// Original NCGR/NCLR/NCER cell, two screen pixels per DS pixel.
struct HGSSBattleBallSprite: View {
    let ball: InventoryItem
    let cell: Int
    let bundle: Bundle
    var darkened = false
    var body: some View {
        if let url = bundle.url(forResource: String(format: "capture-%@-%02d", ball.rawValue, cell), withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: image.size.width * 2, height: image.size.height * 2)
                .overlay { if darkened { Color.black.opacity(0.35).mask(Image(nsImage: image).resizable().interpolation(.none)) } }
        }
    }
}
