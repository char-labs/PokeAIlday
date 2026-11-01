import AppKit
import PetDomain
import SwiftUI

@MainActor
public protocol TokenUsageViewState: ObservableObject {
    var game: TrainerGame { get }
    func chooseStarter(_ species: String)
    func chooseActive(_ id: UUID)
    func startBattle()
    func deferBattle()
    func useMove(at slot: Int)
    func resolveVictory(capture: Bool)
    func buyBall()
    func buyPotion()
    func buyEther()
    func usePotion()
    func useEther()
    func freeRest()
    func acceptPendingEvolution()
    func cancelPendingEvolution()
}

public struct PetView<UsageStore: TokenUsageViewState>: View {
    @ObservedObject private var store: UsageStore
    private let movePet: (CGSize) -> Void
    private let sprite: (String) -> NSImage?
    @State private var dragTracker = PetDragTracker()
    @State private var showsCollection = false

    public init(tokenUsageStore: UsageStore, movePet: @escaping (CGSize) -> Void = { _ in }, sprite: @escaping (String) -> NSImage? = { _ in nil }) {
        _store = ObservedObject(wrappedValue: tokenUsageStore)
        self.movePet = movePet
        self.sprite = sprite
    }

    public var body: some View {
        VStack(spacing: 5) {
            if let pet = store.game.active {
                Group {
                    if let image = sprite(pet.name) {
                        Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                    } else {
                        Text(String(pet.name.prefix(1))).font(.system(size: 32, weight: .black))
                    }
                }
                    .frame(width: 72, height: 72)
                    .gesture(DragGesture().onChanged { movePet(dragTracker.delta(for: $0.translation)) }.onEnded { _ in dragTracker.reset() })
                Text("\(pet.name) Lv.\(pet.progression.profile.level)").font(.system(size: 11, weight: .bold))
                ProgressView(value: Double(pet.progression.profile.experience % 100), total: 100)
                Text("XP \(pet.progression.profile.experience % 100)/100").font(.system(size: 9))
                Text("¥\(store.game.money) · Balls \(store.game.balls)").font(.system(size: 9))
                if let evolution = pet.progression.pendingEvolution {
                    Text("Evolve to \(evolution.targetSpeciesName)?")
                    HStack {
                        Button("Evolve") { store.acceptPendingEvolution() }
                        Button("Not now") { store.cancelPendingEvolution() }
                    }
                }
                if let encounter = store.game.pendingEncounter {
                    if let image = sprite(encounter.pokemon.name) {
                        Image(nsImage: image).interpolation(.none).resizable().scaledToFit().frame(width: 48, height: 48)
                    }
                    Text("Wild \(encounter.pokemon.name) appeared!")
                    HStack {
                        Button("Battle") { store.startBattle() }
                        Button("Later") { store.deferBattle() }
                    }
                }
                if let battle = store.game.battle {
                    if let image = sprite(battle.wild.name) {
                        Image(nsImage: image).interpolation(.none).resizable().scaledToFit().frame(width: 60, height: 60)
                    }
                    Text("\(battle.wild.name) HP \(battle.wild.hp)/\(battle.wild.maxHP)")
                    Text("Your HP \(pet.hp)/\(pet.maxHP)")
                    Text(battle.log).font(.system(size: 9))
                    if battle.wild.hp == 0 {
                        HStack {
                            Button("Catch") { store.resolveVictory(capture: true) }.disabled(store.game.balls == 0)
                            Button("Release") { store.resolveVictory(capture: false) }
                        }
                    } else {
                        ForEach(pet.moves.indices, id: \.self) { slot in
                            Button("\(pet.moves[slot].name) PP \(pet.moves[slot].pp)") { store.useMove(at: slot) }
                                .disabled(pet.moves[slot].pp == 0)
                        }
                    }
                }
                Button("Pokémon (\(store.game.pokemon.count))") { showsCollection.toggle() }
                if showsCollection {
                    ForEach(store.game.pokemon) { pokemon in
                        Button("\(pokemon.name) Lv.\(pokemon.progression.profile.level)") { store.chooseActive(pokemon.id) }
                    }
                    Button("Buy Ball · ¥200") { store.buyBall() }.disabled(store.game.money < 200)
                    Button("Buy Potion · ¥300") { store.buyPotion() }.disabled(store.game.money < 300)
                    Button("Buy Ether · ¥400") { store.buyEther() }.disabled(store.game.money < 400)
                    Button("Potion (\(store.game.potions))") { store.usePotion() }
                    Button("Ether (\(store.game.ethers))") { store.useEther() }
                    Button("Rest · free / 20 min") { store.freeRest() }
                }
                if !store.game.message.isEmpty { Text(store.game.message).font(.system(size: 9)) }
            } else {
                Text("Choose your first Pokémon").font(.system(size: 11, weight: .bold))
                HStack(spacing: 2) {
                    ForEach(["Bulbasaur", "Charmander", "Squirtle"], id: \.self) { species in
                        Button {
                            store.chooseStarter(species)
                        } label: {
                            VStack(spacing: 3) {
                                if let image = sprite(species) {
                                    Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                                        .frame(width: 54, height: 54)
                                }
                                Text(species).font(.system(size: 9))
                            }
                        }
                    }
                }
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.white)
        .padding(8)
        .frame(minWidth: 170)
        .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 10))
    }
}
