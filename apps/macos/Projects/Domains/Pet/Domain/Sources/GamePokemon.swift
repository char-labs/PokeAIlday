import Foundation

public struct GamePokemon: Codable, Equatable, Identifiable, Sendable {
    public struct ServerStats: Codable, Equatable, Sendable {
        public let catalogVersion: String
        public let dexNumber: Int
        public let ivs: [Int]
        public let nature: String
        public let values: [Int]
        public let captureRate: Int
    }
    public var serverStats: ServerStats?
    public var learning: MoveLearningState?
    public var ability: GameAbility?
    public var heldItem: String?
    public var heldItemDisplayName: String? { heldItem.map { LocalBattleCatalog.abilityMetadata.itemNames[$0] ?? "도구" } }
    public var gender: PokemonGender {
        let dex = KantoSpecies.species(named: name)?.dexNumber ?? 0
        let rate = LocalBattleCatalog.abilityMetadata.genderRates[String(dex)] ?? -1
        guard rate >= 0 else { return .genderless }
        let value = Int(id.uuid.15)
        return value < rate * 32 ? .female : .male
    }
    public let id: UUID
    public var progression: PetProgression
    public var hp: Int
    public var moves: [GameMove]
    public var status: BattleStatus?

    public var maxHP: Int { serverStats?.values.first ?? (20 + progression.profile.level * 2) }
    public var name: String { progression.profile.speciesName }
    public var needsLearningRefresh: Bool {
        guard let learning else { return true }
        return learning.level < progression.profile.level || learning.species != KantoSpecies.species(named: name)?.dexNumber
    }
    public var baseCatchRate: Int { serverStats?.captureRate ?? KantoSpecies.species(named: name)?.captureRate ?? 120 }

    public init(species: String, level: Int = 5, id: UUID = UUID()) {
        self.id = id
        progression = PetProgression(profile: PetProfile(speciesName: species, level: level, experience: level * 100))
        hp = 20 + level * 2
        moves = [.init(name: "Tackle", power: 40, pp: 35, maxPP: 35)]
        status = nil
        serverStats = nil
        learning = nil
        ability = nil
        reconcileLocalMoves()
    }

    mutating func reconcileLocalMoves() {
        guard serverStats == nil || serverStats?.catalogVersion == "local-v1",
              let dex = KantoSpecies.species(named: name)?.dexNumber,
              let species = LocalMoveCatalog.data.species.first(where: { $0.dexNumber == dex }) else { return }
        let eligible = species.learnset.filter { $0.level <= progression.profile.level }.map(\.moveId)
        var processed = learning?.processed ?? []
        var pending = learning?.pending ?? []
        if learning == nil {
            moves = eligible.reduce(into: [GameMove]()) { result, id in
                if let move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }), !result.contains(where: { $0.moveId == id }) { result.append(move) }
            }.suffix(4).map { $0 }
            processed = eligible
        } else {
            for id in eligible where !processed.contains(id) && !pending.contains(where: { $0.moveId == id }) {
                guard let move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }) else { continue }
                pending.append(move)
            }
        }
        if serverStats?.catalogVersion == "local-v1" {
            for index in moves.indices { moves[index].applyLocalSupport() }
            for index in pending.indices { pending[index].applyLocalSupport() }
        }
        learning = MoveLearningState(catalogVersion: "hgss-local-v1", level: progression.profile.level,
                                    species: dex, processed: processed, pending: pending)
    }


}

public enum PokemonGender: String, Codable, Sendable { case male, female, genderless }
