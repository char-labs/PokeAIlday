import SwiftUI

/// Battle party artwork exported by `scripts/export-hgss-battle-party-artwork.py`.
struct HGSSBattlePartyArt: View {
    let name: String
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        if let image = HGSSBattleRestorePPScreen<EmptyView>.image(name, bundle: bundle) {
            Image(nsImage: image).resizable().interpolation(.none)
        } else {
            Color.clear
        }
    }
}

/// BattleCursor (src/battle/battle_cursor.c): four 16×16 corners centred on the DS anchors (x1, y1)–(x2, y2).
/// Animations 0…3 in a/0/0/8 member 252 step each corner outward by 0, 1, 2, 1 DS pixels, six 60 Hz frames per step.
struct HGSSBattleSubMenuCursor: View {
    let rect: (x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            let step = CGFloat([0, 1, 2, 1][Int(timeline.date.timeIntervalSinceReferenceDate * 10) % 4])
            ZStack(alignment: .topLeading) {
                ForEach(0..<4, id: \.self) { corner in
                    let right = corner % 2 == 1, bottom = corner >= 2
                    let x = (right ? rect.x2 + step : rect.x1 - step) - 8
                    let y = (bottom ? rect.y2 + step : rect.y1 - step) - 8
                    HGSSBattlePartyArt(name: "cursor-\(corner)").frame(width: 32, height: 32).offset(x: x * 2, y: y * 2)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
