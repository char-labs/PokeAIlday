import Foundation
import Observation
import PetDomain

/// Runs a nearby trade for the trade screen: who is around, the session with one of them, and the settled swap.
/// The link carries messages; `apply` changes the save and reports whether the change is on disk.
///
/// The trade belongs to the trade screen, not to the panel: hiding the panel keeps the link and the session
/// (`setHidden`). Leaving the screen ends the session, while app-level listening can continue.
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
        /// How long to return to an idle lobby after hiding the panel.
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
    public private(set) var session: TradeSession? {
        didSet {
            if let oldValue, oldValue.phase == .incoming, session?.phase != .incoming {
                onInvitationEnd?(oldValue.id)
            }
        }
    }
    @ObservationIgnored public var onInvitationEnd: ((UUID) -> Void)?
    @ObservationIgnored public var otherBusy: () -> Bool = { false }
    public var preferences = NearbyPreferences()
    public var blocksNewRequest: Bool {
        switch session?.phase {
        case nil, .ended(.declined), .ended(.unavailable): return completed != nil
        default: return true
        }
    }

    public func refreshAdvertising() {
        link.setAdvertising(preferences.visible)
        if session?.phase == .incoming, !preferences.visible || !preferences.trades {
            finishRequest(.unavailable(.unavailable))
        }
    }

    /// Set once both sides saved the swap; the screen plays the trade and then calls `finishTrade()`.
    public private(set) var completed: Completed?
    /// Incoming invitations and session updates while the screen is hidden.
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

    /// Non-nil when the app owns the listener beyond this screen's lifetime.
    @ObservationIgnored private var admit: ((UUID) -> Bool)?

    /// Keep the listener available independently of the screen. Refresh on Trainer Card changes.
    public func listenForInvitations(admit: @escaping (UUID) -> Bool) {
        let reopen = isOpen, hidden = isHidden
        self.admit = nil
        close()
        self.admit = admit
        guard let me = game().tradeTrainer else { return }
        isHidden = hidden || !reopen
        isOpen = reopen
        link.setBrowsing(!isHidden)
        start(as: me)
    }

    /// Manual blocks use the same saved Trainer Card IDs as the legality checks.
    func setBlocked(_ id: UUID, _ blocked: Bool) -> Bool {
        guard session == nil || (session?.phase == .incoming && session?.peer.id == id) else { return false }
        let name = session?.peer.name ?? nearby.first(where: { $0.id == id })?.name
        guard NearbyTrainerBlocks.update(id, name: name, blocked: blocked, game: game, apply: apply) else { return false }
        if blocked, session?.phase == .incoming { finishRequest(.unavailable(.unavailable)) }
        return true
    }

    public func setDiscoverable(_ enabled: Bool) {
        link.setDiscoverable(enabled)
    }

    public func open() {
        guard let me = game().tradeTrainer else { return }
        if isOpen { setHidden(false); return }
        isOpen = true
        isHidden = false
        if admit != nil { link.setBrowsing(true) }
        else { start(as: me) }
    }

    private func start(as me: TradeTrainer) {
        status = .searching
        link.onPeers = { [weak self] trainers in
            guard let self, self.isOpen, !self.isHidden else { return }
            self.nearby = trainers.filter { $0.id != me.id }
            self.askAboutUnsettledTrade()
        }
        link.onMessage = { [weak self] in self?.receive($0) }
        link.onDisconnect = { [weak self] in self?.peerDisconnected() }
        link.onStatus = { [weak self] in self?.status = $0 }
        link.onBusyMessage = { message in
            guard case .request(_, _, _, _, _, let detailed) = message else { return nil }
            return detailed == true ? .unavailable(.busy) : .decline
        }
        link.start(as: me)
    }

    /// The player left the trade screen: an unfinished session is cancelled. A swap already saved stays.
    public func close() {
        timer?.cancel(); timer = nil
        if let message = session?.cancel() { link.send(message) }
        if admit == nil { link.stop() }
        else { link.disconnect(); link.setBrowsing(false) }
        isOpen = false; isHidden = admit != nil; nearby = []; session = nil; saved = nil; completed = nil; asking = nil; notice = nil
    }

    /// The panel was hidden or shown again with the trade screen on it. Hidden, the trade goes on;
    /// without a session it stops by itself after `Timing.hiddenIdle`.
    public func setHidden(_ hidden: Bool) {
        guard isOpen, isHidden != hidden else { return }
        isHidden = hidden
        if admit != nil {
            link.setBrowsing(!hidden)
            if hidden { nearby = [] }
        }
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
        guard !otherBusy() else { notice = L10n.t("진행 중인 통신을 먼저 마쳐 주세요."); return }
        guard peers.contains(where: { $0.id == peer.id }) else {
            notice = L10n.t("상대가 목록에서 사라졌어요.")
            return
        }
        guard isOpen, session == nil, completed == nil, current.tradeBlock == nil, current.unsettledTrade == nil, !current.isBlocked(peer.id),
              let me = current.tradeTrainer, peer.id != me.id else { return }
        asking = nil
        link.disconnect()
        notice = nil
        let started = TradeSession(requesting: peer)
        session = started
        link.connect(to: peer)
        link.send(.request(me, session: started.id, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: true, detailedReplies: true))
        scheduleAnswerTimeout()
    }

    public func accept() {
        let current = game()
        guard let peer = session?.peer, !current.isBlocked(peer.id), current.tradeBlock == nil else { finishRequest(.unavailable(.unavailable)); return }
        guard let me = current.tradeTrainer, let message = session?.accept(as: me) else { return }
        cancelTimer()
        link.send(message)
    }

    @ObservationIgnored private var detailedReplies = false

    public func decline() { finishRequest(.decline) }

    private func finishRequest(_ reply: TradeMessage) {
        guard session?.phase == .incoming else { return }
        cancelTimer()
        session = nil
        link.sendFinal(detailedReplies ? reply : .decline)
        if isHidden { setIdleTimer() }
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
        case .request(let trainer, let id, let previewsFocus, let acceptsVoltTackle, let acceptsJohto, let detailed):
            func reject(_ reason: TradeRequestFailure) {
                link.sendFinal(detailed == true ? .unavailable(reason) : .decline)
            }
            let current = game()
            // A second request on a live stream cannot replace its active session.
            guard !blocksNewRequest else {
                if session?.isOver == true || completed != nil { reject(.busy) }
                return
            }
            session = nil
            guard preferences.visible, preferences.trades, trainer.id != current.trainer?.id,
                  !current.isBlocked(trainer.id) else { reject(.unavailable); return }
            guard !otherBusy(), completed == nil, current.tradeBlock == nil,
                  current.unsettledTrade == nil else { reject(.busy); return }
            guard admit?(trainer.id) != false else { reject(.retryLater); return }
            asking = nil
            cancelTimer()
            notice = nil
            detailedReplies = detailed == true
            session = TradeSession(incomingFrom: trainer, id: id, previewsFocus: previewsFocus == true, acceptsVoltTackle: acceptsVoltTackle == true,
                                   acceptsJohto: acceptsJohto == true)
            if admit != nil {
                schedule(after: timing.answer) { center in
                    guard center.session?.phase == .incoming else { return }
                    center.session = nil
                    center.link.sendFinal(.cancel)
                    center.notice = L10n.t("신청 시간이 지났어요.")
                }
            }
        case .focus:
            session?.receive(message)
            return
        case .offer(let pokemon, _):
            guard session?.phase == .choosing else { return }
            if let rejection = game().tradeRejection(receiving: pokemon, giving: session?.myOffer?.id) {
                // A Pokémon that breaks the rules ends the trade and blocks the trainer who offered it.
                if rejection == .illegalPokemon, let offender = session?.peer { _ = apply("trade-block") { $0.blockTrader(offender.id, name: offender.name) } }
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
        if session != before, completed == nil, let session,
           (isHidden || (admit != nil && session.phase == .incoming)), before?.phase != .incoming || admit == nil, let text = Self.attention(for: session, after: before) {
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
            if admit != nil, before?.phase == .incoming { dismissEnding(); return }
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
            center.link.sendFinal(.cancel)
            if center.isHidden { center.setIdleTimer() }
        }
    }

    private func setIdleTimer() {
        guard isOpen else { return }
        schedule(after: timing.hiddenIdle) { $0.close() }
    }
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

/// Shared by both nearby services. Pruning on admission avoids an idle timer.
@MainActor
public final class NearbyInvitationLimit {
    private var latest: ContinuousClock.Instant?
    private var recent: [UUID: ContinuousClock.Instant] = [:]

    public init() {}

    public func admit(_ peer: UUID, now: ContinuousClock.Instant = .now) -> Bool {
        if let latest, now - latest < .seconds(5) { return false }
        recent = recent.filter { now - $0.value < .seconds(30) }
        guard recent[peer] == nil else { return false }
        recent[peer] = now
        latest = now
        return true
    }
}


@MainActor
enum NearbyTrainerBlocks {
    static func update(_ id: UUID, name: String?, blocked: Bool, game: () -> TrainerGame,
                       apply: (String, (inout TrainerGame) -> Void) -> Bool) -> Bool {
        let current = game()
        guard id != current.trainer?.id, !blocked || current.blockedTraders.count < TrainerGame.blockedTraderLimit else {
            return false
        }
        let saved = apply(blocked ? "trade-block" : "trade-unblock") { game in
            if blocked { game.blockTrader(id, name: name) } else { game.unblockTrader(id) }
        }
        return saved && game().isBlocked(id) == blocked
    }
}

/// One set of device preferences for the two nearby services.
@MainActor @Observable
public final class NearbyPreferences {
    private let defaults: UserDefaults?
    @ObservationIgnored public var onChange: (() -> Void)?
    public var visible: Bool { didSet { save(visible, "visible") } }
    public var trades: Bool { didSet { save(trades, "trades") } }
    public var battles: Bool { didSet { save(battles, "battles") } }

    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        visible = defaults?.object(forKey: "nearby-visible") as? Bool ?? true
        trades = defaults?.object(forKey: "nearby-trades") as? Bool ?? true
        battles = defaults?.object(forKey: "nearby-battles") as? Bool ?? true
    }

    private func save(_ value: Bool, _ key: String) {
        defaults?.set(value, forKey: "nearby-" + key)
        onChange?()
    }
}
