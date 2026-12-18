import GameNotifications
import LocalTrade
import PetDomain
import PetPresentation

extension TokenUsageStore {
    /// Nearby trade for the local adventure: Bonjour link, this store's game, and changes that count only once saved.
    func makeTradeCenter() -> TradeCenter {
        let center = TradeCenter(link: BonjourTradeLink(), game: { [unowned self] in self.game }, apply: { [unowned self] command, change in
            guard self.isLocalOnly else { return false }
            let result = self.changeLocal(change, command: command)
            return result == .saved || result == .unchanged
        })
        // Bind the notification to this session so a stale click cannot open a new trade screen.
        center.onInvitationEnd = { [weak self] id in
            guard let self else { return }
            let previous = self.notificationTask
            self.notificationTask = Task { [weak self] in
                await previous?.value
                self?.gameNotifications.endInvitation(id, kind: .trade)
            }
        }
        center.onAttention = { [weak self, weak center] _, text in
            guard let self, let sessionID = center?.session?.id else { return }
            let invitation = center?.session?.phase == .incoming
            let previous = self.notificationTask
            self.notificationTask = Task { [weak self, weak center] in
                await previous?.value
                guard center?.session?.id == sessionID, !invitation || center?.session?.phase == .incoming else { return }
                await self?.gameNotifications.trade(session: sessionID, title: L10n.t("교환"), body: text, accountId: Self.localOwner, kind: .trade, invitation: invitation)
            }
        }
        return center
    }
}
