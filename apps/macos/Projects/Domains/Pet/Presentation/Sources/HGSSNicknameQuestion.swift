import PetDomain
import SwiftUI

/// "Give a nickname to the caught Pokémon?" after a catch, as HGSS `Task_GetPokemon` asks an already-registered species:
/// the battle background without platforms, the caught Pokémon alone at DS (128, 72), the question in the battle
/// message window, and the lower screen's `BATTLE_MENU_YES_NO`. The screens fade in from black, and YES fades them out before naming.
struct HGSSNicknameQuestion<Sprite: View>: View {
    let name: String
    @Binding var cursor: Int
    var battlefieldResource = "battlefield-general-0"
    var animates = true
    let onYes: () -> Void
    let onNo: () -> Void
    @ViewBuilder let sprite: () -> Sprite
    @Environment(\.hgssAssetBundle) private var bundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The palette fade level, 16 (black) to 0.
    @State private var fade = 16
    @State private var answering = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                // ov12_02237D00 reloads BG3 from NARC7 without BattleSystem_SetBackground's platforms (the "-intro" picture).
                HGSSBattleBackdrop(bundle: bundle, resource: battlefieldResource + "-intro")
                sprite()
                    .frame(width: HGSS.ds(80), height: HGSS.ds(80))
                    .position(x: HGSS.ds(128), y: HGSS.ds(72))
                HGSSDialogueWindow(text: L10n.t("{pokemon}에게 이름을 붙이겠습니까?", ["pokemon": name]))
                    .offset(y: HGSS.ds(144))
            }
            .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
            .clipped()
            choices
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height * 2)
        .overlay(Color.black.opacity(Double(fade) / 16).allowsHitTesting(false))
        .environment(\.colorScheme, .light)
        .task { await fadeIn() }
        .gameKeyboard(priority: 30) { key in
            guard !answering else { return true }
            switch key {
            case .up, .down: cursor = 1 - cursor
            case .confirm: answer(cursor)
            case .cancel, .back: answer(1)
            default: return false
            }
            return true
        }
    }

    /// The two-option lower screen: DS (8, 40)–(248, 96) and (8, 112)–(248, 168); B answers NO.
    private var choices: some View {
        ZStack(alignment: .topLeading) {
            HGSSCommandBackdrop()
            ForEach(0..<2, id: \.self) { index in
                Button { answer(index) } label: {
                    Text(index == 0 ? L10n.t("예") : L10n.t("아니요"))
                        .font(HGSS.font(32, bold: true))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(HGSSCommandButtonStyle(color: Self.buttonBlue, selected: cursor == index))
                .frame(width: HGSS.ds(240), height: HGSS.ds(56))
                .offset(x: HGSS.ds(8), y: HGSS.ds(index == 0 ? 40 : 112))
                .onHover { if $0 { cursor = index } }
            }
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
        .clipped()
    }

    /// No button colour comes from the source here; the battle command screen's blue (spec: app choice).
    private static var buttonBlue: Color { Color(red: 0.21, green: 0.53, blue: 0.77) }

    private var steps: Bool { animates && !reduceMotion }

    private func answer(_ index: Int) {
        guard !answering else { return }
        cursor = index
        guard index == 0 else { onNo(); return }
        guard steps else { onYes(); return }
        answering = true
        Task { @MainActor in
            await run(from: 0, to: 16)
            onYes()
        }
    }

    private func fadeIn() async {
        guard steps else { fade = 0; return }
        await run(from: 16, to: 0)
    }

    /// `SelectedPaletteData_SetTimedFadeParams` with wait 1: two levels every two frames, 16 frames in all.
    private func run(from start: Int, to end: Int) async {
        guard steps else { fade = end; return }
        fade = start
        let direction = end > start ? 2 : -2
        while fade != end {
            try? await Task.sleep(nanoseconds: 2 * 16_666_667)
            fade += direction
        }
    }
}
