import PetDomain
import SwiftUI

enum LearningText {
    static func subject(_ name: String) -> String { name + particle(name, consonant: "은", vowel: "는") }
    static func object(_ name: String) -> String { name + particle(name, consonant: "을", vowel: "를") }
    private static func particle(_ name: String, consonant: String, vowel: String) -> String {
        guard let value = name.unicodeScalars.last?.value, (0xAC00...0xD7A3).contains(value) else { return consonant }
        return (value - 0xAC00) % 28 == 0 ? vowel : consonant
    }
}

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
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(LearningText.subject(PokemonDisplayName.name(for: pokemon.name))) 새로\n\(LearningText.object(move.displayName ?? move.name)) 배우고 싶다!").font(HGSS.text())
            Text(pokemon.moves.count < 4 ? "새로운 기술을 배우겠습니까?" : choosesReplacement ? "어느 기술을 잊게 하겠습니까?" : "하지만 기술을 4개 알고 있으므로\n더 이상 기술을 배울 수 없다!\n다른 기술을 잊게 하겠습니까?")
                .font(HGSS.text(.secondary)).fixedSize(horizontal: false, vertical: true)
            Button("새 기술 설명") { inspectedMove = move }
            if pokemon.moves.count < 4 {
                Button("기술 배우기") { if let id = move.moveId { onLearn(id, pokemon.moves.count) } }
            } else if !choosesReplacement {
                Button("예") { choosesReplacement = true }
            }
            if move.supported == false {
                Text("이 기술의 특수 효과는 아직 배틀에서 지원하지 않습니다.")
                    .font(HGSS.text(.secondary)).fixedSize(horizontal: false, vertical: true)
            }
            if let feedback { Text(feedback).font(HGSS.text(.secondary)).foregroundStyle(.red) }
            if pokemon.moves.count == 4 && choosesReplacement {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                ForEach(pokemon.moves.indices, id: \.self) { slot in
                    HStack(spacing: 2) {
                    Button(pokemon.moves[slot].displayName ?? pokemon.moves[slot].name) {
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
                Button("나중에", action: onLater)
                Spacer()
                Button("아니요") { pendingChoice = -1 }
            }
        }
        .padding(12).frame(width: 456)
        .foregroundStyle(HGSS.ink)
        .background(HGSSFrame().fill(.white))
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        .buttonStyle(HGSSButtonStyle())
        .overlay {
            if let inspectedMove {
                MoveInformationPanel(move: inspectedMove, onClose: { self.inspectedMove = nil })
            }
        }
        .confirmationDialog(
            pendingChoice == -1 ? "\(LearningText.object(move.displayName ?? move.name)) 배우는 것을 포기하겠습니까?" : "이 기술을 잊게 하겠습니까?",
            isPresented: Binding(get: { pendingChoice != nil }, set: { if !$0 { pendingChoice = nil } }),
            titleVisibility: .visible
        ) {
            Button("예") {
                if let slot = pendingChoice, let id = move.moveId { onLearn(id, slot) }
                pendingChoice = nil
            }
            Button("아니요", role: .cancel) { pendingChoice = nil }
        }
        .gameKeyboard(priority: 40) { key in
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
        .onChange(of: move.moveId) { _, _ in selectedSlot = 0; choosesReplacement = false; pendingChoice = nil }
    }
}
