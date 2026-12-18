import AppKit
import CoreGraphics
import Darwin
import Foundation
import PetDomain
import PetPresentation
import TokenUsageTracking

extension TokenUsageStore {
    var encounterDisplayProgress: Double {
        game.encounterProgress(observedDesktopSeconds: desktopEncounterSeconds, now: encounterClock)
    }

    /// Advances the cooldown part of the gauge and creates the encounter as soon as the shown progress reaches 100%.
    func advanceEncounterCooldown(now: Date) async {
        if let end = game.lastResolvedAt?.addingTimeInterval(TrainerGame.localEncounterCooldown), encounterClock < end {
            encounterClock = now
        }
        guard game.pendingEncounter == nil, game.encounterProgress >= 1, encounterDisplayProgress >= 1,
              !gameCommandInFlight, now >= nextAgentSaveRetry else { return }
        let result = await changeLocalInBackground({ _ = $0.createEncounterIfReady(now: now) }, onSaved: {
            if let id = game.pendingEncounter?.pokemon.id { showEncounterNotification(id: id) }
        })
        if result == .failed { nextAgentSaveRetry = now.addingTimeInterval(2) }
    }

    func applyAgentActivity(_ activity: AgentActivityObservation, now: Date = Date()) async {
        guard !Task.isCancelled, !preparingAppUpdate else { return }
        confirmedAgentActive = activity.isActive
        defer { publishPetActivity() }
        if isLocalOnly {
            if activity.confirmedTokens > appliedAgentTokens {
                desktopEncounterActivity.pauseAccrualForCLI(now: now)
                desktopEncounterSeconds = 0
            }
            if now >= nextDesktopEncounterObservation {
                nextDesktopEncounterObservation = now.addingTimeInterval(2)
                let sample = readDesktopSample()
                // Recover missed lock notifications and fast user switches without another timer.
                setNearbyVisible(sample.nearbyVisible ?? sample.sessionActive)
                await observeDesktopEncounterActivity(bundleID: sample.bundleID, idleSeconds: sample.idleSeconds,
                    sessionActive: sample.sessionActive, claudeComputerUseActive: sample.claudeComputerUseActive, now: now)
            }
            await advanceEncounterCooldown(now: now)
        }
        guard isLocalOnly, !gameCommandInFlight, now >= nextAgentSaveRetry else { return }
        let hasNewTokens = game.activeID != nil && activity.confirmedTokens > appliedAgentTokens
        let tracksGrowth = tracksTokenGrowth
        let hasGrowthToFlush = tracksGrowth &&
            (game.hasCompletedDailyTokenGrowth(at: now) || game.hasCompletedTokenGrowthWindows(at: now))
        guard hasNewTokens || hasGrowthToFlush else { return }
        let previousLead = game.active
        let previousEncounter = game.pendingEncounter?.pokemon.id
        var completedGrowth: DailyTokenGrowth?
        var completedWindows: [TokenGrowthWindow] = []
        let result = await changeLocalInBackground({ next in
            if hasGrowthToFlush {
                completedGrowth = next.takeCompletedDailyTokenGrowth(at: now)
                completedWindows = next.takeCompletedTokenGrowthWindows(at: now)
            }
            guard hasNewTokens else { return }
            let recipient = tracksGrowth ? next.active : nil
            let delta = activity.confirmedTokens - appliedAgentTokens
            let baseline = max(0, next.processedTokens)
            if next.processedTokens < 0 { next.establishTokenBaseline(baseline, resetsGrowth: false) }
            _ = next.applyTokens(baseline + min(delta, Int.max - baseline), now: now)
            if let recipient {
                next.recordTokenGrowth(for: recipient, tokens: next.processedTokens - baseline, at: now)
            }
        }, onSaved: {
            if hasNewTokens {
                appliedAgentTokens = activity.confirmedTokens
                if let previousLead, let lead = game.active, lead.id == previousLead.id,
                   lead.progression.profile.level > previousLead.progression.profile.level,
                   lead.learning?.pending.isEmpty != false {
                    showTokenLevelUpNotification(for: lead)
                }
            }
            if let completedGrowth { recordDailyTokenGrowth(completedGrowth) }
            completedWindows.map(Self.tokenGrowthWindowEvent).forEach(analytics.record)
            if let id = game.pendingEncounter?.pokemon.id, id != previousEncounter { showEncounterNotification(id: id) }
        })
        if hasNewTokens, result == .unchanged { appliedAgentTokens = activity.confirmedTokens }
        if result == .failed { nextAgentSaveRetry = now.addingTimeInterval(2) }
    }

    static func canAdvertiseNearby() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?[kCGSessionOnConsoleKey as String] as? Bool == true
            && session?["CGSSessionScreenIsLocked"] as? Bool != true
    }

    static func systemDesktopSample() -> DesktopSample {
        let visible = canAdvertiseNearby()
        let active = visible && CGDisplayIsAsleep(CGMainDisplayID()) == 0
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        return DesktopSample(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            idleSeconds: idle, sessionActive: active, claudeComputerUseActive: active && hasClaudeComputerUseHelper(),
            nearbyVisible: visible)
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
                                         cliObserved: Bool = false, claudeComputerUseActive: Bool = false, now: Date) async {
        let canObserveDesktop = isLocalOnly && game.activeID != nil && !preparingAppUpdate && !appUpdateBlocked
        let claudeDesktopInUse = bundleID == "com.anthropic.claudefordesktop"
            && DesktopActivityTracker.isActive(bundleID: bundleID, idleSeconds: idleSeconds, sessionActive: sessionActive)
        desktopAppActive = canObserveDesktop && sessionActive && (claudeComputerUseActive || claudeDesktopInUse)
        publishPetActivity()
        let eligible = canObserveDesktop && game.pendingEncounter == nil && game.battle == nil
            && game.pendingCapturedPokemon == nil && localBattleSteps.isEmpty && !localSaveBlocked
        desktopEncounterActivity.observe(bundleID: bundleID, idleSeconds: idleSeconds, sessionActive: sessionActive && eligible,
                                         cliObserved: cliObserved, now: now)
        guard eligible, !cliObserved else { desktopEncounterSeconds = 0; return }
        desktopEncounterSeconds = min(30, desktopEncounterSeconds + desktopEncounterActivity.consumeSeconds())
        guard desktopEncounterSeconds > 0, !gameCommandInFlight, now >= nextAgentSaveRetry else { return }
        let reachesThreshold = game.encounterProgress < 1 && encounterDisplayProgress >= 1
        guard desktopEncounterSeconds >= 10 || !desktopEncounterActivity.isActive || reachesThreshold else { return }
        let seconds = desktopEncounterSeconds
        let result = await changeLocalInBackground({ $0.applyDesktopEncounterActivity(seconds: seconds, now: now) }, onSaved: {
            desktopEncounterSeconds = 0
            if let id = game.pendingEncounter?.pokemon.id { showEncounterNotification(id: id) }
        })
        if result == .unchanged { desktopEncounterSeconds = 0 }
        if result == .failed { nextAgentSaveRetry = now.addingTimeInterval(2) }
    }

    func publishPetActivity() {
        let active = confirmedAgentActive || desktopAppActive
        if active != isAgentActive { isAgentActive = active }
    }
}
