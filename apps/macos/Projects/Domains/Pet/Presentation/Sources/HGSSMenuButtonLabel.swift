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
    var notices: [String] = []

    var body: some View {
        HStack(spacing: notices.isEmpty ? 12 : 8) {
            HGSSMenuIcon(resource: icon)
            Text(title).font(HGSS.font(16, bold: true)).lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(notices, id: \.self) { notice in
                    Text(notice).font(HGSS.font(12, bold: true)).fixedSize()
                        .foregroundStyle(Color(red: 0.12, green: 0.17, blue: 0.15))
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .background(HGSSFrame().fill(Color(red: 1, green: 0.88, blue: 0.42)))
                        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([title] + notices).joined(separator: "、"))
    }
}
