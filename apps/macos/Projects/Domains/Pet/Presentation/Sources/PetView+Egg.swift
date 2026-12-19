import PetDomain
import SwiftUI

/// Johto stage 6: a ready egg hatches when the open panel shows the menu or the Lounge with nothing else in front,
/// as an evolution waits for the panel (`dueEvolutionID`).
extension PetView {
    var dueHatch: Bool {
        guard store.game.egg?.isReadyToHatch == true, showsStatus, hatchingBaby == nil, evolutionPlayback == nil,
              dueEvolutionID == nil, store.online == nil, store.game.battle == nil, store.localBattleSteps.isEmpty,
              linkBattle == nil, namingPokemonID == nil, nicknameOfferPokemon == nil, !store.gameCommandInFlight,
              !showsConnectionPanel, !updateState.visible, !updateState.blocksGameplay, routeMessage == nil,
              learnedMoveNotice.isEmpty, learningPanelPokemon == nil, gameConfirmation == nil, store.tradeCenter?.isOpen != true
        else { return false }
        return showsMainMenu || usesLoungeCanvas
    }

    func startHatch() {
        guard dueHatch, let baby = store.hatchEgg() else { return }
        hatchingBaby = baby
    }

    @ViewBuilder var hatchOverlay: some View {
        if let baby = hatchingBaby {
            HGSSEggHatchScreen(baby: baby) { nickname in
                hatchingBaby = nil
                if nickname { namingPokemonID = baby.id }
                else if store.game.nicknameOfferID == baby.id { store.dismissNicknameOffer() }
            }
            .id(baby.id)
        }
    }
}
