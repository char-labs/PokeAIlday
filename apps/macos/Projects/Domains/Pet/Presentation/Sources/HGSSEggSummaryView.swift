import AppKit
import PetDomain
import SwiftUI

/// An egg's summary: HGSS shows an egg only the trainer memo page (`summary-base`, lined paper on the left, the name
/// plate and picture on the right), with the Egg Watch (`trainer_memo.c` `FormatEggWatch`) on the memo.
struct HGSSEggSummaryView: View {
    let egg: GameEgg
    let onBack: () -> Void
    @Environment(\.hgssAssetBundle) private var bundle

    /// Memo rows: `summary-base`'s dotted lines are at DS y 39, 55, 71…; each row's text sits just above one.
    static let memoTop: CGFloat = HGSS.ds(24)
    static let memoRow: CGFloat = HGSS.ds(16)

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let base = PartyPokemonSummaryView.image("summary-base", bundle: bundle) {
                Image(nsImage: base).resizable().interpolation(.none)
                    .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
            }
            label(L10n.t("트레이너 메모"), color: .white, shadow: PartyPokemonSummaryView.labelShadow)
                .padding(.leading, 12).frame(width: 192, height: 32, alignment: .leading).offset(x: 304, y: 16)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(memo.enumerated()), id: \.offset) { _, line in
                    label(line).frame(width: 264, height: Self.memoRow, alignment: .bottomLeading)
                }
            }
            .offset(x: 18, y: Self.memoTop)
            label(L10n.t("알"), color: .white, shadow: PartyPokemonSummaryView.labelShadow)
                .padding(.horizontal, 8).frame(width: 196, height: 32, alignment: .leading).offset(x: 316, y: 62)
            if let sprite = HGSSEggArtwork.image("egg-front", bundle: bundle).flatMap(Self.firstFrame) {
                Image(nsImage: sprite).resizable().interpolation(.none)
                    .frame(width: HGSS.ds(80), height: HGSS.ds(80)).position(x: 398, y: 212).accessibilityHidden(true)
            }
            Button(action: onBack) { Text(L10n.t("돌아가기")) }
                .buttonStyle(HGSSButtonStyle(selected: true))
                .frame(width: 160).offset(x: 336, y: 324)
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
        .clipped()
        .background(HGSS.paper)
        .font(HGSS.text())
        .foregroundStyle(PartyPokemonSummaryView.ink)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("알 상태"))
        .gameKeyboard(priority: 20) { key in
            switch key {
            case .confirm, .cancel, .back: onBack(); return true
            default: return false
            }
        }
    }

    /// The memo: where the egg came from, then the Egg Watch heading and its line (msg_0302 105–108), word-wrapped
    /// onto the paper's rows.
    private var memo: [String] {
        [L10n.t("라운지에서 받은 알."), "", L10n.t("“알 상태 관찰”")] + egg.watch.line.split(separator: "\n").map(String.init)
    }

    private func label(_ text: String, color: Color = PartyPokemonSummaryView.ink,
                       shadow: Color = PartyPokemonSummaryView.inkShadow) -> some View {
        Text(text).font(HGSS.text()).foregroundStyle(color).hgssFit(minimumScale: HGSS.Fit.tight)
            .shadow(color: shadow, radius: 0, x: 2, y: 2)
    }

    /// `egg-front` holds two 80×80 frames side by side; the summary shows the first.
    static func firstFrame(_ sheet: NSImage) -> NSImage? {
        guard let cg = sheet.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let crop = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.height, height: cg.height)) else { return nil }
        return NSImage(cgImage: crop, size: NSSize(width: crop.width, height: crop.height))
    }
}
