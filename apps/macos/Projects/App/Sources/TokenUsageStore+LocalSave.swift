import AppKit
import AppUpdates
import Foundation
import PetDomain
import PetPresentation

extension TokenUsageStore {
    /// `command` names a user command (nil for background activity); `steps` are the battle steps it produced.
    /// Analytics events are derived before the save, so milestone IDs persist with it, and recorded only after it succeeds.
    enum LocalChangeResult { case saved, unchanged, notAttempted, failed }

    @discardableResult
    func changeLocal(_ change: (inout TrainerGame) -> Void, command: String? = nil,
                             duringBattleDialogue: Bool = false,
                             steps: () -> [LocalBattleStep] = { [] }) -> LocalChangeResult {
        guard duringBattleDialogue || localBattleSteps.isEmpty, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, let localSave else { return .notAttempted }
        var next = game
        change(&next)
        guard next != game else { return .unchanged }
        let events = prepareEvents(next: &next, command: command, steps: steps())
        do {
            try localSave.save(next)
            publishLocalChange(next, events: events)
            return .saved
        } catch {
            reportLocalSaveFailure(error)
            return .failed
        }
    }

    /// The activity reader calls this serially. A concurrent foreground command wins and the reader
    /// retries from its unapplied token/seconds balance on its next observation.
    func changeLocalInBackground(_ change: (inout TrainerGame) -> Void, command: String? = nil,
                                 steps: () -> [LocalBattleStep] = { [] },
                                 onSaved: () -> Void = {}) async -> LocalChangeResult {
        guard localBattleSteps.isEmpty, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked,
              !Task.isCancelled, let localSave else { return .notAttempted }
        let revision = gameRevision
        var next = game
        change(&next)
        guard next != game else { return .unchanged }
        let events = prepareEvents(next: &next, command: command, steps: steps())
        pendingActivityAndBattleSaves += 1
        defer { pendingActivityAndBattleSaves -= 1 }
        do {
            let prepared = try await stageLocalSave(next, in: localSave)
            guard canCommitLocalSave(from: revision), localBattleSteps.isEmpty else { return .notAttempted }
            try prepared.commit()
            publishLocalChange(next, events: events)
            onSaved()
            return .saved
        } catch {
            guard canCommitLocalSave(from: revision) else { return .notAttempted }
            reportLocalSaveFailure(error)
            return .failed
        }
    }

    func stageLocalSave(_ snapshot: TrainerGame, in store: LocalGameSaveStore) async throws -> LocalGameSaveStore.PreparedSave {
        let prepare = prepareLocalSave
        // The agent poll runs at a lower priority; the saves it starts do not.
        return try await Task.detached(priority: max(Task.currentPriority, .userInitiated)) { try prepare(snapshot, store) }.value
    }

    func canCommitLocalSave(from revision: UInt64) -> Bool {
        revision == gameRevision && !localSaveBlocked && !Task.isCancelled
    }

    private func prepareEvents(next: inout TrainerGame, command: String?, steps: [LocalBattleStep]) -> [AnalyticsEvent] {
        var events = AnalyticsTransition.prepare(previous: game, next: &next, command: command, steps: steps)
        if tracksTokenGrowth {
            events += Self.tokenGrowthEvolutionEvents(previous: game, next: &next, command: command, now: Date())
        }
        return events
    }

    private func publishLocalChange(_ next: TrainerGame, events: [AnalyticsEvent]) {
        let previousClears = game.defeatedSpecialTrainers, previousBadges = game.earnedGymBadges.map(\.badge.rawValue)
        recordSaveResult(nil)
        connectionIssue = nil
        game = next
        observeGrowthNotifications(next)
        events.forEach(analytics.record)
        observeFirstActivity(events: events, game: next)
        if previousClears != next.defeatedSpecialTrainers || previousBadges != next.earnedGymBadges.map(\.badge.rawValue) {
            recordClears(previousClears: previousClears, previousBadges: previousBadges)
        }
    }

    private func reportLocalSaveFailure(_ error: Error) {
        recordSaveResult(error)
        connectionIssue = L10n.t("모험을 저장하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인해 주세요. 변경은 적용하지 않았습니다.")
    }

    /// Failures are reported at once; successes are batched hourly so background saves do not flood analytics.
    func recordSaveResult(_ error: Error?) {
        if let error {
            analytics.record(AnalyticsEvent(name: "save_result",
                properties: ["result": .string(Self.saveFailureCode(error)), "count": .int(1)]))
            return
        }
        successfulSavesSinceReport += 1
        guard Date().timeIntervalSince(lastSaveReport) >= Self.saveReportInterval else { return }
        analytics.record(AnalyticsEvent(name: "save_result",
            properties: ["result": .string("ok"), "count": .int(successfulSavesSinceReport)]))
        successfulSavesSinceReport = 0
        lastSaveReport = Date()
    }

    static func saveFailureCode(_ error: Error) -> String {
        switch error {
        case LocalGameSaveStore.Failure.unsupportedVersion, LocalGameSaveStore.Failure.unknownSaveKey: return "unsupportedVersion"
        case is LocalGameSaveStore.Failure, is EncodingError: return "encodeFailed"
        default: return "writeFailed"
        }
    }

    func retryLocalSave() {
        guard isLocalOnly, !gameCommandInFlight, let localSave else { return }
        do {
            if localSaveBlocked {
                guard let loaded = try localSave.load() else {
                    connectionIssue = L10n.t("저장본을 찾지 못했습니다. 저장 폴더를 확인한 뒤 다시 시도해 주세요.")
                    return
                }
                var resumed = loaded.snapshot.game
                resumed.performLocalCommand(.refreshLearning)
                var steps: [LocalBattleStep] = []
                resumed.performLocalCommand(.resumeFainted, onStep: { steps.append($0) })
                resumed.performLocalCommand(.resumeEntry, onStep: { steps.append($0) })
                try localSave.save(resumed)
                game = resumed
                localBattleSteps = steps
                localSaveBlocked = false
                savedAdventureUnreadable = false
            } else {
                try localSave.save(game)
            }
            connectionIssue = nil
            accountMessage = L10n.t("모험을 안전하게 저장했습니다.")
        } catch {
            connectionIssue = L10n.t("저장 상태를 확인하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인한 뒤 다시 시도해 주세요.")
        }
    }

    func exportLocalSave() {
        guard isLocalOnly, !localSaveBlocked, let localSave else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "PokeAIlday-local-backup.pokeaildaysave"
        panel.beginAboveGamePanel { [weak self] url in self?.writeBackup(to: url) }
    }

    private func writeBackup(to url: URL) {
        guard isLocalOnly, !localSaveBlocked, let localSave else { return }
        do {
            try localSave.encode(game).write(to: url, options: .atomic)
            accountMessage = L10n.t("백업을 내보냈습니다.")
        } catch { accountMessage = L10n.t("백업을 내보내지 못했습니다. 저장 위치를 확인해 주세요.") }
    }

    func importLocalSave() {
        guard isLocalOnly, let localSave, game.battle == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.beginAboveGamePanel { [weak self] url in self?.restoreBackup(from: url) }
    }

    private func restoreBackup(from url: URL) {
        // Checked again: the panel no longer blocks play, so a battle may have started meanwhile.
        guard isLocalOnly, let localSave, game.battle == nil else { return }
        do {
            let restored = try localSave.decodeBackup(at: url).game
            let baseline = reader.readAgentActivity().confirmedTokens
            try localSave.restore(restored)
            appliedAgentTokens = baseline
            desktopEncounterActivity.reset()
            desktopEncounterSeconds = 0
            localSaveBlocked = false
            connectionIssue = nil
            game = restored
            dismissFirstPokemonGuide()
            accountMessage = L10n.t("백업을 복원했습니다.")
        } catch { accountMessage = L10n.t("호환되는 로컬 백업이 아닙니다. 현재 모험은 그대로 유지했습니다.") }
    }

    func setAppUpdateBlocked(_ blocked: Bool) { appUpdateBlocked = blocked }

    struct LegacySaveMigrationMarker { let key: String; let allowsLegacyPlaintext: Bool; let created: Bool }

    /// Keychain add-only claim: no read prompt after ad-hoc re-signing. A Keychain failure keeps migration open
    /// rather than locking a real legacy player out of their adventure.
    static func claimLegacySaveMigration(profileDirectory: String) -> LegacySaveMigrationMarker {
        let key = "local-save-sealed-v1.\(profileDirectory)"
        guard let created = try? Keychain.addIfAbsent("1", key: key) else {
            return LegacySaveMigrationMarker(key: key, allowsLegacyPlaintext: true, created: false)
        }
        return LegacySaveMigrationMarker(key: key, allowsLegacyPlaintext: created, created: created)
    }

    var hasPendingLocalSave: Bool {
        pendingActivityAndBattleSaves > 0 || encounterDisplaySave != nil || (isLocalOnly && gameCommandInFlight)
    }

    func prepareForAppUpdate() async throws {
        preparingAppUpdate = true
        confirmedAgentActive = false
        desktopAppActive = false
        publishPetActivity()
        desktopEncounterActivity.reset()
        desktopEncounterSeconds = 0
        onlineSession?.stop()
        tokenScan.cancel()
        let deadline = Date().addingTimeInterval(10)
        while hasPendingLocalSave || gameCommandInFlight || onlineSession?.isBusy == true {
            guard Date() < deadline else { throw AppUpdateFailure.localSaveFailed }
            try await Task.sleep(for: .milliseconds(50))
        }
        agentActivityTask?.cancel(); agentActivityTask = nil
        if let onlineSession { try onlineSession.checkpointForAppUpdate(); return }
        // A save that never opened this launch leaves nothing in memory to keep, and its files were not touched.
        // The update must still go through: it may be the version that can read them again.
        if localSaveBlocked, game.pokemon.isEmpty { return }
        guard !localSaveBlocked, let localSave else { throw AppUpdateFailure.localSaveFailed }
        try localSave.save(game)
    }

    func resumeAfterFailedAppUpdate() {
        preparingAppUpdate = false
        start()
    }
}
