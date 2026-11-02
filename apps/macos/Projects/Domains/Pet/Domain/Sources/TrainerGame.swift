import Foundation

public struct GamePokemon: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var progression: PetProgression
    public var hp: Int
    public var moves: [GameMove]

    public var maxHP: Int { 20 + progression.profile.level * 2 }
    public var name: String { progression.profile.speciesName }

    public init(species: String, level: Int = 5, id: UUID = UUID()) {
        self.id = id
        progression = PetProgression(profile: PetProfile(speciesName: species, level: level, experience: level * 100))
        hp = 20 + level * 2
        moves = [.init(name: "Tackle", power: 40, pp: 35, maxPP: 35)]
    }
}

public struct GameMove: Codable, Equatable, Sendable {
    public let name: String
    public let power: Int
    public var pp: Int
    public let maxPP: Int

    public init(name: String, power: Int, pp: Int, maxPP: Int) {
        self.name = name
        self.power = power
        self.pp = pp
        self.maxPP = maxPP
    }
}

public struct WildEncounter: Codable, Equatable, Sendable {
    public var pokemon: GamePokemon
    public let createdAt: Date
}

public struct BattleState: Codable, Equatable, Sendable {
    public var wild: GamePokemon
    public var log: String
}

public struct TrainerGame: Codable, Equatable, Sendable {
    public private(set) var pokemon: [GamePokemon] = []
    public private(set) var activeID: UUID?
    public private(set) var money = 3_000
    public private(set) var balls = 5
    public private(set) var potions = 2
    public private(set) var ethers = 1
    public private(set) var lastFreeRestAt: Date?
    public private(set) var processedTokens = -1
    public private(set) var encounterXP = 0
    public private(set) var pendingEncounter: WildEncounter?
    public private(set) var battle: BattleState?
    public private(set) var lastResolvedAt: Date?
    public private(set) var message = ""

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case pokemon, activeID, money, balls, potions, ethers, lastFreeRestAt
        case processedTokens, encounterXP, pendingEncounter, battle, lastResolvedAt, message
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        pokemon = try values.decode([GamePokemon].self, forKey: .pokemon)
        activeID = try values.decodeIfPresent(UUID.self, forKey: .activeID)
        money = try values.decode(Int.self, forKey: .money)
        balls = try values.decode(Int.self, forKey: .balls)
        potions = try values.decodeIfPresent(Int.self, forKey: .potions) ?? 2
        ethers = try values.decodeIfPresent(Int.self, forKey: .ethers) ?? 1
        lastFreeRestAt = try values.decodeIfPresent(Date.self, forKey: .lastFreeRestAt)
        processedTokens = try values.decode(Int.self, forKey: .processedTokens)
        encounterXP = try values.decode(Int.self, forKey: .encounterXP)
        pendingEncounter = try values.decodeIfPresent(WildEncounter.self, forKey: .pendingEncounter)
        battle = try values.decodeIfPresent(BattleState.self, forKey: .battle)
        lastResolvedAt = try values.decodeIfPresent(Date.self, forKey: .lastResolvedAt)
        message = try values.decode(String.self, forKey: .message)
    }

    public var active: GamePokemon? { pokemon.first { $0.id == activeID } }

    public mutating func chooseStarter(_ species: String) {
        guard pokemon.isEmpty, ["Bulbasaur", "Charmander", "Squirtle"].contains(species) else { return }
        let starter = GamePokemon(species: species)
        pokemon = [starter]
        activeID = starter.id
    }

    public mutating func chooseActive(_ id: UUID) {
        guard pokemon.contains(where: { $0.id == id }), battle == nil else { return }
        activeID = id
    }

    public mutating func applyTokens(_ total: Int, now: Date = Date()) -> Bool {
        guard activeID != nil else { return false }
        if processedTokens < 0 {
            processedTokens = max(0, total)
            return false
        }
        guard total > processedTokens else { return createEncounterIfReady(now: now) }
        let oldXP = processedTokens / 100
        let newXP = total / 100
        processedTokens = total
        let gained = newXP - oldXP
        guard gained > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return false }
        let events = pokemon[index].progression.applyTokenDelta(gained * 100)
        for event in events {
            if case let .learnedMove(name, _) = event,
               !pokemon[index].moves.contains(where: { $0.name == name }) {
                if pokemon[index].moves.count == 4 { pokemon[index].moves.removeFirst() }
                pokemon[index].moves.append(GameMove(name: name, power: 40, pp: 20, maxPP: 20))
            }
        }
        encounterXP += gained
        return createEncounterIfReady(now: now)
    }

    @discardableResult public mutating func createEncounterIfReady(now: Date = Date()) -> Bool {
        guard encounterXP >= 100, pendingEncounter == nil, battle == nil,
              lastResolvedAt.map({ now.timeIntervalSince($0) >= 1_200 }) ?? true,
              let active else { return false }
        encounterXP -= 100
        let ordinaryDex = KantoSpecies.catalog.filter { ![144, 145, 146, 150, 151].contains($0.dexNumber) }
        let dex = ordinaryDex[(processedTokens / 10_000) % ordinaryDex.count].dexNumber
        guard let species = KantoSpecies.species(dexNumber: dex) else { return false }
        pendingEncounter = WildEncounter(pokemon: GamePokemon(species: species.name, level: max(2, active.progression.profile.level - 1)), createdAt: now)
        message = "Wild \(species.name) appeared!"
        return true
    }

    public mutating func startBattle() {
        guard let encounter = pendingEncounter else { return }
        battle = BattleState(wild: encounter.pokemon, log: "Wild \(encounter.pokemon.name) appeared!")
        pendingEncounter = nil
    }

    public mutating func runAway(now: Date = Date()) {
        guard pendingEncounter != nil else { return }
        pendingEncounter = nil
        lastResolvedAt = now
        message = "Escaped from the wild Pokémon."
    }

    public mutating func useMove(at slot: Int, now: Date = Date()) {
        guard var battle, battle.wild.hp > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }),
              pokemon[index].moves.indices.contains(slot), pokemon[index].moves[slot].pp > 0 else { return }
        pokemon[index].moves[slot].pp -= 1
        let level = pokemon[index].progression.profile.level
        let power = pokemon[index].moves[slot].power
        let damage = max(1, (2 * level / 5 + 2) * power / 50 + 2)
        battle.wild.hp = max(0, battle.wild.hp - damage)
        battle.log = "\(pokemon[index].name) used \(pokemon[index].moves[slot].name)!"
        if battle.wild.hp == 0 {
            money += max(50, battle.wild.progression.profile.level * 20)
            battle.log = "Victory! Capture with a Poké Ball or let it go."
        } else {
            pokemon[index].hp = max(0, pokemon[index].hp - max(1, battle.wild.progression.profile.level / 2 + 2))
            if pokemon[index].hp == 0 {
                let loss = money / 10
                money -= loss
                pokemon[index].hp = pokemon[index].maxHP
                self.battle = nil
                lastResolvedAt = now
                message = "Lost the battle and ¥\(loss)."
                return
            }
        }
        self.battle = battle
    }

    public mutating func resolveVictory(capture: Bool, now: Date = Date()) {
        guard let battle, battle.wild.hp == 0 else { return }
        if capture && balls > 0 {
            balls -= 1
            var caught = battle.wild
            caught.hp = caught.maxHP
            pokemon.append(caught)
            message = "Caught \(caught.name)!"
        } else {
            message = "Encounter complete"
        }
        self.battle = nil
        lastResolvedAt = now
    }

    public mutating func buyBall() {
        guard money >= 200 else { return }
        money -= 200
        balls += 1
    }

    public mutating func buyPotion() {
        guard money >= 300 else { return }
        money -= 300
        potions += 1
    }

    public mutating func buyEther() {
        guard money >= 400 else { return }
        money -= 400
        ethers += 1
    }

    public mutating func usePotion() {
        guard potions > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }),
              pokemon[index].hp < pokemon[index].maxHP, battle == nil else { return }
        potions -= 1
        pokemon[index].hp = min(pokemon[index].maxHP, pokemon[index].hp + 20)
    }

    public mutating func useEther() {
        guard ethers > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }),
              battle == nil, pokemon[index].moves.contains(where: { $0.pp < $0.maxPP }) else { return }
        ethers -= 1
        for slot in pokemon[index].moves.indices {
            pokemon[index].moves[slot].pp = min(pokemon[index].moves[slot].maxPP, pokemon[index].moves[slot].pp + 10)
        }
    }

    public mutating func freeRest(now: Date = Date()) {
        guard battle == nil, lastFreeRestAt.map({ now.timeIntervalSince($0) >= 1_200 }) ?? true,
              let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return }
        pokemon[index].hp = pokemon[index].maxHP
        for slot in pokemon[index].moves.indices {
            pokemon[index].moves[slot].pp = pokemon[index].moves[slot].maxPP
        }
        lastFreeRestAt = now
        message = "Rested and restored HP/PP."
    }

    public mutating func acceptEvolution() {
        guard let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return }
        guard pokemon[index].progression.pendingEvolution != nil else { return }
        let events = pokemon[index].progression.acceptPendingEvolution()
        for event in events {
            if case let .learnedMove(name, _) = event,
               !pokemon[index].moves.contains(where: { $0.name == name }) {
                if pokemon[index].moves.count == 4 { pokemon[index].moves.removeFirst() }
                pokemon[index].moves.append(GameMove(name: name, power: 40, pp: 20, maxPP: 20))
            }
        }
        message = "축하합니다! \(pokemon[index].name)(으)로 진화했습니다!"
    }

    public mutating func cancelEvolution() {
        guard let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return }
        guard pokemon[index].progression.pendingEvolution != nil else { return }
        _ = pokemon[index].progression.cancelPendingEvolution()
        message = "진화를 멈췄습니다."
    }
}
