import PetDomain
import SwiftUI

struct MoveLearningPanel: View {
    let pokemon: GamePokemon
    let move: GameMove
    let onLearn: (Int, Int) -> Void
    let onLater: () -> Void
    var feedback: String? = nil
    @State private var selectedSlot = 0
    @State private var choosesReplacement = false
    @State private var pendingChoice: Int?
    @State private var inspectedMove: GameMove?
    @State private var confirmsChoice = false
    var body: some View {
        Group {
            if let inspectedMove {
                MoveInformationPanel(move: inspectedMove, onClose: { self.inspectedMove = nil })
            } else {
                learningPanel
            }
        }
    }

    private var learningPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let choice = pendingChoice {
                Text(choice == -1
                     ? "\(LearningText.object(MoveDisplayName.name(for: move))) 배우는 것을 포기하겠습니까?"
                     : "\(LearningText.object(MoveDisplayName.name(for: pokemon.moves[choice]))) 잊게 하겠습니까?")
                    .font(HGSS.text()).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("아니요") { pendingChoice = nil; confirmsChoice = false }
                        .buttonStyle(HGSSButtonStyle(selected: !confirmsChoice))
                    Spacer()
                    Button("예", action: acceptChoice)
                        .buttonStyle(HGSSButtonStyle(selected: confirmsChoice))
                }
            } else {
                Text(LearningText.invitation(pokemon: PokemonDisplayName.name(for: pokemon.name), move: MoveDisplayName.name(for: move)).replacingOccurrences(of: " 새로 ", with: " 새로\n")).font(HGSS.text())
                Text(pokemon.moves.count < 4 ? "새로운 기술을 배우겠습니까?" : choosesReplacement ? "어느 기술을 잊게 하겠습니까?" : "하지만 기술을 4개 알고 있으므로\n더 이상 기술을 배울 수 없다!\n다른 기술을 잊게 하겠습니까?")
                    .font(HGSS.text(.secondary)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button("새 기술 설명") { inspectedMove = move }
                    if move.supported == false {
                        Text("배틀 사용 불가").font(HGSS.font(14))
                    }
                }
                if pokemon.moves.count < 4 {
                    Button("기술 배우기") { if let id = move.moveId { onLearn(id, pokemon.moves.count) } }
                } else if !choosesReplacement {
                    Button("예") { choosesReplacement = true }
                }
                if let feedback { Text(feedback).font(HGSS.text(.secondary)).foregroundStyle(.red) }
                if pokemon.moves.count == 4 && choosesReplacement {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    ForEach(pokemon.moves.indices, id: \.self) { slot in
                        HStack(spacing: 2) {
                        Button(MoveDisplayName.name(for: pokemon.moves[slot])) {
                            selectedSlot = slot
                            pendingChoice = slot
                        }
                        .buttonStyle(HGSSButtonStyle(selected: selectedSlot == slot))
                        Button("설명") { inspectedMove = pokemon.moves[slot] }
                        }
                    }
                }
                }
                HStack {
                    Button("잠시 닫기", action: onLater)
                    Spacer()
                    Button("아니요") { pendingChoice = -1 }
                }
            }
        }
        .padding(12).frame(width: 456)
        .foregroundStyle(HGSS.ink)
        .background(HGSSFrame().fill(.white))
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        .buttonStyle(HGSSButtonStyle())
        .gameKeyboard(priority: 40) { key in
            if pendingChoice != nil {
                switch key {
                case .left: confirmsChoice = false
                case .right: confirmsChoice = true
                case .confirm:
                    if confirmsChoice { acceptChoice() } else { pendingChoice = nil }
                case .cancel, .back: pendingChoice = nil; confirmsChoice = false
                default: break
                }
                return true
            }
            switch key {
            case .up, .down, .left, .right, .number:
                selectedSlot = GameGridNavigation.move(key, index: selectedSlot, count: pokemon.moves.count)
            case .confirm:
                if pokemon.moves.count < 4, let id = move.moveId { onLearn(id, pokemon.moves.count) }
                else if !choosesReplacement { choosesReplacement = true }
                else if pokemon.moves.indices.contains(selectedSlot) { pendingChoice = selectedSlot }
            case .cancel, .back: onLater()
            case .pocket: return false
            default: break // Do not navigate away underneath a pending learning choice.
            }
            return true
        }
        .onChange(of: pendingChoice) { _, _ in confirmsChoice = false }
        .onChange(of: move.moveId) { _, _ in
            selectedSlot = 0; choosesReplacement = false; pendingChoice = nil; inspectedMove = nil; confirmsChoice = false
        }
    }

    private func acceptChoice() {
        guard let slot = pendingChoice, let id = move.moveId else { return }
        onLearn(id, slot)
        pendingChoice = nil
        confirmsChoice = false
    }
}
