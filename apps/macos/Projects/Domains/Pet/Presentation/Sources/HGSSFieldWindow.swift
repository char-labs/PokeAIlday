import AppKit
import SwiftUI

extension View {
    /// The HGSS field menu window (menus, YES/NO, the money box): the original frame tiles one DS tile
    /// outside a white window (LoadUserFrameGfx1 frame 0, scripts/export-hgss-field-window.py).
    func hgssFieldWindow() -> some View {
        padding(HGSS.Metrics.fieldWindowFrame).background { HGSSFieldWindowFrame() }
    }
}

/// Stretches the 24-pixel frame at 2× with each 8-pixel tile kept crisp.
struct HGSSFieldWindowFrame: View {
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        let inset = HGSS.Metrics.fieldWindowFrame
        if let image = Self.image(bundle) {
            Image(nsImage: image)
                .resizable(capInsets: EdgeInsets(top: inset, leading: inset, bottom: inset, trailing: inset))
                .interpolation(.none)
        } else {
            HGSSFrame().fill(.white).overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        }
    }

    static func image(_ bundle: Bundle) -> NSImage? {
        guard let url = bundle.url(forResource: "field-window", withExtension: "png", subdirectory: "HGSSFieldWindowArtwork")
                ?? bundle.url(forResource: "field-window", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: HGSS.ds(image.size.width), height: HGSS.ds(image.size.height))
        return image
    }
}

/// The field choice window (YES/NO and other short lists): one 16-pixel line per choice, ▶ before the chosen one,
/// in the original frame. Rows size to the longest title, as the original menu window does.
struct HGSSFieldChoices: View {
    let titles: [String]
    let selected: Int
    var isEnabled: (Int) -> Bool = { _ in true }
    var onHover: ((Int) -> Void)?
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                Button { onSelect(index) } label: {
                    HStack(spacing: HGSS.ds(2)) {
                        Text("▶").font(HGSS.text(.secondary)).foregroundStyle(HGSS.ink).frame(width: HGSS.ds(9))
                            .opacity(selected == index ? 1 : 0).accessibilityHidden(true)
                        Text(title).hgssDialogue().lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: HGSS.Metrics.dialogueLine, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled(index))
                .opacity(isEnabled(index) ? 1 : 0.4)
                .onHover { if $0 { onHover?(index) } }
                .accessibilityAddTraits(selected == index ? .isSelected : [])
            }
        }
        .fixedSize()
        .hgssFieldWindow()
    }
}
