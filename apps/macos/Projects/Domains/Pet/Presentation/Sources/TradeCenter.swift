import Foundation
import Observation
import PetDomain

/// Runs a nearby trade for the trade screen: who is around, the session with one of them, and the settled swap.
/// The link carries messages; `commit` applies the swap to the save and reports why it could not.
@MainActor
@Observable
public final class TradeCenter {
    public struct Completed: Equatable {
        public let peer: TradeTrainer
        public let given: GamePokemon
        public let received: GamePokemon
    }

    public private(set) var isOpen = false
    public private(set) var peers: [TradeTrainer] = []
    public private(set) var session: TradeSession?
    /// Set once the swap is saved; the screen plays the trade and then calls `finishTrade()`.
    public private(set) var completed: Completed?

    @ObservationIgnored private let link: TradeLink
    @ObservationIgnored private let game: () -> TrainerGame
    @ObservationIgnored private let commit: (UUID, GamePokemon) -> TradeRejection?

    public init(link: TradeLink, game: @escaping () -> TrainerGame, commit: @escaping (UUID, GamePokemon) -> TradeRejection?) {
        self.link = link
        self.game = game
        self.commit = commit
    }

    /// Starts advertising and looking for trainers. Does nothing without a Trainer Card.
    public func open() {
        guard !isOpen, let me = game().tradeTrainer else { return }
        link.onPeers = { [weak self] in self?.peers = $0 }
        link.onMessage = { [weak self] in self?.receive($0) }
        link.onDisconnect = { [weak self] in self?.session?.disconnect() }
        link.start(as: me)
        isOpen = true
    }

    public func close() {
        if let message = session?.cancel() { link.send(message) }
        link.stop()
        isOpen = false; peers = []; session = nil
    }

    public func request(_ peer: TradeTrainer) {
        guard isOpen, session == nil, completed == nil, let me = game().tradeTrainer else { return }
        session = TradeSession(requesting: peer)
        link.connect(to: peer)
        link.send(.request(me))
    }

    public func accept() {
        guard let me = game().tradeTrainer, let message = session?.accept(as: me) else { return }
        link.send(message)
    }

    public func decline() {
        guard let message = session?.decline() else { return }
        link.send(message)
    }

    /// Puts a party Pokémon up for trade; returns why it cannot be offered.
    @discardableResult
    public func offer(_ id: UUID) -> TradeRejection? {
        let current = game()
        if let rejection = current.tradeRejection(giving: id, receiving: session?.theirOffer) { return rejection }
        guard let pokemon = current.pokemonForTrade(id), let message = session?.offer(pokemon) else { return .notInParty }
        link.send(message)
        return nil
    }

    public func confirm() {
        guard let message = session?.confirm() else { return }
        link.send(message)
        settleIfBothConfirmed()
    }

    public func cancel() {
        guard let message = session?.cancel() else { return }
        link.send(message)
    }

    /// Back to the list after a declined, cancelled or failed session.
    public func dismissEnding() {
        guard case .ended = session?.phase else { return }
        link.disconnect()
        session = nil
    }

    public func finishTrade() {
        link.disconnect()
        completed = nil; session = nil
    }

    private func receive(_ message: TradeMessage) {
        switch message {
        case .request(let trainer):
            // Only one trade at a time; a request during one is answered for the player.
            guard session == nil, completed == nil else { link.send(.decline); return }
            session = TradeSession(incomingFrom: trainer)
        case .offer(let pokemon):
            if let rejection = game().tradeRejection(receiving: pokemon) {
                session?.fail(rejection)
                link.send(.cancel)
            } else {
                session?.receive(message)
            }
        default:
            session?.receive(message)
        }
        settleIfBothConfirmed()
    }

    private func settleIfBothConfirmed() {
        guard let settled = session, settled.phase == .settled, completed == nil,
              let given = settled.myOffer, let received = settled.theirOffer else { return }
        if let rejection = commit(given.id, received) {
            session?.fail(rejection)
            link.send(.cancel)
        } else {
            completed = Completed(peer: settled.peer, given: given, received: received)
        }
    }
}
