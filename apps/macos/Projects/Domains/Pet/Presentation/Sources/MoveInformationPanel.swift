import PetDomain
import SwiftUI

struct MoveInformationPanel: View {
    let move: GameMove
    let onClose: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(MoveDisplayName.name(for: move)).font(HGSS.text())
            if let info = MoveInformation.find(move) {
                Text("\(typeName(info.type)) · \(info.damageClass == "physical" ? L10n.t("물리") : info.damageClass == "special" ? L10n.t("특수") : L10n.t("변화"))")
                Text(L10n.t("위력 {power}   명중 {accuracy}   PP {pp}/{maxPP}", [
                    "power": info.power == 0 ? "—" : String(info.power), "accuracy": info.accuracy.map(String.init) ?? "—",
                    "pp": "\(move.pp)", "maxPP": "\(move.maxPP)",
                ]))
                Text(info.localizedDescription).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L10n.t("설명 없음"))
            }
            Button(L10n.t("돌아가기"), action: onClose)
        }
        .font(HGSS.text(.secondary))
        .padding(16).frame(width: 456)
        .foregroundStyle(HGSS.ink)
        .background(HGSSFrame().fill(HGSS.paper))
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        .buttonStyle(HGSSButtonStyle())
        .gameKeyboard(priority: 60) { key in
            if key == .cancel || key == .back || key == .confirm { onClose(); return true }
            return true
        }
    }
    private func typeName(_ type: String) -> String {
        PokemonTypeName.name(for: type) ?? L10n.t("알 수 없음")
    }
}
