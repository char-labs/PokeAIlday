import AppKit
import PetDomain
import SwiftUI

extension PetView {
    func battleAvailableMoves(_ pet: GamePokemon) -> [GameMove] {
        guard store.online == nil, let battle = battleGame.battle else { return pet.moves }
        return LocalBattleMoveAvailability.moves(pokemon:pet,opponent:battle.wild,
            conditions:battle.playerConditions ?? [:],opponentConditions:battle.opponentConditions ?? [:])
    }

    private func canUseBattleStruggle(_ pet: GamePokemon) -> Bool {
        (store.online == nil || isGymBattle) ? GymMoveEligibility.canUseStruggle(battleAvailableMoves(pet)) : battleAvailableMoves(pet).allSatisfy { $0.pp == 0 }
    }

    func battleOptionCount(_ pet: GamePokemon) -> Int {
        if (store.online?.battleControlledElsewhere == true) { return 1 }
        if battleGame.pendingEncounter != nil, localEncounterOffer == nil { return 2 }
        return battleMenu == "moves" ? battleAvailableMoves(pet).count + (canUseBattleStruggle(pet) ? 2 : 1) : 4
    }

    func enabledBattleSlots(_ pet: GamePokemon) -> [Int] {
        if (store.online?.battleControlledElsewhere == true) { return [0] }
        if battleGame.pendingEncounter != nil, localEncounterOffer == nil { return [0, 1] }
        if battleMenu == "moves" {
            var slots = battleAvailableMoves(pet).indices.filter { pet.hp > 0 && battleAvailableMoves(pet)[$0].pp > 0 && (isGymBattle ? GymMoveEligibility.isExecutable(battleAvailableMoves(pet)[$0]) : battleAvailableMoves(pet)[$0].supported != false) }
            if canUseBattleStruggle(pet), pet.hp > 0 { slots.append(battleAvailableMoves(pet).count) }
            slots.append(battleOptionCount(pet) - 1) // Returning never executes a move.
            return slots
        }
        var enabled = pet.hp > 0 ? [0, 1, 3] : [1, 3]
        if linkBattle != nil, !LinkBattlePresentation.canSwitch(battleGame) { enabled.removeAll { $0 == 3 } }
        if store.online == nil || isGymBattle || store.game.activitySyncVersion == 1 { enabled.append(2) }
        return enabled.sorted()
    }

    func selectedBattleSlot(_ pet: GamePokemon) -> Int {
        let enabled = enabledBattleSlots(pet)
        return enabled.contains(battleCursor) ? battleCursor : enabled.first ?? 0
    }

    private var canSubmitBattleInput: Bool {
        destination == .battle && !showsMainMenu && !isBattlePlaying && !store.gameCommandInFlight
            && !(store.online?.battleControlledElsewhere == true) && battleGame.battle != nil
    }

    func selectBattleFight(_ pet: GamePokemon) {
        guard canSubmitBattleInput, battleMenu == "main", battleGame.activeID == pet.id,
              battleGame.battle?.awaitsPlayerSwitch != true else { return }
        if store.online == nil, let action = LocalBattleFightPolicy.forcedAction(player: pet, battle: battleGame.battle) {
            battleMenu = "main"; battleCursor = 0
            switch action {
            case let .move(slot): useMove(at: slot)
            case .recharge: useMove(at: -1)
            }
        } else {
            // A switch-in keeps the slot; one without a move there starts on the first (BattleInput_CursorMove_FightMenu).
            battleMenu = "moves"; battleCursor = battleAvailableMoves(pet).indices.contains(lastBattleMove) ? lastBattleMove : 0
        }
    }

    var canContinueLockedBattleAction: Bool {
        guard canSubmitBattleInput, showsStatus, battleSurfaceAvailable, !presentsStatusModal,
              battleMenu == "main", !localPlayback.isBusy, entrancePlaybackID == nil,
              store.online == nil, linkBattle == nil, let pet = battleGame.active else { return false }
        return LocalBattleFightPolicy.skipsCommandMenu(player: pet, battle: battleGame.battle)
    }

    func continueLockedBattleAction() {
        guard canContinueLockedBattleAction, let pet = battleGame.active else { return }
        selectBattleFight(pet)
    }

    func useBattleMove(_ pet: GamePokemon, at slot: Int) {
        guard canSubmitBattleInput, battleMenu == "moves", battleGame.activeID == pet.id,
              battleGame.battle?.awaitsPlayerSwitch != true else { return }
        if slot >= 0 { lastBattleMove = slot }
        useMove(at: slot)
    }

    /// The store's move, or the nearby battle's choice.
    private func useMove(at slot: Int) {
        if linkBattle != nil { sendLinkCommand(.fight(slot: slot)) } else { store.useMove(at: slot) }
    }

    func switchBattlePokemon(to id: UUID) {
        guard canSubmitBattleInput, battleMenu == "party" || battleGame.battle?.awaitsPlayerSwitch == true else { return }
        if linkBattle != nil { sendLinkCommand(.switchTo(id)); return }
        store.switchGym(to: id)
        battleSelectedPokemonID = nil
        battleMenu = "main"
        battleCursor = 0
    }

    func runFromWildBattle() {
        awaitsRunResult = store.online != nil
        store.runAway()
        resolveRunResult()
    }

    /// A rejected run leaves the battle or encounter in place; only a completed run returns to the menu.
    func resolveRunResult() {
        guard awaitsRunResult, !store.gameCommandInFlight else { return }
        awaitsRunResult = false
        guard store.game.battle == nil, store.game.pendingEncounter == nil else { return }
        if hasBattleActivity { returnsToMenuAfterRun = true } else { openMainMenu() }
    }

    func activateBattleSelection(_ pet: GamePokemon) {
        guard !isBattlePlaying, !store.gameCommandInFlight else { return }
        if (store.online?.battleControlledElsewhere == true) { store.online?.takeBattleControl(); return }
        let index = selectedBattleSlot(pet)
        if localEncounterOffer != nil {
            // 싸운다, 가방 (the field bag: no battle yet), 도망, 포켓몬.
            switch index {
            case 0: startOfferedBattle()
            case 1: openEncounterBag()
            case 2: exitBattle()
            case 3: battleMenu = "party"; battleCursor = 0; battleSelectedPokemonID = nil
            default: break
            }
        } else if battleGame.pendingEncounter != nil {
            if index == 0 { battleMenu = "main"; Task { await store.startBattle() } } else { runFromWildBattle() }
        } else if battleMenu == "moves" {
            if index < battleAvailableMoves(pet).count { useBattleMove(pet, at: index) }
            else if index == battleOptionCount(pet) - 1 { battleMenu = "main"; battleCursor = 0 }
            else { useBattleMove(pet, at: -1) }
        } else {
            switch index {
            case 0: selectBattleFight(pet)
            case 1: if linkBattle != nil { sendLinkCommand(.bag) } else { battleMenu = "bag" }
            case 2:
                if linkBattle != nil { sendLinkCommand(.run) }
                else if isGymBattle && !isGaugeTrainerBattle { confirmationCursor = 0; gameConfirmation = .forfeit }
                else if store.online == nil || store.game.activitySyncVersion == 1 { runFromWildBattle() }
            case 3:
                if isGymBattle || store.online == nil { battleMenu = "party"; battleCursor = 0; battleSelectedPokemonID = nil } else { destination = .party }
            default: break
            }
        }
    }
}
