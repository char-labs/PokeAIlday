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
        // With the panel hidden, what the other trainer did arrives as a notification that opens the trade screen.
        center.onAttention = { [weak self] peer, text in
            guard let self else { return }
            let previous = self.notificationTask
            self.notificationTask = Task { [weak self] in
                await previous?.value
                await self?.gameNotifications.trade(peer: peer.id, title: L10n.t("교환"), body: text, accountId: Self.localOwner)
            }
        }
        return center
    }
}
