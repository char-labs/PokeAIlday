import Foundation

public struct TrainerGame: Codable, Equatable, Sendable {
    public private(set) var localDesktopSeconds = 0
    public private(set) var localDesktopDay: String?
    public private(set) var localDesktopXP = 0
    public private(set) var serverAuthority = false
    public private(set) var activitySyncVersion = 0
    public private(set) var encounterEpochId: String?
    public private(set) var activityRemainder: Int64 = 0
    public private(set) var battleControlDeviceId: String?
    public private(set) var battleControlGeneration: Int64 = 0
    public private(set) var encounterNotificationClaimed = false
    public static let maximumPokemonCount = 6
    public static let maximumMoney = 1_000_000_000
    /// HGSS has no separate lead: outside battle the first healthy party member goes out (and is the desktop pet).
    public private(set) var pokemon: [GamePokemon] = [] { didSet { settleLead() } }
    public private(set) var pendingCapturedPokemon: GamePokemon?
    /// A just-caught Pokémon whose nickname question has not been answered yet (asked once after the battle).
    public private(set) var nicknameOfferID: UUID?
    public private(set) var storage = PokemonStorage()
    public private(set) var activeID: UUID?
    public private(set) var money = 3_000
    public private(set) var inventory = Inventory(stacks: [.pokeBall: 5, .potion: 2, .ether: 1])
    public private(set) var earnedGymBadges: [EarnedGymBadge] = []
    public private(set) var gymProgress: GymProgress?
    public private(set) var caughtSpecies: [Int] = []
    public private(set) var legendaryEncounterCount = 0
    public private(set) var lastFreeRestAt: Date?
    public private(set) var processedTokens = -1
    /// Local wild encounters need this many token credits (100 tokens each).
    static let localEncounterCredits = 400
    private static let desktopEncounterDuration = 300
    /// Persisted encounterProgressRemainder is measured in 1/180 credit units.
    private static let encounterUnitsPerCredit = 180
    private var isLocalCatalog: Bool { active?.serverStats?.catalogVersion == "local-v1" }
    private var encounterThreshold: Int { isLocalCatalog ? Self.localEncounterCredits : 75 }
    public private(set) var encounterXP = 0
    public private(set) var encounterProgressRemainder = 0
    public private(set) var encounterProgressVersion: String?
    public private(set) var pendingEncounter: WildEncounter?
    public private(set) var battle: BattleState? {
        didSet {
            // Every battle exit funnels through here: in-battle switches never outlive the battle.
            if battle == nil, oldValue != nil { settleLead() }
        }
    }
    public private(set) var lastResolvedAt: Date?
    public private(set) var message = ""
    public private(set) var analyticsProfile: AnalyticsProfile?
    public private(set) var analyticsMilestones: [AnalyticsMilestone] = []
    public static let maximumAnalyticsMilestones = 100

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case localDesktopSeconds, localDesktopDay, localDesktopXP
        case serverAuthority
        case activitySyncVersion, encounterEpochId, activityRemainder, battleControlDeviceId, battleControlGeneration, encounterNotificationClaimed
        case pokemon, pendingCapturedPokemon, activeID, money, inventory, balls, potions, ethers, earnedGymBadges, lastFreeRestAt
        case gymProgress, caughtSpecies, legendaryEncounterCount
        case encounterProgressRemainder, encounterProgressVersion
        case processedTokens, encounterXP, pendingEncounter, battle, lastResolvedAt, message
        case analyticsProfile, analyticsMilestones
        case storage
        case nicknameOfferID
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        localDesktopSeconds = try values.decodeIfPresent(Int.self, forKey: .localDesktopSeconds) ?? 0
        localDesktopDay = try values.decodeIfPresent(String.self, forKey: .localDesktopDay)
        localDesktopXP = try values.decodeIfPresent(Int.self, forKey: .localDesktopXP) ?? 0
        serverAuthority = try values.decodeIfPresent(Bool.self, forKey: .serverAuthority) ?? false
        activitySyncVersion = try values.decodeIfPresent(Int.self, forKey: .activitySyncVersion) ?? 0
        encounterEpochId = try values.decodeIfPresent(String.self, forKey: .encounterEpochId)
        activityRemainder = try values.decodeIfPresent(Int64.self, forKey: .activityRemainder) ?? 0
        battleControlDeviceId = try values.decodeIfPresent(String.self, forKey: .battleControlDeviceId)
        battleControlGeneration = try values.decodeIfPresent(Int64.self, forKey: .battleControlGeneration) ?? 0
        encounterNotificationClaimed = try values.decodeIfPresent(Bool.self, forKey: .encounterNotificationClaimed) ?? false
        pokemon = try values.decode([GamePokemon].self, forKey: .pokemon)
        pendingCapturedPokemon = try values.decodeIfPresent(GamePokemon.self, forKey: .pendingCapturedPokemon)
        storage = try values.decodeIfPresent(PokemonStorage.self, forKey: .storage) ?? PokemonStorage()
        nicknameOfferID = try values.decodeIfPresent(UUID.self, forKey: .nicknameOfferID)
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
        analyticsProfile = try values.decodeIfPresent(AnalyticsProfile.self, forKey: .analyticsProfile)
        analyticsMilestones = try values.decodeIfPresent([AnalyticsMilestone].self, forKey: .analyticsMilestones) ?? []
        encounterXP = pendingEncounter != nil || battle != nil || pendingCapturedPokemon != nil
            ? 0 : min(max(75, Self.localEncounterCredits), max(0, encounterXP))
        // Saves from before the first-slot lead: keep the chosen healthy representative by moving it to the front once.
        if battle == nil, !serverAuthority, let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }),
           let first = pokemon.firstIndex(where: { $0.hp > 0 }), index != first {
            pokemon.swapAt(first, index)
        }
        settleLead()
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(localDesktopSeconds, forKey: .localDesktopSeconds)
        try values.encodeIfPresent(localDesktopDay, forKey: .localDesktopDay)
        try values.encode(localDesktopXP, forKey: .localDesktopXP)
        try values.encode(serverAuthority, forKey: .serverAuthority)
        try values.encode(activitySyncVersion, forKey: .activitySyncVersion)
        try values.encodeIfPresent(encounterEpochId, forKey: .encounterEpochId)
        try values.encode(activityRemainder, forKey: .activityRemainder)
        try values.encodeIfPresent(battleControlDeviceId, forKey: .battleControlDeviceId)
        try values.encode(battleControlGeneration, forKey: .battleControlGeneration)
        try values.encode(encounterNotificationClaimed, forKey: .encounterNotificationClaimed)
        try values.encode(pokemon, forKey: .pokemon)
        try values.encodeIfPresent(pendingCapturedPokemon, forKey: .pendingCapturedPokemon)
        // Empty storage stays off the wire so server and older JSON shapes are unchanged.
        if storage != PokemonStorage() { try values.encode(storage, forKey: .storage) }
        try values.encodeIfPresent(nicknameOfferID, forKey: .nicknameOfferID)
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
        try values.encodeIfPresent(analyticsProfile, forKey: .analyticsProfile)
        if !analyticsMilestones.isEmpty { try values.encode(analyticsMilestones, forKey: .analyticsMilestones) }
    }

    public var active: GamePokemon? { pokemon.first { $0.id == activeID } }

    /// Gives the save a stable analytics identity once; restores and backups keep it.
    @discardableResult public mutating func assignAnalyticsProfileIfNeeded(id: UUID = UUID()) -> Bool {
        guard analyticsProfile == nil else { return false }
        analyticsProfile = AnalyticsProfile(id: id, origin: pokemon.isEmpty ? .newAdventure : .existingSave)
        return true
    }

    public func analyticsMilestoneID(key: String) -> UUID? {
        analyticsMilestones.first { $0.key == key }?.id
    }

    /// Returns a new ID for a newly created milestone, or nil when the key is already tracked.
    @discardableResult public mutating func registerAnalyticsMilestone(key: String, id: UUID = UUID()) -> UUID? {
        guard analyticsMilestoneID(key: key) == nil else { return nil }
        analyticsMilestones.append(AnalyticsMilestone(key: key, id: id))
        // Unshown milestones must not grow the save without bound; the oldest are dropped.
        if analyticsMilestones.count > Self.maximumAnalyticsMilestones {
            analyticsMilestones.removeFirst(analyticsMilestones.count - Self.maximumAnalyticsMilestones)
        }
        return id
    }

    /// Returns the ID the first time a milestone is shown, then forgets it.
    @discardableResult public mutating func consumeAnalyticsMilestone(key: String) -> UUID? {
        guard let index = analyticsMilestones.firstIndex(where: { $0.key == key }) else { return nil }
        return analyticsMilestones.remove(at: index).id
    }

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

    /// "Make lead": swaps the Pokémon into the first slot, like the party SWITCH.
    public mutating func chooseActive(_ id: UUID) {
        guard let index = pokemon.firstIndex(where: { $0.id == id && $0.hp > 0 }), battle == nil else { return }
        if serverAuthority { activeID = id; return }
        pokemon.swapAt(0, index)
    }

    /// HGSS party SWITCH: swaps two slots outside battle. A healthy Pokémon moved into the first slot becomes the representative.
    public mutating func swapPokemon(_ first: UUID, _ second: UUID) {
        guard battle == nil, first != second,
              let a = pokemon.firstIndex(where: { $0.id == first }),
              let b = pokemon.firstIndex(where: { $0.id == second }) else { return }
        pokemon.swapAt(a, b)
    }

    /// Outside battle (local play) the lead is the first healthy Pokémon in party order, or the first slot if all fainted.
    private mutating func settleLead() {
        guard battle == nil, !serverAuthority else { return }
        let lead = (pokemon.first { $0.hp > 0 } ?? pokemon.first)?.id
        if activeID != lead { activeID = lead }
    }

    private var nextHealthyPokemonID: UUID? {
        guard !pokemon.isEmpty else { return nil }
        let current = pokemon.firstIndex { $0.id == activeID } ?? pokemon.count - 1
        for offset in 1...pokemon.count {
            let candidate = pokemon[(current + offset) % pokemon.count]
            if candidate.hp > 0 { return candidate.id }
        }
        return nil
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
        let isLocal = isLocalCatalog
        let threshold = encounterThreshold
        let encounterInProgress = pendingEncounter != nil || battle != nil || pendingCapturedPokemon != nil
        encounterXP = encounterInProgress ? 0 : min(threshold, encounterXP)
        if encounterInProgress { encounterProgressRemainder = 0 }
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
        if !encounterInProgress {
            if isLocal {
                let ability = active?.ability?.identifier
                let unitsPerCredit = Self.encounterUnitsPerCredit
                let gainedUnits = min(threshold * 2, gained) * unitsPerCredit
                    * (ability == "illuminate" ? 2 : 1) / (ability == "stench" ? 2 : 1)
                let units = min(threshold * unitsPerCredit, encounterXP * unitsPerCredit + encounterProgressRemainder + gainedUnits)
                encounterXP = units / unitsPerCredit
                encounterProgressRemainder = units % unitsPerCredit
            } else { encounterXP += min(gained, threshold - encounterXP) }
        }
        if pokemon[index].serverStats?.catalogVersion == "local-v1" {
            var random = LocalBattleRandom(state: 0)
            pokemon[index].refreshLocalStats(random: &random)
        }
        return createsLocalEncounter && createEncounterIfReady(now: now)
    }

    @discardableResult public mutating func createEncounterIfReady(now: Date = Date()) -> Bool {
        if active?.serverStats?.catalogVersion == "local-v1" { return createLocalEncounter(now: now) }
        guard encounterXP >= 75, pendingEncounter == nil, battle == nil, pendingCapturedPokemon == nil,
              lastResolvedAt.map({ now.timeIntervalSince($0) >= 1_200 }) ?? true,
              let active else { return false }
        encounterXP = 0
        let species = LocalWildEncounterPolicy.species(for: Int.random(in: 0..<LocalWildEncounterPolicy.totalWeight))
        var wild = GamePokemon(species: species.name, level: max(2, active.progression.profile.level - 1))
        if !serverAuthority, activitySyncVersion == 0, LocalWildEncounterPolicy.rollShiny() { wild.shiny = true }
        pendingEncounter = WildEncounter(pokemon: wild, createdAt: now, analyticsID: UUID())
        message = PokemonDisplayName.wildAnnouncement(for: wild)
        return true
    }

    public mutating func startBattle(maximumPokemonCount: Int = Self.maximumPokemonCount) {
        guard !requiresRosterCapacityResolution(maximumPokemonCount: maximumPokemonCount), let encounter = pendingEncounter else { return }
        var next = BattleState(wild: encounter.pokemon, log: PokemonDisplayName.wildAnnouncement(for: encounter.pokemon))
        next.experienceParticipantIDs = activeID.map { Set([$0]) } ?? []
        battle = next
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
        battle.log = L10n.t("{pokemon}의 {move}!", ["pokemon": PokemonDisplayName.name(of: pokemon[index]), "move": MoveDisplayName.name(for: pokemon[index].moves[slot])])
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
        guard !requiresRosterCapacityResolution(maximumPokemonCount: maximumPokemonCount), canStoreCapture, ball.category == .balls, var battle, battle.wild.hp > 0, battle.gym == nil, !battle.awaitsPlayerSwitch,
              let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }), inventory.consume(ball) else { return nil }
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
            caught.captureBall = ball
            caught.hp = caught.maxHP
            if pokemon.count < maximumPokemonCount {
                pokemon.append(caught)
                nicknameOfferID = caught.id
            } else if storeCaptured(caught) == nil {
                pendingCapturedPokemon = caught
            } else {
                nicknameOfferID = caught.id
            }
            money += max(50, caught.progression.profile.level * 20)
            self.battle = nil
            lastResolvedAt = now
            message = pokemon.count == maximumPokemonCount && pendingCapturedPokemon != nil
                ? L10n.t("{pokemon|을/를} 잡았다! 함께하려면 포켓몬 한 마리를 놓아주세요.", ["pokemon": PokemonDisplayName.name(of: caught)])
                : L10n.t("{ball|으로/로} {pokemon|을/를} 잡았다!", ["ball": ball.displayName, "pokemon": PokemonDisplayName.name(of: caught)])
            return resolution
        }
        battle.log = L10n.t("{ball|이/가} {shakes}번 흔들렸다. {pokemon|이/가} 볼에서 나왔다!", ["ball": ball.displayName, "shakes": "\(resolution.shakes)", "pokemon": PokemonDisplayName.name(of: battle.wild)])
        if resolveOpponentTurn(&battle, activeIndex: index, now: now) { return resolution }
        self.battle = battle
        return resolution
    }

    public mutating func resolveRosterRelease(releasing id: UUID, maximumPokemonCount: Int = Self.maximumPokemonCount) {
        if let pending = pendingCapturedPokemon {
            if id == pending.id {
                pendingCapturedPokemon = nil
                message = L10n.t("새로 잡은 {pokemon|을/를} 놓아주었다.", ["pokemon": PokemonDisplayName.name(of: pending)])
                return
            }
            guard pokemon.count == maximumPokemonCount,
                  let index = pokemon.firstIndex(where: { $0.id == id }) else { return }
            let released = pokemon.remove(at: index)
            pokemon.append(pending)
            if activeID == released.id { activeID = pending.id }
            pendingCapturedPokemon = nil
            message = L10n.t("{pokemon|을/를} 놓아주고 {pokemon2|과/와} 함께하기로 했다.", ["pokemon": PokemonDisplayName.name(of: released), "pokemon2": PokemonDisplayName.name(of: pending)])
            return
        }

        // Older local saves may already contain more than six Pokémon; retain them until the player chooses whom to release.
        guard pokemon.count > maximumPokemonCount,
              let index = pokemon.firstIndex(where: { $0.id == id }) else { return }
        let released = pokemon.remove(at: index)
        if activeID == released.id { activeID = pokemon.first?.id }
        message = L10n.t("{pokemon|을/를} 놓아주었다.", ["pokemon": PokemonDisplayName.name(of: released)])
    }

    public mutating func resolveVictory(capture: Bool, now: Date = Date()) {
        guard let battle, battle.wild.hp == 0 else { return }
        message = capture ? "A fainted Pokémon cannot be captured." : "Encounter complete"
        self.battle = nil
        lastResolvedAt = now
    }

    /// HGSS shop quantity ceiling: what the money buys, what the bag can still hold (0 when locked).
    public func purchasableQuantity(of item: InventoryItem) -> Int {
        guard let active, let offer = StoreCatalog.offer(for: item), offer.price > 0,
              offer.isUnlocked(badgeTier: gymBadgeTier, petLevel: active.progression.profile.level) else { return 0 }
        return max(0, min(money / offer.price, Inventory.maximumQuantity - inventory.quantity(of: item)))
    }

    /// All or nothing: buys `quantity` only if every one fits the money and the bag.
    @discardableResult
    public mutating func purchase(_ item: InventoryItem, quantity: Int = 1) -> Bool {
        guard quantity >= 1, quantity <= purchasableQuantity(of: item), let offer = StoreCatalog.offer(for: item) else { return false }
        money -= offer.price * quantity
        inventory.add(item, count: quantity)
        message = quantity == 1
            ? L10n.t("{item|을/를} 구입했습니다.", ["item": item.displayName])
            : L10n.t("{item|을/를} {quantity}개 구입했습니다.", ["item": item.displayName, "quantity": "\(quantity)"])
        return true
    }

    func clampingLegacyInventory() -> TrainerGame {
        var game = self
        game.inventory = inventory.clampedToLimit()
        return game
    }

    public mutating func buyBall() { _ = purchase(.pokeBall) }
    public mutating func buyPotion() { _ = purchase(.potion) }
    public mutating func buyEther() { _ = purchase(.ether) }

    @discardableResult
    public mutating func useItem(_ item: InventoryItem, moveSlot: Int? = nil, now: Date = Date()) -> Bool {
        if battle != nil { return useBattleItem(item, moveSlot: moveSlot, now: now) }
        guard let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return false }
        if applyRecoveryItem(item, to: index, moveSlot: moveSlot) {
            message = L10n.t("{item|을/를} 사용했다.", ["item": item.displayName])
            return true
        }
        guard item == .ppUp,
              let slot = moveSlot,
              pokemon[index].moves.indices.contains(slot),
              inventory.quantity(of: item) > 0,
              pokemon[index].moves[slot].applyPPUp() else { return false }
        _ = inventory.consume(item)
        message = L10n.t("{move}의 최대 PP가 늘어났다.", ["move": MoveDisplayName.name(for: pokemon[index].moves[slot])])
        return true
    }

    @discardableResult
    public mutating func useBattleItem(_ item: InventoryItem, moveSlot: Int? = nil, now: Date = Date()) -> Bool {
        guard var battle, battle.wild.hp > 0,
              let index = pokemon.firstIndex(where: { $0.id == activeID }),
              applyRecoveryItem(item, to: index, moveSlot: moveSlot) else { return false }
        battle.log = L10n.t("{item|을/를} 사용했다!", ["item": item.displayName])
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
        message = L10n.t("{badge|을/를} 받았다!", ["badge": result.badge.displayName])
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

    private mutating func applyRecoveryItem(_ item: InventoryItem, to index: Int, moveSlot: Int?) -> Bool {
        if let restoredHP = item.revivalHP(maximumHP: pokemon[index].maxHP) {
            guard pokemon[index].hp == 0, inventory.consume(item) else { return false }
            pokemon[index].hp = restoredHP
            pokemon[index].status = nil
            return true
        }
        guard pokemon[index].hp > 0 else { return false }
        if let healingAmount = item.healingAmount {
            guard pokemon[index].hp < pokemon[index].maxHP, inventory.consume(item) else { return false }
            let amount = healingAmount == .max ? pokemon[index].maxHP : healingAmount
            pokemon[index].hp = min(pokemon[index].maxHP, pokemon[index].hp + amount)
            return true
        }
        if let restoreAmount = item.ppRestoreAmount {
            guard let slot = resolvedMoveSlot(moveSlot, for: index), inventory.consume(item) else { return false }
            let amount = restoreAmount == .max ? pokemon[index].moves[slot].maxPP : restoreAmount
            pokemon[index].moves[slot].pp = min(pokemon[index].moves[slot].maxPP, pokemon[index].moves[slot].pp + amount)
            return true
        }
        if let status = pokemon[index].status, item.cures(status), inventory.consume(item) {
            pokemon[index].status = nil
            return true
        }
        return false
    }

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

    public var canLearnPendingMovesBetweenTurns: Bool {
        guard !serverAuthority, isLocalCatalog, let battle, let active,
              active.hp > 0, active.temporaryBattleForm == nil, battle.wild.hp > 0, !battle.awaitsPlayerSwitch else { return false }
        let conditions = battle.playerConditions ?? [:]
        return conditions["resume-move"] == nil
            && LocalBattleMoveAvailability.forcedAction(pokemon: active, conditions: conditions) == nil
    }

    public mutating func chooseLocalMove(pokemonID: UUID, moveID: Int, slot: Int, afterDefeating opponentID: UUID? = nil,
                                         betweenTurns: Bool = false) {
        let earnedInBattle = opponentID.map { battle?.experienceAwardedOpponentIDs?.contains($0) == true } == true
        guard !serverAuthority, battle == nil || earnedInBattle || (betweenTurns && canLearnPendingMovesBetweenTurns),
              let index = pokemon.firstIndex(where: { $0.id == pokemonID }),
              let state = pokemon[index].learning,
              let move = state.pending.first, move.moveId == moveID else { return }
        guard slot >= -1 else { return }
        var known = pokemon[index].temporaryBattleForm?.moves ?? pokemon[index].moves
        if slot >= 0 {
            if known.count < 4 { known.append(move) }
            else if known.indices.contains(slot), MachineLearning.canForget(known[slot]) { known[slot] = move }
            else { return }
        }
        if var form = pokemon[index].temporaryBattleForm {
            form.moves = known
            pokemon[index].temporaryBattleForm = form
        } else { pokemon[index].moves = known }
        pokemon[index].learning = MoveLearningState(catalogVersion: state.catalogVersion, level: state.level,
            species: state.species, processed: state.processed + [moveID], pending: Array(state.pending.dropFirst()))
    }

    /// A machine and the changed move list are committed together by the local save.
    @discardableResult
    public mutating func teachMachine(_ item: InventoryItem, to pokemonID: UUID, replacing slot: Int) -> Bool {
        guard !serverAuthority, isLocalCatalog, battle == nil, inventory.quantity(of: item) > 0,
              let index = pokemon.firstIndex(where: { $0.id == pokemonID }),
              MachineLearning.status(item, for: pokemon[index]) == .compatible,
              let move = MachineLearning.move(item), let id = move.moveId else { return false }
        var pet = pokemon[index]
        if pet.moves.count < 4 {
            guard slot == pet.moves.count else { return false }
            pet.moves.append(move)
        } else {
            guard pet.moves.indices.contains(slot), MachineLearning.canForget(pet.moves[slot]) else { return false }
            pet.moves[slot] = move
        }
        if let state = pet.learning, state.pending.contains(where: { $0.moveId == id }) {
            pet.learning = MoveLearningState(catalogVersion: state.catalogVersion, level: state.level, species: state.species,
                processed: state.processed + [id], pending: state.pending.filter { $0.moveId != id })
        }
        if !item.isHiddenMachine { inventory.consume(item) }
        pokemon[index] = pet
        return true
    }

    /// The Pokémon whose evolution scene plays next: those waiting to evolve, in party order.
    public var pendingEvolutionPokemonID: UUID? {
        pokemon.first { $0.progression.pendingEvolution != nil }?.id
    }

    /// Evolves `id` (the active Pokémon when nil). A local adventure also evolves during a battle,
    /// right after the turn that levelled the Pokémon up; battle-only changes stay on the field.
    public mutating func acceptEvolution(of id: UUID? = nil) {
        guard let index = pokemon.firstIndex(where: { $0.id == id ?? activeID }) else { return }
        guard battle == nil || pokemon[index].serverStats?.catalogVersion == "local-v1" else { return }
        guard pokemon[index].progression.pendingEvolution != nil else { return }
        let suspended = pokemon[index].suspendTemporaryBattleForm()
        defer { pokemon[index].resumeTemporaryBattleForm(suspended) }
        let previousMaximum = pokemon[index].maxHP
        _ = pokemon[index].progression.acceptPendingEvolution()
        if !serverAuthority { pokemon[index].reconcileLocalMoves() }
        if pokemon[index].hp > 0 {
            pokemon[index].hp += max(0, pokemon[index].maxHP - previousMaximum)
        }
        if pokemon[index].serverStats?.catalogVersion == "local-v1" {
            var random = LocalBattleRandom(state: 0)
            pokemon[index].refreshLocalStats(random: &random)
        }
        message = L10n.t("축하합니다! {pokemon|으로/로} 진화했습니다!", ["pokemon": PokemonDisplayName.name(for: pokemon[index].name)])
    }

    public mutating func cancelEvolution(of id: UUID? = nil) {
        guard let index = pokemon.firstIndex(where: { $0.id == id ?? activeID }) else { return }
        guard pokemon[index].progression.pendingEvolution != nil else { return }
        _ = pokemon[index].progression.cancelPendingEvolution()
        message = L10n.t("진화를 멈췄습니다.")
    }
}

// Local v0.1.0 commands own one value transaction. The app persists before publishing it.
extension TrainerGame {
    public mutating func chooseLocalStarter(_ species: String, seed: UInt64 = UInt64.random(in: .min ... .max), tokenBaseline: Int? = nil) {
        guard pokemon.isEmpty else { return }
        chooseStarter(species)
        guard !pokemon.isEmpty else { return }
        var random = LocalBattleRandom(state: seed)
        pokemon[0].refreshLocalStats(random: &random)
        caughtSpecies = [pokemon[0].serverStats!.dexNumber]
        if let tokenBaseline { establishTokenBaseline(tokenBaseline, resetsGrowth: false) }
    }

    public mutating func applyDesktopActivity(seconds: Int, now: Date = Date()) {
        guard seconds > 0, seconds <= 30, battle == nil, let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return }
        let day = String(Int(now.timeIntervalSince1970 / 86_400))
        if localDesktopDay != day { localDesktopDay = day; localDesktopXP = 0; localDesktopSeconds = 0 }
        localDesktopSeconds += seconds
        let xp = min(60 - localDesktopXP, localDesktopSeconds / 60)
        localDesktopSeconds %= 60
        if xp > 0 {
            localDesktopXP += xp
            pokemon[index].progression.applyLocalExperience(xp)
            var random = LocalBattleRandom(state: 0)
            pokemon[index].refreshLocalStats(random: &random)
        }
        applyDesktopEncounterActivity(seconds: seconds, now: now)
    }

    public mutating func applyDesktopEncounterActivity(seconds: Int, now: Date = Date()) {
        guard isLocalCatalog, !serverAuthority, battle == nil, (1...30).contains(seconds) else { return }
        if pendingEncounter == nil && pendingCapturedPokemon == nil {
            let ability = active?.ability?.identifier
            let unitsPerCredit = Self.encounterUnitsPerCredit
            let threshold = Self.localEncounterCredits * unitsPerCredit
            let gainedUnits = seconds * threshold * (ability == "illuminate" ? 2 : 1)
                / (Self.desktopEncounterDuration * (ability == "stench" ? 2 : 1))
            let units = min(threshold, encounterXP * unitsPerCredit + encounterProgressRemainder + gainedUnits)
            encounterXP = units / unitsPerCredit
            encounterProgressRemainder = units % unitsPerCredit
            _ = createLocalEncounter(now: now)
        } else { encounterXP = 0; encounterProgressRemainder = 0 }
    }

    @discardableResult
    mutating func createLocalEncounter(now: Date, seed: UInt64 = UInt64.random(in: .min ... .max)) -> Bool {
        guard encounterXP >= Self.localEncounterCredits, pendingEncounter == nil, battle == nil, pendingCapturedPokemon == nil,
              lastResolvedAt.map({ now.timeIntervalSince($0) >= 180 }) ?? true, active != nil else { return false }
        var random = LocalBattleRandom(state: seed)
        let policy = LocalBattleCatalog.encounters
        let eligible = policy.species.filter { $0.minimumBadges <= gymBadgeTier }
        let uncaught = eligible.filter { $0.category == "L" && !caughtSpecies.contains($0.dexNumber) }
        let groups = policy.tiers.first { $0.badgeCount == gymBadgeTier }!.basisPoints
        var roll = random.next(10_000)
        var category = "C"
        for key in ["C", "U", "R", "E", "L"] {
            roll -= groups[key, default: 0]
            if roll < 0 { category = key; break }
        }
        if !uncaught.isEmpty && legendaryEncounterCount >= policy.legendaryGuarantee - 1 { category = "L" }
        var candidates = category == "L" && !uncaught.isEmpty ? uncaught : eligible.filter { $0.category == category }
        let favoredType = active?.ability?.identifier == "static" ? "electric" : active?.ability?.identifier == "magnet-pull" ? "steel" : nil
        if let favoredType, random.next(2) == 0 {
            let favored = candidates.filter { candidate in LocalBattleCatalog.battle.species.first(where: { $0.dexNumber == candidate.dexNumber })?.types.contains(favoredType) == true }
            if !favored.isEmpty { candidates = favored }
        }
        guard !candidates.isEmpty else { return false }
        roll = random.next(candidates.reduce(0) { $0 + $1.weight })
        let selected = candidates.first { candidate in roll -= candidate.weight; return roll < 0 }!
        let levels = pokemon.map { $0.progression.profile.level }.sorted()
        let median = levels.count.isMultiple(of: 2) ? (levels[levels.count / 2 - 1] + levels[levels.count / 2]) / 2 : levels[levels.count / 2]
        let species = LocalBattleCatalog.stats.species.first { $0.dexNumber == selected.dexNumber }!
        let lowerLevel = max(2, median - 4), upperLevel = min(100, max(2, median))
        var wild = GamePokemon(species: species.name, level: max(selected.minimumLevel, lowerLevel + random.next(upperLevel - lowerLevel + 1)))
        let ivs = (0..<6).map { stat -> Int in
            let known = pokemon.compactMap { $0.serverStats?.ivs[stat] }.sorted()
            guard !known.isEmpty else { return random.next(32) }
            let center = known.count.isMultiple(of: 2) ? (known[known.count / 2 - 1] + known[known.count / 2]) / 2 : known[known.count / 2]
            let lower = max(0, center - 5), upper = min(31, center + 5)
            return lower + random.next(upper - lower + 1)
        }
        let synchronizedNature = active?.ability?.identifier == "synchronize" && random.next(2) == 0 ? active?.serverStats?.nature : nil
        wild.refreshLocalStats(random: &random, initialIVs: ivs, initialNature: synchronizedNature)
        if !serverAuthority, activitySyncVersion == 0, LocalWildEncounterPolicy.rollShiny(seed: seed) { wild.shiny = true }
        legendaryEncounterCount = uncaught.isEmpty || category == "L" ? 0 : legendaryEncounterCount + 1
        pendingEncounter = WildEncounter(pokemon: wild, createdAt: now, analyticsID: UUID())
        encounterXP = 0; encounterProgressRemainder = 0
        message = PokemonDisplayName.wildAnnouncement(for: wild)
        return true
    }

    public mutating func performLocalCommand(_ action: String, item: String? = nil, pokemonID: UUID? = nil, moveSlot: Int? = nil, quantity: Int = 1,
                                            now: Date = Date(), seed: UInt64 = UInt64.random(in: .min ... .max), onStep: (LocalBattleStep) -> Void = { _ in }) {
        guard !serverAuthority, activitySyncVersion == 0 else { return }
        switch action {
        case "startBattle":
            guard active?.hp ?? 0 > 0, battle == nil else { return }
            startBattle()
            battle?.localRandomState = seed
            battle?.rulesVersion = "local-battle-v1"
            if let wild = battle?.wild {
                let announcement = PokemonDisplayName.wildAnnouncement(for: wild)
                message = announcement
                battle?.log = announcement
            }
            if var current = battle, let lead = active {
                LocalCombat.planOpponent(in: &current, lead: lead, party: pokemon, seed: seed)
                applyLocalEntryAbilities(&current, startsBattle: true, onStep: onStep)
                battle = current
            }
        case "startGym":
            guard let item, let badge = GymBadge(rawValue: item), badge == GymBadge.next(after: gymBadgeTier),
                  battle == nil, pendingEncounter == nil, pendingCapturedPokemon == nil, active?.hp ?? 0 > 0 else { return }
            var random = LocalBattleRandom(state: seed)
            var opponents = GymLeaderParty.party(for: badge).members.map { member in
                var pet = GamePokemon(species: member.species, level: member.level)
                pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
                let dex = pet.serverStats!.dexNumber
                let learned = LocalMoveCatalog.data.species.first { $0.dexNumber == dex }!.learnset.filter { $0.level <= member.level }.map(\.moveId)
                var eligible: [GameMove] = []
                for id in learned {
                    if var move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }), LocalCombat.executable(move), !eligible.contains(where: { $0.moveId == id }) {
                        move.applyLocalSupport(); eligible.append(move)
                    }
                }
                pet.moves = Array(eligible.suffix(4))
                if !pet.moves.contains(where: { $0.damageClass != "status" }), let attack = eligible.last(where: { $0.damageClass != "status" }) {
                    pet.moves = Array(pet.moves.suffix(3)) + [attack]
                }
                return pet
            }
            let opponent = opponents.removeFirst()
            var next = BattleState(wild: opponent, log: L10n.t("{leaderName|과/와}의 배틀 시작!", ["leaderName": badge.leaderName]))
            next.gym = GymChallenge(gymId: badge.rawValue, remainingOpponents: opponents, opponentCount: opponents.count + 1)
            next.localRandomState = random.state; next.rulesVersion = "local-battle-v1"
            next.experienceParticipantIDs = activeID.map { Set([$0]) } ?? []
            if let lead = active { LocalCombat.planOpponent(in: &next, lead: lead, party: pokemon, seed: seed) }
            applyLocalEntryAbilities(&next, startsBattle: true, onStep: onStep)
            battle = next; message = next.log; encounterXP = 0; encounterProgressRemainder = 0
        case "switchGym":
            guard var current = battle, let pokemonID,
                  let index = pokemon.firstIndex(where: { $0.id == pokemonID && $0.hp > 0 }), activeID != pokemonID else { return }
            let forced = current.awaitsPlayerSwitch
            let batonPass = current.pendingPlayerSwitch == "baton-pass"
            let batonOpponentActed = current.playerConditions?["baton-opponent-acted"] == 1
            if !forced, current.playerConditions?["ingrain"] != nil || current.playerConditions?["trap"] != nil || current.playerConditions?["mean-look"] != nil {
                message = L10n.t("지금은 교대할 수 없습니다."); return
            }
            if !forced, let outgoing = active, LocalAbilityLifecycle.trapped(outgoing, by: current.wild) { message = L10n.t("상대의 특성 때문에 교대할 수 없습니다."); return }
            prepareLocalBattleContext(&current)
            var pursuitIntercepted = false
            if !forced, let oldIndex = pokemon.firstIndex(where: { $0.id == activeID }) {
                pursuitIntercepted = LocalCombat.pursuitBeforeSwitch(player: &pokemon[oldIndex], battle: &current, onStep: onStep)
                if pokemon[oldIndex].hp == 0 {
                    LocalCombat.finishSwitchTurn(player:&pokemon[oldIndex],battle:&current,onStep:onStep)
                    battle = current; finishLocalTurn(now: now, onStep: onStep); return
                }
            }
            if let oldIndex = pokemon.firstIndex(where: { $0.id == activeID }), LocalAbilityLifecycle.effective(pokemon[oldIndex], conditions: current.playerConditions ?? [:]) == "natural-cure" { pokemon[oldIndex].status = nil }
            if !batonPass, let outgoing = active, outgoing.hp > 0 {
                onStep(.init(player: outgoing, opponent: current.wild,
                    message: L10n.t("잘했어! {pokemon}, 돌아와!", ["pokemon": PokemonDisplayName.name(of: outgoing)]), gymID: current.gym?.gymId,
                    pokemonTransition: .init(kind: .recall, isPlayer: true, ball: outgoing.captureBall ?? .pokeBall)))
            }
            if let oldIndex = pokemon.firstIndex(where: { $0.id == activeID }) { pokemon[oldIndex].restoreTemporaryBattleForm() }
            current.opponentConditions?.removeValue(forKey: "mean-look")
            current.opponentConditions?.removeValue(forKey: "trap")
            current.opponentConditions?.removeValue(forKey: "infatuation")
            registerActiveExperienceParticipant(in: &current)
            let healingWish = current.playerConditions?["healing-wish"] != nil
            activeID = pokemonID; current.gym?.awaitingSwitch = false; current.pendingPlayerSwitch = nil
            if !batonPass { current.playerStages = [:] }
            registerActiveExperienceParticipant(in: &current)
            current.playerConditions = batonPass ? LocalAdvancedControlEffects.afterBatonPass(current.playerConditions) : LocalMoveEffects.afterSwitch(current.playerConditions)
            if healingWish { current.playerConditions?["healing-wish"] = 1 }
            pokemon[index].battleSubstitute = current.playerConditions?["substitute-hp"] != nil
            current.log = L10n.t("{pokemon}, 나와라!", ["pokemon": PokemonDisplayName.name(of: pokemon[index])])
            onStep(.init(player:pokemon[index],opponent:current.wild,message:current.log,gymID:current.gym?.gymId, pokemonTransition: .init(kind: .sendOut, isPlayer: true, ball: pokemon[index].captureBall ?? .pokeBall)))
            applyLocalEntry(to:index,in:&current,onStep:onStep)
            if pokemon[index].hp > 0, !forced || batonPass {
                if pursuitIntercepted || (batonPass && batonOpponentActed) {
                    LocalCombat.finishSwitchTurn(player: &pokemon[index], battle: &current, onStep: onStep)
                } else {
                    LocalCombat.opponentTurn(player: &pokemon[index], battle: &current, continuingTurn: batonPass, playerJustSwitched: true, onStep: onStep)
                }
            }
            battle = current; finishLocalTurn(now: now, onStep: onStep)
        case "forfeitGym", "runAway":
            if battle?.gym != nil && action == "runAway" { message = L10n.t("관장전에서는 도망칠 수 없습니다."); return }
            if action == "runAway", active?.ability?.identifier != "run-away", battle?.playerConditions?["ingrain"] != nil || battle?.playerConditions?["trap"] != nil || battle?.playerConditions?["mean-look"] != nil {
                message = L10n.t("지금은 도망칠 수 없습니다."); return
            }
            if action == "runAway", let active, let target = battle?.wild, active.ability?.identifier != "run-away", LocalAbilityLifecycle.trapped(active, by: target) { message = L10n.t("상대의 특성 때문에 도망칠 수 없습니다."); return }
            guard battle != nil || pendingEncounter != nil else { return }
            restoreLocalBattleParty(battle)
            battle = nil; pendingEncounter = nil; encounterXP = 0; lastResolvedAt = now
            message = action == "forfeitGym" ? L10n.t("체육관 도전을 마쳤습니다.") : L10n.t("무사히 도망쳤다!")
        case "strike":
            guard var current = battle, current.wild.hp > 0, !current.awaitsPlayerSwitch,
                  let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }) else { return }
            let availableMoves = LocalBattleMoveAvailability.moves(pokemon:pokemon[index],opponent:current.wild,conditions:current.playerConditions ?? [:],opponentConditions:current.opponentConditions ?? [:])
            let available = availableMoves.indices.filter { availableMoves[$0].pp > 0 && availableMoves[$0].supported != false }
            let forcedAction = LocalBattleMoveAvailability.forcedAction(pokemon: pokemon[index], conditions: current.playerConditions ?? [:])
            let slot: Int?
            switch forcedAction {
            case let .move(forcedSlot): slot = forcedSlot
            case .recharge: slot = nil
            case nil: slot = available.isEmpty ? nil : item.flatMap(Int.init)
            }
            if forcedAction == nil, !available.isEmpty && (slot == nil || !available.contains(slot!)) { message = L10n.t("이 기술은 현재 사용할 수 없습니다."); return }
            registerActiveExperienceParticipant(in: &current)
            prepareLocalBattleContext(&current)
            if let replacement = LocalCombat.opponentSwitchIndex(in: &current, facing: pokemon[index]) {
                switchLocalOpponent(in: &current, to: replacement, playerIndex: index, playerSlot: slot, onStep: onStep)
            } else {
                LocalCombat.turn(player: &pokemon[index], battle: &current, slot: slot, onStep: onStep)
            }
            battle = current; finishLocalTurn(now: now, onStep: onStep)
        case "capture":
            guard var current = battle, current.gym == nil, current.wild.hp > 0, !current.awaitsPlayerSwitch,
                  let value = item.flatMap(InventoryItem.init(rawValue:)), value.category == .balls,
                  let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }),
                  !requiresRosterCapacityResolution(), canStoreCapture, inventory.consume(value) else { return }
            current.captureAttempts += 1
            let result = CapturePolicy.resolve(currentHP: current.wild.hp, maxHP: current.wild.maxHP,
                baseCatchRate: current.wild.baseCatchRate, ball: value, status: current.wild.status,
                seed: "\(current.localRandomState ?? seed):\(current.captureAttempts):\(value.rawValue)")
            let outcome = CaptureDialogue.result(result, pokemon: current.wild.name)
            onStep(.init(player: pokemon[index], opponent: current.wild, message: CaptureDialogue.use(value),
                capture: .init(ball: value, result: result, initialPartyCount: pokemon.count)))
            onStep(.init(player: pokemon[index], opponent: current.wild, message: outcome, opponentCaptured: result.success))
            if result.success {
                current.wild.captureBall = value
                current.wild.restoreTemporaryBattleForm()
                restoreLocalBattleParty(battle)
                var transfer: (box: Int, previous: Int)?
                if pokemon.count < Self.maximumPokemonCount { pokemon.append(current.wild) }
                else if let stored = storeCaptured(current.wild) { transfer = stored }
                else { pendingCapturedPokemon = current.wild }
                if pendingCapturedPokemon?.id != current.wild.id { nicknameOfferID = current.wild.id }
                if let dex = current.wild.serverStats?.dexNumber, !caughtSpecies.contains(dex) {
                    caughtSpecies.append(dex)
                    onStep(.init(player: pokemon[index], opponent: current.wild,
                        message: L10n.t("{pokemon}의 데이터가 새로\n포켓몬 도감에 등록됩니다!", ["pokemon": PokemonDisplayName.name(for: current.wild.name)]), opponentCaptured: true))
                }
                if let transfer {
                    onStep(.init(player: pokemon[index], opponent: current.wild,
                        message: Self.transferMessage(current.wild, box: transfer.box, previous: transfer.previous, storage: storage), opponentCaptured: true))
                }
                money += max(50, current.wild.progression.profile.level * 20)
                var pickupRandom = LocalBattleRandom(state: current.localRandomState ?? seed)
                for index in pokemon.indices { LocalAbilityLifecycle.pickup(&pokemon[index], random: &pickupRandom) }
                battle = nil; lastResolvedAt = now; message = outcome
            } else {
                prepareLocalBattleContext(&current)
                LocalCombat.opponentTurn(player: &pokemon[index], battle: &current, onStep: onStep)
                battle = current; finishLocalTurn(now: now, onStep: onStep)
            }
        case "purchase":
            guard battle == nil, let value = item.flatMap(InventoryItem.init(rawValue:)) else { return }
            if !purchase(value, quantity: quantity) { message = L10n.t("잔액이 부족하거나 아직 구입할 수 없는 도구입니다.") }
        case "useItem":
            guard let value = item.flatMap(InventoryItem.init(rawValue:)), value.bagPocket == .medicine,
                  let index = pokemon.firstIndex(where: { $0.id == (pokemonID ?? activeID) }),
                  battle?.awaitsPlayerSwitch != true,
                  pokemon[index].localRecoveryReason(value, moveSlot: moveSlot) == nil,
                  inventory.quantity(of: value) > 0 else { message = L10n.t("사용해도 효과가 없습니다."); return }
            if value == .ppUp {
                guard battle == nil, let moveSlot, pokemon[index].moves[moveSlot].applyPPUp() else { return }
                _ = inventory.consume(value)
            } else { guard applyRecoveryItem(value, to: index, moveSlot: moveSlot) else { return } }
            message = L10n.t("{pokemon}에게 {item|을/를} 사용했다!", ["pokemon": PokemonDisplayName.name(of: pokemon[index]), "item": value.displayName])
            if var current = battle, let activeIndex = pokemon.firstIndex(where: { $0.id == activeID }) {
                onStep(.init(player: pokemon[activeIndex], opponent: current.wild, message: message, gymID: current.gym?.gymId))
                prepareLocalBattleContext(&current)
                LocalCombat.opponentTurn(player: &pokemon[activeIndex], battle: &current, onStep: onStep)
                battle = current; finishLocalTurn(now: now, onStep: onStep)
            }
        case "rest":
            guard battle == nil, lastFreeRestAt.map({ now.timeIntervalSince($0) >= 1_200 }) ?? true else { message = L10n.t("아직 쉴 수 없습니다."); return }
            for index in pokemon.indices {
                pokemon[index].hp = pokemon[index].maxHP; pokemon[index].status = nil
                for slot in pokemon[index].moves.indices { pokemon[index].moves[slot].pp = pokemon[index].moves[slot].maxPP }
            }
            lastFreeRestAt = now; message = L10n.t("포켓몬이 모두 건강해졌습니다!")
        case "resumeEntry":
            guard var current = battle else { return }
            applyLocalEntryAbilities(&current, onStep: onStep)
            battle = current
        case "resumeFainted":
            guard active?.hp == 0 else { return }
            if let current = battle, current.awaitsPlayerSwitch, !pokemon.contains(where: { $0.hp > 0 }) {
                finishLocalTurn(now: now, onStep: onStep)
            } else if battle == nil, let replacement = nextHealthyPokemonID {
                activeID = replacement
            }
        case "refreshLearning":
            for index in pokemon.indices {
                pokemon[index].reconcileLocalMoves()
                pokemon[index].refreshLocalAbilitySupport()
            }
        default: break
        }
    }

    private mutating func restoreLocalBattleParty(_ current: BattleState?) {
        for index in pokemon.indices {
            let conditions = pokemon[index].id == activeID ? current?.playerConditions ?? [:] : [:]
            if LocalAbilityLifecycle.effective(pokemon[index],conditions:conditions) == "natural-cure" { pokemon[index].status = nil }
            pokemon[index].restoreTemporaryBattleForm()
        }
    }

    private mutating func applyLocalEntry(to index: Int, in current: inout BattleState, onStep: (LocalBattleStep) -> Void) {
        var conditions = current.playerConditions ?? [:], logs: [String] = []
        let initialHP = pokemon[index].hp
        LocalAdvancedControlEffects.enter(&pokemon[index],side:&conditions,logs:&logs)
        for line in logs { onStep(.init(player:pokemon[index],opponent:current.wild,message:line,gymID:current.gym?.gymId,initialPlayerHP:initialHP,initialOpponentHP:current.wild.hp)) }
        if pokemon[index].hp > 0, conditions.removeValue(forKey:"healing-wish") != nil {
            let before = pokemon[index].hp
            pokemon[index].hp = pokemon[index].maxHP; pokemon[index].status = nil
            onStep(.init(player:pokemon[index],opponent:current.wild,message:L10n.t("치유소원이 이루어졌다!"),gymID:current.gym?.gymId,initialPlayerHP:before,initialOpponentHP:current.wild.hp))
        }
        current.playerConditions = conditions
        applyLocalEntryAbilities(&current, onStep: onStep)
    }

    private mutating func switchLocalOpponent(in current: inout BattleState, to replacement: Int, playerIndex: Int, playerSlot: Int?, onStep: (LocalBattleStep) -> Void) {
        guard var gym = current.gym else { return }
        let pursuit = playerSlot.map { pokemon[playerIndex].moves[$0].moveId == 228 } ?? false
        if pursuit {
            LocalCombat.playerTurnWhileOpponentSwitches(player: &pokemon[playerIndex], battle: &current, slot: playerSlot, intercepts: true, onStep: onStep)
            if current.wild.hp == 0 {
                LocalCombat.finishSwitchTurn(player: &pokemon[playerIndex], battle: &current, onStep: onStep)
                return
            }
        }
        current.opponentStrategy?.switchCooldown = 2
        var outgoing = current.wild
        onStep(.init(player: pokemon[playerIndex], opponent: outgoing,
            message: L10n.t("잘했어! {pokemon}, 돌아와!", ["pokemon": PokemonDisplayName.name(of: outgoing)]), gymID: gym.gymId,
            pokemonTransition: .init(kind: .recall, isPlayer: false, ball: outgoing.captureBall ?? .pokeBall)))

        if LocalAbilityLifecycle.effective(outgoing, conditions: current.opponentConditions ?? [:]) == "natural-cure" {
            outgoing.status = nil
        }
        if outgoing.status == .sleep, let turns = current.opponentConditions?["sleep"] {
            if gym.opponentSleepTurns == nil { gym.opponentSleepTurns = [:] }
            gym.opponentSleepTurns?[outgoing.id] = turns
        }
        outgoing.restoreTemporaryBattleForm()
        current.wild = gym.remainingOpponents[replacement]
        gym.remainingOpponents[replacement] = outgoing
        current.gym = gym
        current.opponentStages = [:]
        current.opponentConditions = LocalMoveEffects.afterSwitch(current.opponentConditions)
        for key in ["mean-look", "trap", "infatuation"] { current.playerConditions?.removeValue(forKey: key) }
        current.experienceParticipantIDs = current.experienceParticipantsByOpponent?[current.wild.id] ?? []
        registerActiveExperienceParticipant(in: &current)
        prepareLocalBattleContext(&current)
        onStep(.init(player: pokemon[playerIndex], opponent: current.wild,
            message: L10n.t("{pokemon|이/가} 나왔다!", ["pokemon": PokemonDisplayName.name(of: current.wild)]), gymID: gym.gymId,
            pokemonTransition: .init(kind: .sendOut, isPlayer: false, ball: current.wild.captureBall ?? .pokeBall)))
        applyLocalOpponentEntry(&current, onStep: onStep)
        if pursuit {
            LocalCombat.finishSwitchTurn(player: &pokemon[playerIndex], battle: &current, onStep: onStep)
        } else {
            LocalCombat.playerTurnWhileOpponentSwitches(player: &pokemon[playerIndex], battle: &current, slot: playerSlot, onStep: onStep)
        }
    }

    private mutating func applyLocalOpponentEntry(_ current: inout BattleState, onStep: (LocalBattleStep) -> Void) {
        guard let active else { return }
        var conditions = current.opponentConditions ?? [:], logs: [String] = []
        if let sleepTurns = current.gym?.opponentSleepTurns?.removeValue(forKey: current.wild.id), current.wild.status == .sleep {
            conditions["sleep"] = sleepTurns
        }
        let initialHP = current.wild.hp
        LocalAdvancedControlEffects.enter(&current.wild,side:&conditions,logs:&logs)
        for line in logs { onStep(.init(player:active,opponent:current.wild,message:line,gymID:current.gym?.gymId,initialPlayerHP:active.hp,initialOpponentHP:initialHP)) }
        if current.wild.hp > 0, conditions.removeValue(forKey:"healing-wish") != nil {
            let before = current.wild.hp
            current.wild.hp = current.wild.maxHP; current.wild.status = nil
            onStep(.init(player:active,opponent:current.wild,message:L10n.t("치유소원이 이루어졌다!"),gymID:current.gym?.gymId,initialPlayerHP:active.hp,initialOpponentHP:before))
        }
        current.opponentConditions = conditions
        applyLocalEntryAbilities(&current, onStep: onStep)
    }

    private func applyLocalEntryAbilities(_ current: inout BattleState, startsBattle: Bool = false, onStep: (LocalBattleStep) -> Void) {
        guard let active else { return }
        LocalCombat.enter(player: active, battle: &current, startsBattle: startsBattle, onStep: onStep)
    }

    private func prepareLocalBattleContext(_ current: inout BattleState) {
        if current.playerConditions == nil { current.playerConditions = [:] }
        if current.opponentConditions == nil { current.opponentConditions = [:] }
        current.playerConditions?["replacement-count"] = pokemon.filter { $0.hp > 0 && $0.id != activeID }.count
        current.playerConditions?["party-status"] = pokemon.filter { $0.status != nil }.count
        current.opponentConditions?["replacement-count"] = current.gym?.remainingOpponents.filter { $0.hp > 0 }.count ?? 0
        current.opponentConditions?["party-status"] = current.gym?.remainingOpponents.filter { $0.status != nil }.count ?? 0
    }

    private mutating func applyPartyCures(_ current: inout BattleState) {
        if current.playerConditions?.removeValue(forKey: "party-cure") != nil {
            for index in pokemon.indices { pokemon[index].status = nil }
            for key in ["sleep","toxic","nightmare"] { current.playerConditions?.removeValue(forKey:key) }
        }
        if current.opponentConditions?.removeValue(forKey: "party-cure") != nil {
            current.wild.status = nil
            if var gym = current.gym {
                for index in gym.remainingOpponents.indices { gym.remainingOpponents[index].status = nil }
                gym.opponentSleepTurns = nil
                current.gym = gym
            }
            for key in ["sleep","toxic","nightmare"] { current.opponentConditions?.removeValue(forKey:key) }
        }
    }

    private func registerActiveExperienceParticipant(in battle: inout BattleState) {
        guard let activeID else { return }
        battle.experienceParticipantIDs = (battle.experienceParticipantIDs ?? []).union([activeID])
        if battle.experienceParticipantsByOpponent == nil { battle.experienceParticipantsByOpponent = [:] }
        battle.experienceParticipantsByOpponent?[battle.wild.id] = battle.experienceParticipantIDs
    }

    private mutating func awardDefeatedOpponentExperience(in battle: inout BattleState, onStep: (LocalBattleStep) -> Void) {
        guard battle.wild.hp == 0, !(battle.experienceAwardedOpponentIDs ?? []).contains(battle.wild.id), let active else { return }
        battle.experienceAwardedOpponentIDs = (battle.experienceAwardedOpponentIDs ?? []).union([battle.wild.id])
        registerActiveExperienceParticipant(in: &battle)
        let participantIDs = battle.experienceParticipantIDs ?? []
        let participants = pokemon.indices.filter { pokemon[$0].hp > 0 && participantIDs.contains(pokemon[$0].id) }
        let defeatedName = PokemonDisplayName.name(of: battle.wild)
        onStep(.init(player: active, opponent: battle.wild, message: L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": defeatedName]), gymID: battle.gym?.gymId, faintedSideIsPlayer: false))
        guard let dex = battle.wild.serverStats?.dexNumber ?? KantoSpecies.species(named: battle.wild.name)?.dexNumber else { return }
        let amount = BattleExperiencePolicy.share(defeatedDex: dex, level: battle.wild.progression.profile.level, isTrainer: battle.gym != nil, participants: participants.count)
        for index in participants {
            var initialRecipient = pokemon[index]
            initialRecipient.restoreTemporaryBattleForm()
            guard let award = pokemon[index].grantBattleExperience(amount: amount), let displayedActive = self.active else { continue }
            let name = PokemonDisplayName.name(of: pokemon[index])
            func recipient(at level: Int, experience: Int) -> GamePokemon {
                var snapshot = pokemon[index]
                snapshot.restoreTemporaryBattleForm()
                let values = LocalBattleLevelUp(pokemon: snapshot, level: level, showsTotals: true).values
                if snapshot.progression.profile.level != level || snapshot.progression.profile.experience != experience {
                    snapshot.progression = PetProgression(profile: PetProfile(speciesName: snapshot.name, level: level, experience: experience))
                }
                if let stats = snapshot.serverStats, values.count == 6 {
                    snapshot.serverStats = GamePokemon.ServerStats(catalogVersion: stats.catalogVersion, dexNumber: stats.dexNumber,
                        ivs: stats.ivs, nature: stats.nature, values: values, captureRate: stats.captureRate)
                    snapshot.hp = min(snapshot.maxHP, initialRecipient.hp + max(0, snapshot.maxHP - initialRecipient.maxHP))
                }
                return snapshot
            }
            var previousExperience = award.initialNormalizedExperience
            var previousLevel = award.initialLevel
            var announced = false
            var emittedMoves = Set<Int>()
            func experiencePage(through experience: Int, level: Int) {
                let segment = BattleExperienceAward(pokemonID: award.pokemonID, rawExperience: announced ? 0 : award.rawExperience,
                    initialNormalizedExperience: previousExperience, finalNormalizedExperience: experience,
                    initialLevel: previousLevel, finalLevel: level)
                let message = announced ? "" : L10n.t("{name|은/는}\n{experience}의 경험치를 얻었다!", ["name": name, "experience": "\(award.rawExperience)"])
                onStep(.init(player: displayedActive, opponent: battle.wild, message: message, gymID: battle.gym?.gymId,
                    experienceAward: segment, experienceRecipient: recipient(at: level, experience: experience)))
                announced = true; previousExperience = experience; previousLevel = level
            }
            if award.finalLevel > award.initialLevel {
                for level in (award.initialLevel + 1)...award.finalLevel {
                    experiencePage(through: level * 100, level: level)
                    let message = L10n.t("{name|은/는}\n레벨 {level|이/가} 되었다!", ["name": name, "level": "\(String(level))"])
                    onStep(.init(player: displayedActive, opponent: battle.wild, message: message, gymID: battle.gym?.gymId,
                        experienceRecipient: recipient(at: level, experience: level * 100), experienceDisplayLevel: level))
                    for totals in [false, true] {
                        onStep(.init(player: displayedActive, opponent: battle.wild, message: message, gymID: battle.gym?.gymId,
                            experienceRecipient: recipient(at: level, experience: level * 100), experienceDisplayLevel: level,
                            levelUp: LocalBattleLevelUp(pokemon: pokemon[index], level: level, showsTotals: totals)))
                    }
                    let learnset = LocalMoveCatalog.data.species.first { $0.dexNumber == pokemon[index].learning?.species }?.learnset ?? []
                    for move in pokemon[index].learning?.pending ?? [] {
                        guard let id = move.moveId, !emittedMoves.contains(id),
                              learnset.first(where: { $0.moveId == id })?.level ?? 0 <= level else { continue }
                        emittedMoves.insert(id)
                        onStep(.init(player: displayedActive, opponent: battle.wild, message: LearningText.invitation(pokemon: name, move: MoveDisplayName.name(for: move)),
                            gymID: battle.gym?.gymId, experienceRecipient: recipient(at: level, experience: level * 100), experienceDisplayLevel: level, learningMove: move))
                    }
                }
            }
            if !announced || previousExperience < award.finalNormalizedExperience {
                experiencePage(through: award.finalNormalizedExperience, level: award.finalLevel)
            }
        }
    }

    @discardableResult
    private mutating func resumeLocalPlayerAction(_ current: inout BattleState, onStep: (LocalBattleStep) -> Void) -> Bool {
        guard current.wild.hp > 0, let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }),
              let move = current.playerConditions?.removeValue(forKey:"resume-move") else { return false }
        let slot = pokemon[index].moves.firstIndex { $0.moveId == move }
        LocalCombat.playerAfterOpponentSwitch(player:&pokemon[index],battle:&current,slot:slot,onStep:onStep)
        return true
    }

    private mutating func resolveBattleReplacement(_ current: inout BattleState, now: Date, onStep: (LocalBattleStep) -> Void) -> Bool {
        if current.playerConditions?["baton-pass"] != nil {
            current.pendingPlayerSwitch = "baton-pass"
            battle = current; return true
        }
        let playerForced = current.playerConditions?["forced-out"] != nil
        let opponentForced = current.opponentConditions?["forced-out"] != nil
        let opponentBaton = current.opponentConditions?["baton-pass"] != nil
        if opponentBaton, current.opponentConditions?["baton-opponent-acted"] != 1 {
            if current.playerConditions == nil { current.playerConditions = [:] }
            let plannedMove = current.playerConditions?["planned-move"] ?? 165
            current.playerConditions?["resume-move"] = plannedMove
        }
        guard playerForced || opponentForced || opponentBaton else { return false }
        if current.gym == nil {
            battle = nil; lastResolvedAt = now
            message = L10n.t("배틀을 마쳤다!"); return true
        }
        var random = LocalBattleRandom(state: current.localRandomState ?? 0)
        // The move already announced the forced switch. The exit steps only play the transition.
        if playerForced {
            let choices = pokemon.indices.filter { pokemon[$0].hp > 0 && pokemon[$0].id != activeID }
            guard !choices.isEmpty else { return false }
            if let outgoing = active, outgoing.hp > 0 {
                onStep(.init(player: outgoing, opponent: current.wild, message: "", gymID: current.gym?.gymId,
                    pokemonTransition: .init(kind: .forcedExit, isPlayer: true)))
            }
            if let old = pokemon.firstIndex(where: { $0.id == activeID }) { pokemon[old].restoreTemporaryBattleForm() }
            let next = choices[random.next(choices.count)]
            activeID = pokemon[next].id
            current.playerStages = [:]; current.playerConditions = LocalMoveEffects.afterSwitch(current.playerConditions)
            registerActiveExperienceParticipant(in: &current)
            onStep(.init(player: pokemon[next],opponent:current.wild,message:L10n.t("{pokemon}, 나와라!", ["pokemon": PokemonDisplayName.name(of: pokemon[next])]),gymID:current.gym?.gymId, pokemonTransition: .init(kind: .sendOut, isPlayer: true, ball: pokemon[next].captureBall ?? .pokeBall)))
            applyLocalEntry(to:next,in:&current,onStep:onStep)
        }
        if opponentForced || opponentBaton, var gym = current.gym {
            let choices = gym.remainingOpponents.indices.filter { gym.remainingOpponents[$0].hp > 0 }
            guard !choices.isEmpty else { return false }
            let index = choices[random.next(choices.count)]
            if !opponentBaton, let active, current.wild.hp > 0 {
                onStep(.init(player: active, opponent: current.wild, message: "", gymID: gym.gymId,
                    pokemonTransition: .init(kind: .forcedExit, isPlayer: false)))
            }
            current.wild.restoreTemporaryBattleForm()
            let outgoing = current.wild
            current.wild = gym.remainingOpponents.remove(at:index)
            gym.remainingOpponents.append(outgoing); current.gym = gym
            current.opponentConditions = opponentBaton ? LocalAdvancedControlEffects.afterBatonPass(current.opponentConditions) : LocalMoveEffects.afterSwitch(current.opponentConditions)
            if !opponentBaton { current.opponentStages = [:] }
            current.experienceParticipantIDs = current.experienceParticipantsByOpponent?[current.wild.id] ?? []
            registerActiveExperienceParticipant(in: &current)
            current.wild.battleSubstitute = current.opponentConditions?["substitute-hp"] != nil
            current.log = L10n.t("{pokemon|이/가} 나왔다!", ["pokemon": PokemonDisplayName.name(of: current.wild)])
            if let active { onStep(.init(player:active,opponent:current.wild,message:current.log,gymID:gym.gymId, pokemonTransition: .init(kind: .sendOut, isPlayer: false, ball: current.wild.captureBall ?? .pokeBall))) }
            applyLocalOpponentEntry(&current,onStep:onStep)
        }
        current.localRandomState = random.state
        if !resumeLocalPlayerAction(&current,onStep:onStep), let index = pokemon.firstIndex(where: { $0.id == activeID }), pokemon[index].hp > 0, current.wild.hp > 0 {
            LocalCombat.finishSwitchTurn(player:&pokemon[index],battle:&current,onStep:onStep)
        }
        battle = current
        return false
    }

    private mutating func resolveLocalDefeat(_ current: BattleState, now: Date, onStep: (LocalBattleStep) -> Void) {
        guard let outgoing = active else { return }
        let gymID = current.gym?.gymId
        func page(_ text: String, stage: LocalDefeatStage? = nil) {
            onStep(.init(player: outgoing, opponent: current.wild, message: text, gymID: gymID, defeatStage: stage))
        }
        onStep(.init(player: outgoing, opponent: current.wild,
            message: L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": PokemonDisplayName.name(of: outgoing)]),
            gymID: gymID, faintedSideIsPlayer: true))
        page(L10n.t("더 이상 싸울 수 있는 포켓몬이 없다!"))
        let loss = LocalDefeatPolicy.moneyLoss(highestLevel: pokemon.map { $0.progression.profile.level }.max() ?? 1,
            badges: gymBadgeTier, money: money)
        money -= loss
        if loss > 0 {
            page(gymID == nil ? L10n.t("당황해서\n¥{loss|을/를} 떨어뜨렸다!", ["loss": "\(String(loss))"]) : L10n.t("상금으로 ¥{loss|을/를} 건네주었다!", ["loss": "\(String(loss))"]))
        }
        page("…… ……")
        page("…… ……", stage: .sceneFade)
        page(L10n.t("눈앞이 깜깜해졌다!"), stage: .blackout)
        page(L10n.t("눈앞이 깜깜해졌다!"), stage: .exitFade)
        let rescue = L10n.t("상처 입고 쓰러진\n포켓몬을 보호하며\n포켓몬센터로\n서둘러 돌아왔다…")
        page(rescue, stage: .rescue)
        page(rescue, stage: .rescueExit)
        restoreLocalBattleParty(current)
        for index in pokemon.indices {
            pokemon[index].hp = pokemon[index].maxHP
            pokemon[index].status = nil
            pokemon[index].battleSubstitute = false
            for slot in pokemon[index].moves.indices { pokemon[index].moves[slot].pp = pokemon[index].moves[slot].maxPP }
        }
        battle = nil; pendingEncounter = nil; encounterXP = 0; encounterProgressRemainder = 0
        lastResolvedAt = now
        message = L10n.t("포켓몬의 체력이\n모두 회복되었다!")
        if let recovered = active {
            onStep(.init(player: recovered, opponent: current.wild, message: message, gymID: gymID, defeatStage: .recovered))
        }
    }

    private mutating func finishLocalTurn(now: Date, onStep: (LocalBattleStep) -> Void) {
        guard var current = battle else { return }
        defer {
            if battle == nil {
                restoreLocalBattleParty(current)
                if active?.hp == 0, let replacement = nextHealthyPokemonID { activeID = replacement }
            }
        }
        applyPartyCures(&current)
        message = current.log
        if !pokemon.contains(where: { $0.hp > 0 }) {
            resolveLocalDefeat(current, now: now, onStep: onStep)
            return
        }
        if resolveBattleReplacement(&current, now:now, onStep:onStep) { return }
        guard let active else { return }
        if current.playerConditions?["escaped"] != nil || current.opponentConditions?["escaped"] != nil {
            battle = nil; lastResolvedAt = now
            message = current.log.components(separatedBy: "\n").last ?? L10n.t("무사히 도망쳤다!")
            return
        }
        if active.hp <= 0, pokemon.contains(where: { $0.hp > 0 }) {
            onStep(.init(player:active,opponent:current.wild,message:L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": PokemonDisplayName.name(of: active)]),gymID:current.gym?.gymId,faintedSideIsPlayer:true))
            if current.wild.hp > 0 {
                current.pendingPlayerSwitch = "faint"; current.gym?.awaitingSwitch = true
                battle = current
                return
            }
        }
        guard current.wild.hp == 0 else {
            if current.gym != nil && active.hp <= 0 { current.gym?.awaitingSwitch = true; battle = current }
            return
        }
        awardDefeatedOpponentExperience(in: &current, onStep: onStep)
        if var gym = current.gym {
            if !gym.remainingOpponents.isEmpty {
                current.playerConditions?.removeValue(forKey: "trap")
                let healingWish = current.opponentConditions?["healing-wish"] != nil
                current.wild = gym.remainingOpponents.removeFirst()
                current.gym = gym; current.opponentStages = [:]; current.opponentConditions = LocalMoveEffects.afterSwitch(current.opponentConditions)
                current.log = L10n.t("{pokemon|이/가} 나왔다!", ["pokemon": PokemonDisplayName.name(of: current.wild)])
                if healingWish { current.opponentConditions?["healing-wish"] = 1 }
                onStep(.init(player:active,opponent:current.wild,message:current.log,gymID:gym.gymId, pokemonTransition: .init(kind: .sendOut, isPlayer: false, ball: current.wild.captureBall ?? .pokeBall)))
                applyLocalOpponentEntry(&current,onStep:onStep)
                message = current.log
                current.gym?.awaitingSwitch = active.hp <= 0
                current.experienceParticipantIDs = current.experienceParticipantsByOpponent?[current.wild.id] ?? []
                if active.hp > 0 { registerActiveExperienceParticipant(in:&current) }
                let resumed = resumeLocalPlayerAction(&current,onStep:onStep)
                battle = current
                if active.hp <= 0, current.wild.hp > 0 {
                    current.pendingPlayerSwitch = "faint"; battle = current
                } else if current.wild.hp == 0 || resumed { finishLocalTurn(now:now,onStep:onStep) }
            } else {
                if let badge = gym.badge, applyGymBattleResult(.init(badge: badge, outcome: .victory, resolvedAt: now)) {
                    let prize = LocalGymPrizePolicy.amount(for: badge)
                    let machine = LocalGymPrizePolicy.technicalMachine(for: badge)
                    money = min(Self.maximumMoney, money + prize)
                    inventory.add(machine)
                    // HGSS BattleWin: trainer acknowledgement -> prize -> field badge dialogue.
                    // Korean payout wording checked against HGSS footage; omit the absent player name.
                    message = L10n.t("{leaderName}에게 승리했다!\n{victoryDialogue}\n상금으로 {prize}원을 손에 넣었다!\n{badge|을/를} 받았다!", ["leaderName": badge.leaderName, "victoryDialogue": badge.victoryDialogue, "prize": "\(prize)", "badge": badge.displayName])
                    message += "\n" + L10n.t("{item|을/를} 받았다!", ["item": machine.displayName])
                }
                var pickupRandom = LocalBattleRandom(state: current.localRandomState ?? 0)
                for index in pokemon.indices { LocalAbilityLifecycle.pickup(&pokemon[index], random: &pickupRandom) }
                money = min(Self.maximumMoney, money + LocalAdvancedDamageEffects.payDayMoney(current))
                battle = nil; lastResolvedAt = now
            }
        } else {
            money += LocalAdvancedDamageEffects.payDayMoney(current)
            money += max(50, current.wild.progression.profile.level * 20)
            var pickupRandom = LocalBattleRandom(state: current.localRandomState ?? 0)
            for index in pokemon.indices { LocalAbilityLifecycle.pickup(&pokemon[index], random: &pickupRandom) }
            battle = nil; lastResolvedAt = now; message = L10n.t("야생 포켓몬과의 배틀에서 승리했다!")
        }
    }
}

// MARK: - PC storage (spec 2026-11-15-pc-storage)

extension TrainerGame {
    public func pokemon(at location: StorageLocation) -> GamePokemon? {
        switch location {
        case .party(let index): pokemon.indices.contains(index) ? pokemon[index] : nil
        case .box(let box, let slot):
            storage.boxes.indices.contains(box) && (0..<PokemonStorage.slotsPerBox).contains(slot) ? storage.boxes[box].slots[slot] : nil
        }
    }

    /// Local saves send a full-party capture to the boxes; with every box full no ball can be thrown.
    var canStoreCapture: Bool { serverAuthority || pokemon.count < Self.maximumPokemonCount || !storage.isFull }

    /// HGSS: the box that received the capture becomes the current box.
    mutating func storeCaptured(_ caught: GamePokemon) -> (box: Int, previous: Int)? {
        guard !serverAuthority, let spot = storage.firstEmptySlot(from: storage.currentBox) else { return nil }
        let previous = storage.currentBox
        storage.boxes[spot.box].slots[spot.slot] = caught
        storage.currentBox = spot.box
        return (spot.box, previous)
    }

    static func transferMessage(_ pet: GamePokemon, box: Int, previous: Int, storage: PokemonStorage) -> String {
        let name = PokemonDisplayName.name(of: pet)
        return box == previous
            ? L10n.t("{pokemon|은/는}\n{box|으로/로} 전송되었다!", ["pokemon": name, "box": storage.name(of: box)])
            : L10n.t("{previous|이/가} 가득 차서\n{pokemon|은/는} {box|으로/로} 전송되었다!", ["previous": storage.name(of: previous), "pokemon": name, "box": storage.name(of: box)])
    }

    /// HGSS `BoxAppMan_OnLastAliveMon`: the party may lose this Pokémon only if it is fainted or another one can fight.
    private func partyCanLose(_ index: Int) -> Bool {
        pokemon.count > 1 && (pokemon[index].hp == 0 || pokemon.indices.contains { $0 != index && pokemon[$0].hp > 0 })
    }

    private mutating func reassignActiveIfNeeded() {
        guard !pokemon.contains(where: { $0.id == activeID }) else { return }
        activeID = (pokemon.first { $0.hp > 0 } ?? pokemon.first)?.id
    }

    private func isValid(_ location: StorageLocation) -> Bool {
        switch location {
        case .party(let index): (0..<Self.maximumPokemonCount).contains(index)
        case .box(let box, let slot): (0..<PokemonStorage.boxCount).contains(box) && (0..<PokemonStorage.slotsPerBox).contains(slot)
        }
    }

    public mutating func selectBox(_ index: Int) {
        guard (0..<PokemonStorage.boxCount).contains(index) else { return }
        storage.currentBox = index
    }

    /// Sets or clears (empty text) the nickname of a party or PC Pokémon. Answers a pending nickname question.
    @discardableResult
    public mutating func renamePokemon(_ id: UUID, to text: String) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        if let index = pokemon.firstIndex(where: { $0.id == id }) {
            pokemon[index].nickname = PokemonNickname.normalized(text, species: pokemon[index].name)
        } else if let box = storage.boxes.firstIndex(where: { $0.slots.contains { $0?.id == id } }),
                  let slot = storage.boxes[box].slots.firstIndex(where: { $0?.id == id }),
                  var stored = storage.boxes[box].slots[slot] {
            stored.nickname = PokemonNickname.normalized(text, species: stored.name)
            storage.boxes[box].slots[slot] = stored
        } else {
            return .invalid
        }
        if nicknameOfferID == id { nicknameOfferID = nil }
        return nil
    }

    /// "No" to the nickname question after a catch.
    public mutating func dismissNicknameOffer() {
        nicknameOfferID = nil
    }

    /// HGSS NAME: trimmed, cut to 8 characters; an empty name restores the default.
    @discardableResult
    public mutating func renameBox(_ index: Int, to name: String) -> StorageRejection? {
        guard (0..<PokemonStorage.boxCount).contains(index) else { return .invalid }
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PokemonStorage.nameLimit))
        storage.boxes[index].name = trimmed.isEmpty || trimmed == PokemonStorage.defaultName(index) ? nil : trimmed
        return nil
    }

    @discardableResult
    public mutating func setWallpaper(_ index: Int, to wallpaper: Int) -> StorageRejection? {
        guard (0..<PokemonStorage.boxCount).contains(index), (0..<PokemonStorage.wallpaperCount).contains(wallpaper) else { return .invalid }
        storage.boxes[index].wallpaper = wallpaper == index % PokemonStorage.wallpaperCount ? nil : wallpaper
        return nil
    }

    /// Party → first empty slot of `box`.
    @discardableResult
    public mutating func deposit(partyIndex: Int, toBox box: Int) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        guard pokemon.indices.contains(partyIndex), (0..<PokemonStorage.boxCount).contains(box) else { return .invalid }
        guard partyCanLose(partyIndex) else { return .lastHealthy }
        guard let slot = storage.boxes[box].slots.firstIndex(where: { $0 == nil }) else { return .boxFull }
        storage.boxes[box].slots[slot] = pokemon.remove(at: partyIndex)
        reassignActiveIfNeeded()
        return nil
    }

    /// Box → end of the party.
    @discardableResult
    public mutating func withdraw(box: Int, slot: Int) -> StorageRejection? {
        guard pokemon.count < Self.maximumPokemonCount || battle != nil else { return .partyFull }
        return move(from: .box(box, slot), to: .party(pokemon.count))
    }

    /// Moves into an empty slot or swaps with the occupant. `.party(pokemon.count)` appends to the party.
    @discardableResult
    public mutating func move(from source: StorageLocation, to target: StorageLocation) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        guard isValid(source), isValid(target) else { return .invalid }
        guard source != target else { return nil }
        guard let moving = pokemon(at: source) else { return .empty }
        let occupant = pokemon(at: target)
        switch (source, target) {
        case (.party, .party):
            guard let occupant else { return .invalid }
            swapPokemon(moving.id, occupant.id)
        case let (.party(from), .box(box, slot)):
            if let occupant {
                guard occupant.hp > 0 || partyCanLose(from) else { return .lastHealthy }
                pokemon[from] = occupant
            } else {
                guard partyCanLose(from) else { return .lastHealthy }
                pokemon.remove(at: from)
            }
            storage.boxes[box].slots[slot] = moving
        case let (.box(box, slot), .party(to)):
            if let occupant {
                guard moving.hp > 0 || partyCanLose(to) else { return .lastHealthy }
                pokemon[to] = moving
            } else {
                guard pokemon.count < Self.maximumPokemonCount else { return .partyFull }
                pokemon.append(moving)
            }
            storage.boxes[box].slots[slot] = occupant
        case let (.box(fromBox, fromSlot), .box(toBox, toSlot)):
            storage.boxes[fromBox].slots[fromSlot] = occupant
            storage.boxes[toBox].slots[toSlot] = moving
        }
        reassignActiveIfNeeded()
        return nil
    }

    @discardableResult
    public mutating func release(at location: StorageLocation) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        guard isValid(location) else { return .invalid }
        guard pokemon(at: location) != nil else { return .empty }
        switch location {
        case .party(let index):
            guard partyCanLose(index) else { return .lastHealthy }
            pokemon.remove(at: index)
            reassignActiveIfNeeded()
        case .box(let box, let slot):
            storage.boxes[box].slots[slot] = nil
        }
        return nil
    }

    /// Save schema 1 → 2 (spec D4): the pending capture and any party overflow move into the boxes.
    public mutating func migrateIntoStorage() {
        guard !serverAuthority else { return }
        var moving: [GamePokemon] = []
        if pokemon.count > Self.maximumPokemonCount {
            moving = Array(pokemon[Self.maximumPokemonCount...])
            pokemon.removeSubrange(Self.maximumPokemonCount...)
        }
        if let pending = pendingCapturedPokemon { moving.append(pending) }
        guard !moving.isEmpty else { return }
        for pet in moving {
            guard let spot = storage.firstEmptySlot(from: 0) else { break }
            storage.boxes[spot.box].slots[spot.slot] = pet
        }
        if let pending = pendingCapturedPokemon {
            pendingCapturedPokemon = nil
            message = Self.transferMessage(pending, box: 0, previous: 0, storage: storage)
        }
        reassignActiveIfNeeded()
    }
}
