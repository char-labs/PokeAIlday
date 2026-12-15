import PetDomain
import SwiftUI

/// HGSS battle party select-Pokémon screen (`b_plist_gra` screens 18+19). DS pixel coordinates follow pokeplatinum's
/// `battle_party_text.c` (sSelectPokemonScreenWindowTemplates), `battle_party_sprites.c` (sprite at 128,72, cursor stops)
/// and `battle_party.c` (sSelectPokemonScreenTouchRects); HGSS ships the same NARC.
struct HGSSBattleSelectPokemonScreen<Icon: View>: View {
    let pokemon: GamePokemon
    let icon: Icon
    /// 0 Shift, 1 Summary, 2 Check moves, 3 return.
    let selectedIndex: Int
    /// The refusal from `CheckCanSwitchPokemon`, shown in the error message box until the next input.
    let message: String?
    let onSelect: (Int) -> Void

    static var cancelIndex: Int { 3 }
    private static var cursorRects: [(x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat)] {
        [(16, 16, 240, 136), (8, 160, 96, 184), (112, 160, 200, 184), (224, 160, 248, 184)]
    }

    /// sSelectPokemonScreenCursorPositions: down from Shift returns to the bottom button it came from.
    static func cursor(after key: GameKey, from index: Int, previous: Int?) -> Int {
        switch (key, index) {
        case (.down, 0): previous ?? 1
        case (.up, 1...3): 0
        case (.left, 2...3): index - 1
        case (.right, 1...2): index + 1
        default: index
        }
    }

    /// CheckCanSwitchPokemon order: fainted first (line 77), then already in battle (line 76), then the active Pokémon
    /// held in by `BattlerCanSwitch` (line 78, naming the active one).
    /// Korean follows the Korean Platinum ROM, which ships the same battle party screen; line 78 follows the official
    /// Korean line in PSDK `Dialogs/100020.csv` row 37, a later-generation text, not checked against the Platinum ROM.
    static func cantSwitchMessage(for pokemon: GamePokemon, activeID: UUID?, trappedActive: GamePokemon? = nil) -> String? {
        let name = PokemonDisplayName.name(of: pokemon)
        if pokemon.hp <= 0 { return L10n.t("{name|은/는} 싸우기 위한 기력이 남아있지 않습니다!", ["name": name]) }
        if pokemon.id == activeID { return L10n.t("{name|은/는} 이미 배틀에 나가 있습니다", ["name": name]) }
        if let trappedActive { return L10n.t("{name|을/를} 돌아오게 할 수 없습니다!", ["name": PokemonDisplayName.name(of: trappedActive)]) }
        return nil
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSBattlePartyArt(name: "select-pokemon-background").frame(width: 512, height: 384)
            button(0, x: 16, y: 16, width: 480, height: 272)
            header
            label(L10n.t("교체한다")).frame(width: 160).offset(x: 176, y: 204)
            button(1, x: 0, y: 304, width: 208, height: 80)
            label(L10n.t("능력치를 본다")).hgssFit().frame(width: 176).offset(x: 16, y: 332)
            button(2, x: 208, y: 304, width: 208, height: 80)
            label(L10n.t("기술을 본다")).hgssFit().frame(width: 176).offset(x: 224, y: 332)
            button(Self.cancelIndex, x: 432, y: 304, width: 80, height: 80)
            HGSSBattleSubMenuCursor(rect: Self.cursorRects[min(max(selectedIndex, 0), Self.cancelIndex)])
            if let message { HGSSBattlePartyResultBox(text: message) }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            icon.frame(width: 64, height: 64).offset(x: 224, y: 112)
            HStack(spacing: 4) {
                label(PokemonDisplayName.name(of: pokemon))
                Text(pokemon.gender == .female ? "♀" : pokemon.gender == .male ? "♂" : "")
                    .font(HGSS.font(24))
                    .foregroundStyle(pokemon.gender == .female ? Color(red: 1, green: 0.45, blue: 0.4) : Color(red: 0.45, green: 0.7, blue: 1))
            }
            .hgssFit()
            .frame(width: 192, height: 48).offset(x: 160, y: 64)
        }
        .allowsHitTesting(false)
    }

    private func button(_ index: Int, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        Button { onSelect(index) } label: { Color.clear.frame(width: width, height: height).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(index == 0 ? L10n.t("교체한다") : index == 1 ? L10n.t("능력치를 본다")
                : index == 2 ? L10n.t("기술을 본다") : L10n.t("돌아가기"))
            .offset(x: x, y: y)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(HGSS.font(24)).foregroundStyle(Color.white)
            .shadow(color: Color(red: 82 / 255, green: 99 / 255, blue: 99 / 255), radius: 0, x: 2, y: 2)
            // Drawn over its button, so a click on the words reaches the button (user report 2026-12-06).
            .allowsHitTesting(false)
    }
}

/// Covers the command artwork beneath a battle party result.
struct HGSSBattlePartyResultBox: View {
    let text: String

    var body: some View {
        let footer = HGSSBattleLayout.message
        return HGSSDialogueWindow(text: text)
            .offset(x: footer.minX, y: footer.minY)
            .allowsHitTesting(false)
    }
}
