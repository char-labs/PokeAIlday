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
        HStack(spacing: 0) {
            HGSSMenuIcon(resource: icon)
                .padding(.trailing, HGSS.ds(6))
            Text(title).hgssDialogue(ink: .white, compact: true)
                .lineLimit(1).minimumScaleFactor(0.75)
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
                .padding(.leading, HGSS.Metrics.gap)
                .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: HGSS.ds(19), alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([title] + notices).joined(separator: "、"))
    }
}
