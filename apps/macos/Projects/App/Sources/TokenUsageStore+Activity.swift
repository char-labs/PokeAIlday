import AppKit
import CoreGraphics
import Darwin
import Foundation
import PetDomain
import PetPresentation
import TokenUsageTracking

extension TokenUsageStore {
    func applyAgentActivity(_ activity: AgentActivityObservation) {
        guard !Task.isCancelled, !preparingAppUpdate else { return }
        confirmedAgentActive = activity.isActive
        defer { publishPetActivity() }
        let now = Date()
        if isLocalOnly {
            if activity.confirmedTokens > appliedAgentTokens {
                desktopEncounterActivity.pauseAccrualForCLI(now: now)
                desktopEncounterSeconds = 0
            }
            if now >= nextDesktopEncounterObservation {
                nextDesktopEncounterObservation = now.addingTimeInterval(2)
                let sample = readDesktopSample()
                observeDesktopEncounterActivity(bundleID: sample.bundleID, idleSeconds: sample.idleSeconds,
                    sessionActive: sample.sessionActive, claudeComputerUseActive: sample.claudeComputerUseActive, now: now)
            }
        }
        guard isLocalOnly, game.activeID != nil, activity.confirmedTokens > appliedAgentTokens,
              now >= nextAgentSaveRetry else { return }
        let delta = activity.confirmedTokens - appliedAgentTokens
        let previousEncounter = game.pendingEncounter?.pokemon.id
        let result = changeLocal { next in
            let baseline = max(0, next.processedTokens)
            if next.processedTokens < 0 { next.establishTokenBaseline(baseline, resetsGrowth: false) }
            _ = next.applyTokens(baseline + min(delta, Int.max - baseline), now: now)
        }
        if result == .saved || result == .unchanged { appliedAgentTokens = activity.confirmedTokens }
        if result == .failed { nextAgentSaveRetry = Date().addingTimeInterval(2) }
        if let id = game.pendingEncounter?.pokemon.id, id != previousEncounter { showEncounterNotification(id: id) }
    }

    static func systemDesktopSample() -> DesktopSample {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let active = session?[kCGSessionOnConsoleKey as String] as? Bool == true
            && session?["CGSSessionScreenIsLocked"] as? Bool != true
            && CGDisplayIsAsleep(CGMainDisplayID()) == 0
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        return DesktopSample(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            idleSeconds: idle, sessionActive: active, claudeComputerUseActive: active && hasClaudeComputerUseHelper())
    }

    private static func hasClaudeComputerUseHelper() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").contains { app in
            guard let bundle = app.bundleURL?.resolvingSymlinksInPath() else { return false }
            let expectedPath = bundle.appendingPathComponent("Contents/Helpers/app-cu-helper").path
            let parent = app.processIdentifier
            let capacity = Int(proc_listchildpids(parent, nil, 0))
            guard capacity > 0 else { return false }
            var children = [pid_t](repeating: 0, count: capacity)
            let count = children.withUnsafeMutableBytes { proc_listchildpids(parent, $0.baseAddress, Int32($0.count)) }
            guard count > 0 else { return false }
            return children.prefix(Int(count)).contains { child in
                guard child > 0 else { return false }
                var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
                let length = path.withUnsafeMutableBytes { proc_pidpath(child, $0.baseAddress, UInt32($0.count)) }
                return length > 0 && String(cString: path) == expectedPath
            }
        }
    }

    func observeDesktopEncounterActivity(bundleID: String?, idleSeconds: TimeInterval, sessionActive: Bool,
                                         cliObserved: Bool = false, claudeComputerUseActive: Bool = false, now: Date) {
        let canObserveDesktop = isLocalOnly && game.activeID != nil && !preparingAppUpdate && !appUpdateBlocked
        desktopAppActive = canObserveDesktop && sessionActive && (
            claudeComputerUseActive || DesktopActivityTracker.isActive(bundleID: bundleID, idleSeconds: idleSeconds, sessionActive: true)
        )
        publishPetActivity()
        let eligible = canObserveDesktop && game.pendingEncounter == nil && game.battle == nil
            && game.pendingCapturedPokemon == nil && localBattleSteps.isEmpty && !localSaveBlocked
        desktopEncounterActivity.observe(bundleID: bundleID, idleSeconds: idleSeconds, sessionActive: sessionActive && eligible,
                                         cliObserved: cliObserved, now: now)
        guard eligible, !cliObserved else { desktopEncounterSeconds = 0; return }
        desktopEncounterSeconds = min(30, desktopEncounterSeconds + desktopEncounterActivity.consumeSeconds())
        guard desktopEncounterSeconds > 0, now >= nextAgentSaveRetry,
              desktopEncounterSeconds >= 10 || !desktopEncounterActivity.isActive else { return }
        let seconds = desktopEncounterSeconds
        let result = changeLocal { $0.applyDesktopEncounterActivity(seconds: seconds, now: now) }
        if result == .saved || result == .unchanged { desktopEncounterSeconds = 0 }
        if result == .failed { nextAgentSaveRetry = now.addingTimeInterval(2) }
        if result == .saved, let id = game.pendingEncounter?.pokemon.id { showEncounterNotification(id: id) }
    }

    func publishPetActivity() {
        let active = confirmedAgentActive || desktopAppActive
        if active != isAgentActive { isAgentActive = active }
    }

    func refresh() {
        guard !isLocalOnly, !preparingAppUpdate, !tokenScan.isRunning else { return }
        let reader = reader
        // A scan spanning an unconfirmed/new epoch can award growth, never a new encounter.
        let observedEpochId = epochBoundaryPending ? nil : confirmedEncounterEpoch
        epochBoundaryPending = false
        tokenScan.request(read: { reader.readObservation() }) { [weak self] observation in
            self?.apply(observation: observation, observedEpochId: observedEpochId)
        }
    }

    private func apply(observation: TokenUsageObservation, observedEpochId: String?) {
        guard !preparingAppUpdate else { return }
        guard !localSaveBlocked, !appUpdateBlocked, localBattleSteps.isEmpty else { return }
        latestActivitySources = observation.activitySources
        if game.activitySyncVersion == 1 {
            if syncClient.isSignedIn, !accountOperationInFlight, !syncClient.hasPendingConflict, let accountId = syncClient.accountIdentifier {
                do {
                    guard let activityOutbox else { activityQueueFailure = true; refreshSyncPresentation(); return }
                    _ = try activityOutbox.observe(accountId: accountId, sources: observation.activitySources, epochId: observedEpochId)
                    activityQueueFailure = false
                    updateActivityPreview(accountId: accountId)
                } catch {
                    activityQueueFailure = true
                    syncStatus = L10n.t("활동을 저장하지 못했습니다. 저장 공간을 확인해 주세요")
                }
            }
            return
        }
        guard !gameCommandInFlight, !accountOperationInFlight else { return }
        if !hasEstablishedTokenBaseline {
            hasEstablishedTokenBaseline = true
            let resetsGrowth = !UserDefaults.standard.bool(forKey: "tokenGrowthPolicyV2")
            game.establishTokenBaseline(observation.snapshot.totalTokens, resetsGrowth: resetsGrowth)
            save()
            UserDefaults.standard.set(true, forKey: "tokenGrowthPolicyV2")
        }

        let previousGame = game
        _ = game.applyTokens(observation.snapshot.totalTokens, createsLocalEncounter: false)
        if game.serverAuthority, isSignedIn, !hasSyncConflict, game.battle == nil,
           game.pokemon.contains(where: { $0.needsLearningRefresh || $0.ability == nil }), Date() >= nextLearningRefresh {
            nextLearningRefresh = Date().addingTimeInterval(30)
            persistLocally()
            performGameCommand("refreshLearning")
            return
        }
        if game != previousGame { save() }
        if let policy = encounterPolicy, isSignedIn, game.encounterXP >= policy.xp, game.pendingEncounter == nil, game.battle == nil,
           game.pendingCapturedPokemon == nil,
           game.lastResolvedAt.map({ Date().timeIntervalSince($0) >= policy.cooldown }) ?? true {
            performGameCommand("encounter")
        }
        if !game.serverAuthority { observeGrowthNotifications(game) }
    }
}
