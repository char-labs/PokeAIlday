import PetDomain
import SwiftUI

/// Battle panel between encounters: the same two DS screens as a battle, with the opponent platform left empty.
struct HGSSEncounterWaitingScreen<Pet: View>: View {
    let partyCount: Int
    let encounterProgress: Double
    @ViewBuilder let pet: () -> Pet
    let onMenu: () -> Void
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                HGSSBattleBackdrop(bundle: bundle)
                pet()
                    .frame(width: 224, height: 128, alignment: .bottom)
                    .offset(y: HGSSBattleLayout.playerBaseline - 128)
                // Sits where the opponent's status box would be.
                HGSSEncounterGauge(progress: encounterProgress)
                    .foregroundStyle(HGSS.ink)
                    .padding(8)
                    .background(HGSS.paper, in: HGSSFrame())
                    .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                    .offset(x: 16, y: HGSSBattleLayout.opponentHUD.minY)
                HGSSBattleMessageBox(text: L10n.t("다음 배틀을 기다리고 있어요") + "\n" + L10n.t("AI 작업을 하면 야생 포켓몬을 만날 수 있어요."))
                    .offset(y: 288)
            }
            .frame(width: 512, height: 384)
            .clipped()
            HGSSBattleCommandScreen(mode: .idle, partyCount: partyCount, onCancel: onMenu)
        }
        .frame(width: 512, height: 768)
    }
}

/// The panel-sized waiting view used when the battle canvas is off.
struct HGSSEncounterWaitingPanel<Pet: View>: View {
    let encounterProgress: Double
    @ViewBuilder let pet: () -> Pet

    var body: some View {
        VStack(spacing: HGSS.Metrics.gap) {
            Spacer()
            pet()
            Text(L10n.t("다음 배틀을 기다리고 있어요"))
                .font(HGSS.text())
            Text(L10n.t("AI 작업을 하면 야생 포켓몬을 만날 수 있어요."))
                .font(HGSS.text(.secondary))
                .multilineTextAlignment(.center)
            HGSSEncounterGauge(progress: encounterProgress)
            Spacer()
        }
        .foregroundStyle(Color(red: 0.10, green: 0.22, blue: 0.23))
        .padding(24)
        .frame(maxWidth: .infinity)
        .frame(height: 300)
    }
}

/// How close the next wild encounter is, as grass-green cells that light up one by one.
/// Deliberately not the EXP rail: this measures the wait for an encounter, not a Pokémon's growth, and shows no number.
struct HGSSEncounterGauge: View {
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let cells = 20
    private let cellSize = CGSize(width: 8, height: 12)
    private let cellGap: CGFloat = 2
    private var lit: Int { Int(floor(min(1, max(0, progress)) * Double(Self.cells))) }

    var body: some View {
        VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
            Text(L10n.t("야생 포켓몬의 기척")).font(HGSS.text())
            HStack(spacing: cellGap) {
                ForEach(0..<Self.cells, id: \.self) { index in
                    let on = index < lit
                    Rectangle()
                        .fill(on ? HGSS.selectedGreen : Color(white: 0.76))
                        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(on ? 0.55 : 0.35)).frame(height: 2) }
                        .overlay(alignment: .bottom) { Rectangle().fill(on ? HGSS.darkGreen : Color(white: 0.6)).frame(height: 2) }
                        .frame(width: cellSize.width, height: cellSize.height)
                }
            }
            .padding(2)
            .background(HGSS.ink)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: lit)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("야생 포켓몬의 기척"))
        .accessibilityValue(Text(min(1, max(0, progress)), format: .percent.precision(.fractionLength(0))))
    }
}
