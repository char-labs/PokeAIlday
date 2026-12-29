import Foundation

extension TrainerGame {
    /// HGSS msg_0197_00793. The Korean wording is not checked against a Korean ROM.
    public static var noRunningFromTrainerMessage: String { L10n.t("안 돼! 승부 도중에 상대에게 등을 보일 수는 없어!") }

    /// A normal battle restriction still applies when the same command is repeated.
    public var runAwayRestriction: String? {
        if battle?.gym != nil || battle == nil && pendingEncounter?.trainer != nil {
            return Self.noRunningFromTrainerMessage
        }
        guard active?.ability?.identifier != "run-away" else { return nil }
        let conditions = battle?.playerConditions ?? [:]
        if ["ingrain", "trap", "mean-look"].contains(where: { conditions[$0] != nil }) {
            return L10n.t("지금은 도망칠 수 없습니다.")
        }
        if let active, let target = battle?.wild, LocalAbilityLifecycle.trapped(active, by: target) {
            return L10n.t("상대의 특성 때문에 도망칠 수 없습니다.")
        }
        return nil
    }

    /// BattlerCanSwitch: the voluntary-switch refusals in `switchGym` (binding, Ingrain, Mean Look, a trapping Ability),
    /// which the battle party screen shows on Shift. A forced switch (fainted, Baton Pass) is never held in.
    public var playerSwitchTrapped: Bool {
        guard let current = battle, !current.awaitsPlayerSwitch, let outgoing = active else { return false }
        let own = current.playerConditions ?? [:]
        return ["ingrain", "trap", "mean-look"].contains { own[$0] != nil } || LocalAbilityLifecycle.trapped(outgoing, by: current.wild)
    }

    private mutating func startJohtoBoss(_ boss: JohtoBoss, now: Date, seed: UInt64, onStep: (LocalBattleStep) -> Void) {
        guard boss == .silver ? canBattleSilver(at: now) : boss == nextLeagueBoss(), battle == nil, pendingEncounter == nil,
              pendingCapturedPokemon == nil, active?.hp ?? 0 > 0 else { return }
        var random = LocalBattleRandom(state: seed)
        let (opponents, items) = johtoBossParty(boss, random: &random)
        beginTrainerBattle(id: boss.rawValue, name: boss.name, opponents: opponents, seed: seed, random: random, onStep: onStep)
        guard battle != nil else { return }
        setTrainerItems(gymID: boss.rawValue, rulesVersion: "kanto-gym-v1", count: items)
        if !metSpecialTrainers.contains(boss.rawValue) { metSpecialTrainers.append(boss.rawValue) }
        if boss == .silver { lastSilverBattleAt = now }
    }

    /// One flag per trainer item, emptied when used; nil when the trainer has none.
    private mutating func setTrainerItems(gymID: String, rulesVersion: String, count: Int) {
        let items = Self.trainerItemCount(gymID: gymID, rulesVersion: rulesVersion, count: count)
        bossTrainerItems = items > 0 ? Array(repeating: true, count: items) : nil
    }

    private mutating func beginTrainerBattle(id: String, name: String, opponents: [GamePokemon], seed: UInt64,
                                             random: LocalBattleRandom, weather: BattleWeatherState? = nil,
                                             rulesVersion: String = "kanto-gym-v1", link: LinkBattleContext? = nil, log: String? = nil,
                                             onStep: (LocalBattleStep) -> Void) {
        guard let first = opponents.first, let lead = active else { return }
        var next = BattleState(wild: first, log: log ?? L10n.t("{leaderName|과/와}의 배틀 시작!", ["leaderName": name]))
        next.gym = GymChallenge(gymId: id, rulesVersion: rulesVersion, remainingOpponents: Array(opponents.dropFirst()), opponentCount: opponents.count)
        next.link = link
        next.weather = weather
        next.localRandomState = random.state
        next.rulesVersion = "local-battle-v1"
        next.experienceParticipantIDs = [lead.id]
        LocalCombat.planOpponent(in: &next, lead: lead, party: pokemon, seed: seed)
        if let trainer = SpecialTrainer(rawValue: id) {
            for page in trainer.openingPages(rematch: rulesVersion == GymRematch.rulesVersion) {
                onStep(.init(player: lead, opponent: first, message: page, gymID: id, trainerAppearance: .fieldDialogue))
            }
        } else if let script = trainerScript(gymID: id, rulesVersion: rulesVersion) {
            for page in script.opening {
                onStep(.init(player: lead, opponent: first, message: page, gymID: id, trainerAppearance: .fieldDialogue))
            }
        }
        if let weather {
            onStep(.init(player: lead, opponent: first, message: WeatherDialogue.starts(weather.kind), gymID: id,
                         startsBattle: true, weather: .init(kind: weather.kind, phase: .overworldStart)))
        }
        applyLocalEntryAbilities(&next, startsBattle: weather == nil, onStep: onStep)
        battle = next
        message = next.log
        resetLocalEncounterGauge()
        setTrainerItems(gymID: id, rulesVersion: rulesVersion, count: 0) // Johto bosses set their count afterwards.
    }

    /// A nearby battle on a scratch game: the requester's party is `pokemon`, the accepter's is the trainer side.
    /// `LinkBattleContext.gymID` matches no badge or special trainer, so no leader text, prize or badge applies.
    mutating func beginLinkBattle(_ context: LinkBattleContext, opponents: [GamePokemon], seed: UInt64, log: String,
                                  onStep: (LocalBattleStep) -> Void = { _ in }) {
        beginTrainerBattle(id: LinkBattleContext.gymID, name: "", opponents: opponents, seed: seed,
                           random: LocalBattleRandom(state: seed), rulesVersion: LinkBattleContext.rulesVersion,
                           link: context, log: log, onStep: onStep)
    }

    public mutating func performLocalCommand(_ command: GameCommand,
                                            now: Date = Date(), seed: UInt64 = UInt64.random(in: .min ... .max), onStep: (LocalBattleStep) -> Void = { _ in }) {
        guard !serverAuthority, activitySyncVersion == 0 else { return }
        if battle?.link != nil {
            // Nearby battle: no bag, capture or running; the run slot asks to forfeit instead.
            switch command {
            case .capture, .useItem, .runAway: return
            default: break
            }
        }
        switch command {
        case .startBattle:
            guard active?.hp ?? 0 > 0, battle == nil else { return }
            if let encounter = pendingEncounter, let pending = encounter.trainer, let trainer = pending.trainerClass {
                beginTrainerBattle(id: trainer.gymID, name: trainer.name, opponents: [encounter.pokemon] + pending.remainingOpponents,
                                   seed: seed, random: LocalBattleRandom(state: seed), rulesVersion: LocalTrainerClass.rulesVersion,
                                   onStep: onStep)
                if battle != nil { pendingEncounter = nil }
                return
            }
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
                if roamingLegends.contains(where: { $0.id == current.wild.id }) {
                    var conditions = current.opponentConditions ?? [:]
                    conditions[LocalCombat.roamingFleeKey] = 1
                    current.opponentConditions = conditions
                }
                battle = current
            }
        case let .startGym(badge):
            guard badge == GymBadge.next(after: gymBadgeTier),
                  battle == nil, pendingEncounter == nil, pendingCapturedPokemon == nil, active?.hp ?? 0 > 0 else { return }
            var random = LocalBattleRandom(state: seed)
            let opponents = GymLeaderParty.party(for: badge).members.map { member in
                var pet = GamePokemon(species: member.species, level: member.level)
                pet.progression.friendship = 255 // HGSS TrMon_FrustrationCheckAndSetFriendship
                pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
                pet.moves = member.moves.isEmpty ? GymLeaderParty.levelUpMoves(for: pet) : GymLeaderParty.moves(member.moves)
                return pet
            }
            beginTrainerBattle(id: badge.rawValue, name: badge.leaderName, opponents: opponents, seed: seed, random: random, onStep: onStep)
        case let .rematchGym(badge):
            guard canRematch(badge, at: now), battle == nil, pendingEncounter == nil,
                  pendingCapturedPokemon == nil, active?.hp ?? 0 > 0 else { return }
            var random = LocalBattleRandom(state: seed)
            let opponents = GymRematch.party(for: badge, random: &random)
            beginTrainerBattle(id: badge.rawValue, name: badge.leaderName, opponents: opponents, seed: seed, random: random,
                               rulesVersion: GymRematch.rulesVersion, onStep: onStep)
        case let .startJohtoGym(badge):
            guard badge == nextJohtoGym(), battle == nil, pendingEncounter == nil,
                  pendingCapturedPokemon == nil, active?.hp ?? 0 > 0 else { return }
            var random = LocalBattleRandom(state: seed)
            let opponents = JohtoGym.firstParty(for: badge, random: &random)
            beginTrainerBattle(id: badge.rawValue, name: badge.leaderName, opponents: opponents, seed: seed, random: random,
                               rulesVersion: JohtoGym.rulesVersion, onStep: onStep)
        case let .rematchJohtoGym(badge):
            guard canRematch(badge, at: now), battle == nil, pendingEncounter == nil,
                  pendingCapturedPokemon == nil, active?.hp ?? 0 > 0 else { return }
            var random = LocalBattleRandom(state: seed)
            let opponents = JohtoGym.rematchParty(for: badge, random: &random)
            beginTrainerBattle(id: badge.rawValue, name: badge.leaderName, opponents: opponents, seed: seed, random: random,
                               rulesVersion: JohtoGym.rematchRulesVersion, onStep: onStep)
        case let .startJohtoBoss(boss):
            startJohtoBoss(boss, now: now, seed: seed, onStep: onStep)
        case let .startTrainerBattle(trainer):
            guard canBattle(trainer, at: now), battle == nil, pendingEncounter == nil,
                  pendingCapturedPokemon == nil, active?.hp ?? 0 > 0 else { return }
            var random = LocalBattleRandom(state: seed)
            // Green's rematch is on the leaders' terms: one win a week and nothing lost in defeat. Red's stays as the first battle.
            let rematch = trainer == .green && hasDefeated(trainer)
            let opponents = trainer.party(rematch: rematch, random: &random)
            beginTrainerBattle(id: trainer.rawValue, name: trainer.name, opponents: opponents, seed: seed, random: random,
                               weather: trainer == .red ? .mountSilverHail : nil,
                               rulesVersion: rematch ? GymRematch.rulesVersion : "kanto-gym-v1", onStep: onStep)
            if battle != nil, !metSpecialTrainers.contains(trainer.rawValue) { metSpecialTrainers.append(trainer.rawValue) }
            if trainer == .red {
                let hour = Calendar.current.component(.hour, from: now)
                battle?.gym?.battlefieldPalette = (4..<17).contains(hour) ? 0 : (17..<20).contains(hour) ? 1 : 2
            }
        case let .switchGym(pokemonID):
            guard var current = battle,
                  let index = pokemon.firstIndex(where: { $0.id == pokemonID && $0.hp > 0 }), activeID != pokemonID else { return }
            let forced = current.awaitsPlayerSwitch
            let batonPass = current.pendingPlayerSwitch == "baton-pass"
            // U-turn (subscript_0175_PivotMove) continues the turn like Baton Pass but passes nothing on.
            let pivot = current.pendingPlayerSwitch == "u-turn"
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
                    message: pivot ? LocalPokemonTransition.pivotMessage(outgoing, isPlayer: true) : LocalPokemonTransition.recallMessage(outgoing, isPlayer: true), gymID: current.gym?.gymId,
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
            if batonPass, current.playerConditions?["power-trick"] != nil { LocalAdvancedSupportEffects.swapAttackAndDefense(&pokemon[index]) }
            // A replacement after a faint comes in between turns (BattleControllerPlayer_TurnEnd), so Speed Boost works on its first turn.
            if forced, !batonPass, !pivot { current.playerConditions?[LocalAbilityLifecycle.settledKey] = 1 }
            pokemon[index].battleSubstitute = current.playerConditions?["substitute-hp"] != nil
            current.log = LocalPokemonTransition.sendOutMessage(pokemon[index], isPlayer: true)
            onStep(.init(player:pokemon[index],opponent:current.wild,message:current.log,gymID:current.gym?.gymId, pokemonTransition: .init(kind: .sendOut, isPlayer: true, ball: pokemon[index].captureBall ?? .pokeBall)))
            applyLocalEntry(to:index,in:&current,onStep:onStep)
            if pokemon[index].hp > 0, !forced || batonPass || pivot {
                if pursuitIntercepted || ((batonPass || pivot) && batonOpponentActed) {
                    LocalCombat.finishSwitchTurn(player: &pokemon[index], battle: &current, onStep: onStep)
                } else if !batonPass, !pivot, current.link != nil, let replacement = LocalCombat.opponentSwitchIndex(in: &current, facing: pokemon[index]) {
                    // Both nearby trainers switched: the accepter's Pokémon comes in, then the turn ends.
                    switchLocalOpponent(in: &current, to: replacement, playerIndex: index, playerSlot: nil, playerActs: false, onStep: onStep)
                } else {
                    LocalCombat.opponentTurn(player: &pokemon[index], battle: &current, continuingTurn: batonPass || pivot, playerJustSwitched: true, onStep: onStep)
                }
            }
            battle = current; finishLocalTurn(now: now, onStep: onStep)
        case .forfeitGym, .runAway:
            // msg_0197_00793 for every trainer battle, and for a gauge trainer who is still waiting to battle.
            if command == .runAway, let restriction = runAwayRestriction {
                message = restriction; return
            }
            guard battle != nil || pendingEncounter != nil else { return }
            // Forfeiting a gym or trainer battle is a defeat with its usual penalty (kanto-gyms contract).
            if command == .forfeitGym, let current = battle, current.gym != nil {
                resolveLocalDefeat(current, now: now, forfeited: true, onStep: onStep)
                encounterXP = 0; encounterDesktopUnits = nil
                return
            }
            let specialTrainer = battle?.gym.flatMap { SpecialTrainer(rawValue: $0.gymId) }
            restoreLocalBattleParty(battle)
            battle = nil; pendingEncounter = nil; encounterXP = 0; lastResolvedAt = now
            encounterDesktopUnits = nil
            message = command == .forfeitGym ? L10n.t("체육관 도전을 마쳤습니다.") : L10n.t("무사히 도망쳤다!")
            if command == .forfeitGym, let specialTrainer { message = L10n.t("{trainer|과/와}의 배틀을 마쳤다.", ["trainer": specialTrainer.name]) }
        case let .strike(requestedSlot):
            guard var current = battle, current.wild.hp > 0, !current.awaitsPlayerSwitch,
                  let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }) else { return }
            let availableMoves = LocalBattleMoveAvailability.moves(pokemon:pokemon[index],opponent:current.wild,conditions:current.playerConditions ?? [:],opponentConditions:current.opponentConditions ?? [:])
            let available = availableMoves.indices.filter { availableMoves[$0].pp > 0 && availableMoves[$0].supported != false }
            let forcedAction = LocalBattleMoveAvailability.forcedAction(pokemon: pokemon[index], conditions: current.playerConditions ?? [:])
            let slot: Int?
            switch forcedAction {
            case let .move(forcedSlot): slot = forcedSlot
            case .recharge: slot = nil
            case nil: slot = available.isEmpty ? nil : requestedSlot
            }
            if forcedAction == nil, !available.isEmpty && (slot == nil || !available.contains(slot!)) { message = L10n.t("이 기술은 현재 사용할 수 없습니다."); return }
            if forcedAction == nil, available.isEmpty {
                // Invalid continuations from the saved turn cannot override Struggle.
                if var conditions = current.playerConditions {
                    LocalAdvancedDamageEffects.interrupt(&conditions)
                    conditions.removeValue(forKey: "charging-slot")
                    conditions.removeValue(forKey: "charging-move")
                    current.playerConditions = conditions
                }
                let player = pokemon[index]
                let notice = L10n.t("{name|은/는} 쓸 수 있는 기술이 없다!", ["name": PokemonDisplayName.name(of: player)])
                onStep(.init(player: player, opponent: current.wild, message: notice, gymID: current.gym?.gymId))
            }
            registerActiveExperienceParticipant(in: &current)
            prepareLocalBattleContext(&current)
            if let replacement = LocalCombat.opponentSwitchIndex(in: &current, facing: pokemon[index]) {
                switchLocalOpponent(in: &current, to: replacement, playerIndex: index, playerSlot: slot, onStep: onStep)
            } else if useOpponentItem(in: &current, playerIndex: index, playerSlot: slot, onStep: onStep) {
            } else {
                LocalCombat.turn(player: &pokemon[index], battle: &current, slot: slot, onStep: onStep)
            }
            battle = current; finishLocalTurn(now: now, onStep: onStep)
        case let .capture(value):
            guard var current = battle, current.wild.hp > 0, !current.awaitsPlayerSwitch,
                  value.category == .balls,
                  let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }),
                  inventory.quantity(of: value) > 0 else { return }
            if let gym = current.gym {
                onStep(.init(player: pokemon[index], opponent: current.wild, message: CaptureDialogue.use(value),
                             gymID: gym.gymId, capture: .init(deflectedBall: value, initialPartyCount: pokemon.count)))
                for page in [L10n.t("트레이너가 볼을 튕겨내 버렸다!"), L10n.t("남의 것에 손대면 도둑!")] {
                    onStep(.init(player: pokemon[index], opponent: current.wild, message: page, gymID: gym.gymId))
                }
                prepareLocalBattleContext(&current)
                LocalCombat.opponentTurn(player: &pokemon[index], battle: &current, onStep: onStep)
                battle = current
                finishLocalTurn(now: now, onStep: onStep)
                return
            }
            if let reason = uniqueWildCaptureBlock(for: current.wild.name) {
                message = reason
                onStep(.init(player: pokemon[index], opponent: current.wild, message: message))
                return
            }
            guard !requiresRosterCapacityResolution(), canStoreCapture, inventory.consume(value) else { return }
            current.captureAttempts += 1
            let result = CapturePolicy.resolve(currentHP: current.wild.hp, maxHP: current.wild.maxHP,
                baseCatchRate: current.wild.baseCatchRate, ball: value, status: current.wild.status,
                seed: "\(current.localRandomState ?? seed):\(current.captureAttempts):\(value.rawValue)")
            let outcome = CaptureDialogue.result(result, pokemon: current.wild.name)
            onStep(.init(player: pokemon[index], opponent: current.wild, message: CaptureDialogue.use(value),
                capture: .init(ball: value, result: result, initialPartyCount: pokemon.count)))
            onStep(.init(player: pokemon[index], opponent: current.wild, message: outcome, opponentCaptured: result.success))
            if result.success {
                awardOpponentExperience(in: &current, captured: true, onStep: onStep)
                current.wild.captureBall = value
                current.wild.restoreTemporaryBattleForm()
                current.wild.restoreKnockedOffItem()
                recordUniqueWildCapture(current.wild)
                recordUnownForm(of: current.wild)
                restoreLocalBattleParty(battle)
                var transfer: (box: Int, previous: Int)?
                if pokemon.count < partyRoom { pokemon.append(current.wild) }
                else if let stored = storeCaptured(current.wild, now: now) { transfer = stored }
                else { pendingCapturedPokemon = current.wild }
                if pendingCapturedPokemon?.id != current.wild.id { nicknameOfferID = current.wild.id }
                if let dex = KantoSpecies.species(named: current.wild.name)?.dexNumber, !caughtSpecies.contains(dex) {
                    caughtSpecies.append(dex)
                    onStep(.init(player: pokemon[index], opponent: current.wild,
                        message: L10n.t("{pokemon}의 데이터가 새로\n포켓몬 도감에 등록됩니다!", ["pokemon": PokemonDisplayName.name(for: current.wild.name)]), opponentCaptured: true))
                }
                if let transfer {
                    onStep(.init(player: pokemon[index], opponent: current.wild,
                        message: Self.transferMessage(current.wild, box: transfer.box, previous: transfer.previous, storage: storage), opponentCaptured: true))
                }
                money += max(50, current.wild.progression.profile.level * 20)
                battle = nil; lastResolvedAt = now; message = outcome
            } else {
                prepareLocalBattleContext(&current)
                LocalCombat.opponentTurn(player: &pokemon[index], battle: &current, onStep: onStep)
                battle = current; finishLocalTurn(now: now, onStep: onStep)
            }
        case let .purchase(value, quantity):
            guard canShop else { return }
            if !purchase(value, quantity: quantity) { message = L10n.t("잔액이 부족하거나 아직 구입할 수 없는 도구입니다.") }
        case let .useItem(value, pokemonID, moveSlot):
            guard [.medicine, .pp].contains(value.category) || value.category == .vitamins && battle == nil,
                  let index = pokemon.firstIndex(where: { $0.id == (pokemonID ?? activeID) }),
                  battle?.awaitsPlayerSwitch != true,
                  pokemon[index].localRecoveryReason(value, moveSlot: moveSlot) == nil,
                  inventory.quantity(of: value) > 0 else { message = L10n.t("사용해도 효과가 없습니다."); return }
            let before = pokemon[index]
            if value == .ppUp {
                guard battle == nil, let moveSlot, pokemon[index].moves[moveSlot].applyPPUp() else { return }
                _ = inventory.consume(value)
                message = L10n.t("{move}의 최대 PP가 늘어났다.", ["move": MoveDisplayName.name(for: pokemon[index].moves[moveSlot])])
            } else {
                guard applyRecoveryItem(value, to: index, moveSlot: moveSlot) else { return }
                message = battle == nil ? Self.fieldUseMessage(value, before: before, after: pokemon[index])
                    : L10n.t("{pokemon}에게 {item|을/를} 사용했다!", ["pokemon": PokemonDisplayName.name(of: before), "item": value.displayName])
            }
            if var current = battle, let activeIndex = pokemon.firstIndex(where: { $0.id == activeID }) {
                // App choice (2026-12-20): the field bar already rose with the battle party card, so this line shows
                // it full instead of HGSS's second scroll (subscript_0224_BagItemRestoreHp → BATTLE_SUBSCRIPT_UPDATE_HP).
                onStep(.init(player: pokemon[activeIndex], opponent: current.wild, message: message, gymID: current.gym?.gymId))
                prepareLocalBattleContext(&current)
                LocalCombat.opponentTurn(player: &pokemon[activeIndex], battle: &current, onStep: onStep)
                battle = current; finishLocalTurn(now: now, onStep: onStep)
            }
        case .rest:
            if healAtCenter(now: now) == .healed { message = L10n.t("포켓몬이 모두 건강해졌습니다!") }
        case .resumeEntry:
            guard var current = battle else { return }
            applyLocalEntryAbilities(&current, onStep: onStep)
            battle = current
        case .resumeFainted:
            guard active?.hp == 0 else { return }
            if let current = battle, current.awaitsPlayerSwitch, !pokemon.contains(where: { $0.hp > 0 }) {
                finishLocalTurn(now: now, onStep: onStep)
            } else if battle == nil, let replacement = nextHealthyPokemonID {
                activeID = replacement
            }
        case .refreshLearning:
            for index in pokemon.indices {
                pokemon[index].reconcileLocalMoves()
                pokemon[index].refreshLocalAbilitySupport()
            }
        case .encounter, .claimEncounterNotification, .learnMove, .chooseActive, .release, .acceptEvolution, .cancelEvolution, .takeControl:
            break
        }
    }
}
