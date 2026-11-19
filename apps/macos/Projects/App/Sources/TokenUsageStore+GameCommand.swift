import Foundation
import PetDomain
import PetPresentation
#if DEBUG
import OSLog
#endif

extension TokenUsageStore {
    func takeBattleControl() { performGameCommand("takeControl") }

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
                    experienceRecipient: displayedRecipient, experienceDisplayLevel: step.experienceDisplayLevel, followsEvolution: step.followsEvolution)
            }
            localBattleSteps.replaceSubrange(0...0, with: receipts)
            game = next
            connectionIssue = nil
        } catch {
            recordSaveResult(error)
            connectionIssue = L10n.t("기술 선택을 저장하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인한 뒤 다시 시도해 주세요.")
        }
    }

    func refreshLearnedMoves() { performGameCommand("refreshLearning") }

    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
        guard canPresentMoveLearning, !gameCommandInFlight, !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly {
            changeLocal({ $0.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot, betweenTurns: true) }, command: "learnMove")
            return
        }
        if !game.serverAuthority {
            game.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot)
            save()
            return
        }
        performGameCommand("learnMove", item: String(moveID), pokemonID: pokemonID, moveSlot: slot)
    }

    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool {
        guard isLocalOnly, game.battle == nil, canPresentMoveLearning, !gameCommandInFlight else { return false }
        return changeLocal({ _ = $0.teachMachine(item, to: pokemonID, replacing: slot) }) == .saved
    }

    func acknowledgeBattlePresentation(_ id: UUID) {
        if battlePresentation?.id == id { battlePresentation = nil }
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
        if isLocalOnly {
            // Selection is the start of growth, not launch or time spent browsing starters.
            let baseline = reader.readAgentActivity().confirmedTokens
            let result = changeLocal { $0.chooseLocalStarter(species, tokenBaseline: 0) }
            if result == .saved { appliedAgentTokens = baseline }
            guidePokemonID = game.activeID
            defaults.set(game.activeID?.uuidString, forKey: "local-first-pokemon-guide-id")
            return
        }
        game.chooseStarter(species)
        if let pokemon = game.active {
            guidePokemonID = pokemon.id
            defaults.set(pokemon.id.uuidString, forKey: Self.guideKey)
        }
        save(); refresh()
    }

    func chooseActive(_ id: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly { changeLocal({ $0.chooseActive(id) }, command: "chooseActive"); return }
        if game.activitySyncVersion == 1 { performGameCommand("chooseActive", pokemonID: id); return }
        game.chooseActive(id); save()
    }

    func swapPokemon(_ first: UUID, _ second: UUID) {
        // Order is a local-save detail with no analytics action; server adventures have no reorder command yet.
        guard isLocalOnly, !preparingAppUpdate, !appUpdateBlocked else { return }
        changeLocal { $0.swapPokemon(first, second) }
    }

    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection? {
        guard isLocalOnly, !preparingAppUpdate, !appUpdateBlocked else { return .notSaved }
        var probe = game
        if let rejection = change(&probe) { return rejection }
        switch changeLocal({ _ = change(&$0) }) {
        case .saved, .unchanged: return nil
        case .notAttempted, .failed: return .notSaved
        }
    }

    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection? {
        changeStorage { $0.renamePokemon(id, to: nickname) }
    }

    func dismissNicknameOffer() {
        guard isLocalOnly, game.nicknameOfferID != nil else { return }
        changeLocal { $0.dismissNicknameOffer() }
    }

    func startBattle() { performGameCommand("startBattle") }

    func startGym(_ badge: GymBadge) { performGameCommand("startGym", item: badge.rawValue) }

    func switchGym(to id: UUID) { performGameCommand("switchGym", pokemonID: id) }

    func forfeitGym() { performGameCommand("forfeitGym") }

    func runAway() {
        performGameCommand("runAway")

        save()
    }

    func useMove(at slot: Int) { performGameCommand("strike", item: String(slot)) }

    func resolveVictory(capture: Bool) {
        if isLocalOnly { changeLocal({ $0.resolveVictory(capture: capture) }, command: "resolveVictory"); return }
        guard game.activitySyncVersion != 1 else { return }
        game.resolveVictory(capture: capture); save()
    }

    /// Server commands buy one at a time; the shop caps the quantity at 1 there.
    func purchase(_ item: InventoryItem, quantity: Int) { performGameCommand("purchase", item: item.rawValue, quantity: isLocalOnly ? quantity : 1) }

    func useItem(_ item: InventoryItem, moveSlot: Int?) { performGameCommand("useItem", item: item.rawValue, moveSlot: moveSlot) }

    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?) {
        performGameCommand("useItem", item: item.rawValue, pokemonID: pokemonID, moveSlot: moveSlot)
    }

    func loadRecoveryOptions(for item: InventoryItem) async {
        if isLocalOnly {
            if recoveryOptions?.item != item.rawValue { recoveryMessage = nil }
            recoveryOptions = RecoveryItemOptions.local(item: item, game: game)
            return
        }
        let id = UUID()
        recoveryRequestID = id
        recoveryOptions = nil
        recoveryMessage = nil
        isLoadingRecoveryOptions = true
        defer { if recoveryRequestID == id { isLoadingRecoveryOptions = false } }
        do {
            let result = try await syncClient.recoveryOptions(item: item.rawValue, state: JSONEncoder().encode(game))
            guard recoveryRequestID == id, !Task.isCancelled else { return }
            recoveryOptions = result
        } catch {
            guard recoveryRequestID == id, !Task.isCancelled else { return }
            recoveryMessage = L10n.t("사용 가능 여부를 확인하지 못했습니다. 로그인과 연결을 확인한 뒤 다시 시도해 주세요.")
        }
    }

    func throwBall(_ ball: InventoryItem) { performGameCommand("capture", item: ball.rawValue) }

    func usePotion() { useItem(.potion, moveSlot: nil) }

    func useEther() { useItem(.ether, moveSlot: nil) }

    func freeRest() { performGameCommand("rest") }

    func acceptPendingEvolution(of pokemonID: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly {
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
                            gymID: scene.gymID, experienceRecipient: recipient, learningMove: move, followsEvolution: true)
                    }
                    steps.insert(contentsOf: offers, at: 0)
                }
                localBattleSteps = steps
            }
            return
        }
        // Server commands only know the active Pokémon.
        guard pokemonID == game.activeID else { return }
        if game.activitySyncVersion == 1 { performGameCommand("acceptEvolution"); return }
        game.acceptEvolution()
        save()
        if game.serverAuthority { performGameCommand("refreshLearning") }
    }

    func cancelPendingEvolution(of pokemonID: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly {
            if changeLocal({ $0.cancelEvolution(of: pokemonID) }, command: "cancelEvolution", duringBattleDialogue: true) == .saved {
                evolutionBattleContext.removeValue(forKey: pokemonID)
            }
            return
        }
        guard pokemonID == game.activeID else { return }
        if game.activitySyncVersion == 1 { performGameCommand("cancelEvolution"); return }
        game.cancelEvolution(); save()
    }

    func resolveRosterRelease(releasing id: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly { changeLocal({ $0.resolveRosterRelease(releasing: id) }, command: "release"); return }
        if game.serverAuthority { performGameCommand("release", pokemonID: id); return }
        game.resolveRosterRelease(releasing: id, maximumPokemonCount: rosterMaximumPokemonCount)
        save()
    }

    func performGameCommand(_ action: String, item: String? = nil, pokemonID: UUID? = nil, moveSlot: Int? = nil, quantity: Int = 1) {
        if isLocalOnly {
            guard localBattleSteps.isEmpty else {
#if DEBUG
                if Self.battleCommands.contains(action) {
                    Self.localBattleLogger.notice("command=\(action, privacy: .public) result=blockedByDialogue")
                }
#endif
                return
            }
            let before = game
            var steps: [LocalBattleStep] = []
            let result = changeLocal({ $0.performLocalCommand(action, item: item, pokemonID: pokemonID, moveSlot: moveSlot, quantity: quantity, onStep: { steps.append($0) }) },
                                     command: action, steps: { steps })
            // The domain rejects a battle command by leaving the game unchanged; it has no finer error cases.
            if result == .unchanged, before.battle != nil, Self.battleCommands.contains(action) {
                analytics.record(AnalyticsEvent(name: "battle_blocked",
                    properties: ["reason": .string("rejected"), "command": .string(action)]))
            }
            if game != before {
                if let player = game.active, let oldOpponent = before.battle?.wild,
                   (game.battle == nil || game.battle?.wild.id != oldOpponent.id),
                   ["strike", "capture", "useItem"].contains(action), !steps.contains(where: { $0.defeatStage != nil }) {
                    let opponent = steps.last?.opponent ?? oldOpponent
                    let resultPlayer = steps.last?.player ?? player
                    for page in (action == "capture" ? [game.message] : game.message.split(separator: "\n").map(String.init)) where !steps.contains(where: { $0.message == page }) {
                        steps.append(.init(player: resultPlayer, opponent: opponent,
                                           message: String(page), gymID: before.battle?.gym?.gymId))
                    }
                }
                if before.battle != nil, game.battle == nil,
                   !steps.contains(where: { $0.defeatStage != nil }),
                   let player = steps.last?.player ?? before.active, let opponent = steps.last?.opponent ?? before.battle?.wild {
                    if steps.isEmpty {
                        steps.append(.init(player: player, opponent: opponent, message: game.message, gymID: before.battle?.gym?.gymId))
                    }
                    steps.append(.init(player: player, opponent: opponent, message: steps.last?.message ?? game.message,
                                       gymID: before.battle?.gym?.gymId,
                                       opponentCaptured: steps.contains { $0.capture?.result.success == true }, fadesBattleOut: true))
                }
                evolutionBattleContext.removeAll()
                localBattleSteps = steps
                if before.battle != nil, game.battle == nil, let last = steps.last, let battle = before.battle {
                    let captured = game.pokemon.contains { $0.id == battle.wild.id } || game.pendingCapturedPokemon?.id == battle.wild.id
                    displayTracker.expectBattleResult(stepID: last.id, properties: [
                        "battleKind": .string(battle.gym == nil ? "wild" : "gym"),
                        "outcome": .string(AnalyticsTransition.outcome(command: action, steps: steps, capturedWildID: captured)),
                    ])
                }
            }
#if DEBUG
            if before.battle != nil, Self.battleCommands.contains(action) {
                let moves = result == .saved ? steps.compactMap { step in
                    step.move?.moveId.map { "\(step.playerActs ? "player" : "opponent"):\($0)" }
                }.joined(separator: ",") : ""
                Self.localBattleLogger.notice("command=\(action, privacy: .public) result=\(String(describing: result), privacy: .public) switched=\(before.activeID != self.game.activeID) hpBefore=\(before.active?.hp ?? -1) hpAfter=\(self.game.active?.hp ?? -1) moves=\(moves, privacy: .public)")
            }
#endif
            battleFeedback = ["startGym", "strike", "capture", "runAway", "forfeitGym", "switchGym"].contains(action) && !game.message.isEmpty ? game.message : nil
            if action == "startGym" { gymEntranceOpponentID = game.battle?.wild.id }
            if action == "useItem", let item, let value = InventoryItem(rawValue: item) {
                recoveryOptions = .local(item: value, game: game)
                recoveryMessage = game.message
            }
            return
        }
        guard pvpBattle?.isActive != true else { pvpMessage = L10n.t("통신대전이 끝난 뒤 변경할 수 있습니다."); return }
        guard !preparingAppUpdate, !appUpdateBlocked, !accountOperationInFlight, !gameCommandInFlight else { return }
        if battleControlledElsewhere, ["strike", "capture", "useItem", "runAway", "switchGym", "forfeitGym"].contains(action) {
            battleFeedback = L10n.t("다른 기기에서 배틀 중입니다. 이 Mac에서 이어하기를 선택해 주세요")
            return
        }
        connectionIssue = nil
        guard syncClient.isSignedIn else {
            syncStatus = L10n.t("야생 조우와 상점 이용을 위해 GitHub 로그인이 필요합니다")
            connectionIssue = syncStatus
            return
        }
        guard !syncClient.requiresSaveReview, !hasSyncConflict else {
            connectionIssue = L10n.t("기존 모험과 저장본을 먼저 확인해 주세요")
            return
        }
        gameCommandInFlight = true
        battleFeedback = nil
        Task {
            defer { gameCommandInFlight = false }
            do {
                try await syncClient.prepareGameCommand(state: JSONEncoder().encode(game))
                let data = try await syncClient.gameCommand(id: UUID(), action: action, item: item, pokemonID: pokemonID, moveSlot: moveSlot,
                    controlGeneration: game.activitySyncVersion == 1 ? game.battleControlGeneration : nil)
                try adoptSharedState(data)
                gymEntranceOpponentID = action == "startGym" && !syncClient.commandWasSuperseded ? game.battle?.wild.id : nil
                syncClient.markSynced(state: try JSONEncoder().encode(game))
                if let presentation = syncClient.latestBattlePresentation, battlePresentationGate.claim(presentation.id) {
                    battlePresentation = presentation
                }
                refreshSyncPresentation()
                if syncClient.commandWasSuperseded {
                    battleFeedback = L10n.t("다른 기기의 최신 상태를 반영했습니다. 행동을 다시 선택해 주세요")
                } else if action == "claimEncounterNotification", let id = game.pendingEncounter?.pokemon.id {
                    showEncounterNotification(id: id)
                }
                if action == "useItem", let item, let inventoryItem = InventoryItem(rawValue: item) {
                    recoveryMessage = game.message
                    await loadRecoveryOptions(for: inventoryItem)
                    recoveryMessage = game.message
                }
            } catch {
                refreshSyncPresentation()
                syncStatus = game.activitySyncVersion == 1 ? L10n.t("서버 요청 대기 중 · 연결을 확인한 뒤 다시 시도해 주세요") : L10n.t("서버 요청을 완료하지 못했습니다. 연결과 저장본을 확인해 주세요")
                battleFeedback = GameSyncClient.commandFeedback(for: error)
                connectionIssue = battleFeedback
                if action == "useItem" {
                    recoveryMessage = L10n.t("도구 사용을 확인하지 못했습니다. 상태가 바뀌었을 수 있으니 사용 가능 여부를 다시 확인해 주세요.")
                }
            }
        }
    }
}
