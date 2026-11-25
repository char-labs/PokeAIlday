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

struct WildBattleOffer {
    let canBattle: Bool
    let onYes: () -> Void
    let onNo: () -> Void
}

/// The panel-sized waiting view used when the battle canvas is off.
struct HGSSEncounterWaitingPanel<Pet: View>: View {
    let encounterProgress: Double
    var offer: WildBattleOffer? = nil
    @State private var selectsNo = false
    @ViewBuilder let pet: () -> Pet

    var body: some View {
        VStack(spacing: HGSS.Metrics.gap) {
            Spacer()
            pet()
            if let offer {
                Text(offer.canBattle ? L10n.t("야생 포켓몬과 배틀할까요?") : L10n.t("포켓몬을 먼저 회복해 주세요."))
                    .font(HGSS.text())
                HStack(spacing: HGSS.Metrics.inset) {
                    Button(action: offer.onYes) { Text(L10n.t("예")).frame(minWidth: HGSS.ds(28)) }
                        .buttonStyle(HGSSButtonStyle(selected: !selectsNo && offer.canBattle))
                        .disabled(!offer.canBattle)
                    Button(action: offer.onNo) { Text(L10n.t("아니요")).frame(minWidth: HGSS.ds(28)) }
                        .buttonStyle(HGSSButtonStyle(selected: selectsNo || !offer.canBattle))
                }
                .gameKeyboard(priority: 30) { key in
                    switch key {
                    case .left, .up, .number(1): selectsNo = false
                    case .right, .down, .number(2): selectsNo = true
                    case .confirm:
                        if selectsNo || !offer.canBattle { offer.onNo() } else { offer.onYes() }
                    case .cancel, .back: offer.onNo()
                    default: return false
                    }
                    return true
                }
            } else {
                Text(L10n.t("다음 배틀을 기다리고 있어요"))
                    .font(HGSS.text())
                Text(L10n.t("AI 작업을 하면 야생 포켓몬을 만날 수 있어요."))
                    .font(HGSS.text(.secondary))
                    .multilineTextAlignment(.center)
            }
            HGSSEncounterGauge(progress: encounterProgress, isReady: offer != nil)
            Spacer()
        }
        .foregroundStyle(Color(red: 0.10, green: 0.22, blue: 0.23))
        .padding(.horizontal, 24)
        .padding(.vertical, offer == nil ? 24 : HGSS.Metrics.inset)
        .frame(maxWidth: .infinity)
        .frame(height: 300)
    }
}

/// How close the next wild encounter is, as grass-green cells that light up one by one.
/// Deliberately not the EXP rail: this measures the wait for an encounter, not a Pokémon's growth, and shows no number.
struct HGSSEncounterGauge: View {
    let progress: Double
    var isReady = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let cells = 20
    private let cellSize = CGSize(width: 8, height: 12)
    private let cellGap: CGFloat = 2
    // Keep the last pixel empty while the cooldown or a pending save still delays the encounter.
    private var filledPixels: Int {
        let width = Self.cells * Int(cellSize.width)
        return isReady ? width : min(width - 1, Int(min(1, max(0, progress)) * Double(width)))
    }

    private func cell(_ fill: Color, top: Color, bottom: Color) -> some View {
        Rectangle().fill(fill)
            .overlay(alignment: .top) { Rectangle().fill(top).frame(height: 2) }
            .overlay(alignment: .bottom) { Rectangle().fill(bottom).frame(height: 2) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
            Text(L10n.t("야생 포켓몬의 기척")).font(HGSS.text())
            HStack(spacing: cellGap) {
                ForEach(0..<Self.cells, id: \.self) { index in
                    let width = min(cellSize.width, max(0, CGFloat(filledPixels) - CGFloat(index) * cellSize.width))
                    cell(Color(white: 0.76), top: .white.opacity(0.35), bottom: Color(white: 0.6))
                        .frame(width: cellSize.width, height: cellSize.height)
                        .overlay(alignment: .leading) {
                            cell(HGSS.selectedGreen, top: .white.opacity(0.55), bottom: HGSS.darkGreen)
                                .frame(width: width)
                        }
                }
            }
            .padding(2)
            .background(HGSS.ink)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: filledPixels)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("야생 포켓몬의 기척"))
        .accessibilityValue(Text(Double(filledPixels) / Double(Self.cells * Int(cellSize.width)), format: .percent.precision(.fractionLength(0))))
    }
}
