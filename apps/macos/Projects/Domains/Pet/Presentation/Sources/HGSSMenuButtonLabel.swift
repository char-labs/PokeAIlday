import AppKit
import SwiftUI

struct HGSSMenuIcon: View {
    let resource: String
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        Group {
            if let url = bundle.url(forResource: resource, withExtension: "png"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none)
            } else { Color.clear }
        }
        .frame(width: 40, height: 32)
        .accessibilityHidden(true)
    }
}

struct HGSSMenuButtonLabel: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            HGSSMenuIcon(resource: icon)
            Text(title).font(HGSS.font(16, bold: true)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
    }
}
