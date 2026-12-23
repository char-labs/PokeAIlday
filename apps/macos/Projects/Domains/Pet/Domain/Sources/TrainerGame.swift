import Foundation

public struct TrainerGame: Codable, Equatable, Sendable {
    public internal(set) var localDesktopSeconds = 0
    public internal(set) var localDesktopDay: String?
    public internal(set) var localDesktopXP = 0
    public internal(set) var serverAuthority = false
    public internal(set) var activitySyncVersion = 0
    public internal(set) var encounterEpochId: String?
    public internal(set) var activityRemainder: Int64 = 0
    public internal(set) var battleControlDeviceId: String?
    public internal(set) var battleControlGeneration: Int64 = 0
    public internal(set) var encounterNotificationClaimed = false
    public static let maximumPokemonCount = 6
    public static let maximumMoney = 999_999
    /// HGSS has no separate lead: outside battle the first healthy party member goes out (and is the desktop pet).
    public internal(set) var pokemon: [GamePokemon] = [] { didSet { settleLead() } }
    public internal(set) var pendingCapturedPokemon: GamePokemon?
    /// A just-caught Pokémon whose nickname question has not been answered yet (asked once after the battle).
    public internal(set) var nicknameOfferID: UUID?
    public internal(set) var storage = PokemonStorage()
    /// Nil until the player makes a Trainer Card.
    public internal(set) var trainer: TrainerProfile?
    /// When the first Pokémon was chosen; nil for saves from before the Trainer Card.
    public internal(set) var adventureStartedAt: Date?
    /// A nearby trade saved here whose other half is not known to be saved (spec 2026-11-22-local-network-trade).
    public internal(set) var unsettledTrade: TradeRecord?
    /// The last nearby trades saved here, newest last; answers a trainer asking whether a trade went through.
    public internal(set) var recentTradeIDs: [UUID] = []
    /// Nearby battle score per trainer ID (spec 2026-11-28-local-network-battle).
    public internal(set) var linkBattleRecords: [UUID: LinkBattleRecord] = [:]
    /// Results saved here that the other side has not confirmed saving.
    public internal(set) var unconfirmedLinkBattles: [UnconfirmedLinkBattle] = []
    /// The last nearby battles counted here, newest last, so one battle is never counted twice.
    public internal(set) var recentLinkBattleIDs: [UUID] = []
    /// Display names captured when blocking. Older saves only have the IDs.
    public internal(set) var blockedTrainerNames: [UUID: String] = [:]
    /// Manual and legality blocks shared by trade and battle, newest last.
    public internal(set) var blockedTraders: [UUID] = []
    public internal(set) var activeID: UUID?
    public internal(set) var money = 5_000 {
        didSet {
            if !serverAuthority, activitySyncVersion == 0, money > Self.maximumMoney {
                money = Self.maximumMoney
            }
        }
    }
    public internal(set) var inventory = Inventory(stacks: [.pokeBall: 5, .potion: 2, .ether: 1])
    var hasAnnouncedEvolutionStones = false
    /// Set when the one Exp. Share of a save is given (spec 2026-12-02-exp-share), even if it is later tossed.
    public internal(set) var hasReceivedExpShare = false
    /// The case the first Pokémon came from; nil for saves from before the Johto starters or with the switch off (Kanto).
    public internal(set) var starterRegion: StarterRegion?
    /// Set once the Red reward (a starter of the other region) is taken; it is never offered again.
    public internal(set) var hasReceivedRedReward = false
    /// Raw values of the special trainers the player has started a battle with, and has beaten.
    public internal(set) var metSpecialTrainers: [String] = []
    public internal(set) var defeatedSpecialTrainers: [String] = []
    public internal(set) var earnedGymBadges: [EarnedGymBadge] = []
    /// Johto stage 5: badges from the eight Johto Gyms, kept apart so the Kanto eight-badge rules stay unchanged.
    public internal(set) var earnedJohtoBadges: [EarnedJohtoBadge] = []
    /// When each leader's rematch was last won, by badge raw value; one win per rematch window (`hasWonRematch`).
    public internal(set) var rematchWins: [String: Date] = [:]
    /// Wins in the current Elite Four run, 0 to 4; nil in saves from before runs restarted (`leagueRunWins`).
    var leagueWins: Int?
    /// Red is back on the summit: set by each Lance win after he was beaten, cleared by beating him again.
    public internal(set) var redReturned = false
    /// When the last Silver battle started; one a week (`canBattleSilver`).
    public internal(set) var lastSilverBattleAt: Date?
    /// The current boss's bag (trainers.json `items`): true while that slot's Full Restore is unused. Set when a
    /// boss battle starts. Kept out of `GymChallenge`: one more field there pushed the Debug battle path past the
    /// test thread's stack (2026-12-19).
    var bossTrainerItems: [Bool]?
    public internal(set) var gymProgress: GymProgress?
    public internal(set) var caughtSpecies: [Int] = []
    var wildCaughtUniqueSpecies: Set<Int> = []
    public internal(set) var legendaryEncounterCount = 0
    /// Roamers met and still roaming, with the HP and status they left the last battle with (Johto stage 4).
    var roamingLegends: [GamePokemon] = []
    /// The Lounge egg (Johto stage 6), kept apart from `pokemon`; it takes a party slot (`partyRoom`).
    public internal(set) var egg: GameEgg?
    /// Unown forms caught (Johto stage 6), `UnownForm.all` names.
    var unownForms: [String] = []
    /// Wild encounters since the last gauge trainer; the next one after three is a trainer.
    var localWildEncountersSinceTrainer = 0
    /// Species of the last wild encounters, oldest first (spec 2026-12-15-wild-first-stage-variety).
    var recentWildSpecies: [Int] = []
    /// The last successful Pokémon Center heal; the Lounge gauge counts from here.
    public internal(set) var lastFreeRestAt: Date?
    /// Tokens since `lastFreeRestAt`, capped at the gauge goal; nil in saves from before the Lounge.
    var centerHealTokens: Int?
    /// Battle Points, kept apart from money; saves from before the BP exchange open with 0.
    public internal(set) var battlePoints = 0
    public internal(set) var processedTokens = -1
    /// Local play counts each effective token as 1.8 for growth and encounters (spec 2026-12-15-codex-input-weight).
    static let localTokenBoostPercent = 180
    /// Local wild encounters need this many token credits (100 tokens each), 30,000 tokens. A multiple of 5,
    /// so 300 desktop seconds fill the gauge without a rounding gap.
    static let localEncounterCredits = 300
    static let desktopEncounterDuration = 300
    /// Seconds after the last encounter ends before the next local encounter can appear.
    public static let localEncounterCooldown: TimeInterval = 180
    public static let localEncounterAnalyticsRulesVersion = "local-v1"
    var isLocalCatalog: Bool { active?.serverStats?.catalogVersion == "local-v1" }
    private var encounterThreshold: Int { isLocalCatalog ? Self.localEncounterCredits : 75 }
    public internal(set) var encounterXP = 0
    public internal(set) var encounterProgressRemainder = 0
    /// Local-only attribution. Nil with nonempty progress means its sources predate tracking.
    var encounterDesktopUnits: Int?
    /// 0...1 toward the next wild encounter, including the fractional remainder.
    public var encounterProgress: Double {
        min(1, Double(localEncounterGaugeUnits) / Double(encounterThreshold * EncounterGauge.unitsPerCredit))
    }
    public internal(set) var encounterProgressVersion: String?
    public internal(set) var pendingEncounter: WildEncounter?
    public internal(set) var battle: BattleState? {
        didSet {
            // Every battle exit funnels through here: in-battle switches never outlive the battle.
            if battle == nil, let oldValue {
                settleRoamingLegend(after: oldValue)
                for index in pokemon.indices { pokemon[index].restoreKnockedOffItem() }
                settleLead()
            }
        }
    }
    public internal(set) var lastResolvedAt: Date?
    public internal(set) var message = ""
    public internal(set) var analyticsProfile: AnalyticsProfile?
    var dailyTokenGrowth: DailyTokenGrowth?
    var tokenGrowthWindows: TokenGrowthWindows?
    public internal(set) var starterPokemonID: UUID?
    public internal(set) var analyticsMilestones: [AnalyticsMilestone] = []
    public static let maximumAnalyticsMilestones = 100

    public init() {}

    public var active: GamePokemon? { pokemon.first { $0.id == activeID } }

    /// The Pokémon the desktop pet shows outside battle. In battle it stays the first healthy one in party order,
    /// whoever is sent out.
    public var lead: GamePokemon? { (battle == nil ? active : nil) ?? pokemon.first { $0.hp > 0 } ?? pokemon.first }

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

    public mutating func chooseStarter(_ species: String, johto: Bool = JohtoRelease.isEnabled) {
        guard pokemon.isEmpty, let region = StarterRegion.choosable(johto: johto).first(where: { $0.species.contains(species) }) else { return }
        let starter = GamePokemon(species: species)
        pokemon = [starter]
        activeID = starter.id
        if johto { starterRegion = region }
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
    mutating func settleLead() {
        guard battle == nil, !serverAuthority else { return }
        let lead = (pokemon.first { $0.hp > 0 } ?? pokemon.first)?.id
        if activeID != lead { activeID = lead }
    }

    var nextHealthyPokemonID: UUID? {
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
            encounterDesktopUnits = nil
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
        if encounterInProgress { resetLocalEncounterGauge() }
        if processedTokens < 0 {
            processedTokens = max(0, total)
            return false
        }
        guard total > processedTokens else { return createsLocalEncounter && createEncounterIfReady(now: now) }
        countCenterHealTokens(upTo: total)
        countEggTokens(upTo: total)
        let oldXP = processedTokens / 100
        let newXP = total / 100
        processedTokens = total
        let gained = newXP - oldXP
        guard gained > 0, let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return false }
        let previousMaximum = pokemon[index].maxHP
        if !serverAuthority { pokemon[index].reconcileLocalMoves() }
        _ = pokemon[index].progression.applyTokenDelta(gained * (isLocal ? Self.localTokenBoostPercent : 100), now: now)
        if !serverAuthority { pokemon[index].reconcileLocalMoves() }
        if pokemon[index].hp > 0 {
            pokemon[index].hp += max(0, pokemon[index].maxHP - previousMaximum)
        }
        if !encounterInProgress {
            if isLocal {
                let ability = active?.ability?.identifier
                let gainedUnits = min(threshold * 2, gained) * EncounterGauge.unitsPerCredit
                    * (ability == "illuminate" ? 2 : 1) / (ability == "stench" ? 2 : 1)
                advanceLocalEncounterGauge(by: gainedUnits, fromDesktop: false)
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
              serverAuthority || uniqueWildCaptureBlock(for: battle.wild.name) == nil,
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
            if !serverAuthority && activitySyncVersion == 0 {
                awardOpponentExperience(in: &battle, captured: true, onStep: { _ in })
            }
            var caught = battle.wild
            caught.restoreTemporaryBattleForm()
            recordUniqueWildCapture(caught)
            caught.captureBall = ball
            caught.hp = caught.maxHP
            if pokemon.count < min(maximumPokemonCount, partyRoom) {
                pokemon.append(caught)
                nicknameOfferID = caught.id
            } else if storeCaptured(caught, now: now) == nil {
                pendingCapturedPokemon = caught
            } else {
                nicknameOfferID = caught.id
            }
            money += max(50, caught.progression.profile.level * 20)
            self.battle = nil
            lastResolvedAt = now
            message = pokemon.count >= min(maximumPokemonCount, partyRoom) && pendingCapturedPokemon != nil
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
            guard pokemon.count >= min(maximumPokemonCount, partyRoom),
                  let index = pokemon.firstIndex(where: { $0.id == id }) else { return }
            guard !pokemon[index].holdsExpShare else { message = StorageRejection.holdsExpShare.message; return }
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
        guard !pokemon[index].holdsExpShare else { message = StorageRejection.holdsExpShare.message; return }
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
        guard let target = pokemon[index].progression.pendingEvolution?.targetSpeciesName,
              KantoSpecies.species(named: target) != nil else { return }
        let suspended = pokemon[index].suspendTemporaryBattleForm()
        defer { pokemon[index].resumeTemporaryBattleForm(suspended) }
        let previousMaximum = pokemon[index].maxHP
        // EVO_TRADE_ITEM uses the held item up when the Pokémon evolves.
        if let item = pokemon[index].progression.pendingEvolution?.consumedHeldItem, pokemon[index].heldItem == item {
            pokemon[index].heldItem = nil
        }
        _ = pokemon[index].progression.acceptPendingEvolution()
        // The original registers the evolved species (Pokedex_Capture in evolution.c).
        if let dex = KantoSpecies.species(named: pokemon[index].name)?.dexNumber, !caughtSpecies.contains(dex) { caughtSpecies.append(dex) }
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
        // A trade evolution cannot be stopped, as in the original (no B-cancel flag for EVO_CLASS_BY_TRADE).
        guard let pending = pokemon[index].progression.pendingEvolution, !pending.isByTrade else { return }
        _ = pokemon[index].progression.cancelPendingEvolution()
        message = L10n.t("진화를 멈췄습니다.")
    }
}
