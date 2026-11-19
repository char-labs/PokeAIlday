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
        let events = AnalyticsTransition.prepare(previous: game, next: &next, command: command, steps: steps())
        do {
            try localSave.save(next)
            recordSaveResult(nil)
            connectionIssue = nil
            game = next
            observeGrowthNotifications(next)
            events.forEach(analytics.record)
            return .saved
        } catch {
            recordSaveResult(error)
            connectionIssue = L10n.t("모험을 저장하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인해 주세요. 변경은 적용하지 않았습니다.")
            return .failed
        }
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
                resumed.performLocalCommand("refreshLearning")
                var steps: [LocalBattleStep] = []
                resumed.performLocalCommand("resumeFainted", onStep: { steps.append($0) })
                resumed.performLocalCommand("resumeEntry", onStep: { steps.append($0) })
                try localSave.save(resumed)
                game = resumed
                localBattleSteps = steps
                localSaveBlocked = false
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
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try localSave.encode(game).write(to: url, options: .atomic)
            accountMessage = L10n.t("백업을 내보냈습니다.")
        } catch { accountMessage = L10n.t("백업을 내보내지 못했습니다. 저장 위치를 확인해 주세요.") }
    }

    func importLocalSave() {
        guard isLocalOnly, let localSave, game.battle == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let restored = try localSave.decodeBackup(Data(contentsOf: url)).game
            let baseline = reader.readAgentActivity().confirmedTokens
            try localSave.restore(restored)
            appliedAgentTokens = baseline
            desktopEncounterActivity.reset()
            desktopEncounterSeconds = 0
            localSaveBlocked = false
            connectionIssue = nil
            game = restored
            hasEstablishedTokenBaseline = true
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

    func prepareForAppUpdate() async throws {
        preparingAppUpdate = true
        confirmedAgentActive = false
        desktopAppActive = false
        publishPetActivity()
        desktopEncounterActivity.reset()
        desktopEncounterSeconds = 0
        agentActivityTask?.cancel(); agentActivityTask = nil
        refreshTask?.cancel(); refreshTask = nil
        tokenScan.cancel()
        let deadline = Date().addingTimeInterval(10)
        while gameCommandInFlight || activitySyncInFlight || accountOperationInFlight || invitationBusy {
            guard Date() < deadline else { throw AppUpdateFailure.localSaveFailed }
            try await Task.sleep(for: .milliseconds(50))
        }
        if isLocalOnly {
            guard !localSaveBlocked, let localSave else { throw AppUpdateFailure.localSaveFailed }
            try localSave.save(game)
            return
        }
        guard !activityQueueFailure, let activityOutbox else { throw AppUpdateFailure.localSaveFailed }
        try activityOutbox.checkpoint()
        let data = try JSONEncoder().encode(sharedAuthoritativeGame ?? game)
        defaults.set(data, forKey: Self.gameKey)
        guard defaults.synchronize() else { throw AppUpdateFailure.localSaveFailed }
    }

    func resumeAfterFailedAppUpdate() {
        preparingAppUpdate = false
        start()
    }

    func save() {
        guard !isLocalOnly else { return }
        guard let data = persistLocally(), !game.pokemon.isEmpty else { return }
        Task {
            guard !appUpdateBlocked, !preparingAppUpdate, game.activitySyncVersion != 1, syncClient.isSignedIn, !accountOperationInFlight, !gameCommandInFlight, !syncClient.hasPendingGameCommand else { return }
            await syncClient.sync(state: data)
            refreshSyncPresentation()
        }
    }

    @discardableResult
    func persistLocally() -> Data? {
        guard let data = try? JSONEncoder().encode(sharedAuthoritativeGame ?? game) else { return nil }
        defaults.set(data, forKey: Self.gameKey)
        return data
    }
}
