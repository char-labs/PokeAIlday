import PetDomain
import SwiftUI

struct MoveLearningPanel: View {
    let pokemon: GamePokemon
    let move: GameMove
    let onLearn: (Int, Int) -> Void
    let onLater: () -> Void
    var feedback: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(pokemon.name)은\n\(move.displayName ?? move.name)을 배우고 싶다!").font(HGSS.text())
            Text("어느 기술을 잊게 할까요? 새 기술 PP \(move.maxPP)").font(HGSS.text(.secondary))
            if move.supported == false {
                Text("이 기술의 특수 효과는 아직 배틀에서 지원하지 않습니다.")
                    .font(HGSS.text(.secondary)).fixedSize(horizontal: false, vertical: true)
            }
            if let feedback { Text(feedback).font(HGSS.text(.secondary)).foregroundStyle(.red) }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                ForEach(pokemon.moves.indices, id: \.self) { slot in
                    Button(pokemon.moves[slot].displayName ?? pokemon.moves[slot].name) {
                        if let id = move.moveId { onLearn(id, slot) }
                    }
                }
            }
            HStack {
                Button("나중에", action: onLater)
                Spacer()
                Button("새 기술 포기") { if let id = move.moveId { onLearn(id, -1) } }
            }
        }
        .padding(12).frame(width: 456)
        .foregroundStyle(HGSS.ink)
        .background(HGSSFrame().fill(.white))
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        .buttonStyle(HGSSButtonStyle())
    }
}
