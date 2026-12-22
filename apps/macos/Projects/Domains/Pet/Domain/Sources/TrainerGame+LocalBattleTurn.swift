import Foundation

extension TrainerGame {
    /// `sFriendshipModTable` FAINT_SMALL, or FAINT_LARGE when the opponent is 30+ levels higher (`AdjustFriendshipOnBattleFaint`).
    mutating func lowerFriendshipOnFaint(_ id: UUID, opponent: GamePokemon) {
        guard let index = pokemon.firstIndex(where: { $0.id == id }) else { return }
        if opponent.progression.profile.level - pokemon[index].progression.profile.level >= 30 {
            pokemon[index].progression.changeFriendship(low: -5, middle: -5, high: -10)
        } else { pokemon[index].progression.changeFriendship(low: -1, middle: -1, high: -1) }
    }

    /// `FRIENDSHIP_EVENT_LEAGUE_BATTLE`: every party Pokémon after beating a leader, Red or Green.
    mutating func raisePartyFriendshipForLeagueVictory() {
        for index in pokemon.indices { pokemon[index].progression.changeFriendship(low: 3, middle: 2, high: 1) }
    }

    mutating func restoreLocalBattleParty(_ current: BattleState?) {
        for index in pokemon.indices {
            let conditions = pokemon[index].id == activeID ? current?.playerConditions ?? [:] : [:]
            if LocalAbilityLifecycle.effective(pokemon[index],conditions:conditions) == "natural-cure" { pokemon[index].status = nil }
            pokemon[index].restoreTemporaryBattleForm()
        }
    }

    mutating func applyLocalEntry(to index: Int, in current: inout BattleState, onStep: (LocalBattleStep) -> Void) {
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

    mutating func switchLocalOpponent(in current: inout BattleState, to replacement: Int, playerIndex: Int, playerSlot: Int?,
                                      playerActs: Bool = true, onStep: (LocalBattleStep) -> Void) {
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
            message: LocalPokemonTransition.recallMessage(outgoing, isPlayer: false), gymID: gym.gymId,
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
            message: LocalPokemonTransition.sendOutMessage(current.wild, isPlayer: false), gymID: gym.gymId,
            pokemonTransition: .init(kind: .sendOut, isPlayer: false, ball: current.wild.captureBall ?? .pokeBall)))
        applyLocalOpponentEntry(&current, onStep: onStep)
        if pursuit || !playerActs {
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

    func applyLocalEntryAbilities(_ current: inout BattleState, startsBattle: Bool = false, onStep: (LocalBattleStep) -> Void) {
        guard let active else { return }
        LocalCombat.enter(player: active, battle: &current, startsBattle: startsBattle, onStep: onStep)
    }

    func prepareLocalBattleContext(_ current: inout BattleState) {
        if current.playerConditions == nil { current.playerConditions = [:] }
        if current.opponentConditions == nil { current.opponentConditions = [:] }
        current.playerConditions?["replacement-count"] = pokemon.filter { $0.hp > 0 && $0.id != activeID }.count
        current.playerConditions?["party-status"] = pokemon.filter { $0.status != nil }.count
        current.opponentConditions?["replacement-count"] = current.gym?.remainingOpponents.filter { $0.hp > 0 }.count ?? 0
        current.opponentConditions?["party-status"] = current.gym?.remainingOpponents.filter { $0.status != nil }.count ?? 0
        // Beat Up strikers (BtlCmd_BeatUp). The trainer's order is its active Pokémon, then the rest as kept.
        func beatUp(_ party: [GamePokemon], user: UUID?, into conditions: inout [String: Int]?) {
            for key in conditions?.keys.filter({ $0.hasPrefix("beat-up-") }) ?? [] { conditions?.removeValue(forKey: key) }
            let strikers = party.filter { $0.id == user || $0.hp > 0 && $0.status == nil }
            for (index, pet) in strikers.enumerated() {
                let dex = KantoSpecies.species(named: pet.name)?.dexNumber ?? 0
                conditions?["beat-up-\(index)"] = dex * 1000 + pet.progression.profile.level
                if pet.id == user { conditions?["beat-up-user"] = index }
            }
        }
        beatUp(pokemon, user: activeID, into: &current.playerConditions)
        if let gym = current.gym { beatUp([current.wild] + gym.remainingOpponents, user: current.wild.id, into: &current.opponentConditions) }
    }

    private mutating func applyPartyCures(_ current: inout BattleState) {
        // party-cure 2 is Heal Bell: BattleIOCmd_RefreshPartyStatus leaves Soundproof party members as they are.
        func cures(_ pet: GamePokemon, _ cure: Int) -> Bool { cure != 2 || pet.ability?.identifier != "soundproof" }
        if let cure = current.playerConditions?.removeValue(forKey: "party-cure") {
            for index in pokemon.indices where cures(pokemon[index], cure) { pokemon[index].status = nil }
            if active.map({ cures($0, cure) }) ?? true {
                for key in ["sleep","toxic","nightmare"] { current.playerConditions?.removeValue(forKey:key) }
            }
        }
        if let cure = current.opponentConditions?.removeValue(forKey: "party-cure") {
            if var gym = current.gym {
                for index in gym.remainingOpponents.indices where cures(gym.remainingOpponents[index], cure) {
                    gym.remainingOpponents[index].status = nil
                    gym.opponentSleepTurns?.removeValue(forKey: gym.remainingOpponents[index].id)
                }
                if cure != 2 { gym.opponentSleepTurns = nil }
                current.gym = gym
            }
            if cures(current.wild, cure) {
                current.wild.status = nil
                for key in ["sleep","toxic","nightmare"] { current.opponentConditions?.removeValue(forKey:key) }
            }
        }
    }

    func registerActiveExperienceParticipant(in battle: inout BattleState) {
        guard let activeID else { return }
        battle.experienceParticipantIDs = (battle.experienceParticipantIDs ?? []).union([activeID])
        if battle.experienceParticipantsByOpponent == nil { battle.experienceParticipantsByOpponent = [:] }
        battle.experienceParticipantsByOpponent?[battle.wild.id] = battle.experienceParticipantIDs
    }

    mutating func awardOpponentExperience(in battle: inout BattleState, captured: Bool, onStep: (LocalBattleStep) -> Void) {
        guard captured || battle.wild.hp == 0, !(battle.experienceAwardedOpponentIDs ?? []).contains(battle.wild.id), let active else { return }
        battle.experienceAwardedOpponentIDs = (battle.experienceAwardedOpponentIDs ?? []).union([battle.wild.id])
        registerActiveExperienceParticipant(in: &battle)
        let participantIDs = battle.experienceParticipantIDs ?? []
        let participants = pokemon.indices.filter { pokemon[$0].hp > 0 && participantIDs.contains(pokemon[$0].id) }
        if !captured {
            let name = PokemonDisplayName.name(of: battle.wild)
            onStep(.init(player: active, opponent: battle.wild, message: L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": name]),
                         gymID: battle.gym?.gymId, faintedSideIsPlayer: false))
        }
        // Nearby battles award no experience (and so no level-up, learning or evolution).
        if battle.link != nil { return }
        guard let dex = battle.wild.serverStats?.dexNumber ?? KantoSpecies.species(named: battle.wild.name)?.dexNumber else { return }
        // Gauge trainers give the wild 1.25× (user decision 2026-12-04); Gym Leaders, Green and Red keep HGSS's 1.5×.
        let isTrainer = battle.gym.map { LocalTrainerClass.with(gymID: $0.gymId) == nil } ?? false
        // Exp. Share (`battle_command.c:1231-1265, 6040-6070`): living holders split the other half.
        // A knocked-off Exp. Share is still the holder's (it comes back after the battle).
        let holders = pokemon.indices.filter {
            pokemon[$0].hp > 0 && (pokemon[$0].heldItem ?? pokemon[$0].knockedOffItem) == InventoryItem.expShare.heldID
        }
        func share(_ count: Int) -> Int {
            count == 0 ? 0 : BattleExperiencePolicy.share(defeatedDex: dex, level: battle.wild.progression.profile.level,
                isTrainer: isTrainer, participants: count, captureHP: captured ? (battle.wild.hp, battle.wild.maxHP) : nil,
                halved: !holders.isEmpty, trainerBonus: false)
        }
        let battlerShare = share(participants.count), holderShare = share(holders.count)
        let recipients = pokemon.indices.filter { participants.contains($0) || holders.contains($0) }
        // HGSS gives base points only for a knockout (`BattleScript_CalcEffortValues` in the faint EXP flow), not a capture.
        if !captured, let yield = BattleExperienceCatalog.species(dex: dex)?.effortYield {
            for index in recipients { pokemon[index].gainEffort(yield) }
        }
        for index in recipients {
            var amount = (participants.contains(index) ? battlerShare : 0) + (holders.contains(index) ? holderShare : 0)
            // HGSS adds both shares, then applies the trainer ×1.5 once (`battle_command.c:6050-6062`).
            if isTrainer { amount = amount * 150 / 100 }
            guard amount > 0 else { continue }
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
                    experienceAward: segment, opponentCaptured: captured, experienceRecipient: recipient(at: level, experience: experience)))
                announced = true; previousExperience = experience; previousLevel = level
            }
            if award.finalLevel > award.initialLevel {
                for level in (award.initialLevel + 1)...award.finalLevel {
                    experiencePage(through: level * 100, level: level)
                    let message = L10n.t("{name|은/는}\n레벨 {level|이/가} 되었다!", ["name": name, "level": "\(String(level))"])
                    onStep(.init(player: displayedActive, opponent: battle.wild, message: message, gymID: battle.gym?.gymId,
                        opponentCaptured: captured, experienceRecipient: recipient(at: level, experience: level * 100), experienceDisplayLevel: level))
                    for totals in [false, true] {
                        onStep(.init(player: displayedActive, opponent: battle.wild, message: message, gymID: battle.gym?.gymId,
                            opponentCaptured: captured, experienceRecipient: recipient(at: level, experience: level * 100), experienceDisplayLevel: level,
                            levelUp: LocalBattleLevelUp(pokemon: pokemon[index], level: level, showsTotals: totals)))
                    }
                    let learnset = LocalMoveCatalog.data.species.first { $0.dexNumber == pokemon[index].learning?.species }?.learnset ?? []
                    for move in pokemon[index].learning?.pending ?? [] {
                        guard let id = move.moveId, !emittedMoves.contains(id),
                              learnset.first(where: { $0.moveId == id })?.level ?? 0 <= level else { continue }
                        emittedMoves.insert(id)
                        onStep(.init(player: displayedActive, opponent: battle.wild, message: LearningText.invitation(pokemon: name, move: MoveDisplayName.name(for: move)),
                            gymID: battle.gym?.gymId, opponentCaptured: captured, experienceRecipient: recipient(at: level, experience: level * 100), experienceDisplayLevel: level, learningMove: move))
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
        for pass in ["baton-pass", "u-turn"] where current.playerConditions?[pass] != nil {
            current.pendingPlayerSwitch = pass
            battle = current; return true
        }
        let playerForced = current.playerConditions?["forced-out"] != nil
        let opponentForced = current.opponentConditions?["forced-out"] != nil
        // U-turn takes Baton Pass's way out, but as an ordinary switch: no stages or conditions pass on.
        let opponentPivot = current.opponentConditions?["u-turn"] != nil
        let opponentBaton = current.opponentConditions?["baton-pass"] != nil || opponentPivot
        if opponentBaton, current.opponentConditions?["baton-opponent-acted"] != 1 {
            if current.playerConditions == nil { current.playerConditions = [:] }
            let plannedMove = current.playerConditions?["planned-move"] ?? 165
            current.playerConditions?["resume-move"] = plannedMove
        }
        if opponentBaton, current.link != nil, current.linkOpponentChoice?.replacementID == nil {
            // Nearby battle: wait for the accepter to pick who receives the Baton Pass.
            current.pendingOpponentSwitch = opponentPivot ? "u-turn" : "baton-pass"
            battle = current; return true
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
            onStep(.init(player: pokemon[next],opponent:current.wild,message:LocalPokemonTransition.sendOutMessage(pokemon[next], isPlayer: true),gymID:current.gym?.gymId, pokemonTransition: .init(kind: .sendOut, isPlayer: true, ball: pokemon[next].captureBall ?? .pokeBall)))
            applyLocalEntry(to:next,in:&current,onStep:onStep)
        }
        if opponentForced || opponentBaton, var gym = current.gym {
            let choices = gym.remainingOpponents.indices.filter { gym.remainingOpponents[$0].hp > 0 }
            guard !choices.isEmpty else { return false }
            let index: Int
            if opponentBaton, let id = current.linkOpponentChoice?.replacementID,
               let chosen = choices.first(where: { gym.remainingOpponents[$0].id == id }) {
                index = chosen
            } else {
                index = choices[random.next(choices.count)]
            }
            if !opponentBaton, let active, current.wild.hp > 0 {
                onStep(.init(player: active, opponent: current.wild, message: "", gymID: gym.gymId,
                    pokemonTransition: .init(kind: .forcedExit, isPlayer: false)))
            }
            if opponentPivot, let active, current.wild.hp > 0 {
                onStep(.init(player: active, opponent: current.wild, message: LocalPokemonTransition.pivotMessage(current.wild, isPlayer: false),
                    gymID: gym.gymId, pokemonTransition: .init(kind: .recall, isPlayer: false, ball: current.wild.captureBall ?? .pokeBall)))
            }
            current.wild.restoreTemporaryBattleForm()
            let outgoing = current.wild
            current.wild = gym.remainingOpponents.remove(at:index)
            gym.remainingOpponents.append(outgoing); current.gym = gym
            let passes = opponentBaton && !opponentPivot
            current.opponentConditions = passes ? LocalAdvancedControlEffects.afterBatonPass(current.opponentConditions) : LocalMoveEffects.afterSwitch(current.opponentConditions)
            if !passes { current.opponentStages = [:] }
            if passes, current.opponentConditions?["power-trick"] != nil { LocalAdvancedSupportEffects.swapAttackAndDefense(&current.wild) }
            if !opponentBaton { current.opponentConditions?[LocalAbilityLifecycle.settledKey] = 1 }
            current.experienceParticipantIDs = current.experienceParticipantsByOpponent?[current.wild.id] ?? []
            registerActiveExperienceParticipant(in: &current)
            current.wild.battleSubstitute = current.opponentConditions?["substitute-hp"] != nil
            current.log = LocalPokemonTransition.sendOutMessage(current.wild, isPlayer: false)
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

    private mutating func sendOutLocalOpponent(at index: Int, in current: inout BattleState, now: Date, onStep: (LocalBattleStep) -> Void) {
        guard let active, var gym = current.gym else { return }
        current.playerConditions?.removeValue(forKey: "trap")
        let healingWish = current.opponentConditions?["healing-wish"] != nil
        current.wild = gym.remainingOpponents.remove(at: index)
        current.gym = gym; current.opponentStages = [:]; current.opponentConditions = LocalMoveEffects.afterSwitch(current.opponentConditions)
        current.log = LocalPokemonTransition.sendOutMessage(current.wild, isPlayer: false)
        if healingWish { current.opponentConditions?["healing-wish"] = 1 }
        onStep(.init(player:active,opponent:current.wild,message:current.log,gymID:gym.gymId, pokemonTransition: .init(kind: .sendOut, isPlayer: false, ball: current.wild.captureBall ?? .pokeBall)))
        applyLocalOpponentEntry(&current,onStep:onStep)
        message = current.log
        current.gym?.awaitingSwitch = active.hp <= 0
        current.experienceParticipantIDs = current.experienceParticipantsByOpponent?[current.wild.id] ?? []
        if active.hp > 0 { registerActiveExperienceParticipant(in:&current) }
        presentLastOpponentDialogue(&current, onStep: onStep)
        let resumed = resumeLocalPlayerAction(&current,onStep:onStep)
        battle = current
        if active.hp <= 0, current.wild.hp > 0 {
            current.pendingPlayerSwitch = "faint"; battle = current
        } else if current.wild.hp == 0 || resumed { finishLocalTurn(now:now,onStep:onStep) }
    }

    /// The accepter's received replacement in a nearby battle: after a faint, or the Baton Pass target.
    mutating func chooseLinkOpponent(_ id: UUID, now: Date, onStep: (LocalBattleStep) -> Void) {
        guard var current = battle, current.link != nil, let pending = current.pendingOpponentSwitch,
              let index = current.gym?.remainingOpponents.firstIndex(where: { $0.id == id && $0.hp > 0 }) else { return }
        current.pendingOpponentSwitch = nil
        if pending == "baton-pass" || pending == "u-turn" {
            current.linkOpponentChoice = .replacement(id)
            battle = current
            finishLocalTurn(now: now, onStep: onStep)
        } else {
            sendOutLocalOpponent(at: index, in: &current, now: now, onStep: onStep)
        }
    }

    /// Green and the Johto leaders and bosses speak when their last Pokémon comes out and again at half HP.
    static func hasLastOpponentDialogue(gymID: String?) -> Bool {
        guard let gymID else { return false }
        return gymID == SpecialTrainer.green.rawValue || JohtoGymBadge(rawValue: gymID) != nil || JohtoBoss(rawValue: gymID) != nil
    }

    private func presentLastOpponentDialogue(_ current: inout BattleState, onStep: (LocalBattleStep) -> Void) {
        guard let active, var gym = current.gym, Self.hasLastOpponentDialogue(gymID: gym.gymId),
              gym.remainingOpponents.isEmpty, current.wild.hp > 0 else { return }
        let script = gym.gymId == SpecialTrainer.green.rawValue
            ? TrainerScript(last: [L10n.t("후후후... 이렇게\n방심하게 한 후... 쓰러뜨린다!")], half: [L10n.t("방심한 것은 나인가?")])
            : trainerScript(gymID: gym.gymId, rulesVersion: gym.rulesVersion)
        let pages: [String]
        switch gym.lastOpponentDialogue {
        case nil:
            gym.lastOpponentDialogue = .appeared
            pages = script?.last ?? []
        case .appeared where current.wild.hp <= current.wild.maxHP / 2:
            gym.lastOpponentDialogue = .reachedHalfHP
            pages = script?.half ?? []
        default: return
        }
        current.gym = gym
        // subscript_0041: TrainerSlideIn, the whole message, TrainerSlideOut. Only the first page brings the trainer in.
        guard let last = pages.last else { return }
        func page(_ text: String, _ appearance: LocalBattleStep.TrainerAppearance) {
            onStep(.init(player: active, opponent: current.wild, message: text, gymID: gym.gymId, trainerAppearance: appearance))
        }
        for (index, line) in pages.enumerated() { page(line, index == 0 ? .entering : .standing) }
        page(last, .leaving)
    }

    /// The Johto script for this battle: the rematch leaves out the Badge pages; Silver follows the badge stage.
    func trainerScript(gymID: String, rulesVersion: String) -> TrainerScript? {
        let name = trainer?.name ?? ""
        if let badge = JohtoGymBadge(rawValue: gymID) {
            var script = badge.script(player: name)
            if rulesVersion == JohtoGym.rematchRulesVersion {
                script.reaction = script.reaction.indices.filter { !script.badgePages.contains($0) }.map { script.reaction[$0] }
            }
            return script
        }
        return JohtoBoss(rawValue: gymID).map {
            $0.script(player: name, silverStage: JohtoBoss.silverStage(kantoBadges: gymBadgeTier, johtoBadges: johtoBadgeTier),
                      champion: hasDefeated(JohtoBoss.lance))
        }
    }

    /// HGSS BattleWin for a scripted trainer: win line, `TRMSG_LOSE` as they slide in, the prize, then the field reaction
    /// and what the player receives.
    func presentScriptedVictory(_ script: TrainerScript?, win: String, prize: String, rewards: [String],
                                player: GamePokemon, opponent: GamePokemon, gymID: String, onStep: (LocalBattleStep) -> Void) {
        func page(_ text: String, _ appearance: LocalBattleStep.TrainerAppearance?) {
            onStep(.init(player: player, opponent: opponent, message: text, gymID: gymID, trainerAppearance: appearance))
        }
        page(win, nil)
        for (index, line) in (script?.lose ?? []).enumerated() { page(line, index == 0 ? .entering : .standing) }
        page(prize, script?.lose.isEmpty == false ? .standing : .entering)
        for line in script?.reaction ?? [] { page(line, .fieldDialogue) }
        for line in rewards { page(line, script?.reaction.isEmpty == false ? .fieldDialogue : .standing) }
    }

    /// What forfeiting the current local gym or trainer battle costs; the confirmation shows this same amount.
    public var localForfeitMoneyLoss: Int? {
        guard !serverAuthority, let current = battle, current.gym != nil else { return nil }
        return localDefeatMoneyLoss(current)
    }

    private func localDefeatMoneyLoss(_ current: BattleState) -> Int {
        // A rematch is optional and pays only a prize, so losing it costs nothing (2026-11-24 user decision).
        if current.gym?.isRematch == true { return 0 }
        return LocalDefeatPolicy.moneyLoss(highestLevel: pokemon.map { $0.progression.profile.level }.max() ?? 1,
            badges: gymBadgeTier, money: money)
    }

    /// A forfeit skips the fainting lines but is otherwise the same defeat (spec 2026-11-28-gym-challenge-confirmation).
    mutating func resolveLocalDefeat(_ current: BattleState, now: Date, forfeited: Bool = false, onStep: (LocalBattleStep) -> Void) {
        guard let outgoing = active else { return }
        let gymID = current.gym?.gymId
        if current.link != nil {
            // Nearby battle: the result is read from the kept state; no prize, blackout or recovery.
            onStep(.init(player: outgoing, opponent: current.wild,
                message: L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": PokemonDisplayName.name(of: outgoing)]),
                gymID: gymID, faintedSideIsPlayer: true))
            battle = current
            return
        }
        if let gymID, JohtoBoss.league.contains(where: { $0.rawValue == gymID }) { leagueWins = 0 }
        // BattleLose: a trainer who slid in to speak stays on screen through the payout and the blackout.
        var winner: LocalBattleStep.TrainerAppearance?
        func page(_ text: String, stage: LocalDefeatStage? = nil) {
            onStep(.init(player: outgoing, opponent: current.wild, message: text, gymID: gymID, defeatStage: stage,
                         trainerAppearance: stage?.isRecoveryScreen == true ? nil : winner))
        }
        if !forfeited {
            lowerFriendshipOnFaint(outgoing.id, opponent: current.wild)
            onStep(.init(player: outgoing, opponent: current.wild,
                message: L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": PokemonDisplayName.name(of: outgoing)]),
                gymID: gymID, faintedSideIsPlayer: true))
            page(L10n.t("더 이상 싸울 수 있는 포켓몬이 없다!"))
        }
        if gymID == SpecialTrainer.red.rawValue {
            onStep(.init(player: outgoing, opponent: current.wild, message: L10n.t("...... ...... ......"),
                         gymID: gymID, trainerAppearance: .wonBattle))
            winner = .wonStanding
        }
        if let gymID, let lines = trainerScript(gymID: gymID, rulesVersion: current.gym?.rulesVersion ?? "")?.win, !lines.isEmpty {
            // TRMSG_WIN: Silver slides in to speak, then stays through the payout like Red.
            for (index, line) in lines.enumerated() {
                onStep(.init(player: outgoing, opponent: current.wild, message: line, gymID: gymID,
                             trainerAppearance: index == 0 ? .wonBattle : .wonStanding))
            }
            winner = .wonStanding
        }
        let loss = localDefeatMoneyLoss(current)
        money -= loss
        if loss > 0 {
            page(gymID == nil ? L10n.t("당황해서\n{loss}원을 떨어뜨렸다!", ["loss": "\(String(loss))"]) : L10n.t("상금으로 {loss}원을 건네주었다!", ["loss": "\(String(loss))"]))
        }
        page("…… ……")
        page("…… ……", stage: .sceneFade)
        page(L10n.t("눈앞이 깜깜해졌다!"), stage: .blackout)
        page(L10n.t("눈앞이 깜깜해졌다!"), stage: .exitFade)
        if forfeited {
            // Spec 2026-12-09-gym-forfeit-keeps-damage: no Pokémon Center pages and no recovery after a forfeit.
            restoreLocalBattleParty(current)
            for index in pokemon.indices { pokemon[index].battleSubstitute = false }
            if active?.hp == 0, let replacement = nextHealthyPokemonID { activeID = replacement }
            battle = nil; pendingEncounter = nil; resetLocalEncounterGauge()
            lastResolvedAt = now
            let trainer = gymID.flatMap(SpecialTrainer.init(rawValue:))
            message = trainer.map { L10n.t("{trainer|과/와}의 배틀을 마쳤다.", ["trainer": $0.name]) } ?? L10n.t("체육관 도전을 마쳤습니다.")
            return
        }
        let rescue = L10n.t("상처 입고 쓰러진\n포켓몬을 보호하며\n포켓몬센터로\n서둘러 돌아왔다…")
        page(rescue, stage: .rescue)
        page(rescue, stage: .rescueExit)
        recoverLocalBattleParty(current)
        battle = nil; pendingEncounter = nil; resetLocalEncounterGauge()
        lastResolvedAt = now
        message = L10n.t("포켓몬의 체력이\n모두 회복되었다!")
        if let recovered = active {
            onStep(.init(player: recovered, opponent: current.wild, message: message, gymID: gymID, defeatStage: .recovered))
        }
    }

    private mutating func recoverLocalBattleParty(_ current: BattleState) {
        restoreLocalBattleParty(current)
        for index in pokemon.indices {
            pokemon[index].hp = pokemon[index].maxHP
            pokemon[index].status = nil
            pokemon[index].battleSubstitute = false
            for slot in pokemon[index].moves.indices { pokemon[index].moves[slot].pp = pokemon[index].moves[slot].maxPP }
        }
    }

    mutating func finishLocalTurn(now: Date, onStep: (LocalBattleStep) -> Void) {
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
            // Only a roamer's run can follow the lead fainting from its own move; it still counts as a faint.
            if active.hp <= 0 {
                lowerFriendshipOnFaint(active.id, opponent: current.wild)
                onStep(.init(player: active, opponent: current.wild, message: L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": PokemonDisplayName.name(of: active)]), gymID: current.gym?.gymId, faintedSideIsPlayer: true))
            }
            battle = nil; lastResolvedAt = now
            message = current.log.components(separatedBy: "\n").last ?? L10n.t("무사히 도망쳤다!")
            return
        }
        if Self.hasLastOpponentDialogue(gymID: current.gym?.gymId), current.wild.hp > 0 {
            presentLastOpponentDialogue(&current, onStep: onStep)
            battle = current
        }
        if active.hp <= 0, pokemon.contains(where: { $0.hp > 0 }) {
            lowerFriendshipOnFaint(active.id, opponent: current.wild)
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
        awardOpponentExperience(in: &current, captured: false, onStep: onStep)
        if let index = pokemon.firstIndex(where: { $0.id == activeID }), current.playerConditions?[LocalCombat.deferredEndOfTurnKey] != nil {
            let hpBefore = pokemon[index].hp
            LocalCombat.finishDeferredEndOfTurn(player: &pokemon[index], battle: &current, onStep: onStep)
            if !pokemon.contains(where: { $0.hp > 0 }) { resolveLocalDefeat(current, now: now, onStep: onStep); return }
            if hpBefore > 0, pokemon[index].hp == 0 {
                lowerFriendshipOnFaint(pokemon[index].id, opponent: current.wild)
                onStep(.init(player: pokemon[index], opponent: current.wild, message: L10n.t("{pokemon|은/는} 쓰러졌다!", ["pokemon": PokemonDisplayName.name(of: pokemon[index])]), gymID: current.gym?.gymId, faintedSideIsPlayer: true))
            }
        }
        guard let active = self.active else { return }
        if let gym = current.gym {
            if current.link != nil {
                if gym.remainingOpponents.contains(where: { $0.hp > 0 }) {
                    // Nearby battle: the accepter picks the next Pokémon (and the requester too after a double knockout).
                    current.pendingOpponentSwitch = "faint"
                    if active.hp <= 0 { current.pendingPlayerSwitch = "faint"; current.gym?.awaitingSwitch = true }
                }
                // Otherwise the accepter is out of Pokémon: keep the state for the result, with no prize.
                battle = current
                return
            }
            if !gym.remainingOpponents.isEmpty {
                sendOutLocalOpponent(at: LocalCombat.opponentReplacementIndex(in: current, facing: active) ?? 0,
                                     in: &current, now: now, onStep: onStep)
            } else {
                // BattleWin: announce the win, slide the defeated trainer in, then keep them through the payout.
                func presentVictory(_ text: String, entersOn entryPage: Int) {
                    for (index, page) in text.split(separator: "\n").enumerated() {
                        let appearance: LocalBattleStep.TrainerAppearance? = index < entryPage ? nil
                            : (index == entryPage ? .entering : .standing)
                        onStep(.init(player: active, opponent: current.wild, message: String(page),
                            gymID: gym.gymId, trainerAppearance: appearance))
                    }
                }
                let hadExpShare = hasReceivedExpShare
                if LocalTrainerClass.with(gymID: gym.gymId) == nil { raisePartyFriendshipForLeagueVictory() }
                if let badge = gym.badge, applyGymBattleResult(.init(badge: badge, outcome: .victory, resolvedAt: now)) {
                    recoverLocalBattleParty(current)
                    let prize = LocalGymPrizePolicy.amount(for: badge)
                    let machine = LocalGymPrizePolicy.technicalMachine(for: badge)
                    money = min(Self.maximumMoney, money + prize)
                    inventory.add(machine)
                    // HGSS BattleWin: trainer acknowledgement -> prize -> field badge dialogue.
                    // Korean payout wording checked against HGSS footage; omit the absent player name.
                    message = L10n.t("{leaderName}에게 승리했다!\n{victoryDialogue}\n상금으로 {prize}원을 손에 넣었다!\n{badge|을/를} 받았다!", ["leaderName": badge.leaderName, "victoryDialogue": badge.victoryDialogue, "prize": "\(prize)", "badge": badge.displayName])
                    message += "\n" + L10n.t("{item|을/를} 받았다!", ["item": machine.displayName])
                    if badge == .earth {
                        inventory.add(.masterBall)
                        message += "\n" + L10n.t("비주기: 여덟 배지를 모두 모았군. 이 마스터볼을 받아라.")
                        message += "\n" + L10n.t("마스터볼을 얻었다!")
                        if !serverAuthority {
                            message += "\n" + L10n.t("관장들이 한층 강해진 포켓몬으로 재대결을 기다린다는 소문이 들린다…")
                            message += "\n" + L10n.t("어딘가에 무시무시하게 강한 트레이너가 나타났다는 소문이 들린다…")
                        }
                    }
                    if !hadExpShare, hasReceivedExpShare {
                        message += "\n" + L10n.t("{item|을/를} 손에 넣었다!", ["item": InventoryItem.expShare.displayName])
                    }
                    if badge == .rainbow, let notice = takeEvolutionStoneNotice() {
                        message += "\n" + notice
                    }
                    presentVictory(message, entersOn: 1)
                }
                if gym.isRematch { rematchWins[gym.gymId] = now }
                if gym.rulesVersion == GymRematch.rulesVersion, let badge = gym.badge {
                    // A rematch pays the prize only; the badge, TM and first-win rewards stay with the first battle.
                    recoverLocalBattleParty(current)
                    let prize = GymRematch.prize(for: badge)
                    money = min(Self.maximumMoney, money + prize)
                    message = L10n.t("{leaderName}에게 승리했다!\n상금으로 {prize}원을 손에 넣었다!", ["leaderName": badge.leaderName, "prize": "\(prize)"])
                    presentVictory(message, entersOn: 1)
                }
                if let badge = gym.johtoBadge {
                    recoverLocalBattleParty(current)
                    let script = trainerScript(gymID: gym.gymId, rulesVersion: gym.rulesVersion)
                    let first = gym.rulesVersion != JohtoGym.rematchRulesVersion && badge == JohtoGymBadge.next(after: johtoBadgeTier)
                    let prize = first ? JohtoGym.prize(for: badge) : JohtoGym.rematchPrize(for: badge)
                    money = min(Self.maximumMoney, money + prize)
                    let win = L10n.t("{leaderName}에게 승리했다!", ["leaderName": badge.leaderName])
                    let prizeLine = L10n.t("상금으로 {prize}원을 손에 넣었다!", ["prize": "\(prize)"])
                    var rewards: [String] = []
                    if first {
                        earnedJohtoBadges.append(EarnedJohtoBadge(badge: badge, earnedAt: now))
                        rewards.append(L10n.t("{badge|을/를} 받았다!", ["badge": badge.displayName]))
                        let machine = JohtoGym.technicalMachine(for: badge)
                        inventory.add(machine)
                        rewards.append(L10n.t("{item|을/를} 받았다!", ["item": machine.displayName]))
                        if badge == .rising { rewards.append(L10n.t("성도의 관장들도 재대결을 기다린다는 소문이 들린다…")) }
                    }
                    message = ([win, prizeLine] + rewards).joined(separator: "\n")
                    presentScriptedVictory(script, win: win, prize: prizeLine, rewards: rewards,
                                           player: active, opponent: current.wild, gymID: gym.gymId, onStep: onStep)
                }
                if let boss = JohtoBoss(rawValue: gym.gymId) {
                    // Like Red: no party heal until Lance. HGSS CalcPrizeMoney: the last member of the party table, whichever fainted last.
                    let prize = johtoBossPrize(boss)
                    money = min(Self.maximumMoney, money + prize)
                    let win = L10n.t("{trainer}에게 승리했다!", ["trainer": "\(boss.className) \(boss.name)"])
                    let prizeLine = L10n.t("상금으로 {prize}원을 손에 넣었다!", ["prize": "\(prize)"])
                    message = win + "\n" + prizeLine
                    var rewards: [String] = []
                    if boss == .lance {
                        leagueWins = 0
                        recoverLocalBattleParty(current) // game_clear.c heals the party after the Hall of Fame.
                        if hasDefeated(.red), !redReturned {
                            redReturned = true
                            rewards.append(L10n.t("은빛산 정상에 누군가 다시 나타났다는 소문이 들린다…"))
                        }
                    } else if boss != .silver {
                        leagueWins = leagueRunWins + 1
                    }
                    presentScriptedVictory(trainerScript(gymID: gym.gymId, rulesVersion: gym.rulesVersion), win: win, prize: prizeLine,
                                           rewards: rewards, player: active, opponent: current.wild, gymID: gym.gymId, onStep: onStep)
                    if !defeatedSpecialTrainers.contains(boss.rawValue) { defeatedSpecialTrainers.append(boss.rawValue) }
                }
                if let trainer = SpecialTrainer(rawValue: gym.gymId) {
                    message = L10n.t("{trainer}에게 승리했다!", ["trainer": trainer.name])
                    func page(_ text: String, _ appearance: LocalBattleStep.TrainerAppearance? = nil) {
                        onStep(.init(player: active, opponent: current.wild, message: text,
                                     gymID: gym.gymId, trainerAppearance: appearance))
                    }
                    page(message)
                    page(trainer.defeatLine, .entering)
                    for line in trainer.afterBattlePages(rematch: gym.isRematch) { page(line, .fieldDialogue) }
                    if trainer == .red { redReturned = false }
                    if !defeatedSpecialTrainers.contains(trainer.rawValue) {
                        defeatedSpecialTrainers.append(trainer.rawValue)
                        if trainer == .green {
                            let rumor = L10n.t("그보다 더 강한 누군가가 기다리고 있다는 이야기가 들린다…")
                            message += "\n" + rumor
                            page(rumor)
                        }
                    }
                }
                if let trainer = LocalTrainerClass.with(gymID: gym.gymId) {
                    // BattleWin: win line, the trainer slides back in with TRMSG_LOSE, then CalcPrizeMoney. No party heal.
                    let prize = trainer.prize(lastLevel: current.wild.progression.profile.level)
                    money = min(Self.maximumMoney, money + prize)
                    func page(_ text: String, _ appearance: LocalBattleStep.TrainerAppearance? = nil) {
                        onStep(.init(player: active, opponent: current.wild, message: text, gymID: gym.gymId, trainerAppearance: appearance))
                    }
                    let prizeLine = L10n.t("상금으로 {prize}원을 손에 넣었다!", ["prize": "\(prize)"])
                    message = L10n.t("{trainer}에게 승리했다!", ["trainer": trainer.name])
                    page(message)
                    for (index, line) in trainer.losePagesText.enumerated() { page(line, index == 0 ? .entering : .standing) }
                    page(prizeLine, .standing)
                    message += "\n" + prizeLine
                }
                money = min(Self.maximumMoney, money + LocalAdvancedDamageEffects.payDayMoney(current))
                battle = nil; lastResolvedAt = now
            }
        } else {
            money += LocalAdvancedDamageEffects.payDayMoney(current)
            money += max(50, current.wild.progression.profile.level * 20)
            var dropRandom = LocalBattleRandom(state: current.localRandomState ?? 0)
            battle = nil; lastResolvedAt = now; message = L10n.t("야생 포켓몬과의 배틀에서 승리했다!")
            // App choice: HGSS has no wild-win drop. 1 in 15 (about 6.67%), lowered from Rock Smash's 10% by user request 2026-11-27.
            if !serverAuthority, dropRandom.next(15) == 0 {
                inventory.add(.heartScale)
                message += "\n" + L10n.t("{item|을/를} 손에 넣었다!", ["item": InventoryItem.heartScale.displayName])
            }
        }
    }
}

extension TrainerGame {
    /// How many Full Restores the trainer carries: the Elite Four, Lance and Silver `count` (trainers.json at
    /// pret/pokeheartgold e1d5a46), Red four, a Johto leader's rematch three. A Johto leader's first battle has two in
    /// place of the original potions, harder after Kanto (user decision 2026-12-20).
    static func trainerItemCount(gymID: String, rulesVersion: String, count: Int) -> Int {
        if JohtoGymBadge(rawValue: gymID) != nil { return rulesVersion == JohtoGym.rematchRulesVersion ? 3 : 2 }
        if gymID == SpecialTrainer.red.rawValue { return 4 }
        return JohtoBoss(rawValue: gymID) == nil ? 0 : count
    }

    /// HGSS trainer AI item use (`ov10_022206B0`): a Full Restore when the active Pokémon is above 0 and below a quarter
    /// of its HP. Slot `i` past the first is tried only while the usable Pokémon number at most `items - i`, so two
    /// Full Restores keep the second for the last Pokémon. The used slot is emptied.
    static func opponentItemSlot(in battle: BattleState, items: [Bool]?) -> Int? {
        guard battle.link == nil, let gym = battle.gym, let items, battle.wild.hp > 0, battle.wild.hp < battle.wild.maxHP / 4,
              items.count == trainerItemCount(gymID: gym.gymId, rulesVersion: gym.rulesVersion, count: items.count)
        else { return nil }
        let usable = 1 + gym.remainingOpponents.filter { $0.hp > 0 }.count
        return items.indices.first { items[$0] && ($0 == 0 || usable <= items.count - $0) }
    }

    /// Uses the item in place of the opponent's move, then runs the player's action alone.
    mutating func useOpponentItem(in current: inout BattleState, playerIndex: Int, playerSlot: Int?, onStep: (LocalBattleStep) -> Void) -> Bool {
        guard let slot = Self.opponentItemSlot(in: current, items: bossTrainerItems), let gym = current.gym else { return false }
        let trainer = JohtoBoss(rawValue: gym.gymId).map { "\($0.className) \($0.name)" }
            ?? JohtoGymBadge(rawValue: gym.gymId)?.leaderName ?? SpecialTrainer(rawValue: gym.gymId)?.name ?? ""
        bossTrainerItems?[slot] = false
        let before = current.wild.hp
        current.wild.hp = current.wild.maxHP
        current.wild.status = nil
        for key in ["confusion", "sleep", "toxic"] { current.opponentConditions?.removeValue(forKey: key) }
        onStep(.init(player: pokemon[playerIndex], opponent: current.wild,
            message: L10n.t("{trainer|은/는} {item|을/를} 사용했다!", ["trainer": trainer, "item": InventoryItem.fullRestore.displayName]),
            gymID: current.gym?.gymId, initialPlayerHP: pokemon[playerIndex].hp, initialOpponentHP: before))
        LocalCombat.playerTurnWhileOpponentSwitches(player: &pokemon[playerIndex], battle: &current, slot: playerSlot, onStep: onStep)
        return true
    }
}
