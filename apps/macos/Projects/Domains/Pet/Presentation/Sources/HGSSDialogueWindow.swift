import SwiftUI

/// Game dialogue uses one typographic layout, including artwork-backed and compound windows.
struct HGSSDialogueText: View {
    let text: String
    var ink = HGSS.ink
    var lines: Int? = 2
    var visibleCharacters: Int? = nil

    var body: some View {
        let line = text.replacingOccurrences(of: "\n", with: "\u{2028}")
        let content: Text
        if let visibleCharacters {
            // Reserve the unprinted suffix so wrapping stays stable as characters appear.
            let count = max(0, visibleCharacters)
            content = Text(verbatim: String(line.prefix(count))) +
                Text(verbatim: String(line.dropFirst(count))).foregroundStyle(.clear)
        } else {
            content = Text(verbatim: line)
        }
        return content.hgssMediumText(size: HGSS.ds(10), ink: ink)
            .multilineTextAlignment(.leading)
            // Galmuri11's ascent plus descent is 7/6 em; line spacing supplies the remaining advance.
            .lineSpacing(HGSS.Metrics.dialogueLine - HGSS.ds(10) * 7 / 6)
            .lineLimit(lines).minimumScaleFactor(HGSS.Fit.standard)
    }
}

extension View {
    /// The original frame has a wider rail for the advance arrow on the right.
    /// Mirror just that edge of the artwork, before drawing text and controls.
    func hgssSymmetricDialogueArtwork() -> some View {
        overlay(alignment: .bottomTrailing) {
            self.scaleEffect(x: -1, y: 1)
                .frame(width: HGSS.ds(24), height: HGSS.ds(48), alignment: .bottomTrailing)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// HGSS starts the printer at the top of its text window, regardless of the number of lines.
    func hgssDialogueArea(height: CGFloat = HGSS.Metrics.dialogueLine * 2) -> some View {
        frame(maxWidth: .infinity, alignment: .leading).frame(height: height, alignment: .top)
    }

    /// The shared frame and padding for dialogue, including compound content beside choices.
    func hgssDialoguePanel(height: CGFloat = HGSS.Metrics.dialogueLine * 2) -> some View {
        hgssDialogueArea(height: height)
            .padding(.horizontal, HGSS.Metrics.dialogueInset)
            .padding(.vertical, HGSS.Metrics.dialogueVerticalInset)
            .background { HGSSFieldDialogueFrame() }
    }
}

/// Full-width field and battle window, with room reserved for the advance indicator.
struct HGSSDialogueWindow: View {
    let text: String
    var showsContinue = false

    var body: some View {
        HGSSDialogueText(text: text)
            // App choice: text starts 24 pt in (the original printer is at 32 pt); the right keeps room for ▼.
            .padding(.trailing, HGSS.ds(16) - HGSS.Metrics.dialogueInset)
            .hgssDialoguePanel()
            .frame(width: HGSS.Metrics.canvas.width)
            .overlay(alignment: .topLeading) {
                if showsContinue {
                    Text("▼").font(HGSS.text(.secondary)).foregroundStyle(HGSS.ink)
                        .offset(x: 480, y: 64)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }
}

/// Resizes the straight edges of the field frame for the compact encounter panel.
private struct HGSSFieldDialogueFrame: View {
    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            let layers: [(CGRect, Color)] = [
                (bounds, Color(white: 0.22)),
                (bounds.insetBy(dx: 4, dy: 4), Color(red: 216 / 255, green: 192 / 255, blue: 112 / 255)),
                (bounds.insetBy(dx: 6, dy: 6), Color(white: 0.42)),
                (bounds.insetBy(dx: 14, dy: 10), Color.white),
            ]
            for (rect, color) in layers {
                context.fill(HGSSFrame(radius: 2, insetAmount: 0).path(in: rect), with: .color(color))
            }
        }
        .background(Color(white: 0.22))
    }
}
