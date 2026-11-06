import Foundation

public struct MoveLearningState: Codable, Equatable, Sendable {
    public let catalogVersion: String
    public let level: Int
    public let species: Int
    public let processed: [Int]
    public let pending: [GameMove]
}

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
        guard serverStats == nil,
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
        learning = MoveLearningState(catalogVersion: "hgss-local-v1", level: progression.profile.level,
                                    species: dex, processed: processed, pending: pending)
    }

    private enum CodingKeys: String, CodingKey { case id, progression, hp, moves, status, serverStats, learning, ability }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        progression = try values.decode(PetProgression.self, forKey: .progression)
        hp = try values.decode(Int.self, forKey: .hp)
        moves = try values.decode([GameMove].self, forKey: .moves)
        status = try values.decodeIfPresent(BattleStatus.self, forKey: .status)
        serverStats = try values.decodeIfPresent(ServerStats.self, forKey: .serverStats)
        learning = try values.decodeIfPresent(MoveLearningState.self, forKey: .learning)
        ability = try values.decodeIfPresent(GameAbility.self, forKey: .ability)
    }
}

public struct GameMove: Codable, Equatable, Sendable {
    public let moveId: Int?
    public let displayName: String?
    public let type: String?
    public let damageClass: String?
    public let supported: Bool?
    public let name: String
    public let power: Int
    public var pp: Int
    public private(set) var maxPP: Int
    public let basePP: Int
    public private(set) var ppUps: Int

    public init(name: String, power: Int, pp: Int, maxPP: Int) {
        self.name = name
        self.power = power
        self.pp = pp
        self.maxPP = maxPP
        basePP = maxPP
        ppUps = 0
        moveId = nil; displayName = nil; type = nil; damageClass = nil; supported = nil
    }

    private enum CodingKeys: String, CodingKey { case name, power, pp, maxPP, basePP, ppUps, moveId, displayName, type, damageClass, supported }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        power = try values.decode(Int.self, forKey: .power)
        pp = try values.decode(Int.self, forKey: .pp)
        maxPP = try values.decode(Int.self, forKey: .maxPP)
        basePP = try values.decodeIfPresent(Int.self, forKey: .basePP) ?? maxPP
        ppUps = try values.decodeIfPresent(Int.self, forKey: .ppUps) ?? 0
        moveId = try values.decodeIfPresent(Int.self, forKey: .moveId)
        displayName = try values.decodeIfPresent(String.self, forKey: .displayName)
        type = try values.decodeIfPresent(String.self, forKey: .type)
        damageClass = try values.decodeIfPresent(String.self, forKey: .damageClass)
        supported = try values.decodeIfPresent(Bool.self, forKey: .supported)
    }

    public mutating func applyPPUp() -> Bool {
        guard ppUps < 3 else { return false }
        ppUps += 1
        let increasedMax = basePP + (basePP / 5) * ppUps
        pp += max(0, increasedMax - maxPP)
        maxPP = increasedMax
        return true
    }
}

public struct WildEncounter: Codable, Equatable, Sendable {
    public var pokemon: GamePokemon
    public let createdAt: Date
}

public struct BattleState: Codable, Equatable, Sendable {
    public var gym: GymChallenge?
    public var weather: BattleWeatherState?
    public var opponentPolicy: String?
    public var rulesVersion: String?
    public var playerStages: [String: Int]?
    public var opponentStages: [String: Int]?
    public var playerConditions: [String: Int]?
    public var opponentConditions: [String: Int]?
    public var wild: GamePokemon
    public var log: String
    public var captureAttempts: Int

    public init(wild: GamePokemon, log: String, captureAttempts: Int = 0) {
        self.wild = wild
        self.log = log
        self.captureAttempts = captureAttempts
        rulesVersion = nil; playerStages = nil; opponentStages = nil; playerConditions = nil; opponentConditions = nil
    }

    private enum CodingKeys: String, CodingKey { case wild, log, captureAttempts, rulesVersion, playerStages, opponentStages, playerConditions, opponentConditions, weather, opponentPolicy, gym }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        wild = try values.decode(GamePokemon.self, forKey: .wild)
        log = try values.decode(String.self, forKey: .log)
        captureAttempts = try values.decodeIfPresent(Int.self, forKey: .captureAttempts) ?? 0
        rulesVersion = try values.decodeIfPresent(String.self, forKey: .rulesVersion)
        playerStages = try values.decodeIfPresent([String: Int].self, forKey: .playerStages)
        opponentStages = try values.decodeIfPresent([String: Int].self, forKey: .opponentStages)
        playerConditions = try values.decodeIfPresent([String: Int].self, forKey: .playerConditions)
        opponentConditions = try values.decodeIfPresent([String: Int].self, forKey: .opponentConditions)
        gym = try values.decodeIfPresent(GymChallenge.self, forKey: .gym)
        weather = try values.decodeIfPresent(BattleWeatherState.self, forKey: .weather)
        opponentPolicy = try values.decodeIfPresent(String.self, forKey: .opponentPolicy)
    }
}

public struct TrainerGame: Codable, Equatable, Sendable {
    public private(set) var serverAuthority = false
    public private(set) var activitySyncVersion = 0
    public private(set) var encounterEpochId: String?
    public private(set) var activityRemainder: Int64 = 0
    public private(set) var battleControlDeviceId: String?
    public private(set) var battleControlGeneration: Int64 = 0
    public private(set) var encounterNotificationClaimed = false
    public static let maximumPokemonCount = 6
    public private(set) var pokemon: [GamePokemon] = []
    public private(set) var pendingCapturedPokemon: GamePokemon?
    public private(set) var activeID: UUID?
    public private(set) var money = 3_000
    public private(set) var inventory = Inventory(stacks: [.pokeBall: 5, .potion: 2, .ether: 1])
    public private(set) var earnedGymBadges: [EarnedGymBadge] = []
    public private(set) var gymProgress: GymProgress?
    public private(set) var caughtSpecies: [Int] = []
    public private(set) var legendaryEncounterCount = 0
    public private(set) var lastFreeRestAt: Date?
    public private(set) var processedTokens = -1
    public private(set) var encounterXP = 0
    public private(set) var encounterProgressRemainder = 0
    public private(set) var encounterProgressVersion: String?
    public private(set) var pendingEncounter: WildEncounter?
    public private(set) var battle: BattleState?
    public private(set) var lastResolvedAt: Date?
    public private(set) var message = ""

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case serverAuthority
        case activitySyncVersion, encounterEpochId, activityRemainder, battleControlDeviceId, battleControlGeneration, encounterNotificationClaimed
        case pokemon, pendingCapturedPokemon, activeID, money, inventory, balls, potions, ethers, earnedGymBadges, lastFreeRestAt
        case gymProgress, caughtSpecies, legendaryEncounterCount
        case encounterProgressRemainder, encounterProgressVersion
        case processedTokens, encounterXP, pendingEncounter, battle, lastResolvedAt, message
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        serverAuthority = try values.decodeIfPresent(Bool.self, forKey: .serverAuthority) ?? false
        activitySyncVersion = try values.decodeIfPresent(Int.self, forKey: .activitySyncVersion) ?? 0
        encounterEpochId = try values.decodeIfPresent(String.self, forKey: .encounterEpochId)
        activityRemainder = try values.decodeIfPresent(Int64.self, forKey: .activityRemainder) ?? 0
        battleControlDeviceId = try values.decodeIfPresent(String.self, forKey: .battleControlDeviceId)
        battleControlGeneration = try values.decodeIfPresent(Int64.self, forKey: .battleControlGeneration) ?? 0
        encounterNotificationClaimed = try values.decodeIfPresent(Bool.self, forKey: .encounterNotificationClaimed) ?? false
        pokemon = try values.decode([GamePokemon].self, forKey: .pokemon)
        pendingCapturedPokemon = try values.decodeIfPresent(GamePokemon.self, forKey: .pendingCapturedPokemon)
        activeID = try values.decodeIfPresent(UUID.self, forKey: .activeID)
        money = try values.decode(Int.self, forKey: .money)
        let legacyBalls = try values.decodeIfPresent(Int.self, forKey: .balls) ?? 5
        let legacyPotions = try values.decodeIfPresent(Int.self, forKey: .potions) ?? 2
        let legacyEthers = try values.decodeIfPresent(Int.self, forKey: .ethers) ?? 1
        inventory = try values.decodeIfPresent(Inventory.self, forKey: .inventory) ?? Inventory(stacks: [
            .pokeBall: legacyBalls,
            .potion: legacyPotions,
            .ether: legacyEthers,
        ])
        earnedGymBadges = try values.decodeIfPresent([EarnedGymBadge].self, forKey: .earnedGymBadges) ?? []
        gymProgress = try values.decodeIfPresent(GymProgress.self, forKey: .gymProgress)
        caughtSpecies = try values.decodeIfPresent([Int].self, forKey: .caughtSpecies) ?? []
        legendaryEncounterCount = try values.decodeIfPresent(Int.self, forKey: .legendaryEncounterCount) ?? 0
        lastFreeRestAt = try values.decodeIfPresent(Date.self, forKey: .lastFreeRestAt)
        processedTokens = try values.decode(Int.self, forKey: .processedTokens)
        encounterXP = try values.decode(Int.self, forKey: .encounterXP)
        encounterProgressRemainder = try values.decodeIfPresent(Int.self, forKey: .encounterProgressRemainder) ?? 0
        encounterProgressVersion = try values.decodeIfPresent(String.self, forKey: .encounterProgressVersion)
        pendingEncounter = try values.decodeIfPresent(WildEncounter.self, forKey: .pendingEncounter)
        battle = try values.decodeIfPresent(BattleState.self, forKey: .battle)
        lastResolvedAt = try values.decodeIfPresent(Date.self, forKey: .lastResolvedAt)
        message = try values.decode(String.self, forKey: .message)
        encounterXP = pendingEncounter != nil || battle != nil || pendingCapturedPokemon != nil
            ? 0 : min(75, max(0, encounterXP))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(serverAuthority, forKey: .serverAuthority)
        try values.encode(activitySyncVersion, forKey: .activitySyncVersion)
        try values.encodeIfPresent(encounterEpochId, forKey: .encounterEpochId)
        try values.encode(activityRemainder, forKey: .activityRemainder)
        try values.encodeIfPresent(battleControlDeviceId, forKey: .battleControlDeviceId)
        try values.encode(battleControlGeneration, forKey: .battleControlGeneration)
        try values.encode(encounterNotificationClaimed, forKey: .encounterNotificationClaimed)
        try values.encode(pokemon, forKey: .pokemon)
        try values.encodeIfPresent(pendingCapturedPokemon, forKey: .pendingCapturedPokemon)
        try values.encodeIfPresent(activeID, forKey: .activeID)
        try values.encode(money, forKey: .money)
        try values.encode(inventory, forKey: .inventory)
        try values.encode(earnedGymBadges, forKey: .earnedGymBadges)
        try values.encodeIfPresent(gymProgress, forKey: .gymProgress)
        try values.encode(caughtSpecies, forKey: .caughtSpecies)
        try values.encode(legendaryEncounterCount, forKey: .legendaryEncounterCount)
        try values.encodeIfPresent(lastFreeRestAt, forKey: .lastFreeRestAt)
        try values.encode(processedTokens, forKey: .processedTokens)
        try values.encode(encounterXP, forKey: .encounterXP)
        try values.encode(encounterProgressRemainder, forKey: .encounterProgressRemainder)
        try values.encodeIfPresent(encounterProgressVersion, forKey: .encounterProgressVersion)
        try values.encodeIfPresent(pendingEncounter, forKey: .pendingEncounter)
        try values.encodeIfPresent(battle, forKey: .battle)
        try values.encodeIfPresent(lastResolvedAt, forKey: .lastResolvedAt)
        try values.encode(message, forKey: .message)
    }

    public var active: GamePokemon? { pokemon.first { $0.id == activeID } }

    /// Display-only growth estimate. Never persist or PUT this copy as authoritative state.
    public func activityPreview(credits: Int64) -> TrainerGame {
        guard credits > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return self }
        var preview = self
        let boundedCredits = min(credits, Int64(Int.max / 100))
        _ = preview.pokemon[index].progression.applyTokenDelta(Int(boundedCredits) * 100)
        return preview
    }
    public func requiresRosterCapacityResolution(maximumPokemonCount: Int = Self.maximumPokemonCount) -> Bool {
        pendingCapturedPokemon != nil || pokemon.count > maximumPokemonCount
    }

    public var verifiedGymBadgeTier: Int { gymProgress?.verifiedTier ?? 0 }
    public var gymBadgeTier: Int { serverAuthority ? verifiedGymBadgeTier : earnedGymBadges.count }
    public var balls: Int { inventory.quantity(of: .pokeBall) }
    public var potions: Int { inventory.quantity(of: .potion) }
    public var ethers: Int { inventory.quantity(of: .ether) }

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

    public mutating func establishTokenBaseline(_ total: Int, resetsGrowth: Bool) {
        processedTokens = max(0, total)
        if resetsGrowth {
            for index in pokemon.indices {
                let species = pokemon[index].name
                pokemon[index].progression = PetProgression(profile: PetProfile(speciesName: species, level: 5, experience: 500))
                if !serverAuthority {
                    pokemon[index].learning = nil
                    pokemon[index].reconcileLocalMoves()
                }
                pokemon[index].hp = pokemon[index].maxHP
            }
            encounterXP = 0
            pendingEncounter = nil
            battle = nil
        }
    }

    public mutating func applyTokens(_ total: Int, now: Date = Date(), createsLocalEncounter: Bool = true) -> Bool {
        guard activeID != nil else { return false }
        let encounterInProgress = pendingEncounter != nil || battle != nil || pendingCapturedPokemon != nil
        encounterXP = encounterInProgress ? 0 : min(75, encounterXP)
        if processedTokens < 0 {
            processedTokens = max(0, total)
            return false
        }
        guard total > processedTokens else { return createsLocalEncounter && createEncounterIfReady(now: now) }
        let oldXP = processedTokens / 100
        let newXP = total / 100
        processedTokens = total
        let gained = newXP - oldXP
        guard gained > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return false }
        let previousMaximum = pokemon[index].maxHP
        if !serverAuthority { pokemon[index].reconcileLocalMoves() }
        _ = pokemon[index].progression.applyTokenDelta(gained * 100, now: now)
        if !serverAuthority { pokemon[index].reconcileLocalMoves() }
        if pokemon[index].hp > 0 {
            pokemon[index].hp += max(0, pokemon[index].maxHP - previousMaximum)
        }
        if !encounterInProgress { encounterXP += min(gained, 75 - encounterXP) }
        return createsLocalEncounter && createEncounterIfReady(now: now)
    }

    @discardableResult public mutating func createEncounterIfReady(now: Date = Date()) -> Bool {
        guard encounterXP >= 75, pendingEncounter == nil, battle == nil, pendingCapturedPokemon == nil,
              lastResolvedAt.map({ now.timeIntervalSince($0) >= 1_200 }) ?? true,
              let active else { return false }
        encounterXP = 0
        let species = LocalWildEncounterPolicy.species(for: Int.random(in: 0..<LocalWildEncounterPolicy.totalWeight))
        pendingEncounter = WildEncounter(pokemon: GamePokemon(species: species.name, level: max(2, active.progression.profile.level - 1)), createdAt: now)
        message = "Wild \(species.name) appeared!"
        return true
    }

    public mutating func startBattle(maximumPokemonCount: Int = Self.maximumPokemonCount) {
        guard !requiresRosterCapacityResolution(maximumPokemonCount: maximumPokemonCount), let encounter = pendingEncounter else { return }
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
            battle.log = "Victory! The wild Pokémon fainted."
        } else if resolveOpponentTurn(&battle, activeIndex: index, now: now) {
            return
        }
        self.battle = battle
    }

    @discardableResult
    public mutating func throwBall(_ ball: InventoryItem, maximumPokemonCount: Int = Self.maximumPokemonCount, now: Date = Date()) -> CaptureResolution? {
        guard !requiresRosterCapacityResolution(maximumPokemonCount: maximumPokemonCount), ball.category == .balls, var battle, battle.wild.hp > 0,
              inventory.consume(ball), let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return nil }
        battle.captureAttempts += 1
        let resolution = CapturePolicy.resolve(
            currentHP: battle.wild.hp,
            maxHP: battle.wild.maxHP,
            baseCatchRate: battle.wild.baseCatchRate,
            ball: ball,
            status: battle.wild.status,
            seed: "\(battle.wild.id.uuidString):\(battle.captureAttempts):\(ball.rawValue)",
        )
        if resolution.success {
            var caught = battle.wild
            caught.hp = caught.maxHP
            if pokemon.count < maximumPokemonCount {
                pokemon.append(caught)
            } else {
                pendingCapturedPokemon = caught
            }
            money += max(50, caught.progression.profile.level * 20)
            self.battle = nil
            lastResolvedAt = now
            message = pokemon.count == maximumPokemonCount && pendingCapturedPokemon != nil
                ? "Caught \(caught.name)! Choose one Pokémon to release before adding it to your roster."
                : "Caught \(caught.name) with \(ball.displayName)!"
            return resolution
        }
        battle.log = "\(ball.displayName) shook \(resolution.shakes) times. \(battle.wild.name) broke free!"
        if resolveOpponentTurn(&battle, activeIndex: index, now: now) { return resolution }
        self.battle = battle
        return resolution
    }

    public mutating func resolveRosterRelease(releasing id: UUID, maximumPokemonCount: Int = Self.maximumPokemonCount) {
        if let pending = pendingCapturedPokemon {
            if id == pending.id {
                pendingCapturedPokemon = nil
                message = "Released the newly caught \(pending.name)."
                return
            }
            guard pokemon.count == maximumPokemonCount,
                  let index = pokemon.firstIndex(where: { $0.id == id }) else { return }
            let released = pokemon.remove(at: index)
            pokemon.append(pending)
            if activeID == released.id { activeID = pending.id }
            pendingCapturedPokemon = nil
            message = "Released \(released.name) and added \(pending.name) to the roster."
            return
        }

        // Older local saves may already contain more than six Pokémon; retain them until the player chooses whom to release.
        guard pokemon.count > maximumPokemonCount,
              let index = pokemon.firstIndex(where: { $0.id == id }) else { return }
        let released = pokemon.remove(at: index)
        if activeID == released.id { activeID = pokemon.first?.id }
        message = "Released \(released.name)."
    }

    public mutating func resolveVictory(capture: Bool, now: Date = Date()) {
        guard let battle, battle.wild.hp == 0 else { return }
        message = capture ? "A fainted Pokémon cannot be captured." : "Encounter complete"
        self.battle = nil
        lastResolvedAt = now
    }

    @discardableResult
    public mutating func purchase(_ item: InventoryItem) -> Bool {
        guard let active,
              let offer = StoreCatalog.offer(for: item),
              offer.isUnlocked(badgeTier: gymBadgeTier, petLevel: active.progression.profile.level),
              money >= offer.price else { return false }
        money -= offer.price
        inventory.add(item)
        message = "Bought \(item.displayName)!"
        return true
    }

    public mutating func buyBall() { _ = purchase(.pokeBall) }
    public mutating func buyPotion() { _ = purchase(.potion) }
    public mutating func buyEther() { _ = purchase(.ether) }

    @discardableResult
    public mutating func useItem(_ item: InventoryItem, moveSlot: Int? = nil, now: Date = Date()) -> Bool {
        if battle != nil { return useBattleItem(item, moveSlot: moveSlot, now: now) }
        guard let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return false }
        if let healingAmount = item.healingAmount {
            guard pokemon[index].hp < pokemon[index].maxHP, inventory.consume(item) else { return false }
            let amount = healingAmount == .max ? pokemon[index].maxHP : healingAmount
            pokemon[index].hp = min(pokemon[index].maxHP, pokemon[index].hp + amount)
            message = "Used \(item.displayName)."
            return true
        }
        if let restoreAmount = item.ppRestoreAmount {
            guard let slot = resolvedMoveSlot(moveSlot, for: index), inventory.consume(item) else { return false }
            let amount = restoreAmount == .max ? pokemon[index].moves[slot].maxPP : restoreAmount
            pokemon[index].moves[slot].pp = min(pokemon[index].moves[slot].maxPP, pokemon[index].moves[slot].pp + amount)
            message = "Used \(item.displayName)."
            return true
        }
        if let status = pokemon[index].status, item.cures(status), inventory.consume(item) {
            pokemon[index].status = nil
            message = "Used \(item.displayName)."
            return true
        }
        guard item == .ppUp,
              let slot = moveSlot,
              pokemon[index].moves.indices.contains(slot),
              inventory.quantity(of: item) > 0,
              pokemon[index].moves[slot].applyPPUp() else { return false }
        _ = inventory.consume(item)
        message = "Raised \(pokemon[index].moves[slot].name)'s max PP."
        return true
    }

    @discardableResult
    public mutating func useBattleItem(_ item: InventoryItem, moveSlot: Int? = nil, now: Date = Date()) -> Bool {
        guard var battle, battle.wild.hp > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return false }
        if let healingAmount = item.healingAmount {
            guard pokemon[index].hp < pokemon[index].maxHP, inventory.consume(item) else { return false }
            let amount = healingAmount == .max ? pokemon[index].maxHP : healingAmount
            pokemon[index].hp = min(pokemon[index].maxHP, pokemon[index].hp + amount)
            battle.log = "Used \(item.displayName)!"
        } else if let restoreAmount = item.ppRestoreAmount {
            guard let slot = resolvedMoveSlot(moveSlot, for: index), inventory.consume(item) else { return false }
            let amount = restoreAmount == .max ? pokemon[index].moves[slot].maxPP : restoreAmount
            pokemon[index].moves[slot].pp = min(pokemon[index].moves[slot].maxPP, pokemon[index].moves[slot].pp + amount)
            battle.log = "Used \(item.displayName)!"
        } else if let status = pokemon[index].status, item.cures(status), inventory.consume(item) {
            pokemon[index].status = nil
            battle.log = "Used \(item.displayName)!"
        } else {
            return false
        }
        if resolveOpponentTurn(&battle, activeIndex: index, now: now) { return true }
        self.battle = battle
        return true
    }

    /// Battle resolution adapter for a future local or server-authoritative gym battle.
    @discardableResult
    public mutating func applyGymBattleResult(_ result: GymBattleResult) -> Bool {
        guard !serverAuthority, result.outcome == .victory,
              let expected = GymBadge.next(after: earnedGymBadges.count), expected == result.badge else { return false }
        earnedGymBadges.append(EarnedGymBadge(badge: result.badge, earnedAt: result.resolvedAt))
        message = "Earned the \(result.badge.displayName)!"
        return true
    }

    /// Domain entry point for a future move-effect resolver. It deliberately does not award XP or badges.
    @discardableResult
    public mutating func applyStatus(_ status: BattleStatus, to pokemonID: UUID) -> Bool {
        if let activeIndex = pokemon.firstIndex(where: { $0.id == pokemonID }) {
            pokemon[activeIndex].status = status
            return true
        }
        guard var battle, battle.wild.id == pokemonID else { return false }
        battle.wild.status = status
        self.battle = battle
        return true
    }

    public mutating func usePotion() { _ = useItem(.potion) }
    public mutating func useEther() { _ = useItem(.ether) }

    private func resolvedMoveSlot(_ requestedSlot: Int?, for pokemonIndex: Int) -> Int? {
        if let requestedSlot, pokemon[pokemonIndex].moves.indices.contains(requestedSlot),
           pokemon[pokemonIndex].moves[requestedSlot].pp < pokemon[pokemonIndex].moves[requestedSlot].maxPP {
            return requestedSlot
        }
        return pokemon[pokemonIndex].moves.indices.first { pokemon[pokemonIndex].moves[$0].pp < pokemon[pokemonIndex].moves[$0].maxPP }
    }

    private mutating func resolveOpponentTurn(_ battle: inout BattleState, activeIndex: Int, now: Date) -> Bool {
        let damage = max(1, battle.wild.progression.profile.level / 2 + 2)
        pokemon[activeIndex].hp = max(0, pokemon[activeIndex].hp - damage)
        if pokemon[activeIndex].hp > 0 { return false }
        let loss = money / 10
        money -= loss
        pokemon[activeIndex].hp = pokemon[activeIndex].maxHP
        self.battle = nil
        lastResolvedAt = now
        message = "Lost the battle and ¥\(loss)."
        return true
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

    public mutating func chooseLocalMove(pokemonID: UUID, moveID: Int, slot: Int) {
        guard !serverAuthority, battle == nil,
              let index = pokemon.firstIndex(where: { $0.id == pokemonID }),
              let state = pokemon[index].learning,
              let move = state.pending.first, move.moveId == moveID else { return }
        if slot >= 0 {
            if pokemon[index].moves.count < 4 { pokemon[index].moves.append(move) }
            else if pokemon[index].moves.indices.contains(slot) { pokemon[index].moves[slot] = move }
            else { return }
        }
        pokemon[index].learning = MoveLearningState(catalogVersion: state.catalogVersion, level: state.level,
            species: state.species, processed: state.processed + [moveID], pending: Array(state.pending.dropFirst()))
    }

    public mutating func acceptEvolution() {
        guard let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return }
        guard pokemon[index].progression.pendingEvolution != nil else { return }
        let previousMaximum = pokemon[index].maxHP
        _ = pokemon[index].progression.acceptPendingEvolution()
        if !serverAuthority { pokemon[index].reconcileLocalMoves() }
        if pokemon[index].hp > 0 {
            pokemon[index].hp += max(0, pokemon[index].maxHP - previousMaximum)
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
