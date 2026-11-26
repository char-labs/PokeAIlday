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

/// The panel-sized waiting view used when the battle canvas is off: the pet, its grass gauge, and one HGSS text
/// window that waits or asks. When the gauge is full the field "!" sits over the pet's head.
struct HGSSEncounterWaitingPanel<Pet: View>: View {
    let encounterProgress: Double
    var offer: WildBattleOffer? = nil
    /// From `HGSSFieldExclamation.panelOrigin`, in the pet box with its headroom.
    var alertOrigin: CGPoint? = nil
    @State private var selectsNo = false
    @ViewBuilder let pet: () -> Pet

    private var petArea: some View {
        let side = HGSSFieldExclamation.panelPetSide, headroom = HGSSFieldExclamation.panelHeadroom
        return ZStack(alignment: .topLeading) {
            pet().frame(width: side, height: side).offset(y: headroom)
            if offer != nil, let alertOrigin {
                HGSSFieldExclamation()
                    .offset(x: alertOrigin.x, y: alertOrigin.y)
                    .accessibilityLabel(L10n.t("야생 포켓몬이 나타났습니다"))
            }
        }
        .frame(width: side, height: side + headroom, alignment: .topLeading)
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: HGSS.Metrics.inset) {
                Text("▶").opacity(selected ? 1 : 0).accessibilityHidden(true)
                Text(title)
            }
            .hgssDialogue()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        VStack(spacing: HGSS.Metrics.inset) {
            Spacer(minLength: 0)
            petArea
            HGSSGrassGauge(progress: offer == nil ? encounterProgress : 1)
            Spacer(minLength: 0)
            HGSSTextWindow {
                HStack {
                    if let offer {
                        Text(offer.canBattle ? L10n.t("야생 포켓몬이 나타났어요!") + "\n" + L10n.t("배틀할까요?")
                                             : L10n.t("야생 포켓몬이 나타났어요!") + "\n" + L10n.t("포켓몬을 먼저 회복해 주세요."))
                        Spacer(minLength: HGSS.Metrics.gap)
                        VStack(alignment: .leading, spacing: HGSS.Metrics.inset) {
                            choice(L10n.t("예"), selected: !selectsNo && offer.canBattle, action: offer.onYes)
                                .disabled(!offer.canBattle)
                                .opacity(offer.canBattle ? 1 : 0.4)
                            choice(L10n.t("아니요"), selected: selectsNo || !offer.canBattle, action: offer.onNo)
                        }
                        // Zero-size host for the AppKit key bridge, so offscreen renders don't draw its placeholder.
                        .background { Color.clear.frame(width: 0, height: 0).gameKeyboard(priority: 30) { key in
                            switch key {
                            case .left, .up, .number(1): selectsNo = false
                            case .right, .down, .number(2): selectsNo = true
                            case .confirm:
                                if selectsNo || !offer.canBattle { offer.onNo() } else { offer.onYes() }
                            case .cancel, .back: offer.onNo()
                            default: return false
                            }
                            return true
                        } }
                    } else {
                        Text(L10n.t("다음 배틀을 기다리고 있어요") + "\n" + L10n.t("AI 작업을 하면 풀숲이 흔들려요."))
                        Spacer(minLength: 0)
                    }
                }
                .hgssDialogue()
                .lineSpacing(HGSS.Metrics.inset)
            }
        }
        .foregroundStyle(HGSS.ink)
        .padding(.horizontal, HGSS.Metrics.gap)
        .padding(.bottom, HGSS.Metrics.inset)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
    }

    /// Fits between the status panel's heading and prompt bar, so the panel never scrolls.
    static var height: CGFloat { 264 }
}

/// The HGSS text window: dark rim, gold line, slate line, white page. Same layers as `HGSSBattleMessageBox`.
private struct HGSSTextWindow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .padding(.horizontal, HGSS.ds(9)).padding(.vertical, HGSS.Metrics.menuSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: HGSSFrame(radius: HGSS.Radius.control))
            .overlay { HGSSFrame(radius: HGSS.Radius.control).stroke(Color(white: 0.42), lineWidth: 2).padding(5) }
            .overlay { HGSSFrame(radius: HGSS.Radius.control).stroke(Color(red: 216 / 255, green: 192 / 255, blue: 112 / 255), lineWidth: 2).padding(3) }
            .overlay { HGSSFrame(radius: HGSS.Radius.control).stroke(Color(white: 0.22), lineWidth: 3) }
    }
}

/// How close the next wild encounter is, drawn like the HGSS HP bar with a "풀숲" (grass) tag in the "HP" slot.
struct HGSSGrassGauge: View {
    let progress: Double
    static let barWidth: CGFloat = 192
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fill = floor((Self.barWidth - 4) * min(1, max(0, progress)) / 2) * 2
        HStack(spacing: 3) {
            Text(L10n.t("풀숲")).font(HGSS.font(12, bold: true)).foregroundStyle(.yellow)
            ZStack(alignment: .leading) {
                Color(red: 0.13, green: 0.22, blue: 0.18)
                Rectangle().fill(Color(red: 0.27, green: 0.95, blue: 0.21))
                    .frame(width: fill)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.65)).frame(height: 2) }
                    .padding(2)
            }
            .frame(width: Self.barWidth, height: 10)
            .clipShape(HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: fill)
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(HGSS.ink, in: HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("풀숲"))
        .accessibilityValue(Text(min(1, max(0, progress)), format: .percent.precision(.fractionLength(0))))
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
