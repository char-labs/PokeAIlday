import SwiftUI

/// A key hint line whose ←, →, ↑, ↓, Enter and Esc words are drawn as pixel keycaps; the rest stays text.
struct HGSSKeyHint: View {
    let text: String
    static let keys: Set<Substring> = ["←", "→", "↑", "↓", "Enter", "Esc"]

    var body: some View {
        HStack(spacing: HGSS.ds(2)) {
            ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { _, word in
                if Self.keys.contains(word) { HGSSKeycap(label: String(word)).padding(.trailing, HGSS.ds(2)) } else { Text(word) }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// The small form of the framed button (`HGSSButtonStyle`): the same cut-corner frame, blue fill, top sheen and ink
/// edge, with a white label. At 24 points the button's inner white keyline would crowd the label, so it is left out.
struct HGSSKeycap: View {
    let label: String
    static let height = HGSS.ds(12)

    /// Square arrow caps; word caps fit "Enter" / "Esc" in the compact dialogue font (51 / 31.5 pt) with 6 pt sides.
    static func width(_ label: String) -> CGFloat {
        switch label {
        case "Enter": HGSS.ds(32)
        case "Esc": HGSS.ds(22)
        default: height
        }
    }

    var body: some View {
        content
            .frame(width: Self.width(label), height: Self.height)
            .background {
                HGSSFrame().fill(HGSS.buttonBlue)
                    .overlay(alignment: .top) { Color.white.opacity(0.2).frame(height: HGSS.ds(4)).padding(HGSS.ds(1)) }
                    .clipShape(HGSSFrame())
            }
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
    }

    @ViewBuilder private var content: some View {
        if let rows = HGSSKeycapArrow.rows[label] {
            HGSSKeycapArrow(rows: rows)
        } else {
            Text(label).hgssDialogue(ink: .white, compact: true)
        }
    }
}

/// Arrow glyphs as 2-point pixels: the font's arrows are thin and land between pixels at this size.
private struct HGSSKeycapArrow: View {
    let rows: [String]
    // Six rows like ↑ ↓, so every arrow is 12 pt tall and sits on the 2 pt grid in its 24 pt cap.
    static let left = ["..X...", ".XX...", "XXXXXX", "XXXXXX", ".XX...", "..X..."]
    static let rows: [String: [String]] = [
        "←": left,
        "→": left.map { String($0.reversed()) },
        "↑": ["..XX..", ".XXXX.", "XXXXXX", "..XX..", "..XX..", "..XX.."],
        "↓": ["..XX..", "..XX..", "..XX..", "XXXXXX", ".XXXX.", "..XX.."],
    ]

    var body: some View {
        Canvas { context, _ in
            for (y, row) in rows.enumerated() {
                for (x, cell) in row.enumerated() where cell == "X" {
                    context.fill(Path(CGRect(x: x * 2, y: y * 2, width: 2, height: 2)), with: .color(.white))
                }
            }
        }
        .frame(width: CGFloat(rows[0].count * 2), height: CGFloat(rows.count * 2))
    }
}
