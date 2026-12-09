import Foundation
import Testing
@testable import PetDomain

struct GymProgressTests {
    @Test func onlyAnOrderedKnownServerProgressionUnlocksGyms() {
        let ids = GymBadge.allCases.map(\.rawValue)
        for count in 0...8 {
            #expect(GymProgress(clearedBadges: Array(ids.prefix(count))).verifiedTier == count)
        }
        for invalid in [["cascade"], ["boulder", "boulder"], ["boulder", "thunder"], ids + ["earth"]] {
            #expect(GymProgress(clearedBadges: invalid).verifiedTier == 0)
        }
        #expect(GymProgress(rulesVersion: "future", clearedBadges: ids).verifiedTier == 0)
    }

    @Test func legacyBadgesRemainStoredButCannotForgeServerProgress() throws {
        var local = TrainerGame()
        let legacyAwarded = local.applyGymBattleResult(.init(badge: .boulder, outcome: .victory))
        #expect(legacyAwarded)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(local)) as? [String: Any])
        object["serverAuthority"] = true
        var managed = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(managed.earnedGymBadges.count == 1)
        #expect(managed.verifiedGymBadgeTier == 0)
        #expect(managed.gymBadgeTier == 0)
        let forgedAwarded = managed.applyGymBattleResult(.init(badge: .cascade, outcome: .victory))
        #expect(!forgedAwarded)
        object["gymProgress"] = ["rulesVersion": "kanto-gym-v1", "clearedBadges": ["boulder"]]
        object["caughtSpecies"] = [1, 144]
        object["legendaryEncounterCount"] = 12
        managed = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(managed.gymBadgeTier == 1)
        #expect(managed.caughtSpecies == [1, 144])
        #expect(managed.legendaryEncounterCount == 12)
        #expect(try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(managed)) == managed)
    }

    @Test func gymBattleRoundTripsWithoutLosingPendingTeamOrSwitchConditions() throws {
        var battle = BattleState(wild: GamePokemon(species: "Geodude", level: 12), log: "웅과의 관장전")
        #expect(try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle)).gym == nil)
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [GamePokemon(species: "Onix", level: 14)], opponentCount: 2, awaitingSwitch: true)
        battle.gym?.playerStatusConditions = ["player-id": ["toxic": 2]]
        let restored = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
        #expect(restored == battle)
        #expect(restored.gym?.remainingCount == 2)
        #expect(restored.gym?.badge == .boulder)
        #expect(restored.gym?.awaitingSwitch == true)
    }

    @Test func redBlueLeaderOrderAndPartiesStayFixed() {
        #expect(GymBadge.allCases.map(\.leaderName) == ["웅", "이슬", "마티스", "민화", "독수", "초련", "강연", "비주기"])
        let parties = GymBadge.allCases.map { GymLeaderParty.party(for: $0) }
        #expect(parties.map { $0.members.count } == [2, 2, 3, 3, 4, 4, 4, 5])
        #expect(parties[0].members == [.init("Geodude", 12), .init("Onix", 14)])
        #expect(parties[7].members.last.map { [$0.species: $0.level] } == ["Rhydon": 50])
        #expect(parties[5].members.contains(.init("Venomoth", 38)))
        #expect(parties.flatMap(\.members).allSatisfy { KantoSpecies.species(named: $0.species) != nil })
    }

    /// Spec 2026-12-09-giovanni-gym-moves: Giovanni's moves are fixed and learnable; other leaders keep level-up picks.
    @Test func giovanniUsesFixedLearnableMovesAndOthersKeepLevelUpMoves() throws {
        func opponents(_ badge: GymBadge) throws -> [GamePokemon] {
            var game = TrainerGame()
            game.chooseLocalStarter("Squirtle", seed: 7)
            game.earnedGymBadges = GymBadge.allCases.prefix { $0 != badge }.map { .init(badge: $0, earnedAt: .distantPast) }
            game.performLocalCommand(.startGym(badge), seed: 3)
            let battle = try #require(game.battle)
            return [battle.wild] + (battle.gym?.remainingOpponents ?? [])
        }
        let giovanni = try opponents(.earth)
        #expect(giovanni.map { $0.moves.map(\.moveId) } == [[444, 89, 92, 36], [89, 389, 444, 163],
                                                            [414, 58, 247, 85], [414, 247, 53, 85], [89, 444, 421, 359]])
        for pet in giovanni {
            let dex = try #require(pet.serverStats?.dexNumber), lineage = PokemonLegality.lineage(of: dex)
            let learnable = PokemonLegality.levelUpMoves(lineage: lineage, level: pet.progression.profile.level).union(
                LocalBattleCatalog.machineCompatibility.filter { !$0.value.isDisjoint(with: lineage) }.compactMap { Int($0.key) })
            #expect(pet.moves.allSatisfy { $0.moveId.map(learnable.contains) == true && LocalCombat.executable($0) }, "\(pet.name)")
        }
        for pet in try opponents(.volcano) {
            #expect(pet.moves == GymLeaderParty.levelUpMoves(for: pet))
        }
    }

    @Test func offlineLegacyUsesOnlyThePublishedZeroBadgeDistribution() {
        let selected = (0..<LocalWildEncounterPolicy.totalWeight).map { LocalWildEncounterPolicy.species(for: $0).dexNumber }
        let counts = Dictionary(grouping: selected, by: { $0 }).mapValues(\.count)
        #expect(counts.count == 12)
        for dex in [10, 13, 16, 19, 21, 41, 74, 129] { #expect(counts[dex] == 45) }
        for dex in [29, 32, 43, 69] { #expect(counts[dex] == 10) }
        #expect(!selected.contains(149))
        #expect(!selected.contains(150))
    }

    @Test func teleportRemainsSelectableInTrainerBattleAndDoesNotInventStruggle() throws {
        let abra = GamePokemon(species: "Abra", level: 10)
        let teleport = try #require(abra.moves.first { $0.moveId == 100 })
        #expect(teleport.pp > 0)
        #expect(teleport.supported != false)
        #expect(GymMoveEligibility.isExecutable(teleport))
        #expect(!GymMoveEligibility.canUseStruggle(abra.moves))
        #expect(abra.moves.first?.pp == teleport.pp)
        let bulbasaur = GamePokemon(species: "Bulbasaur", level: 10)
        #expect(!GymMoveEligibility.canUseStruggle(bulbasaur.moves))
    }
}
