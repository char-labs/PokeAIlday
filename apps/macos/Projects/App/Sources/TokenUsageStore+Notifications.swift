import AppKit
import Foundation
import GameNotifications
import PetDomain
import PetPresentation

extension TokenUsageStore {
    func showEncounterNotification(id: UUID) {
        let owner: UUID
        if isLocalOnly { owner = Self.localOwner }
        else {
            guard let account = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
            owner = account
        }
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.isLocalOnly || (self.syncClient.isSignedIn && self.syncClient.accountIdentifier == owner) else { return }
            await self.gameNotifications.encounter(id: id, accountId: owner)
        }
    }

    func observeGrowthNotifications(_ state: TrainerGame) {
        if isLocalOnly {
            let previous = notificationTask
            notificationTask = Task { [weak self] in
                await previous?.value
                await self?.gameNotifications.observe(game: state, accountId: Self.localOwner)
            }
            return
        }
        guard let owner = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
        // Preserve state order across suspension without blocking game synchronization.
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.syncClient.accountIdentifier == owner, self.syncClient.isSignedIn else { return }
            await self.gameNotifications.observe(game: state, accountId: owner)
        }
    }

    func consumeNotificationRoute() { notificationRoute = nil }

    func refreshNotificationPermission(request: Bool = false) async {
        await gameNotifications.refreshPermission(requestIfNeeded: request)
        switch gameNotifications.permission {
        case .allowed: notificationStatus = gameNotifications.error ?? L10n.t("알림이 켜져 있습니다")
        case .denied: notificationStatus = L10n.t("알림이 꺼져 있습니다. 시스템 설정에서 허용해 주세요.")
        case .notDetermined: notificationStatus = L10n.t("알림을 허용하면 모험 소식을 받을 수 있어요.")
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    func openGameNotification(_ route: GameNotificationRoute) async {
        if isLocalOnly {
            guard route.accountId == Self.localOwner, route.kind != .invitation, !preparingAppUpdate else { return }
            notificationRoute = route
            return
        }
        guard !preparingAppUpdate, syncClient.isSignedIn, syncClient.accountIdentifier == route.accountId else { return }
        let openID = UUID(); notificationOpenID = openID
        notificationMessage = L10n.t("최신 모험 소식을 확인하고 있어요.")
        // Never let a delayed request from another account overwrite this account's save.
        do {
            if route.kind == .invitation {
                let inbox = try await syncClient.fetchBattleInvitations()
                guard notificationOpenID == openID, syncClient.accountIdentifier == route.accountId, inbox.userId == route.accountId else { return }
                battleInvitations = inbox.invitations; invitationOwnerID = inbox.userId
            } else {
                guard !gameCommandInFlight, !accountOperationInFlight, !syncClient.hasPendingGameCommand else {
                    notificationMessage = L10n.t("진행 중인 작업이 끝난 뒤 알림을 다시 열어 주세요."); return
                }
                if let state = try await syncClient.pollGameSave() {
                    guard notificationOpenID == openID, !preparingAppUpdate, syncClient.accountIdentifier == route.accountId, !gameCommandInFlight, !accountOperationInFlight else { return }
                    try adoptSharedState(state)
                }
            }
            guard notificationOpenID == openID, !preparingAppUpdate, syncClient.accountIdentifier == route.accountId else { return }
            notificationRoute = GameNotificationRoute(id: UUID().uuidString, kind: route.kind, accountId: route.accountId, targetId: route.targetId)
            notificationMessage = nil
        } catch {
            guard notificationOpenID == openID, syncClient.accountIdentifier == route.accountId else { return }
            notificationMessage = L10n.t("최신 상태를 확인하지 못했습니다. 연결 후 다시 열어 주세요.")
        }
    }
}
