import AppKit
import PetDomain
import SwiftUI

/// HGSS battle party "Restore which move?" touch screen (`b_plist_gra` screens 8+9, exported by
/// `scripts/export-hgss-battle-party-artwork.py`). DS pixel coordinates follow pokeplatinum's
/// `battle_party_text.c` (sRestoreMovePPScreenWindowTemplates), `battle_party_sprites.c`
/// (sLearnMoveScreen… positions) and `battle_party.c` (sRestoreMovePPScreenTouchRects); HGSS ships the same NARC.
struct HGSSBattleRestorePPScreen<Icon: View>: View {
    let pokemon: GamePokemon
    let icon: Icon
    /// 0…3 are move slots, 4 is the return button.
    let selectedIndex: Int
    let message: String
    let onMove: (Int) -> Void
    let onCancel: () -> Void
    @Environment(\.hgssAssetBundle) private var bundle

    static var cancelIndex: Int { 4 }
    private static var white: Color { Color.white }
    private static var lightShadow: Color { Color(red: 230 / 255, green: 230 / 255, blue: 230 / 255) }
    private static var darkShadow: Color { Color(red: 82 / 255, green: 99 / 255, blue: 99 / 255) }

    /// Cursor stops from `sRestoreMovePPScreenCursorPositions`: a 2×2 move grid over the return button.
    /// Empty move slots are skipped; up from the return button goes back to the move it was entered from
    /// (BATTLE_SUB_MENU_CURSOR_GO_TO_PREVIOUS_POSITION_INDEX_MASK), or the last move.
    static func cursor(after key: GameKey, from index: Int, moveCount: Int, previous: Int? = nil) -> Int {
        let target: Int
        switch (key, index) {
        case (.up, cancelIndex):
            if let previous, previous < moveCount { return previous }
            return max(0, min(3, moveCount - 1))
        case (.up, 2...3): target = index - 2
        case (.down, 0...1): target = index + 2 < moveCount ? index + 2 : cancelIndex
        case (.down, 2...3): target = cancelIndex
        case (.left, 1), (.left, 3): target = index - 1
        case (.right, 0), (.right, 2): target = index + 1
        default: target = index
        }
        return target == cancelIndex || target < moveCount ? target : index
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            artwork("restore-pp-background").frame(width: 512, height: 384)
            header
            ForEach(0..<4, id: \.self) { slot in moveButton(slot) }
            Button(action: onCancel) { Color.clear.frame(width: 80, height: 80).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel(L10n.t("돌아가기"))
                .offset(x: 432, y: 304)
            messageBox
            cursor
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(message)
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            icon.frame(width: 64, height: 64).offset(x: 16, y: -8)
            HStack(spacing: 0) {
                shadowed(PokemonDisplayName.name(of: pokemon), size: 24, shadow: Self.darkShadow)
                Spacer(minLength: 0)
                Text(pokemon.gender == .female ? "♀" : pokemon.gender == .male ? "♂" : "")
                    .font(HGSS.font(24))
                    .foregroundStyle(pokemon.gender == .female ? Color(red: 1, green: 0.45, blue: 0.4) : Color(red: 0.45, green: 0.7, blue: 1))
            }
            .frame(width: 144, height: 32).offset(x: 80, y: 16)
            ForEach(Array(pokemon.speciesTypes.prefix(2).enumerated()), id: \.offset) { index, type in
                typeIcon(type).offset(x: CGFloat(index == 0 ? 228 : 296), y: 16)
            }
        }
    }

    @ViewBuilder
    private func moveButton(_ slot: Int) -> some View {
        let x = CGFloat(slot % 2) * 256, y = CGFloat(96 + slot / 2 * 96)
        if pokemon.moves.indices.contains(slot) {
            let move = pokemon.moves[slot]
            Button { onMove(slot) } label: {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(width: 256, height: 96)
                    shadowed(MoveDisplayName.name(for: move.name), size: 24, shadow: Self.lightShadow)
                        .hgssFit()
                        .frame(width: 224).offset(x: 16, y: 16)
                    typeIcon(MoveInformation.find(move)?.type ?? move.type ?? "normal").offset(x: 16, y: 48)
                    shadowed("PP", size: 24, shadow: Self.darkShadow).offset(x: 96, y: 48)
                    shadowed("\(move.pp)", size: 24, shadow: Self.darkShadow)
                        .frame(width: 60, alignment: .trailing).offset(x: 116, y: 48)
                    shadowed("/\(move.maxPP)", size: 24, shadow: Self.darkShadow).offset(x: 176, y: 48)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(MoveDisplayName.name(for: move.name)) PP \(move.pp)/\(move.maxPP)")
            .offset(x: x, y: y)
        } else {
            artwork("move-button-disabled").frame(width: 256, height: 96).offset(x: x, y: y)
        }
    }

    /// Select-option message box: tiles (2,21) 22×2 inside the window frame.
    private var messageBox: some View {
        ZStack(alignment: .topLeading) {
            HGSSFrame(radius: 2, insetAmount: 0).fill(Color(white: 0.22))
            HGSSFrame(radius: 2, insetAmount: 0).fill(Color.white).padding(4)
            Text(message).hgssDialogue().hgssFit()
                .frame(width: 352, height: 32, alignment: .leading).offset(x: 16, y: 16)
        }
        .frame(width: 384, height: 64).offset(x: 8, y: 320)
        .allowsHitTesting(false)
    }

    /// sRestoreMovePPScreenCursorPositions: the four corner anchors (x1, y1)–(x2, y2) of each stop.
    static var cursorRects: [(x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat)] {
        [(8, 56, 120, 88), (136, 56, 248, 88), (8, 104, 120, 136), (136, 104, 248, 136), (224, 160, 248, 184)]
    }

    /// BattleCursor (src/battle/battle_cursor.c): four 16×16 corners centred on their anchors. Animations 0…3 in
    /// a/0/0/8 member 252 step each corner outward by 0, 1, 2, 1 DS pixels, six 60 Hz frames per step.
    private var cursor: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            let step = [0, 1, 2, 1][Int(timeline.date.timeIntervalSinceReferenceDate * 10) % 4]
            let rect = Self.cursorRects[min(max(selectedIndex, 0), Self.cancelIndex)]
            ZStack(alignment: .topLeading) {
                ForEach(0..<4, id: \.self) { corner in
                    let right = corner % 2 == 1, bottom = corner >= 2
                    let x = (right ? rect.x2 + CGFloat(step) : rect.x1 - CGFloat(step)) - 8
                    let y = (bottom ? rect.y2 + CGFloat(step) : rect.y1 - CGFloat(step)) - 8
                    artwork("cursor-\(corner)").frame(width: 32, height: 32).offset(x: x * 2, y: y * 2)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func shadowed(_ text: String, size: CGFloat, shadow: Color) -> some View {
        Text(text).font(HGSS.font(size)).foregroundStyle(Self.white)
            .shadow(color: shadow, radius: 0, x: 2, y: 2)
    }

    private func typeIcon(_ type: String) -> some View {
        artwork("pc-type-\(type)\(GameText.isTranslated() ? "" : "-ko")").frame(width: 64, height: 32)
            .accessibilityLabel(PokemonTypeName.name(for: type) ?? type)
    }

    @ViewBuilder private func artwork(_ name: String) -> some View {
        if let image = Self.image(name, bundle: bundle) {
            Image(nsImage: image).resizable().interpolation(.none)
        } else {
            Color.clear
        }
    }

    static func image(_ name: String, bundle: Bundle) -> NSImage? {
        for directory in ["HGSSBattlePartyArtwork", "HGSSBoxArtwork"] {
            if let url = bundle.url(forResource: name, withExtension: "png", subdirectory: directory) { return NSImage(contentsOf: url) }
        }
        return bundle.url(forResource: name, withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }
}
