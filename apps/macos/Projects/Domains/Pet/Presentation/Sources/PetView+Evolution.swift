import AppKit
import PetDomain
import SwiftUI

extension PetView {
    var evolutionAlert: some View {
        Text(L10n.t("오잉..?"))
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .fixedSize()
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(.black, lineWidth: 2) }
            .shadow(color: .black.opacity(0.35), radius: 0, x: 2, y: 2)
            .accessibilityLabel(L10n.t("진화할 수 있습니다"))
    }

    func evolutionScene(_ playback: EvolutionPlayback) -> some View {
        HGSSEvolutionScreen(
            sourceName: playback.sourceSpeciesName, targetName: playback.targetSpeciesName,
            messages: .init(
                evolving: L10n.t("오잉..? {pokemon}의 상태가...!", ["pokemon": playback.displayName]),
                congratulations: L10n.t("축하합니다! {pokemon|으로/로} 진화했습니다!", ["pokemon": PokemonDisplayName.name(for: playback.targetSpeciesName)]),
                stopped: L10n.t("어라…? {pokemon}의 변화가 멈췄다!", ["pokemon": playback.displayName])),
            shiny: store.game.pokemon.first(where: { $0.id == playback.pokemonID })?.isShiny ?? false,
            confirmSignal: evolutionConfirmSignal, cancelSignal: evolutionCancelSignal,
            allowsCancel: !PendingEvolution(sourceSpeciesName: playback.sourceSpeciesName, targetSpeciesName: playback.targetSpeciesName, level: 1).isByTrade,
            onCommit: { commitEvolution(playback) },
            onFinish: { evolved in
                if !evolved { cancelEvolution() }
                finishEvolutionPlayback(offerLearning: evolved)
            },
            learning: evolutionLearning(playback))
        .id(playback.id)
    }

    /// 2026-11-28 request: the evolved Pokémon's new move is offered on the evolution scene, as in HGSS,
    /// not on an empty panel after it closes.
    private func evolutionLearning(_ playback: EvolutionPlayback) -> AnyView? {
        guard !isEvolving, store.canPresentMoveLearning,
              let pet = store.game.pokemon.first(where: { $0.id == playback.pokemonID }),
              let move = pet.learning?.pending.first, move.moveId != deferredLearningID else { return nil }
        return AnyView(MoveLearningPanel(pokemon: pet, move: move,
            onLearn: { id, slot in store.chooseLearnedMove(pokemonID: pet.id, moveID: id, replacing: slot) },
            onLater: { deferredLearningID = move.moveId },
            feedback: store.online == nil ? nil : store.battleFeedback, busy: store.gameCommandInFlight)
            .id("\(pet.id)-\(move.moveId ?? 0)")
            .onAppear { recordLearningShown(pokemonID: pet.id, move: move, surface: .evolution) })
    }

    /// The Pokémon whose evolution scene is due: one is waiting (party order) and the open panel shows
    /// the menu or the battle with nothing else in front. During a battle that is the moment the turn's
    /// dialogue ends; outside one it is the moment the pet is clicked.
    var dueEvolutionID: UUID? {
        // A nearby battle's screen is not the save's battle: the save's Pokémon evolve after it.
        let waiting = waitingEvolutionID
        let evolution = store.game.pokemon.first { $0.id == waiting }?.progression.pendingEvolution
        guard showsStatus, evolutionPlayback == nil, PopoverDestination.evolutionCanPlay(showsMainMenu: showsMainMenu, destination: destination, evolution: evolution),
              linkBattle == nil,
              store.localBattleSteps.isEmpty || evolutionHoldsBattleDialogue, store.online?.battlePresentation == nil, store.online?.pvpBattle == nil,
              !localPlayback.isBusy, !frames.live.remote, !frames.live.entrance, !frames.live.gymLeader,
              namingPokemonID == nil, nicknameOfferPokemon == nil, !store.gameCommandInFlight,
              !showsConnectionPanel, !updateState.visible, !updateState.blocksGameplay,
              routeMessage == nil, learnedMoveNotice.isEmpty, learningPanelPokemon == nil, gameConfirmation == nil,
              // A finished trade plays its sequence first; the traded Pokémon evolves after it, as in the original.
              store.tradeCenter?.completed == nil else { return nil }
        return waiting
    }

    /// The battle dialogue has not yet shown this Pokémon's experience and level-up lines.
    func awaitsLevelUpDialogue(_ id: UUID) -> Bool {
        store.localBattleSteps.contains { $0.experienceRecipient?.id == id }
    }

    /// The queued dialogue is past the level-up lines of the Pokémon about to evolve: the scene plays
    /// here, before the next opponent comes out or the battle ends.
    var evolutionHoldsBattleDialogue: Bool {
        guard let step = store.localBattleSteps.first else { return false }
        if evolutionPlayback != nil { return true }
        guard !step.followsEvolution, let id = waitingEvolutionID else { return false }
        return !awaitsLevelUpDialogue(id)
    }

    /// The next Pokémon (party order) still owed its evolution scene while this panel is open.
    var waitingEvolutionID: UUID? {
        // Only a local adventure evolves benched Pokémon and evolves during a battle.
        let waiting = store.online == nil ? store.game.pokemon : store.game.battle == nil ? [store.game.active].compactMap { $0 } : []
        return waiting.first { $0.progression.pendingEvolution != nil && !skippedEvolutionIDs.contains($0.id) }?.id
    }

    func startEvolution(_ id: UUID) {
        guard !isEvolving, evolutionPlayback == nil, let pokemon = store.game.pokemon.first(where: { $0.id == id }),
              let evolution = pokemon.progression.pendingEvolution else { return }
        isEvolving = true
        // The scene asks again for a move put off before the evolution, as the panel did after it.
        deferredLearningID = nil
        evolutionKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.contains(.command),
                  event.charactersIgnoringModifiers?.lowercased() == "c" else { return event }
            Task { @MainActor in evolutionCancelSignal += 1 }
            return nil
        }
        evolutionPlayback = EvolutionPlayback(pokemonID: id, sourceSpeciesName: evolution.sourceSpeciesName,
            targetSpeciesName: evolution.targetSpeciesName, displayName: PokemonDisplayName.name(of: pokemon))
    }

    /// The scene reached its congratulations frame: the species changes and the desktop pet sparkles.
    private func commitEvolution(_ playback: EvolutionPlayback) {
        guard isEvolving else { return }
        store.acceptPendingEvolution(of: playback.pokemonID)
        removeEvolutionKeyMonitor()
        isEvolving = false
        guard playback.pokemonID == store.game.activeID, store.game.active?.name == playback.targetSpeciesName else { return }
        completionBurst = false
        showsPetCompletionEffect = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            withAnimation(.easeOut(duration: 1.0)) { completionBurst = true }
        }
    }

    /// The player stopped the evolution; the next level-up offers it again.
    private func cancelEvolution() {
        guard isEvolving, let evolutionPlayback else { return }
        removeEvolutionKeyMonitor()
        isEvolving = false
        store.cancelPendingEvolution(of: evolutionPlayback.pokemonID)
    }

    /// The scene ended. An evolution it could not resolve waits for the panel to open again.
    private func finishEvolutionPlayback(offerLearning: Bool) {
        guard let playback = evolutionPlayback else { return }
        if store.game.pokemon.contains(where: { $0.id == playback.pokemonID && $0.progression.pendingEvolution != nil }) {
            skippedEvolutionIDs.insert(playback.pokemonID)
        } else if offerLearning {
            if !store.localBattleSteps.isEmpty {
                destination = .battle
                showsMainMenu = false
            } else if let move = store.game.pokemon.first(where: { $0.id == playback.pokemonID })?.learning?.pending.first,
                      move.moveId != deferredLearningID {
                // Only a move the scene could not offer (the learning panel was unavailable) waits for the panel.
                postEvolutionLearnerID = playback.pokemonID
                deferredLearningID = nil
            }
        }
        evolutionPlayback = nil
        showsPetCompletionEffect = false
    }

    /// The panel closed: an unfinished scene decides nothing and plays again the next time it opens.
    func postponeEvolution() {
        removeEvolutionKeyMonitor()
        isEvolving = false
        evolutionPlayback = nil
        showsPetCompletionEffect = false
        skippedEvolutionIDs = []
    }

    func removeEvolutionKeyMonitor() {
        if let evolutionKeyMonitor { NSEvent.removeMonitor(evolutionKeyMonitor) }
        evolutionKeyMonitor = nil
    }
}

extension PopoverDestination {
    /// The screens a waiting evolution plays over: the menu, the battle, and the Lounge for a trade evolution. The
    /// trade screen closes back to the Lounge, and HGSS evolves a traded Pokémon before the player walks again; other
    /// evolutions wait for the menu, so none cuts into a Lounge conversation.
    static func evolutionCanPlay(showsMainMenu: Bool, destination: PopoverDestination, evolution: PendingEvolution?) -> Bool {
        showsMainMenu || destination == .battle || (destination == .lounge && evolution?.isByTrade == true)
    }
}
