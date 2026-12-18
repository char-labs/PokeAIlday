import Foundation
import PetDomain
import PetPresentation

/// The online half of the store's game commands.
extension OnlineGameSession {
    func takeBattleControl() { performGameCommand(.takeControl) }

    func acknowledgeBattlePresentation(_ id: UUID) {
        if battlePresentation?.id == id { battlePresentation = nil }
    }

    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
        if !store.game.serverAuthority {
            store.game.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot)
            save()
            return
        }
        performGameCommand(.learnMove(moveID: moveID, pokemonID: pokemonID, slot: slot))
    }

    func chooseStarter(_ species: String) {
        // Server adventures have no Johto starters.
        store.game.chooseStarter(species, johto: false)
        if let pokemon = store.game.active {
            store.guidePokemonID = pokemon.id
            store.defaults.set(pokemon.id.uuidString, forKey: TokenUsageStore.guideKey)
        }
        save(); refresh()
    }

    func chooseActive(_ id: UUID) {
        if store.game.activitySyncVersion == 1 { performGameCommand(.chooseActive(id)); return }
        store.game.chooseActive(id); save()
    }

    func resolveVictory(capture: Bool) {
        guard store.game.activitySyncVersion != 1 else { return }
        store.game.resolveVictory(capture: capture); save()
    }

    func loadRecoveryOptions(for item: InventoryItem) async {
        let id = UUID()
        recoveryRequestID = id
        store.recoveryOptions = nil
        store.recoveryMessage = nil
        store.isLoadingRecoveryOptions = true
        defer { if recoveryRequestID == id { store.isLoadingRecoveryOptions = false } }
        do {
            let result = try await syncClient.recoveryOptions(item: item.rawValue, state: JSONEncoder().encode(store.game))
            guard recoveryRequestID == id, !Task.isCancelled else { return }
            store.recoveryOptions = result
        } catch {
            guard recoveryRequestID == id, !Task.isCancelled else { return }
            store.recoveryMessage = L10n.t("사용 가능 여부를 확인하지 못했습니다. 로그인과 연결을 확인한 뒤 다시 시도해 주세요.")
        }
    }

    func acceptPendingEvolution(of pokemonID: UUID) {
        // Server commands only know the active Pokémon.
        guard pokemonID == store.game.activeID else { return }
        if store.game.activitySyncVersion == 1 { performGameCommand(.acceptEvolution); return }
        store.game.acceptEvolution()
        save()
        if store.game.serverAuthority { performGameCommand(.refreshLearning) }
    }

    func cancelPendingEvolution(of pokemonID: UUID) {
        guard pokemonID == store.game.activeID else { return }
        if store.game.activitySyncVersion == 1 { performGameCommand(.cancelEvolution); return }
        store.game.cancelEvolution(); save()
    }

    func resolveRosterRelease(releasing id: UUID) {
        if store.game.serverAuthority { performGameCommand(.release(id)); return }
        store.game.resolveRosterRelease(releasing: id, maximumPokemonCount: store.rosterMaximumPokemonCount)
        save()
    }

    func performGameCommand(_ command: GameCommand) {
        if case .startTrainerBattle = command { return }
        if case .rematchGym = command { return }
        let isStartGym = if case .startGym = command { true } else { false }
        guard pvpBattle?.isActive != true else { pvpMessage = L10n.t("통신대전이 끝난 뒤 변경할 수 있습니다."); return }
        guard !store.preparingAppUpdate, !store.appUpdateBlocked, !accountOperationInFlight, !store.gameCommandInFlight else { return }
        if battleControlledElsewhere, command.isBattleAction {
            store.battleFeedback = L10n.t("다른 기기에서 배틀 중입니다. 이 Mac에서 이어하기를 선택해 주세요")
            return
        }
        store.connectionIssue = nil
        guard syncClient.isSignedIn else {
            store.syncStatus = L10n.t("야생 조우와 상점 이용을 위해 GitHub 로그인이 필요합니다")
            store.connectionIssue = store.syncStatus
            return
        }
        guard !syncClient.requiresSaveReview, !hasSyncConflict else {
            store.connectionIssue = L10n.t("기존 모험과 저장본을 먼저 확인해 주세요")
            return
        }
        store.gameCommandInFlight = true
        store.battleFeedback = nil
        Task {
            defer { store.gameCommandInFlight = false }
            do {
                try await syncClient.prepareGameCommand(state: JSONEncoder().encode(store.game))
                let data = try await syncClient.gameCommand(id: UUID(), action: command.name, item: command.item, pokemonID: command.pokemonID, moveSlot: command.moveSlot,
                    controlGeneration: store.game.activitySyncVersion == 1 ? store.game.battleControlGeneration : nil)
                try adoptSharedState(data)
                store.gymEntranceOpponentID = isStartGym && !syncClient.commandWasSuperseded ? store.game.battle?.wild.id : nil
                syncClient.markSynced(state: try JSONEncoder().encode(store.game))
                if let presentation = syncClient.latestBattlePresentation, battlePresentationGate.claim(presentation.id) {
                    battlePresentation = presentation
                }
                refreshSyncPresentation()
                if syncClient.commandWasSuperseded {
                    store.battleFeedback = L10n.t("다른 기기의 최신 상태를 반영했습니다. 행동을 다시 선택해 주세요")
                } else if command == .claimEncounterNotification, let id = store.game.pendingEncounter?.pokemon.id {
                    showEncounterNotification(id: id)
                }
                if case let .useItem(inventoryItem, _, _) = command {
                    store.recoveryMessage = store.game.message
                    await loadRecoveryOptions(for: inventoryItem)
                    store.recoveryMessage = store.game.message
                }
            } catch {
                refreshSyncPresentation()
                store.syncStatus = store.game.activitySyncVersion == 1 ? L10n.t("서버 요청 대기 중 · 연결을 확인한 뒤 다시 시도해 주세요") : L10n.t("서버 요청을 완료하지 못했습니다. 연결과 저장본을 확인해 주세요")
                store.battleFeedback = GameSyncClient.commandFeedback(for: error)
                store.connectionIssue = store.battleFeedback
                if case .useItem = command {
                    store.recoveryMessage = L10n.t("도구 사용을 확인하지 못했습니다. 상태가 바뀌었을 수 있으니 사용 가능 여부를 다시 확인해 주세요.")
                }
            }
        }
    }
}
