import AppKit
import PetDomain
import SwiftUI

extension PetView {
    func handleConfirmationKey(_ key: GameKey, restore: Bool) -> Bool {
        switch key {
        case .left, .up: confirmationCursor = 0
        case .right, .down: confirmationCursor = 1
        case .cancel, .back:
            showsRestoreConfirmation = false; showsGymForfeitConfirmation = false
        case .confirm:
            showsRestoreConfirmation = false; showsGymForfeitConfirmation = false
            if confirmationCursor == 1 {
                if restore { store.importLocalSave() }
                else { store.forfeitGym(); battleMenu = "main"; destination = .badges }
            }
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
        if destination == .battle, !store.localBattleSteps.isEmpty {
            let defeatDialogue = store.localBattleSteps.contains { $0.defeatStage != nil }
            if !localPlaybackBusy, key == .confirm || defeatDialogue && (key == .cancel || key == .back) {
                store.advanceLocalBattleDialogue()
            }
            return true
        }
        guard !store.gameCommandInFlight, !showsGymForfeitConfirmation else { return false }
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
           partySwapping || partyMenuID != nil || partySwapSourceID != nil {
            return handlePartyFlowKey(key)
        }
        if key == .cancel || key == .back {
            if showsMainMenu { showsStatus = false }
            else if selectedRecoveryItem != nil { selectedRecoveryItem = nil }
            else if showsPartySummary { showsPartySummary = false }
            else if destination == .battle && battleMenu != "main" { battleMenu = "main"; battleCursor = 0 }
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
        if destination == .badges {
            switch key {
            case .up, .down, .left, .right:
                // Four badges a row, then the boss/complete card (slot 8) under them.
                let slots = HGSSGymChallengeView.selectableSlots(for: store.game)
                let current = HGSSGymChallengeView.slot(badgeSelection, game: store.game)
                badgeSelection = GameGridNavigation.move(key, index: current, count: 9, columns: 4, selectable: slots)
                return true
            default: return false
            }
        }
        if destination == .account, store.online == nil { return handleSettingsKey(key) }
        if destination == .party {
            let members = Array(store.game.pokemon.prefix(store.rosterMaximumPokemonCount))
            if members.isEmpty {
                return false // StarterBriefcaseView owns exploration and deliberate confirmation.
            } else {
                let index = members.firstIndex { $0.id == selectedPartyID } ?? 0
                if key == .confirm {
                    if partyBackSelected { showsMainMenu = true; partyBackSelected = false }
                    else { selectPartySlot(members[index].id) }
                } else {
                    switch key {
                    case .up, .down, .left, .right, .number:
                        let next = GamePartyNavigation.move(key, index: partyBackSelected ? members.count : index, count: members.count)
                        partyBackSelected = next == members.count
                        if !partyBackSelected { selectedPartyID = members[next].id }
                    default: return false
                    }
                }
            }
            return true
        }
        if destination == .battle, (isGymBattle || store.online == nil),
           battleMenu == "party" || store.game.battle?.awaitsPlayerSwitch == true {
            guard !isBattlePlaying else { return true }
            guard battleSelectedPokemonID == nil else { return true }
            let members = store.game.pokemon
            let forced = store.game.battle?.awaitsPlayerSwitch == true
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
        if destination == .battle, let pet = store.game.active {
            guard !isBattlePlaying else { return true }
            if store.game.pendingEncounter == nil, store.game.battle == nil, key == .confirm {
                showsMainMenu = true
                return true
            }
            guard store.game.pendingEncounter != nil || store.game.battle != nil else { return false }
            if key == .confirm { activateBattleSelection(pet) }
            else {
                switch key {
                case .up, .down, .left, .right, .number:
                    if battleMenu == "main", store.game.pendingEncounter == nil, !(store.online?.battleControlledElsewhere == true) {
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
