import Foundation

public enum MachineLearningStatus: Equatable, Sendable {
    case compatible, incompatible, alreadyKnown, unavailable
}

public enum MachineLearning {
    public static func move(_ item: InventoryItem) -> GameMove? {
        guard let id = item.technicalMachineMoveID,
              var move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }) else { return nil }
        move.applyLocalSupport()
        return move.supported == true ? move : nil
    }

    public static func status(_ item: InventoryItem, for pokemon: GamePokemon) -> MachineLearningStatus {
        guard let id = item.technicalMachineMoveID,
              let dex = KantoSpecies.species(named: pokemon.name)?.dexNumber,
              LocalBattleCatalog.machineCompatibility[String(id)]?.contains(dex) == true else { return .incompatible }
        if pokemon.moves.contains(where: { moveID($0) == id }) { return .alreadyKnown }
        return move(item) == nil ? .unavailable : .compatible
    }

    public static func canForget(_ move: GameMove) -> Bool {
        !InventoryItem.allCases.contains { $0.isHiddenMachine && $0.technicalMachineMoveID == moveID(move) }
    }

    private static func moveID(_ move: GameMove) -> Int? {
        move.moveId ?? MoveDisplayName.moveID(for: move.name)
    }
}
