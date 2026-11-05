import Foundation
@testable import PetDomain

/// Demo actors must obey the same shipped HGSS level-up catalog as production.
enum HGSSBattleFixture {
    enum Failure: Error { case unavailableMove(String, String, Int) }

    static func pokemon(_ species: String, level: Int, moves names: [String]) throws -> GamePokemon {
        let dex = KantoSpecies.species(named: species)?.dexNumber
        let learnset = LocalMoveCatalog.data.species.first { $0.dexNumber == dex }?.learnset ?? []
        var pokemon = GamePokemon(species: species, level: level)
        pokemon.moves = try names.map { name in
            guard let move = LocalMoveCatalog.data.moves.first(where: { $0.name == name }),
                  learnset.contains(where: { $0.moveId == move.moveId && $0.level <= level }) else {
                throw Failure.unavailableMove(species, name, level)
            }
            return move
        }
        return pokemon
    }
}
