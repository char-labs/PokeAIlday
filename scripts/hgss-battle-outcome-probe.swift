// Offline QA: compile against the Debug PetDomain framework with testing enabled.
// Results are observations, not assertions of original per-hit parity.
import Foundation
@testable import PetDomain
func pokemon(_ species: String, _ level: Int, _ move: Int) -> GamePokemon {
    var value = GamePokemon(species: species, level: level)
    var random = LocalBattleRandom(state: 1)
    value.refreshLocalStats(random: &random)
    value.ability = nil
    value.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == move }!]
    return value
}
var records: [[String: Any]] = []
for (tag, playerMove, opponentMove, accuracy) in [("miss-tackle",33,150,true),("immune-earthquake",150,89,false),("double-kick",24,150,false),("bullet-seed",331,150,false)] {
    var player = pokemon("Charizard",42,playerMove)
    var battle = BattleState(wild:pokemon("Venusaur",100,opponentMove),log:"")
    battle.localRandomState = 777
    if accuracy { battle.playerStages = ["accuracy": -6]; battle.opponentStages = ["evasion": 6] }
    let initialPlayerHP = player.hp, initialOpponentHP = battle.wild.hp, initialPP = player.moves[0].pp
    var steps: [LocalBattleStep] = []
    LocalCombat.turn(player:&player,battle:&battle,slot:0) { steps.append($0) }
    let announcements = steps.filter { $0.playsMoveAnimation && $0.move != nil }
    let animated = announcements.flatMap { $0.hitSteps.isEmpty ? [$0] : $0.hitSteps }
    let hitRecords: [[String: Any]] = announcements.flatMap(\.hitSteps).map {
        ["move": $0.move!.moveId!, "playerActs": $0.playerActs,
         "initialPlayerHP": $0.initialPlayerHP!, "playerHP": $0.player.hp,
         "initialOpponentHP": $0.initialOpponentHP!, "opponentHP": $0.opponent.hp]
    }
    records.append(["tag":tag,"initialPlayerHP":initialPlayerHP,"finalPlayerHP":player.hp,"initialOpponentHP":initialOpponentHP,"finalOpponentHP":battle.wild.hp,"playerPPConsumed":initialPP-player.moves[0].pp,"hitSteps":hitRecords,"announcements":announcements.count,"animatedMoves":animated.map { ["move":$0.move!.moveId!,"playerActs":$0.playerActs] as [String:Any] },"messages":steps.map(\.message)])
}
try JSONSerialization.data(withJSONObject:records,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:"/tmp/hgss-app-battle-outcomes.json"))
print(String(data:try JSONSerialization.data(withJSONObject:records,options:[.prettyPrinted,.sortedKeys]),encoding:.utf8)!)
