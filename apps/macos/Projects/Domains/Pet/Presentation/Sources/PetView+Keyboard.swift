import AppKit
import PetDomain
import SwiftUI

extension PetView {
    func handleConfirmationKey(_ key: GameKey) -> Bool {
        switch key {
        case .left, .up: confirmationCursor = 0
        case .right, .down: confirmationCursor = 1
        case .cancel, .back:
            showsRestoreConfirmation = false
        case .confirm:
            showsRestoreConfirmation = false
            if confirmationCursor == 1 { store.importLocalSave() }
        default: break
        }
        return true
    }

    func handleGameKey(_ key: GameKey) -> Bool {
        if evolutionPlayback != nil {
            if key == .cancel { showsStatus = false; return true }
            if key == .confirm { evolutionConfirmSignal += 1; return true }
            return false
        }
        // Esc hides the panel during a battle; the battle itself stays where it is.
        if key == .cancel, usesBattleCanvas, isBattleInProgress {
            showsStatus = false
            return true
        }
        if usesBattleCanvas, entrancePlaybackID != nil, key == .confirm {
            confirmEntranceAnnouncement()
            return true
        }
        if destination == .battle, awaitsBattleDialogue {
            let defeatDialogue = battleSteps.contains { $0.defeatStage != nil }
            if key == .confirm || defeatDialogue && (key == .cancel || key == .back) {
                advanceBattleDialogueFromInput(displayedStepID: battleSteps.first?.id)
            }
            return true
        }
        guard !store.gameCommandInFlight, gameConfirmation == nil, !showsLinkForfeitConfirmation else { return false }
        // During a nearby battle the menu and its shortcuts ask to forfeit instead of leaving (spec "흐름").
        if destination == .battle, linkBattle != nil {
            switch key {
            case .destination, .menu: askToForfeitLinkBattle(); return true
            // Backspace on the command menu has nowhere to go (Esc already hid the panel above).
            case .cancel, .back:
                if battleMenu == "main" && battleSelectedPokemonID == nil && battleGame.battle?.awaitsPlayerSwitch != true { return true }
            default: break
            }
        }
        if routeMessage != nil {
            if key == .confirm || key == .cancel || key == .back { routeMessage = nil }
            if case .pocket = key { return false }
            return true
        }
        if rosterReleaseChoice != nil {
            if key == .cancel || key == .back { rosterReleaseChoice = nil; return true }
            return false // Native confirmation keeps its own keyboard/focus semantics.
        }
        if case .destination(let index) = key, PopoverDestination.menuOrder.indices.contains(index) {
            navigate(to: PopoverDestination.menuOrder[index])
            return true
        }
        if key == .menu { menuCursor = PopoverDestination.menuOrder.firstIndex(of: destination) ?? 0; showsMainMenu = true; return true }
        if destination == .party, !showsMainMenu, !showsPartySummary, selectedRecoveryItem == nil,
           partySwapping || isPartyFlowOpen {
            return handlePartyFlowKey(key)
        }
        if key == .cancel || key == .back {
            if showsMainMenu { showsStatus = false }
            else if selectedRecoveryItem != nil { selectedRecoveryItem = nil }
            else if showsPartySummary { showsPartySummary = false }
            else if destination == .battle && battleMenu != "main" { battleMenu = "main"; battleCursor = 0 }
            else if destination.isLoungeService { returnToLounge() }
            else if destination == .pet, showsGitHubPet { closeGitHubPet() }
            else { showsMainMenu = true; menuCursor = PopoverDestination.menuOrder.firstIndex(of: destination) ?? 0 }
            return true
        }
        if showsMainMenu {
            if key == .confirm {
                navigate(to: PopoverDestination.menuOrder[menuCursor])
            } else {
                switch key {
                case .up, .down, .left, .right, .number:
                    menuCursor = GameGridNavigation.move(key, index: menuCursor, count: PopoverDestination.menuOrder.count)
                default: return false
                }
            }
            return true
        }
        guard selectedRecoveryItem == nil, !showsPartySummary else { return false }
        if showsWaitingParty { return handleWaitingPartyKey(key) }
        if destination == .badges { return badgeCaseContent.handle(key) }
        if destination == .account, store.online == nil { return handleSettingsKey(key) }
        if destination == .pet { return handlePetPageKey(key) }
        if destination == .party {
            // The egg's slot follows the Pokémon (Johto stage 6).
            let members = Array(store.game.pokemon.prefix(store.rosterMaximumPokemonCount)).map(\.id) + [store.game.egg?.id].compactMap { $0 }
            if store.game.pokemon.isEmpty {
                return false // StarterBriefcaseView owns exploration and deliberate confirmation.
            } else {
                let index = members.firstIndex { $0 == selectedPartyID } ?? 0
                if key == .confirm {
                    if partyBackSelected { showsMainMenu = true; partyBackSelected = false }
                    else { selectPartySlot(members[index]) }
                } else {
                    switch key {
                    case .up, .down, .left, .right, .number:
                        let next = GamePartyNavigation.move(key, index: partyBackSelected ? members.count : index, count: members.count)
                        partyBackSelected = next == members.count
                        if !partyBackSelected { selectedPartyID = members[next] }
                    default: return false
                    }
                }
            }
            return true
        }
        if destination == .battle, (isGymBattle || store.online == nil),
           battleMenu == "party" || battleGame.battle?.awaitsPlayerSwitch == true {
            guard !isBattlePlaying else { return true }
            guard battleSelectedPokemonID == nil else { return true }
            let members = battleGame.pokemon
            let forced = battleGame.battle?.awaitsPlayerSwitch == true
            // CANCEL and RUN/FORFEIT follow the party in cursor order (HGSSGymPartyPicker).
            let controls = members.count..<(members.count + HGSSGymPartyPicker.controlCount(forced: forced))
            guard !members.isEmpty else { return true }
            if !members.indices.contains(battleCursor) && !controls.contains(battleCursor) { battleCursor = 0 }
            if key == .confirm {
                if members.indices.contains(battleCursor) { battleSelectedPokemonID = members[battleCursor].id }
                else if battleCursor == controls.upperBound - 1 { exitBattle() }
                else { closeBattleParty() }
            } else {
                switch key {
                case .up, .down, .left, .right, .number:
                    battleCursor = HGSSGymPartyPicker.cursor(after: key, from: battleCursor, count: members.count, forced: forced)
                default: return false
                }
            }
            return true
        }
        if destination == .battle, let pet = battleGame.active {
            // Waiting on the other trainer, the cursor rests on Run, the one command left (it asks to forfeit).
            if linkBattleWaitsForPeer { if key == .confirm { askToForfeitLinkBattle() }; return true }
            guard !isBattlePlaying else { return true }
            if battleGame.pendingEncounter == nil, battleGame.battle == nil, key == .confirm {
                showsMainMenu = true
                return true
            }
            guard battleGame.pendingEncounter != nil || battleGame.battle != nil else { return false }
            if key == .confirm { activateBattleSelection(pet) }
            else {
                switch key {
                case .up, .down, .left, .right, .number:
                    if battleMenu == "main", battleGame.pendingEncounter == nil || localEncounterOffer != nil, !(store.online?.battleControlledElsewhere == true) {
                        let current = selectedBattleSlot(pet)
                        let next: Int
                        switch key {
                        case .left: next = current == 3 ? 2 : current == 2 ? 1 : current
                        case .right: next = current == 1 ? 2 : current == 2 ? 3 : current
                        case .up: next = 0
                        case .down: next = current == 0 ? 2 : current
                        default: next = GameGridNavigation.move(key, index: current, count: 4)
                        }
                        let enabled = enabledBattleSlots(pet)
                        if enabled.contains(next) { battleCursor = next }
                        else if key == .left || key == .right {
                            let lower = enabled.filter { $0 > 0 }
                            battleCursor = GameListNavigation.move(key, index: current, selectable: lower)
                        } else if key == .down, let lower = enabled.first(where: { $0 > 0 }) {
                            battleCursor = lower
                        }
                    } else {
                        battleCursor = GameGridNavigation.move(key, index: selectedBattleSlot(pet), count: battleOptionCount(pet),
                                                               selectable: enabledBattleSlots(pet))
                    }
                default: return false
                }
            }
            return true
        }
        return false
    }
}
