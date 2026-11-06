import PetDomain
import SwiftUI

struct MoveInformationPanel: View {
    let move: GameMove
    let onClose: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(MoveDisplayName.name(for: move)).font(HGSS.text())
            if let info = MoveInformation.find(move) {
                Text("\(typeName(info.type)) · \(info.damageClass == "physical" ? "물리" : info.damageClass == "special" ? "특수" : "변화")")
                Text("위력 \(info.power == 0 ? "—" : String(info.power))   명중 \(info.accuracy.map(String.init) ?? "—")   PP \(move.pp)/\(move.maxPP)")
                Text(info.description).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("설명 없음")
            }
            Button("돌아가기", action: onClose)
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
        ["normal":"노말", "fire":"불꽃", "water":"물", "grass":"풀", "electric":"전기", "ice":"얼음", "fighting":"격투", "poison":"독", "ground":"땅", "flying":"비행", "psychic":"에스퍼", "bug":"벌레", "rock":"바위", "ghost":"고스트", "dragon":"드래곤", "dark":"악", "steel":"강철"][type] ?? "알 수 없음"
    }
}
