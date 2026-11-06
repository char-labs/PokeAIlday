import PetDomain
import SwiftUI

struct RecoveryItemPanel<Store: TokenUsageViewState, Sprite: View>: View {
    @ObservedObject var store: Store
    let item: InventoryItem
    @Binding var selectedPokemonID: UUID?
    let sprite: (String) -> Sprite
    let onBack: () -> Void
    let onUse: (UUID, Int?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.displayName).fontWeight(.bold)
                Text("×\(store.game.inventory.quantity(of: item))").monospacedDigit()
                Spacer()
                Button("돌아가기") { onBack() }
            }
            Text("어느 포켓몬에게 사용할까요?").fontWeight(.semibold)
            if store.game.battle != nil {
                Text("사용하면 상대의 턴이 진행됩니다.").font(HGSS.font(14))
            }
            if store.isLoadingRecoveryOptions {
                ProgressView("사용할 수 있는 대상을 확인하고 있습니다")
            }
            if let options = store.recoveryOptions, options.item == item.rawValue {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(store.game.pokemon) { pokemon in
                        if let option = options.targets.first(where: { $0.pokemonId == pokemon.id }) {
                            Button { selectedPokemonID = pokemon.id } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        sprite(pokemon.name)
                                        Text(PokemonDisplayName.name(for: pokemon.name)).fontWeight(.bold).lineLimit(1)
                                    }
                                    Text("HP \(pokemon.hp)/\(pokemon.maxHP) · \(pokemon.hp == 0 ? "기절" : pokemon.status?.displayName ?? "정상")")
                                        .monospacedDigit()
                                    Text(RecoveryReason.description(option.reason))
                                        .font(.system(size: 10)).fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                                .padding(6)
                                .foregroundStyle(Color.black)
                                .background(selectedPokemonID == pokemon.id && option.canUse
                                    ? Color(red: 0.80, green: 0.93, blue: 0.81)
                                    : Color(red: 0.96, green: 0.96, blue: 0.86), in: HGSSFrame(radius: HGSS.Radius.panel))
                                .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(selectedPokemonID == pokemon.id && option.canUse ? Color.green : Color.black, lineWidth: 2) }
                            }
                            .buttonStyle(.plain)
                            .disabled(!option.canUse)
                            .help(RecoveryReason.description(option.reason))
                            .accessibilityLabel("\(PokemonDisplayName.name(for: pokemon.name)), \(RecoveryReason.description(option.reason))")
                        }
                    }
                }
                if let target = options.targets.first(where: { $0.pokemonId == selectedPokemonID }), target.canUse,
                   let pokemon = store.game.pokemon.first(where: { $0.id == target.pokemonId }) {
                    if target.moves.isEmpty {
                        Button("\(PokemonDisplayName.name(for: pokemon.name))에게 \(item.displayName) 사용") {
                            onUse(target.pokemonId, nil)
                        }
                    } else {
                        Text("\(PokemonDisplayName.name(for: pokemon.name))의 기술을 선택하세요").fontWeight(.bold)
                        ForEach(target.moves, id: \.slot) { move in
                            HStack {
                                    Text("\(MoveDisplayName.name(for: move.name)) · PP \(move.pp)/\(move.maxPP)").monospacedDigit()
                                Spacer()
                                if !move.canUse { Text(RecoveryReason.description(move.reason)).font(HGSS.font(14)) }
                                Button("사용") { onUse(target.pokemonId, move.slot) }
                                    .disabled(!move.canUse)
                                    .accessibilityLabel("\(PokemonDisplayName.name(for: pokemon.name))의 \(MoveDisplayName.name(for: move.name))에 \(item.displayName) 사용")
                            }
                        }
                    }
                }
                if !options.targets.contains(where: \.canUse) {
                    Text("이 도구를 사용할 수 있는 포켓몬이 없습니다.")
                        .font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("사용 가능 여부 다시 확인") {
                Task { await store.loadRecoveryOptions(for: item) }
            }
            .disabled(store.isLoadingRecoveryOptions)
        }
        .font(.system(size: 11, design: .monospaced))
        .padding(8)
        .foregroundStyle(.black)
        .background(Color(red: 0.96, green: 0.96, blue: 0.86), in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(.black, lineWidth: 2) }
        .task(id: item.rawValue) { await store.loadRecoveryOptions(for: item) }
    }

}
