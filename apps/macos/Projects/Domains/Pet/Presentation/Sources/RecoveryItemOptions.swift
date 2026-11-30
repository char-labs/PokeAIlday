import Foundation
import PetDomain

public struct RecoveryItemOptions: Decodable, Sendable {
    public let item: String
    public let saveVersion: Int64
    public let targets: [RecoveryTargetOption]
}

public struct RecoveryTargetOption: Decodable, Sendable {
    public let pokemonId: UUID
    public let canUse: Bool
    public let reason: String?
    public let moves: [RecoveryMoveOption]
}

public struct RecoveryMoveOption: Decodable, Sendable {
    public let slot: Int
    public let name: String
    public let pp: Int
    public let maxPP: Int
    public let canUse: Bool
    public let reason: String?
}

public enum RecoveryReason {
    public static func description(_ code: String?) -> String {
        switch code {
        case "NO_STOCK": L10n.t("보유 수량이 없습니다")
        case "NOT_FAINTED": L10n.t("기절한 포켓몬에게만 사용할 수 있습니다")
        case "MUST_SWITCH": L10n.t("먼저 교대할 포켓몬을 선택해 주세요")
        case "FAINTED": L10n.t("기절한 포켓몬에게는 사용할 수 없습니다")
        case "FULL_HP": L10n.t("HP가 가득 차 있습니다")
        case "NO_MATCHING_STATUS": L10n.t("치료할 수 있는 상태이상이 없습니다")
        case "FULL_PP": L10n.t("이 기술의 PP가 가득 차 있습니다")
        case "MAX_PP_UPS": L10n.t("이미 최대 3회 강화했습니다")
        case "MAX_EFFORT": L10n.t("기초 포인트를 더 올릴 수 없습니다")
        case "NOT_IN_BATTLE": L10n.t("배틀 중에는 사용할 수 없습니다")
        case "NO_ELIGIBLE_MOVE": L10n.t("사용할 수 있는 기술이 없습니다")
        case "INVALID_MOVE": L10n.t("기술을 다시 선택해 주세요")
        case nil: L10n.t("사용 가능")
        default: L10n.t("이 대상에게는 효과가 없습니다")
        }
    }
}

public extension RecoveryItemOptions {
    static func local(item: InventoryItem, game: TrainerGame) -> RecoveryItemOptions {
        let stock = game.inventory.quantity(of: item) > 0
        return RecoveryItemOptions(item: item.rawValue, saveVersion: 0, targets: game.pokemon.map { pet in
            let moves = pet.moves.enumerated().map { slot, move in
                let reason = !stock ? "NO_STOCK" : game.battle?.awaitsPlayerSwitch == true ? "MUST_SWITCH" : item == .ppUp && game.battle != nil ? "NOT_IN_BATTLE" : pet.localRecoveryReason(item, moveSlot: slot)
                return RecoveryMoveOption(slot: slot, name: MoveDisplayName.name(for: move), pp: move.pp, maxPP: move.maxPP, canUse: reason == nil, reason: reason)
            }
            let reason = !stock ? "NO_STOCK" : game.battle?.awaitsPlayerSwitch == true ? "MUST_SWITCH"
                : item.category == .vitamins && game.battle != nil ? "NOT_IN_BATTLE" : item.category == .pp ? (moves.contains { $0.canUse } ? nil : "NO_ELIGIBLE_MOVE") : pet.localRecoveryReason(item)
            return RecoveryTargetOption(pokemonId: pet.id, canUse: reason == nil, reason: reason, moves: item.category == .pp ? moves : [])
        })
    }
}
