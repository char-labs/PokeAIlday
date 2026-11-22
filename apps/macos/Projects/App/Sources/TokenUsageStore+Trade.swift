import LocalTrade
import PetDomain
import PetPresentation

extension TokenUsageStore {
    /// Nearby trade for the local adventure: Bonjour link, this store's game, and a swap that is saved before it counts.
    func makeTradeCenter() -> TradeCenter {
        TradeCenter(link: BonjourTradeLink(), game: { [unowned self] in self.game }, commit: { [unowned self] id, received in
            guard self.isLocalOnly else { return .busy }
            var rejection: TradeRejection?
            let result = self.changeLocal({ rejection = $0.trade(giving: id, receiving: received) }, command: "trade")
            if let rejection { return rejection }
            return result == .saved ? nil : .busy
        })
    }
}
