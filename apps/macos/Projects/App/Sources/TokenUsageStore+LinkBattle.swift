import Foundation
import GameNotifications
import LocalTrade
import PetDomain
import PetPresentation

extension TokenUsageStore {
    /// Nearby battle for the local adventure: its own Bonjour service carrying this app's version and build,
    /// this store's game, and changes that count only once saved.
    func makeLinkBattleCenter() -> LinkBattleCenter {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "0") (\(info?["CFBundleVersion"] as? String ?? "0"))"
        let link = BonjourLink<BattleLinkMessage>(serviceType: BonjourLink<BattleLinkMessage>.battleServiceType, appVersion: version)
        let center = LinkBattleCenter(link: link, appVersion: version, game: { [unowned self] in self.game }, apply: { [unowned self] command, change in
            guard self.isLocalOnly else { return false }
            let result = self.changeLocal(change, command: command)
            return result == .saved || result == .unchanged
        })
        // With the panel hidden, what the other trainer did arrives as a notification that opens the battle screen.
        center.onAttention = { [weak self] peer, text in
            guard let self else { return }
            let previous = self.notificationTask
            self.notificationTask = Task { [weak self] in
                await previous?.value
                await self?.gameNotifications.trade(peer: peer.id, title: L10n.t("대전"), body: text, accountId: Self.localOwner, kind: .linkBattle)
            }
        }
        return center
    }
}
