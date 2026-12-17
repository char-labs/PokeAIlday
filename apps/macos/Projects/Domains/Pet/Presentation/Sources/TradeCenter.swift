import Foundation
import Observation
import PetDomain

/// Runs a nearby trade for the trade screen: who is around, the session with one of them, and the settled swap.
/// The link carries messages; `apply` changes the save and reports whether the change is on disk.
///
/// The trade belongs to the trade screen, not to the panel: hiding the panel keeps the link and the session
/// (`setHidden`), and only leaving the screen ends them (`close`).
@MainActor
@Observable
public final class TradeCenter {
    public struct Completed: Equatable {
        public let peer: TradeTrainer
        public let given: GamePokemon
        public let received: GamePokemon
    }

    /// How long each wait may last before the trade moves on without the other side.
    public struct Timing: Sendable {
        /// An unanswered request, on both sides.
        public var answer: Duration = .seconds(60)
        /// The other side's "saved" line after both confirmed.
        public var commit: Duration = .seconds(5)
        /// Advertising with the panel hidden and no session.
        public var hiddenIdle: Duration = .seconds(600)
        /// A nearby battle's question about an unconfirmed result, before giving up on the answer.
        public var reconcileAnswer: Duration = .seconds(10)
        /// How long the trainer with the larger ID lets the other ask first about the same battle.
        public var reconcileWait: Duration = .seconds(2)
        public init() {}
    }

    public private(set) var isOpen = false
    public private(set) var isHidden = false
    public private(set) var status: TradeLinkStatus = .searching
    /// Everyone advertising nearby, including trainers this player has blocked.
    public private(set) var nearby: [TradeTrainer] = []
    /// Nearby trainers a trade can be asked of.
    public var peers: [TradeTrainer] { let game = game(); return nearby.filter { !game.isBlocked($0.id) } }
    /// Nearby trainers this player blocked; the list shows them so a block can be lifted.
    public var blockedPeers: [TradeTrainer] { let game = game(); return nearby.filter { game.isBlocked($0.id) } }
    public private(set) var session: TradeSession?
    /// Set once both sides saved the swap; the screen plays the trade and then calls `finishTrade()`.
    public private(set) var completed: Completed?
    /// Called while the panel is hidden and the other trainer did something the player should see.
    @ObservationIgnored public var onAttention: ((_ peer: TradeTrainer, _ text: String) -> Void)?

    /// A session or a finished trade waits on the trade screen.
    public var needsScreen: Bool { session != nil || completed != nil }
    /// Saved here; waiting to hear that the other side saved too.
    public var isSaving: Bool { saved != nil }
    /// Shown on the list after an earlier trade was taken back.
    public private(set) var notice: String?

    @ObservationIgnored private let link: TradeLink
    @ObservationIgnored private let game: () -> TrainerGame
    /// Changes the save; false when the change did not reach the disk (the game is then unchanged).
    @ObservationIgnored private let apply: (_ command: String, _ change: (inout TrainerGame) -> Void) -> Bool
    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private var saved: Completed?
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// The trade being asked about over a connection opened only for that.
    @ObservationIgnored private var asking: UUID?

    public init(link: TradeLink, timing: Timing = Timing(), game: @escaping () -> TrainerGame,
                apply: @escaping (_ command: String, _ change: (inout TrainerGame) -> Void) -> Bool) {
        self.link = link
        self.timing = timing
        self.game = game
        self.apply = apply
    }

    /// Starts advertising and looking for trainers. Does nothing without a Trainer Card.
    public func open() {
        setHidden(false)
        guard !isOpen, let me = game().tradeTrainer else { return }
        status = .searching
        link.onPeers = { [weak self] trainers in
            guard let self, self.isOpen else { return }
            self.nearby = trainers.filter { $0.id != me.id }
            self.askAboutUnsettledTrade()
        }
        link.onMessage = { [weak self] in self?.receive($0) }
        link.onDisconnect = { [weak self] in self?.peerDisconnected() }
        link.onStatus = { [weak self] in self?.status = $0 }
        isOpen = true
        link.start(as: me)
    }

    /// The player left the trade screen: an unfinished session is cancelled. A swap already saved stays.
    public func close() {
        timer?.cancel(); timer = nil
        if let message = session?.cancel() { link.send(message) }
        link.stop()
        isOpen = false; isHidden = false; nearby = []; session = nil; saved = nil; completed = nil; asking = nil; notice = nil
    }

    /// The panel was hidden or shown again with the trade screen on it. Hidden, the trade goes on;
    /// without a session it stops by itself after `Timing.hiddenIdle`.
    public func setHidden(_ hidden: Bool) {
        guard isOpen, isHidden != hidden else { return }
        isHidden = hidden
        if hidden { previewFocus(on: nil) }
        switch session?.phase {
        case nil, .ended: hidden ? setIdleTimer() : cancelTimer()
        default: break
        }
    }

    /// Lifts a block the player no longer wants; the trainer can be asked, and can ask, again.
    public func unblock(_ peer: TradeTrainer) {
        guard apply("trade-unblock", { $0.unblockTrader(peer.id) }) else { return }
        notice = L10n.t("{name}의 차단을 풀었어요.", ["name": peer.name])
    }

    public func request(_ peer: TradeTrainer) {
        let current = game()
        guard isOpen, session == nil, completed == nil, current.tradeBlock == nil, current.unsettledTrade == nil, !current.isBlocked(peer.id),
              let me = current.tradeTrainer, peer.id != me.id else { return }
        if asking != nil { asking = nil; link.disconnect() }
        notice = nil
        let started = TradeSession(requesting: peer)
        session = started
        link.connect(to: peer)
        link.send(.request(me, session: started.id, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: true))
        scheduleAnswerTimeout()
    }

    public func accept() {
        let current = game()
        guard current.tradeBlock == nil else { decline(); return }
        guard let me = current.tradeTrainer, let message = session?.accept(as: me) else { return }
        cancelTimer()
        link.send(message)
    }

    public func decline() {
        guard let message = session?.decline() else { return }
        cancelTimer()
        link.send(message)
    }

    /// Preview only party species. A hidden panel clears its preview while the trade continues.
    public func previewFocus(on id: UUID?) {
        let current = game()
        let species: KantoSpecies? = if !isHidden, current.tradeBlock == nil, let id {
            current.pokemon.first(where: { $0.id == id }).flatMap { KantoSpecies.species(named: $0.name) }
        } else {
            nil
        }
        if let message = session?.previewFocus(species) { link.send(message) }
    }

    /// Puts a party Pokémon up for trade; returns why it cannot be offered.
    @discardableResult
    public func offer(_ id: UUID) -> TradeRejection? {
        let current = game()
        if let rejection = current.tradeRejection(giving: id, receiving: session?.theirOffer,
                                                  peerAcceptsVoltTackle: session?.peerAcceptsVoltTackle ?? true,
                                                  peerAcceptsJohto: session?.peerAcceptsJohto ?? true) { return rejection }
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
        cancelTimer()
        link.send(message)
    }

    /// Back to the list after a declined, cancelled or failed session.
    public func dismissEnding() {
        guard case .ended = session?.phase else { return }
        link.disconnect()
        session = nil
        if isHidden { setIdleTimer() }
    }

    public func finishTrade() {
        link.disconnect()
        completed = nil; session = nil
    }

    private func receive(_ message: TradeMessage) {
        let before = session
        switch message {
        case .unsettled(let id):
            // Asked from the list, outside any session: answer from the save and let them hang up.
            link.send(.outcome(id, saved: game().recentTradeIDs.contains(id)))
            return
        case .outcome(let id, let theySaved):
            guard asking == id else { return }
            asking = nil
            link.disconnect()
            if theySaved { _ = apply("trade-settle") { $0.settleTrade(id) } }
            else if apply("trade-undo", { _ = $0.undoTrade(id) }), game().unsettledTrade == nil {
                notice = L10n.t("지난 교환이 상대에게 저장되지 않아 원래대로 되돌렸어요.")
            }
            return
        case .request(let trainer, let id, let previewsFocus, let acceptsVoltTackle, let acceptsJohto):
            // Only one trade at a time; a request during one is answered for the player.
            // A blocked trainer is answered without the player being asked. Settling an earlier trade with them
            // (`unsettled` above) still works.
            let current = game()
            guard session == nil, completed == nil, current.tradeBlock == nil, current.unsettledTrade == nil,
                  trainer.id != current.trainer?.id, !current.isBlocked(trainer.id) else { link.send(.decline); return }
            asking = nil
            cancelTimer()
            session = TradeSession(incomingFrom: trainer, id: id, previewsFocus: previewsFocus == true, acceptsVoltTackle: acceptsVoltTackle == true,
                                   acceptsJohto: acceptsJohto == true)
        case .focus:
            session?.receive(message)
            return
        case .offer(let pokemon, _):
            guard session?.phase == .choosing else { return }
            if let rejection = game().tradeRejection(receiving: pokemon, giving: session?.myOffer?.id) {
                // A Pokémon that breaks the rules ends the trade and blocks the trainer who offered it.
                if rejection == .illegalPokemon, let offender = session?.peer.id { _ = apply("trade-block") { $0.blockTrader(offender) } }
                session?.fail(rejection)
                // Tell the sender why, so an edited Pokémon's owner sees the reason instead of a plain cancel.
                link.send(rejection == .illegalPokemon ? .offerRefused : .cancel)
            } else {
                session?.receive(message)
            }
        default:
            session?.receive(message)
        }
        if session?.phase != before?.phase, session?.phase != .requesting, session?.phase != .incoming { cancelTimer() }
        settleIfBothConfirmed()
        if isHidden, session != before, completed == nil, let session, let text = Self.attention(for: session, after: before) {
            onAttention?(session.peer, text)
        }
        // A request withdrawn while nobody was looking goes back to the list by itself.
        if isHidden, case .ended = session?.phase {
            if before?.phase == .incoming { dismissEnding() }
            else if session?.phase != before?.phase { setIdleTimer() }
        }
    }

    private func peerDisconnected() {
        asking = nil
        let before = session
        session?.disconnect()
        settleIfBothConfirmed()
        guard let session, case .ended = session.phase, session.phase != before?.phase else { return }
        cancelTimer()
        if isHidden {
            if let text = Self.attention(for: session, after: before) { onAttention?(session.peer, text) }
            setIdleTimer()
        }
    }

    /// Both confirmed: save here, tell the other side, and play the trade once they saved too.
    /// If they could not, the swap saved here is taken back.
    private func settleIfBothConfirmed() {
        guard let current = session else { return }
        if current.peerBackedOut, saved != nil {
            saved = nil
            cancelTimer()
            // If this cannot be saved now, the record stays and the trade is taken back when the two meet again.
            _ = apply("trade-undo") { _ = $0.undoTrade(current.id) }
            return
        }
        guard current.phase == .settled, completed == nil, let given = current.myOffer, let received = current.theirOffer else { return }
        if saved == nil {
            var rejection: TradeRejection?
            let onDisk = apply("trade") { rejection = $0.trade(giving: given.id, receiving: received, record: (current.id, current.peer.id)) }
            if let rejection = rejection ?? (onDisk ? nil : .saveFailed) {
                session?.fail(rejection)
                link.send(.cancel)
                return
            }
            saved = Completed(peer: current.peer, given: given, received: received)
            link.send(.committed)
            // A lost answer must not hold the trade that is already saved here.
            schedule(after: timing.commit) { $0.session?.assumeCommitted(); $0.settleIfBothConfirmed() }
        }
        guard session?.theyCommitted == true, let saved else { return }
        cancelTimer()
        self.saved = nil
        // Heard from the other side: nothing is left to check. Unheard, the record waits for the next meeting.
        if session?.commitUnheard == false { _ = apply("trade-settle") { $0.settleTrade(current.id) } }
        completed = saved
        if isHidden { onAttention?(saved.peer, L10n.t("교환이 끝났어요! 펫을 눌러 확인해 보세요.")) }
    }

    static func attention(for session: TradeSession, after before: TradeSession?) -> String? {
        let name = session.peer.name
        switch session.phase {
        case .incoming: return L10n.t("{name|이/가} 교환을 신청했어요.", ["name": name])
        case .choosing where before?.phase == .requesting: return L10n.t("{name|이/가} 교환을 수락했어요.", ["name": name])
        case .choosing where session.theyConfirmed && before?.theyConfirmed != true: return L10n.t("{name|이/가} 교환을 확인했어요.", ["name": name])
        case .choosing where session.theirOffer != before?.theirOffer: return L10n.t("{name|이/가} 보낼 포켓몬을 골랐어요.", ["name": name])
        case .ended(let ending) where before?.phase != session.phase: return HGSSTradeScreen.text(for: ending, peer: session.peer)
        default: return nil
        }
    }

    /// A trade saved here whose other half is unknown, and that trainer is on the list again: ask them.
    private func askAboutUnsettledTrade() {
        guard isOpen, session == nil, completed == nil, asking == nil, let record = game().unsettledTrade,
              let peer = nearby.first(where: { $0.id == record.peer }) else { return }
        asking = record.id
        link.connect(to: peer)
        link.send(.unsettled(record.id))
    }

    // MARK: Waits

    /// Only the asking side keeps time; the asked side hears the withdrawal as a cancel.
    private func scheduleAnswerTimeout() {
        schedule(after: timing.answer) { center in
            guard center.session?.phase == .requesting else { return }
            center.session?.timeOut()
            center.link.send(.cancel)
            if center.isHidden { center.setIdleTimer() }
        }
    }

    private func setIdleTimer() { schedule(after: timing.hiddenIdle) { $0.close() } }
    private func cancelTimer() { timer?.cancel(); timer = nil }

    /// One wait at a time: each step of the trade has at most one thing it is waiting for.
    private func schedule(after delay: Duration, _ action: @escaping (TradeCenter) -> Void) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.timer = nil
            action(self)
        }
    }
}
