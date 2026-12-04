import Foundation
import PetDomain
import PetPresentation
#if DEBUG
import OSLog
#endif

extension TokenUsageStore {
    func acknowledgeGymEntrance(_ id: UUID) {
        if gymEntranceOpponentID == id { gymEntranceOpponentID = nil }
    }

    func advanceLocalBattleDialogue() {
        guard let step = localBattleSteps.first, step.learningMove == nil else { return }
        if let id = step.experienceRecipient?.id,
           game.pokemon.contains(where: { $0.id == id && $0.progression.pendingEvolution != nil }) {
            evolutionBattleContext[id] = step
        }
        localBattleSteps.removeFirst()
        if localBattleSteps.isEmpty { battleFeedback = nil }
    }

    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
        guard isLocalOnly, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, !gameCommandInFlight,
              let step = localBattleSteps.first, let learningMove = step.learningMove, learningMove.moveId == moveID,
              step.experienceRecipient?.id == pokemonID, let localSave,
              let previous = game.pokemon.first(where: { $0.id == pokemonID }) else { return }
        var next = game
        next.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot, afterDefeating: step.opponent.id)
        guard next != game, var updated = next.pokemon.first(where: { $0.id == pokemonID }) else { return }
        do {
            try localSave.save(next)
            recordSaveResult(nil)
            var original = previous
            original.restoreTemporaryBattleForm(); updated.restoreTemporaryBattleForm()
            let pages = slot == -1
                ? [L10n.t("{pokemon|은/는}\n{move|을/를} 배우지 않았다!", ["pokemon": PokemonDisplayName.name(of: updated), "move": MoveDisplayName.name(for: learningMove)])]
                : MoveLearningReceipt.messages(pokemon: PokemonDisplayName.name(of: updated), previous: original.moves, current: updated.moves)
            // Keep the choice visible until saving succeeds; only then publish result pages.
            var displayedRecipient = step.experienceRecipient ?? updated
            displayedRecipient.moves = updated.moves
            displayedRecipient.learning = updated.learning
            let receipts = pages.map { message in
                LocalBattleStep(player: step.player, opponent: step.opponent, message: message, gymID: step.gymID,
                    opponentCaptured: step.opponentCaptured, experienceRecipient: displayedRecipient, experienceDisplayLevel: step.experienceDisplayLevel, followsEvolution: step.followsEvolution)
            }
            localBattleSteps.replaceSubrange(0...0, with: receipts)
            game = next
            connectionIssue = nil
        } catch {
            recordSaveResult(error)
            connectionIssue = L10n.t("기술 선택을 저장하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인한 뒤 다시 시도해 주세요.")
        }
    }

    func refreshLearnedMoves() { performGameCommand(.refreshLearning) }

    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
        guard canPresentMoveLearning, !gameCommandInFlight, !preparingAppUpdate, !appUpdateBlocked else { return }
        if let onlineSession { onlineSession.chooseLearnedMove(pokemonID: pokemonID, moveID: moveID, replacing: slot); return }
        changeLocal({ $0.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot, betweenTurns: true) }, command: "learnMove")
    }

    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool {
        guard isLocalOnly, game.battle == nil, canPresentMoveLearning, !gameCommandInFlight else { return false }
        return changeLocal({ _ = $0.teachMachine(item, to: pokemonID, replacing: slot) }) == .saved
    }

    func relearnMove(_ moveID: Int, pokemonID: UUID, replacing slot: Int) -> Bool {
        guard isLocalOnly, game.battle == nil, canPresentMoveLearning, !gameCommandInFlight else { return false }
        return changeLocal({ _ = $0.relearnMove(moveID, to: pokemonID, replacing: slot) }) == .saved
    }

    func useEvolutionStone(_ item: InventoryItem, pokemonID: UUID, expecting targetID: Int) -> Bool {
        guard isLocalOnly, !gameCommandInFlight else { return false }
        return changeLocal({ _ = $0.useEvolutionStone(item, on: pokemonID, expecting: targetID) },
                           command: "useEvolutionStone") == .saved
    }

    func prepareStarter(_ species: String) async {
        guard canChooseStarter else { return }
        guard isLocalOnly else { chooseStarter(species); return }
        gameCommandInFlight = true
        defer { gameCommandInFlight = false }
        let reader = reader
        let baseline = await Task.detached(priority: .userInitiated) {
            reader.readAgentActivity().confirmedTokens
        }.value
        guard game.pokemon.isEmpty else { return }
        let result = changeLocal { $0.chooseLocalStarter(species, tokenBaseline: 0) }
        if result == .saved { appliedAgentTokens = baseline }
        guidePokemonID = game.activeID
        defaults.set(game.activeID?.uuidString, forKey: "local-first-pokemon-guide-id")
    }

    func chooseStarter(_ species: String) {
        guard canChooseStarter else { return }
        if let onlineSession { onlineSession.chooseStarter(species); return }
        // Selection is the start of growth, not launch or time spent browsing starters.
        let baseline = reader.readAgentActivity().confirmedTokens
        let result = changeLocal { $0.chooseLocalStarter(species, tokenBaseline: 0) }
        if result == .saved { appliedAgentTokens = baseline }
        guidePokemonID = game.activeID
        defaults.set(game.activeID?.uuidString, forKey: "local-first-pokemon-guide-id")
    }

    func chooseActive(_ id: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if let onlineSession { onlineSession.chooseActive(id); return }
        changeLocal({ $0.chooseActive(id) }, command: "chooseActive")
    }

    func swapPokemon(_ first: UUID, _ second: UUID) {
        // Order is a local-save detail with no analytics action; server adventures have no reorder command yet.
        guard isLocalOnly, !preparingAppUpdate, !appUpdateBlocked else { return }
        changeLocal { $0.swapPokemon(first, second) }
    }

    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection? {
        guard isLocalOnly, !preparingAppUpdate, !appUpdateBlocked else { return .notSaved }
        return changeLocal(change, notSaved: .notSaved)
    }

    func changeHeldItem(_ change: (inout TrainerGame) -> HeldItemRejection?) -> HeldItemRejection? {
        guard isLocalOnly, !gameCommandInFlight, !preparingAppUpdate, !appUpdateBlocked else { return .unavailable }
        return changeLocal(change, notSaved: .notSaved)
    }

    private func changeLocal<Rejection>(_ change: (inout TrainerGame) -> Rejection?, notSaved: Rejection) -> Rejection? {
        var probe = game
        if let rejection = change(&probe) { return rejection }
        switch changeLocal({ _ = change(&$0) }) {
        case .saved, .unchanged: return nil
        case .notAttempted, .failed: return notSaved
        }
    }

    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection? {
        changeStorage { $0.renamePokemon(id, to: nickname) }
    }

    func dismissNicknameOffer() {
        guard isLocalOnly, game.nicknameOfferID != nil else { return }
        changeLocal { $0.dismissNicknameOffer() }
    }

    func startBattle() async {
        if let onlineSession { onlineSession.performGameCommand(.startBattle); return }
        guard let opponent = game.pendingEncounter?.pokemon.id, !gameCommandInFlight else { return }
        gameCommandInFlight = true
        defer { gameCommandInFlight = false }
        await encounterDisplaySave?.task.value
        while game.pendingEncounter?.pokemon.id == opponent {
            let revision = gameRevision
            let before = game
            var steps: [LocalBattleStep] = []
            let result = await changeLocalInBackground({ $0.performLocalCommand(.startBattle, onStep: { steps.append($0) }) },
                command: GameCommand.startBattle.name, steps: { steps }, onSaved: {
                    finishLocalCommand(.startBattle, before: before, steps: steps, result: .saved)
                })
            // A display marker or another foreground edit may have committed during preparation.
            if result != .notAttempted || revision == gameRevision { return }
        }
    }

    func startGym(_ badge: GymBadge) { performGameCommand(.startGym(badge)) }

    func startTrainerBattle(_ trainer: SpecialTrainer) { performGameCommand(.startTrainerBattle(trainer)) }
    func rematchGym(_ badge: GymBadge) { performGameCommand(.rematchGym(badge)) }

    func switchGym(to id: UUID) { performGameCommand(.switchGym(to: id)) }

    func forfeitGym() { performGameCommand(.forfeitGym) }

    func runAway() {
        performGameCommand(.runAway)
        onlineSession?.save()
    }

    func useMove(at slot: Int) { performGameCommand(.strike(slot: slot)) }

    func resolveVictory(capture: Bool) {
        if let onlineSession { onlineSession.resolveVictory(capture: capture); return }
        changeLocal({ $0.resolveVictory(capture: capture) }, command: "resolveVictory")
    }

    func takeEvolutionStoneShopNotice() -> String? {
        guard isLocalOnly, !gameCommandInFlight else { return nil }
        var notice: String?
        let result = changeLocal { notice = $0.takeEvolutionStoneNotice() }
        return result == .saved ? notice : nil
    }

    /// Server commands buy one at a time; the shop caps the quantity at 1 there.
    func purchase(_ item: InventoryItem, quantity: Int) { performGameCommand(.purchase(item, quantity: isLocalOnly ? quantity : 1)) }

    func useItem(_ item: InventoryItem, moveSlot: Int?) { performGameCommand(.useItem(item, on: nil, moveSlot: moveSlot)) }

    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?) {
        performGameCommand(.useItem(item, on: pokemonID, moveSlot: moveSlot))
    }

    func loadRecoveryOptions(for item: InventoryItem) async {
        if let onlineSession { await onlineSession.loadRecoveryOptions(for: item); return }
        if recoveryOptions?.item != item.rawValue { recoveryMessage = nil }
        recoveryOptions = RecoveryItemOptions.local(item: item, game: game)
    }

    func throwBall(_ ball: InventoryItem) { performGameCommand(.capture(ball: ball)) }

    func usePotion() { useItem(.potion, moveSlot: nil) }

    func useEther() { useItem(.ether, moveSlot: nil) }

    func healAtCenter() -> CenterHealOutcome {
        guard isLocalOnly else { return .notSaved }
        var outcome = CenterHealOutcome.notReady
        switch changeLocal({ outcome = $0.healAtCenter(now: Date()) }) {
        case .saved, .unchanged: return outcome
        case .notAttempted, .failed: return .notSaved
        }
    }

    func exchangeBattlePoints(for item: InventoryItem, quantity: Int) -> Bool {
        guard isLocalOnly else { return false }
        var exchanged = false
        switch changeLocal({ exchanged = $0.exchangeBattlePoints(for: item, quantity: quantity) }) {
        case .saved: return exchanged
        case .unchanged, .notAttempted, .failed: return false
        }
    }

    func vend(_ item: InventoryItem) -> VendingOutcome {
        guard isLocalOnly else { return .notSaved }
        var outcome: VendingOutcome?
        switch changeLocal({ outcome = $0.vend(item) }) {
        case .saved, .unchanged: return outcome ?? .notSaved
        case .notAttempted, .failed: return .notSaved
        }
    }

    func acceptPendingEvolution(of pokemonID: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if let onlineSession { onlineSession.acceptPendingEvolution(of: pokemonID); return }
        // The scene plays right after the level-up lines, while the rest of the turn is still queued.
        let previous = game.pokemon.first { $0.id == pokemonID }
        changeLocal({ $0.acceptEvolution(of: pokemonID) }, command: "acceptEvolution", duringBattleDialogue: true)
        if let previous, let evolved = game.pokemon.first(where: { $0.id == pokemonID }), evolved.name != previous.name {
            var steps = localBattleSteps.map { $0.showing(evolved: evolved, from: previous) }
            if let context = evolutionBattleContext.removeValue(forKey: pokemonID), game.battle != nil || !steps.isEmpty {
                let scene = context.showing(evolved: evolved, from: previous)
                var recipient = evolved
                recipient.restoreTemporaryBattleForm()
                let offers = (recipient.learning?.pending ?? []).map { move in
                    LocalBattleStep(player: scene.player, opponent: scene.opponent,
                        message: LearningText.invitation(pokemon: PokemonDisplayName.name(of: recipient), move: MoveDisplayName.name(for: move)),
                        gymID: scene.gymID, opponentCaptured: scene.opponentCaptured, experienceRecipient: recipient, learningMove: move, followsEvolution: true)
                }
                steps.insert(contentsOf: offers, at: 0)
            }
            localBattleSteps = steps
        }
    }

    func cancelPendingEvolution(of pokemonID: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if let onlineSession { onlineSession.cancelPendingEvolution(of: pokemonID); return }
        if changeLocal({ $0.cancelEvolution(of: pokemonID) }, command: "cancelEvolution", duringBattleDialogue: true) == .saved {
            evolutionBattleContext.removeValue(forKey: pokemonID)
        }
    }

    func resolveRosterRelease(releasing id: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if let onlineSession { onlineSession.resolveRosterRelease(releasing: id); return }
        changeLocal({ $0.resolveRosterRelease(releasing: id) }, command: "release")
    }

    func performGameCommand(_ command: GameCommand) {
        let action = command.name
        if let onlineSession {
            onlineSession.performGameCommand(command)
            return
        }
        guard localBattleSteps.isEmpty else {
#if DEBUG
            if command.isBattleAction {
                Self.localBattleLogger.notice("command=\(action, privacy: .public) result=blockedByDialogue")
            }
#endif
            return
        }
        let before = game
        var steps: [LocalBattleStep] = []
        let result = changeLocal({ $0.performLocalCommand(command, onStep: { steps.append($0) }) },
                                 command: action, steps: { steps })
        finishLocalCommand(command, before: before, steps: steps, result: result)
    }

    private func finishLocalCommand(_ command: GameCommand, before: TrainerGame, steps initialSteps: [LocalBattleStep],
                                    result: LocalChangeResult) {
        let action = command.name
        var steps = initialSteps
        // The domain rejects a battle command by leaving the game unchanged; it has no finer error cases.
        if result == .unchanged, before.battle != nil, command.isBattleAction {
            analytics.record(AnalyticsEvent(name: "battle_blocked",
                properties: ["reason": .string("rejected"), "command": .string(action)]))
        }
        // 도망 on a wild Pokémon not fought yet ends like a run in battle: the escape line, then the fade.
        let ranFromOffer = if case .runAway = command { before.battle == nil && before.pendingEncounter != nil } else { false }
        if game != before {
            if let player = game.active, let oldOpponent = before.battle?.wild,
               (game.battle == nil || game.battle?.wild.id != oldOpponent.id),
               command.publishesResultPages, !steps.contains(where: { $0.defeatStage != nil }) {
                let opponent = steps.last?.opponent ?? oldOpponent
                let resultPlayer = steps.last?.player ?? player
                let capturing = if case .capture = command { true } else { false }
                for page in (capturing ? [game.message] : game.message.split(separator: "\n").map(String.init)) where !steps.contains(where: { $0.message == page }) {
                    steps.append(.init(player: resultPlayer, opponent: opponent,
                                       message: String(page), gymID: before.battle?.gym?.gymId))
                }
            }
            if before.battle != nil || ranFromOffer, game.battle == nil,
               !steps.contains(where: { $0.defeatStage != nil }),
               let player = steps.last?.player ?? before.active,
               let opponent = steps.last?.opponent ?? before.battle?.wild ?? before.pendingEncounter?.pokemon {
                if steps.isEmpty {
                    steps.append(.init(player: player, opponent: opponent, message: game.message, gymID: before.battle?.gym?.gymId))
                }
                steps.append(.init(player: player, opponent: opponent, message: steps.last?.message ?? game.message,
                                   gymID: before.battle?.gym?.gymId,
                                   opponentCaptured: steps.contains { $0.capture?.result.success == true }, fadesBattleOut: true,
                                   trainerAppearance: steps.last?.trainerAppearance.map { $0 == .fieldDialogue ? .fieldDialogue : .standing }))
            }
            evolutionBattleContext.removeAll()
            localBattleSteps = steps
            if before.battle != nil, game.battle == nil, let last = steps.last, let battle = before.battle {
                let captured = game.pokemon.contains { $0.id == battle.wild.id } || game.pendingCapturedPokemon?.id == battle.wild.id
                displayTracker.expectBattleResult(stepID: last.id, properties: [
                    "battleKind": .string(AnalyticsTransition.battleKind(battle)),
                    "outcome": .string(AnalyticsTransition.outcome(command: action, steps: steps, capturedWildID: captured)),
                ])
            }
        }
#if DEBUG
        if before.battle != nil, command.isBattleAction {
            let moves = result == .saved ? steps.compactMap { step in
                step.move?.moveId.map { "\(step.playerActs ? "player" : "opponent"):\($0)" }
            }.joined(separator: ",") : ""
            Self.localBattleLogger.notice("command=\(action, privacy: .public) result=\(String(describing: result), privacy: .public) switched=\(before.activeID != self.game.activeID) hpBefore=\(before.active?.hp ?? -1) hpAfter=\(self.game.active?.hp ?? -1) moves=\(moves, privacy: .public)")
        }
#endif
        battleFeedback = command.showsBattleFeedback && !game.message.isEmpty ? game.message : nil
        switch command {
        case .startGym, .startTrainerBattle, .rematchGym, .startBattle:
            // A gauge trainer starts from the encounter like a wild Pokémon but enters like a Gym Leader.
            if before.battle == nil, game.battle?.gym != nil { gymEntranceOpponentID = game.battle?.wild.id }
        default: break
        }
        if case let .useItem(value, _, _) = command {
            recoveryOptions = .local(item: value, game: game)
            recoveryMessage = game.message
        }
    }
}

extension GameCommand {
    /// Commands a battle turn takes; they are blocked while another device controls the battle.
    var isBattleAction: Bool {
        switch self {
        case .strike, .capture, .runAway, .useItem, .switchGym, .forfeitGym: true
        default: false
        }
    }

    var showsBattleFeedback: Bool {
        switch self {
        case .startGym, .startTrainerBattle, .rematchGym, .strike, .capture, .runAway, .forfeitGym, .switchGym: true
        default: false
        }
    }

    /// Commands whose closing message becomes battle pages when the battle ends without a defeat sequence.
    var publishesResultPages: Bool {
        switch self {
        case .strike, .capture, .useItem: true
        default: false
        }
    }
}
