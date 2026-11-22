import AppKit
import Foundation
import GameNotifications
import PetDomain
import PetPresentation

extension TokenUsageStore {
    func showEncounterNotification(id: UUID) {
        if let onlineSession { onlineSession.showEncounterNotification(id: id); return }
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            await self?.gameNotifications.encounter(id: id, accountId: Self.localOwner)
        }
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

    func refreshNotificationPermission(request: Bool = false) async {
        await gameNotifications.refreshPermission(requestIfNeeded: request)
        switch gameNotifications.permission {
        case .allowed: notificationStatus = gameNotifications.error ?? L10n.t("알림이 켜져 있습니다")
        case .denied: notificationStatus = L10n.t("알림이 꺼져 있습니다. 시스템 설정에서 허용해 주세요.")
        case .notDetermined: notificationStatus = gameNotifications.error ?? L10n.t("알림을 허용하면 모험 소식을 받을 수 있어요.")
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    func openGameNotification(_ route: GameNotificationRoute) async {
        if let onlineSession { await onlineSession.openGameNotification(route); return }
        guard route.accountId == Self.localOwner, route.kind != .invitation, !preparingAppUpdate else { return }
        notificationRoute = route
    }
}
