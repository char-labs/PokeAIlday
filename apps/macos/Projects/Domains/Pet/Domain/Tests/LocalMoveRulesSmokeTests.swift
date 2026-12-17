import Foundation
import Testing
@testable import PetDomain

struct LocalMoveRulesSmokeTests {
    struct Receipt: Codable {
        let id: Int
        let handler: String
        let announced: [Int]
        let selectedPPAfterAttempt: Int?
        let playerHP: Int
        let opponentHP: Int
        let logs: [String]
    }

    @Test func everyCatalogRuleExecutesAnActualFreshBattleTransaction() throws {
        // Moves added for #152-251 stay unsupported until their handlers exist.
        let rules = LocalBattleCatalog.battle.moves.filter { $0.handler != "unsupported" }.sorted { $0.id < $1.id }
        #expect(rules.count == 419)
        var receipts: [Receipt] = []
        for rule in rules {
            var player = GamePokemon(species: "Mew", level: 50)
            var opponent = GamePokemon(species: "Snorlax", level: 50)
            var random = LocalBattleRandom(state: 1)
            player.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
            opponent.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
            player.ability = nil; opponent.ability = nil
            // Struggle is not a level-up learnset move; its pinned source fields
            // permit this fixture even if the learnset catalog stops including it.
            var selected = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == rule.id }
                ?? (rule.id == 165 ? GameMove(name: "Struggle", power: 50, pp: 2, maxPP: 2, moveId: 165, type: "normal", damageClass: "physical") : nil))
            selected.pp = 2
            player.moves = [selected]
            opponent.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
            var battle = BattleState(wild: opponent, log: "")
            battle.localRandomState = 1
            var pages: [LocalBattleStep] = []
            #expect(LocalCombat.executable(selected), "Move \(rule.id) is wired to an executable handler")
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { pages.append($0) }
            let announcements = pages.filter { $0.playerActs && $0.move != nil }
            let selectedAnnouncement = announcements.first { $0.move?.moveId == rule.id }
            #expect(selectedAnnouncement != nil, "Move \(rule.id) announces its actual attempted move")
            // Transform replaces every visible move with copied PP5; the saved
            // original form is the authoritative PP ledger in that case.
            let originalPP = player.temporaryBattleForm?.moves.first(where: { $0.moveId == rule.id })?.pp
                ?? player.moves.first(where: { $0.moveId == rule.id })?.pp
            #expect(originalPP == 1, "Move \(rule.id) deducts selected PP exactly once")
            #expect((0...player.maxHP).contains(player.hp), "Move \(rule.id) leaves valid player HP")
            #expect((0...battle.wild.maxHP).contains(battle.wild.hp), "Move \(rule.id) leaves valid opponent HP")
            #expect(!pages.contains { $0.message.contains("미지원") || $0.message.contains("구현되지") }, "Move \(rule.id) does not silently take an unsupported fallback")
            receipts.append(Receipt(id: rule.id, handler: rule.handler, announced: announcements.compactMap { $0.move?.moveId },
                selectedPPAfterAttempt: originalPP, playerHP: player.hp,
                opponentHP: battle.wild.hp, logs: pages.map(\.message)))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(receipts).write(to: URL(fileURLWithPath: "/tmp/hgss-all-local-move-rules-smoke.json"), options: .atomic)
    }
}
