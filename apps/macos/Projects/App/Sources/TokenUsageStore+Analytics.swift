import Foundation
import PetDomain
import PetPresentation

extension TokenUsageStore {
    func recordAppEvent(_ event: AnalyticsEvent) { analytics.record(event) }

    func recordCrashDiagnostics(_ events: [AnalyticsEvent]) {
        guard !events.isEmpty else { return }
        events.forEach(analytics.record)
        analytics.flush {}
    }

    /// Waits until the analytics queue has stored what was recorded, or `timeout` passes, so a quit keeps `app_quit`.
    func flushAnalytics(timeout: Duration) async {
        let flushed = FlushSignal()
        analytics.flush { Task { @MainActor in flushed.done = true } }
        let deadline = ContinuousClock.now + timeout
        while !flushed.done, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Spec 2026-12-21-first-activity-guide-and-quit-analytics: whether this Mac has Claude Code or Codex records.
    /// Yes or no only; no path leaves the app.
    static func agentFolderProperties(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                      defaults: UserDefaults = .standard) -> [String: AnalyticsEvent.Value] {
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home.appending(path: path).path) }
        // `AgentHomeDiscovery` keeps the homes it found on running agents under this key.
        let discovered = defaults.dictionary(forKey: "agentHomeFolders") as? [String: [String]] ?? [:]
        return [
            "claudeCodeFound": .bool(exists(".claude/projects") || !(discovered["claude"] ?? []).isEmpty),
            "codexFound": .bool(exists(".codex/sessions") || exists("Library/Application Support/orca/codex-runtime-home/home/sessions")
                || !(discovered["codex"] ?? []).isEmpty),
        ]
    }

    func recordDailyTokenGrowth(_ day: DailyTokenGrowth) {
        let label = day.dayLabel
        for entry in day.entries {
            analytics.record(AnalyticsEvent(name: "token_growth_daily", properties: [
                "growthDay": .string(label), "speciesId": .int(entry.speciesID), "startingLevel": .int(entry.startingLevel),
                "tokenUsageBucket": .string(entry.tokenUsageBucket), "xpGained": .int(entry.xpGained),
            ], eventID: entry.eventID, occurredAt: day.occurredAt))
        }
    }

    static func tokenGrowthWindowEvent(_ window: TokenGrowthWindow) -> AnalyticsEvent {
        AnalyticsEvent(name: "token_growth_window", properties: [
            "growthWindowId": .string(window.id.uuidString), "speciesId": .int(window.speciesID),
            "startingLevel": .int(window.startingLevel), "durationBucket": .string(window.elapsedBucket),
            "tokenUsageBucket": .string(window.tokenUsageBucket), "xpGained": .int(window.xpGained),
            "unlockedEvolution": .bool(window.unlockedEvolution),
        ], eventID: window.id, occurredAt: window.lastAppliedAt)
    }

    static func tokenGrowthEvolutionEvents(previous: TrainerGame, next: inout TrainerGame, command: String?,
                                           now: Date) -> [AnalyticsEvent] {
        var events: [AnalyticsEvent] = []
        for before in previous.pokemon {
            guard let pending = before.progression.pendingEvolution else { continue }
            let after = next.pokemon.first { $0.id == before.id } ?? next.storage.allPokemon.first { $0.id == before.id }
            if command == "acceptEvolution", let profile = after?.progression.profile,
               profile.speciesName == pending.targetSpeciesName, profile.speciesName != before.progression.profile.speciesName,
               let fromSpeciesID = KantoSpecies.species(named: before.progression.profile.speciesName)?.dexNumber,
               let toSpeciesID = KantoSpecies.species(named: profile.speciesName)?.dexNumber {
                let outcome = next.finishTokenGrowthEvolution(for: before.id, from: fromSpeciesID, to: toSpeciesID, at: now)
                if let window = outcome.window { events.append(tokenGrowthWindowEvent(window)) }
                if let link = outcome.link {
                    events.append(AnalyticsEvent(name: "token_growth_evolution", properties: [
                        "growthWindowId": .string(link.windowID.uuidString), "fromSpeciesId": .int(link.fromSpeciesID),
                        "toSpeciesId": .int(link.toSpeciesID), "durationBucket": .string(link.elapsedBucket(at: now)),
                    ], eventID: link.eventID, occurredAt: now))
                }
            } else if command == "cancelEvolution", after?.progression.pendingEvolution != pending {
                next.discardTokenGrowthEvolution(for: before.id)
            } else if after == nil {
                next.discardTokenGrowthEvolution(for: before.id)
            }
        }
        return events
    }

    /// `lounge_setting_changed`: who turns the Lounge off or back on (spec 2026-12-03-lounge-setting).
    func recordLoungeChoice(enabled: Bool) {
        analytics.record(Self.loungeSettingEvent(enabled: enabled))
    }

    static func loungeSettingEvent(enabled: Bool) -> AnalyticsEvent {
        AnalyticsEvent(name: "lounge_setting_changed", properties: ["enabled": .bool(enabled)])
    }

    /// `lounge_entered` and `lounge_facility_used` (spec 2026-12-11-lounge-usage-analytics).
    func recordLoungeVisit() {
        analytics.record(AnalyticsEvent(name: "lounge_entered", properties: [:]))
    }

    func recordLoungeFacility(_ facility: String) {
        analytics.record(AnalyticsEvent(name: "lounge_facility_used", properties: ["facility": .string(facility)]))
    }

    /// `pet_menu_used`: which pet control, and from where (spec 2026-12-17-pet-menu-discoverability).
    func recordPetMenu(item: String, from: String) {
        if item == "quit" { quitReason = "menu" }
        analytics.record(AnalyticsEvent(name: "pet_menu_used", properties: ["item": .string(item), "from": .string(from)]))
    }

    /// `battle_hp_display_mismatch`: numbers and the screen only (spec 2026-12-16-battle-hp-display-mismatch-analytics).
    func recordBattleHPDisplayMismatch(shownHP: Int, startHP: Int, maxHP: Int, shownFrom: String) {
        var properties: [String: AnalyticsEvent.Value] = [
            "shownHP": .int(shownHP), "startHP": .int(startHP), "maxHP": .int(maxHP), "shownFrom": .string(shownFrom),
        ]
        if let battle = game.battle { properties["battleKind"] = .string(AnalyticsTransition.battleKind(battle)) }
        analytics.record(AnalyticsEvent(name: "battle_hp_display_mismatch", properties: properties))
    }

    func recordDisplay(_ display: AnalyticsDisplay) {
        guard isLocalOnly else { return }
        let items = displayTracker.resolve(display, game: game)
        if case .encounter = display, let id = game.pendingEncounter?.analyticsID {
            guard encounterDisplaySave?.id != id, case let .marker(key, event)? = items.first,
                  game.analyticsMilestoneID(key: key) == id else { return }
            recordEncounterDisplay(id: id, key: key, event: event)
            return
        }
        let keys = items.compactMap { item -> String? in if case let .marker(key, _) = item { return key }; return nil }
        let consumed = consumeAnalyticsMarkers(keys)
        for item in items {
            switch item {
            case let .event(event): analytics.record(event)
            case let .marker(key, event): if let id = consumed[key] { analytics.record(event(id)) }
            }
        }
    }

    private func recordEncounterDisplay(id: UUID, key: String, event: @escaping (UUID) -> AnalyticsEvent) {
        let task = Task { @MainActor in
            defer { if encounterDisplaySave?.id == id { encounterDisplaySave = nil } }
            while game.analyticsMilestoneID(key: key) == id, let localSave,
                  !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, !Task.isCancelled {
                let revision = gameRevision
                var next = game
                next.consumeAnalyticsMilestone(key: key)
                do {
                    let prepared = try await stageLocalSave(next, in: localSave)
                    guard canCommitLocalSave(from: revision) else { continue }
                    try prepared.commit()
                    recordSaveResult(nil)
                    game = next
                    analytics.record(event(id))
                    return
                } catch {
                    if revision != gameRevision { continue }
                    recordSaveResult(error)
                    return
                }
            }
        }
        encounterDisplaySave = (id, task)
    }

    /// Removes first-display markers with one save; returns only the markers that were saved as removed.
    private func consumeAnalyticsMarkers(_ keys: [String]) -> [String: UUID] {
        guard !keys.isEmpty, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, let localSave else { return [:] }
        var next = game
        var consumed: [String: UUID] = [:]
        for key in keys { consumed[key] = next.consumeAnalyticsMilestone(key: key) }
        guard !consumed.isEmpty else { return [:] }
        do {
            try localSave.save(next)
            recordSaveResult(nil)
            game = next
            return consumed
        } catch {
            recordSaveResult(error)
            return [:]
        }
    }
}

extension AnalyticsEvent {
    /// Spec 2026-12-17-pet-settings-analytics: the pet settings in use now, registered as Mixpanel super properties
    /// so every event (the SDK's automatic ones too) can be split by size and switch.
    static func petSettings(in defaults: UserDefaults) -> [String: Value] {
        [
            "petScalePercent": .int(Int((PetDisplayPreferences.petScale(in: defaults) * 100).rounded())),
            "petPinned": .bool(PetMenuItem.pin.isOn(in: defaults) ?? true),
            "petMini": .bool(PetMenuItem.mini.isOn(in: defaults) ?? false),
            "petShowsName": .bool(PetMenuItem.name.isOn(in: defaults) ?? true),
            "petShowsExperience": .bool(PetMenuItem.experience.isOn(in: defaults) ?? true),
            // Spec 2026-12-23-github-pet-analytics: who uses the README pet now.
            "githubPetStatus": .string(GitHubPetCoordinator.analyticsStatus(in: defaults)),
        ]
    }
}

@MainActor
private final class FlushSignal { var done = false }
