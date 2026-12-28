import AppKit
import Foundation
import GameNotifications
import os
import PetDomain
import PetPresentation

extension TokenUsageStore {
    func showTokenLevelUpNotification(for pokemon: GamePokemon) {
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            await self?.gameNotifications.tokenLevelUp(pokemon, accountId: Self.localOwner)
        }
    }

    func showEncounterNotification(id: UUID) {
        if let onlineSession { onlineSession.showEncounterNotification(id: id); return }
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            await self?.gameNotifications.encounter(id: id, accountId: Self.localOwner,
                                                    trainerName: self?.game.pendingEncounter?.trainer?.trainerClass?.name)
        }
    }

    /// Growth the queued battle dialogue has not reached: an evolution while its Pokémon still has level-up pages
    /// (the desktop pet's evolution bubble waits the same way), a move until its "wants to learn" page is first.
    static func heldGrowth(in steps: [LocalBattleStep]) -> Set<String> {
        var held = Set(steps.compactMap { $0.experienceRecipient.map { growthKey(.evolution, $0.id, nil) } })
        for step in steps.dropFirst() {
            if let id = step.experienceRecipient?.id, let move = step.learningMove { held.insert(growthKey(.learning, id, move)) }
        }
        return held
    }

    static func growthKey(_ kind: GameNotificationRoute.Kind, _ id: UUID, _ move: GameMove?) -> String {
        "\(kind)-\(id)-\(move?.moveId.map(String.init) ?? move?.name ?? "")"
    }

    func observeGrowthNotifications(_ state: TrainerGame) {
        if let onlineSession { onlineSession.observeGrowthNotifications(state); return }
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            await self?.gameNotifications.observe(game: state, accountId: Self.localOwner)
        }
    }

    func consumeNotificationRoute() { notificationRoute = nil }

    /// The one "new version" notice; a newer build replaces it (spec 2026-12-18-update-available-notification).
    static let appUpdateNoticeID = "app-update"

    /// Sends only when notifications are already allowed: this notice never asks for permission.
    func announceAppUpdate(_ policy: AppUpdatePolicy) async -> Bool {
        guard let release = policy.targetRelease, await notificationTransport.permission() == .allowed else { return false }
        let body = policy.isRequired
            ? L10n.t("계속 모험하려면 PokeAIlday {version} 업데이트가 필요해요.", ["version": release.version])
            : L10n.t("PokeAIlday {version} 업데이트를 받을 수 있어요. 눌러서 설치해 주세요.", ["version": release.version])
        do {
            try await notificationTransport.deliver(GameNotice(id: Self.appUpdateNoticeID, title: L10n.t("새 버전이 나왔어요"), body: body))
            return true
        } catch {
            Logger(subsystem: "com.pokeailday.macos", category: "AppUpdate").error("app update notice failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Spec 2026-12-21-first-activity-guide-and-quit-analytics: one-time notices after the starter until the first
    /// activity growth. The system delivers them even while the app is closed.
    static let firstActivityNotices: [(id: String, after: TimeInterval, code: String)] = [
        ("first-activity-30m", 30 * 60, "30m"), ("first-activity-1d", 24 * 3600, "1d"),
    ]
    private static let firstActivityPendingKey = "first-activity-notices-pending"

    func observeFirstActivity(events: [AnalyticsEvent], game next: TrainerGame) {
        if events.contains(where: { $0.name == "starter_selected" }), let starter = next.pokemon.first {
            scheduleFirstActivityNotices(for: starter)
        } else if defaults.bool(forKey: Self.firstActivityPendingKey),
                  events.contains(where: { $0.name == "growth_applied" && $0.properties["source"] == .string("activity") }) {
            defaults.removeObject(forKey: Self.firstActivityPendingKey)
            notificationTransport.remove(ids: Self.firstActivityNotices.map(\.id))
        }
    }

    /// Only when notifications are already allowed: this guide never asks for permission.
    private func scheduleFirstActivityNotices(for starter: GamePokemon) {
        let title = L10n.t("아직 AI 코딩 도구 작업이 보이지 않아요")
        let body = L10n.t("Claude Code, Codex, Cursor 같은 AI 코딩 도구로 작업하면 {name|이/가} 경험치를 얻어요. Claude·ChatGPT 앱을 써도 자라요.",
                          ["name": PokemonDisplayName.name(of: starter)])
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, await self.notificationTransport.permission() == .allowed else { return }
            self.defaults.set(true, forKey: Self.firstActivityPendingKey)
            for notice in Self.firstActivityNotices {
                do {
                    try await self.notificationTransport.deliver(GameNotice(id: notice.id, title: title, body: body, after: notice.after))
                } catch {
                    Logger(subsystem: "com.pokeailday.macos", category: "Notifications").error("first activity notice failed: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    /// Returns false for any other notice.
    func openFirstActivityNotice(id: String) -> Bool {
        guard let notice = Self.firstActivityNotices.first(where: { $0.id == id }) else { return false }
        analytics.record(AnalyticsEvent(name: "activity_guide_opened", properties: ["notice": .string(notice.code)]))
        NotificationCenter.default.post(name: PetMenuCommand.openPanelNotification, object: nil)
        return true
    }

    func refreshNotificationPermission(request: Bool = false) async {
        await gameNotifications.refreshPermission(requestIfNeeded: request)
        if isLocalOnly { queueRematchNotifications() }
        switch gameNotifications.permission {
        case .allowed: notificationStatus = gameNotifications.error ?? L10n.t("알림이 켜져 있습니다")
        case .denied: notificationStatus = L10n.t("알림이 꺼져 있습니다. 시스템 설정에서 허용해 주세요.")
        case .notDetermined: notificationStatus = gameNotifications.error ?? L10n.t("알림을 허용하면 모험 소식을 받을 수 있어요.")
        }
    }

    /// Use the current committed save when this reaches the queue (including after backup import).
    func queueRematchNotifications() {
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.isLocalOnly else { return }
            let complete = await self.gameNotifications.scheduleRematches(
                unlocked: self.game.rematchUnlocked && !self.localSaveBlocked,
                johtoUnlocked: self.game.johtoRematchUnlocked() && !self.localSaveBlocked, accountId: Self.localOwner)
            self.rematchRetryTask?.cancel()
            self.rematchRetryTask = nil
            if !complete {
                self.rematchRetryTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(60))
                    if !Task.isCancelled { self?.queueRematchNotifications() }
                }
            }
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    func openGameNotification(_ route: GameNotificationRoute) async {
        if let onlineSession { await onlineSession.openGameNotification(route); return }
        guard route.accountId == Self.localOwner, route.kind != .invitation, !preparingAppUpdate else { return }
        if !route.isNearbyRequest {
            if route.kind == .trade, tradeCenter?.session?.id != route.targetId { return }
            if route.kind == .linkBattle, linkBattleCenter?.session?.id != route.targetId { return }
        }
        notificationRoute = route
    }
}
