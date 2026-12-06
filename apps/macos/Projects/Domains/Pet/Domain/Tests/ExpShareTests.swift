import Foundation
import Testing
@testable import PetDomain

/// docs/specs/2026-12-02-exp-share.md
struct ExpShareTests {
    private func pet(_ species: String, level: Int = 30, holding: String? = nil) -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        pet.heldItem = holding
        return pet
    }

    private func game(roster: [GamePokemon], battle: BattleState? = nil, badges: [GymBadge] = [],
                      extra: [String: Any] = [:]) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(roster))
        json["activeID"] = roster[0].id.uuidString
        json["battle"] = try battle.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            badges.map { EarnedGymBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 0)) }))
        for (key, value) in extra { json[key] = value }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func reloaded(_ game: TrainerGame) throws -> TrainerGame {
        try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
    }

    private func wildBattle(level: Int = 10) -> BattleState {
        var foe = pet("Pidgey", level: level)
        foe.hp = 1
        foe.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1
        battle.playerStages = ["speed": 6]
        return battle
    }

    /// Raw EXP per Pokémon from the battle's EXP pages.
    private func knockOut(_ game: inout TrainerGame) -> [UUID: Int] {
        var awards: [UUID: Int] = [:]
        game.performLocalCommand(.strike(slot: 0)) { step in
            if let award = step.experienceAward, award.rawExperience > 0 { awards[award.pokemonID, default: 0] += award.rawExperience }
        }
        return awards
    }

    @Test func itIsABagItemThatCanBeHeld() {
        #expect(InventoryItem.expShare.heldID == "exp-share")
        #expect(InventoryItem(heldID: "exp-share") == .expShare)
        #expect(InventoryItem.expShare.bagPocket == .items)
        #expect(InventoryItem.expShare.isHoldable)
        #expect(LocalBattleCatalog.abilityMetadata.itemNames["exp-share"] == "학습장치")
    }

    /// `battle_command.c:1249-1262`: each half is divided among its own group, at least 1 each.
    @Test func policyHalvesThePoolBeforeDividingIt() {
        // Lv.5 Geodude: 73 × 5 / 7 = 52; wild ×1.25 = 65.
        #expect(BattleExperiencePolicy.share(defeatedDex: 74, level: 5, isTrainer: false, participants: 1) == 65)
        #expect(BattleExperiencePolicy.share(defeatedDex: 74, level: 5, isTrainer: false, participants: 1, halved: true) == 32)
        #expect(BattleExperiencePolicy.share(defeatedDex: 74, level: 5, isTrainer: false, participants: 2, halved: true) == 16)
        #expect(BattleExperiencePolicy.share(defeatedDex: 74, level: 5, isTrainer: true, participants: 1, halved: true) == 39)
        #expect(BattleExperiencePolicy.share(defeatedDex: 74, level: 5, isTrainer: true, participants: 2, halved: true) == 19)
        #expect(BattleExperiencePolicy.share(defeatedDex: 74, level: 1, isTrainer: false, participants: 6, halved: true) == 1)
    }

    @Test func aBenchedHolderSharesTheExperienceAndBasePoints() throws {
        let fighter = pet("Bulbasaur"), holder = pet("Rattata", holding: "exp-share"), idle = pet("Oddish")
        var game = try game(roster: [fighter, holder, idle], battle: wildBattle())
        let awards = knockOut(&game)
        let half = BattleExperiencePolicy.share(defeatedDex: 16, level: 10, isTrainer: false, participants: 1, halved: true)
        #expect(awards[fighter.id] == half)
        #expect(awards[holder.id] == half)
        #expect(awards[idle.id] == nil)
        #expect(game.pokemon[1].effortValues == [0, 0, 0, 0, 0, 1])
        #expect(game.pokemon[2].effortValues == nil)
    }

    @Test func aFightingHolderTakesBothHalves() throws {
        let fighter = pet("Bulbasaur", holding: "exp-share")
        var game = try game(roster: [fighter, pet("Oddish")], battle: wildBattle())
        let awards = knockOut(&game)
        let half = BattleExperiencePolicy.share(defeatedDex: 16, level: 10, isTrainer: false, participants: 1, halved: true)
        #expect(awards[fighter.id] == half * 2)
        #expect(game.pokemon[0].effortValues == [0, 0, 0, 0, 0, 1])
    }

    /// Fainted holders get nothing and are not counted; a Lv.100 holder is counted but gets nothing.
    @Test func faintedHoldersAreLeftOutAndLevelHundredOnlyCounts() throws {
        var fainted = pet("Rattata", holding: "exp-share"); fainted.hp = 0
        let master = pet("Mewtwo", level: 100, holding: "exp-share"), holder = pet("Oddish", holding: "exp-share")
        var game = try game(roster: [pet("Bulbasaur"), fainted, master, holder], battle: wildBattle())
        let awards = knockOut(&game)
        #expect(awards[holder.id] == BattleExperiencePolicy.share(defeatedDex: 16, level: 10, isTrainer: false, participants: 2, halved: true))
        #expect(awards[fainted.id] == nil && awards[master.id] == nil)
    }

    /// Knock Off only parks the item for the battle (`knockedOffItem`), so the holder still shares.
    @Test func aKnockedOffHolderStillShares() throws {
        var holder = pet("Rattata"); holder.knockedOffItem = "exp-share"
        let fighter = pet("Bulbasaur")
        var game = try game(roster: [fighter, holder], battle: wildBattle())
        let awards = knockOut(&game)
        let half = BattleExperiencePolicy.share(defeatedDex: 16, level: 10, isTrainer: false, participants: 1, halved: true)
        #expect(awards[fighter.id] == half)
        #expect(awards[holder.id] == half)
    }

    @Test func noHolderKeepsTheWholeShare() throws {
        let fighter = pet("Bulbasaur")
        var game = try game(roster: [fighter, pet("Oddish")], battle: wildBattle())
        #expect(knockOut(&game)[fighter.id] == BattleExperiencePolicy.share(defeatedDex: 16, level: 10, isTrainer: false, participants: 1))
    }

    @Test func aBenchedHolderSharesCaptureExperienceWithoutBasePoints() throws {
        let fighter = pet("Bulbasaur"), holder = pet("Rattata", holding: "exp-share")
        var battle = wildBattle()
        battle.wild.hp = max(1, battle.wild.maxHP / 2)
        var game = try game(roster: [fighter, holder], battle: battle)
        var copy = try #require(game.battle)
        var awarded = 0
        game.awardOpponentExperience(in: &copy, captured: true) { step in
            if let award = step.experienceAward, award.pokemonID == holder.id { awarded += award.rawExperience }
        }
        let half = BattleExperiencePolicy.share(defeatedDex: 16, level: 10, isTrainer: false, participants: 1,
                                                captureHP: (battle.wild.hp, battle.wild.maxHP), halved: true)
        #expect(half > 0)
        #expect(awarded == half)
        #expect(game.pokemon[1].effortValues == nil)
    }

    /// A fighter holding the share takes both halves of the capture experience.
    @Test func aFightingHolderTakesBothCaptureHalves() throws {
        let fighter = pet("Bulbasaur", holding: "exp-share")
        var battle = wildBattle()
        battle.wild.hp = max(1, battle.wild.maxHP / 2)
        var game = try game(roster: [fighter, pet("Oddish")], battle: battle)
        var copy = try #require(game.battle)
        var awarded = 0
        game.awardOpponentExperience(in: &copy, captured: true) { step in
            if let award = step.experienceAward, award.pokemonID == fighter.id { awarded += award.rawExperience }
        }
        let half = BattleExperiencePolicy.share(defeatedDex: 16, level: 10, isTrainer: false, participants: 1,
                                                captureHP: (battle.wild.hp, battle.wild.maxHP), halved: true)
        #expect(half > 0)
        #expect(awarded == half * 2)
    }

    /// `battle_command.c:6050-6062`: the two shares are added before the trainer ×1.5, so
    /// Lv.10 Onix (154 → 77 each) gives (77 + 77) × 1.5 = 231, not 115 + 115.
    @Test func aGymFighterHoldingTheShareGetsTheBonusOnTheSum() throws {
        let fighter = pet("Bulbasaur", holding: "exp-share")
        var battle = wildBattle()
        var foe = pet("Onix", level: 10)
        foe.hp = 1
        foe.moves = battle.wild.moves
        battle.wild = foe
        battle.gym = GymChallenge(gymId: GymBadge.boulder.rawValue, remainingOpponents: [], opponentCount: 1)
        var game = try game(roster: [fighter, pet("Oddish")], battle: battle)
        #expect(knockOut(&game)[fighter.id] == 231)
    }

    /// Gauge trainers pay the wild 1.25× (docs/specs/2026-12-04-local-trainer-battles.md #12), so a
    /// fighting holder gets two halved wild shares and no trainer ×1.5.
    @Test func aGaugeTrainerFighterHoldingTheShareGetsTheWildRate() throws {
        let fighter = pet("Bulbasaur", holding: "exp-share")
        var battle = wildBattle()
        var foe = pet("Onix", level: 10)
        foe.hp = 1
        foe.moves = battle.wild.moves
        battle.wild = foe
        let trainer = try #require(LocalTrainerClass.all.first)
        battle.gym = GymChallenge(gymId: trainer.gymID, rulesVersion: LocalTrainerClass.rulesVersion,
                                  remainingOpponents: [], opponentCount: 1)
        var game = try game(roster: [fighter, pet("Oddish")], battle: battle)
        let half = BattleExperiencePolicy.share(defeatedDex: 95, level: 10, isTrainer: false, participants: 1, halved: true)
        #expect(half == 96)
        #expect(knockOut(&game)[fighter.id] == half * 2)
    }

    // MARK: Getting it

    private func gymWin(_ badge: GymBadge, cleared: [GymBadge]) throws -> TrainerGame {
        let player = pet("Mewtwo", level: 100)
        let member = try #require(GymLeaderParty.party(for: badge).members.last)
        var foe = pet(member.species, level: member.level)
        foe.hp = 1
        foe.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["speed": 6]
        battle.gym = GymChallenge(gymId: badge.rawValue, remainingOpponents: [], opponentCount: 1)
        var game = try game(roster: [player], battle: battle, badges: cleared)
        game.performLocalCommand(.strike(slot: 0))
        return game
    }

    @Test func theFirstThunderBadgeWinGivesOne() throws {
        let game = try gymWin(.thunder, cleared: [.boulder, .cascade])
        #expect(game.earnedGymBadges.last?.badge == .thunder)
        #expect(game.inventory.quantity(of: .expShare) == 1)
        #expect(game.message.hasSuffix(L10n.t("{item|을/를} 손에 넣었다!", ["item": InventoryItem.expShare.displayName])))
        let restored = try reloaded(game)
        #expect(restored.inventory.quantity(of: .expShare) == 1)
        #expect(restored.hasReceivedExpShare)
        for (badge, cleared) in [(GymBadge.boulder, [GymBadge]()), (.cascade, [.boulder])] {
            #expect(try gymWin(badge, cleared: cleared).inventory.quantity(of: .expShare) == 0)
        }
    }

    @Test func savesWithThreeBadgesGetOneOnceOnLoad() throws {
        let game = try game(roster: [pet("Bulbasaur")], badges: [.boulder, .cascade, .thunder])
        #expect(game.inventory.quantity(of: .expShare) == 1)
        #expect(game.hasReceivedExpShare)
        #expect(try reloaded(game).inventory.quantity(of: .expShare) == 1)

        // It cannot be tossed; a bag that lost it some other way does not get another.
        var lost = game
        _ = lost.inventory.consume(.expShare)
        #expect(try reloaded(lost).inventory.quantity(of: .expShare) == 0)

        #expect(try self.game(roster: [pet("Bulbasaur")], badges: [.boulder, .cascade]).inventory.quantity(of: .expShare) == 0)
        let server = try self.game(roster: [pet("Bulbasaur")], badges: [.boulder, .cascade, .thunder], extra: ["serverAuthority": true])
        #expect(server.inventory.quantity(of: .expShare) == 0)
        let synced = try self.game(roster: [pet("Bulbasaur")], badges: [.boulder, .cascade, .thunder], extra: ["activitySyncVersion": 1])
        #expect(synced.inventory.quantity(of: .expShare) == 0)
    }

    // MARK: Not losing it

    /// Like HGSS Mail ("Please remove the Mail."), a holder cannot be released from the party, a box or the full-party
    /// choice (2026-12-06 user decision).
    @Test func aHolderCannotBeReleased() throws {
        let holder = pet("Rattata", holding: "exp-share")
        var game = try game(roster: [pet("Bulbasaur"), holder])
        #expect(game.release(at: .party(1)) == .holdsExpShare)
        #expect(game.pokemon.map(\.id).contains(holder.id))
        #expect(game.deposit(partyIndex: 1, toBox: 0) == nil)
        let slot = try #require(game.storage.boxes[0].slots.firstIndex { $0?.id == holder.id })
        #expect(game.release(at: .box(0, slot)) == .holdsExpShare)
        #expect(game.storage.boxes[0].slots[slot]?.id == holder.id)

        var overflow = try self.game(roster: [pet("Bulbasaur")] + (0..<6).map { _ in pet("Oddish") } + [holder])
        overflow.resolveRosterRelease(releasing: holder.id)
        #expect(overflow.pokemon.map(\.id).contains(holder.id))
        #expect(overflow.message == StorageRejection.holdsExpShare.message)

        var potion = try self.game(roster: [pet("Bulbasaur"), pet("Rattata", holding: "potion")])
        #expect(potion.release(at: .party(1)) == nil)
        #expect(potion.inventory == (try self.game(roster: [pet("Bulbasaur")])).inventory)
    }

    /// The player's Fling, Trick and Switcheroo fail while the user holds it, so it never leaves the party in battle.
    @Test func battleMovesCannotTakeIt() throws {
        for (move, targetItem) in [(374, nil), (271, "potion"), (415, "potion")] as [(Int, String?)] {
            var user = GamePokemon(species: "Snorlax", level: 50)
            var random = LocalBattleRandom(state: 1)
            user.refreshLocalStats(random: &random)
            user.ability = nil
            user.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
            user.heldItem = "exp-share"
            var wild = GamePokemon(species: "Snorlax", level: 50)
            wild.refreshLocalStats(random: &random)
            wild.ability = nil
            wild.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
            wild.heldItem = targetItem
            var battle = BattleState(wild: wild, log: "")
            battle.localRandomState = 1
            LocalCombat.turn(player: &user, battle: &battle, slot: 0)
            #expect(user.heldItem == "exp-share", "move \(move)")
            #expect(battle.wild.heldItem == targetItem, "move \(move)")
            #expect(battle.playerConditions?["recycle-item"] == nil, "move \(move)")
        }
    }

    @Test func tradingAHolderAwayKeepsItEvenIfTheTradeIsUndone() throws {
        var gold = TrainerGame(), lyra = TrainerGame()
        gold.setTrainer(name: "Gold", appearance: .male); gold.chooseLocalStarter("Squirtle", seed: 1)
        lyra.setTrainer(name: "Lyra", appearance: .female); lyra.chooseLocalStarter("Charmander", seed: 2)
        let holderID = try #require(gold.activeID)
        gold.pokemon[0].heldItem = "exp-share"
        #expect(try #require(gold.pokemonForTrade(holderID)).heldItem == nil)
        let lyraID = try #require(lyra.activeID)
        let incoming = try #require(lyra.pokemonForTrade(lyraID))
        let record = (id: UUID(), peer: UUID())
        #expect(gold.trade(giving: holderID, receiving: incoming, record: record) == nil)
        #expect(gold.inventory.quantity(of: .expShare) == 1)
        let undone = gold.undoTrade(record.id)
        #expect(undone)
        #expect(gold.pokemon[0].id == holderID && gold.pokemon[0].heldItem == nil)
        #expect(gold.inventory.quantity(of: .expShare) == 1)
    }
}
