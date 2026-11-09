import AppKit
import SwiftUI

/// The original16×16 HGSS field emote, including its outlined tail.
struct HGSSFieldExclamation: View {
    @Environment(\.hgssAssetBundle) private var bundle
    var body: some View {
        Group {
            if let url = bundle.url(forResource: "hgss-field-exclamation", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none)
            }
        }
        .frame(width: 32, height: 32)
    }
}
