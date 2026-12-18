import Foundation
import Observation
import PetDomain

/// Runs nearby battles for the battle screen (spec 2026-11-28-local-network-battle), the battle counterpart of
/// `TradeCenter`: who is around and on which app version, the request and answer, the session, the saved result,
/// and settling a result that only one side saved. The link carries messages; `apply` changes the save.
///
/// The battle belongs to the battle screen, not to the panel: hiding the panel keeps the link and the session
/// (`setHidden`). Leaving the screen ends the session, while app-level listening can continue.
@MainActor
@Observable
public final class LinkBattleCenter {
    public private(set) var isOpen = false
    public private(set) var isHidden = false
    public private(set) var status: TradeLinkStatus = .searching
    /// Everyone advertising nearby, including trainers this player has blocked.
    public private(set) var nearby: [TradeTrainer] = []
    /// Nearby trainers who are not blocked. A trainer on another app version is listed but cannot be asked.
    public var peers: [TradeTrainer] { let game = game(); return nearby.filter { !game.isBlocked($0.id) } }
    public private(set) var session: LinkBattleSession? {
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
        case nil, .ended(.declined): return false
        default: return true
        }
    }

    public func refreshAdvertising() {
        link.setAdvertising(preferences.visible)
        if session?.phase == .incoming, !preferences.visible || !preferences.battles {
            answer(false)
        }
    }

    /// The running battle. The screen draws `engine.viewerGame` only: `engine.game` holds the other side's hidden party.
    public var engine: LinkBattleEngine? { session?.engine }
    /// The steps of the turn being read: the opening, then each turn's resolutions. A mid-turn choice (a one-sided
    /// replacement) adds to the turn, as it may arrive while that turn's lines are still read; the screen plays
    /// each step once.
    public private(set) var pendingSteps: [LocalBattleStep] = []
    /// The result just saved is this save's first nearby battle record (all totals were 0 before), so the ending
    /// adds the Trainer Card line. No save field: if reconciliation later takes that only record back, the totals are
    /// 0 again and the line can show once more.
    public private(set) var savedFirstRecord = false
    /// BP the saved result paid here, for the result pages.
    public private(set) var savedBattlePoints = 0
    /// Shown once on the list, for example after an unconfirmed result was taken back.
    public private(set) var notice: String?
    /// Incoming invitations and session updates while the screen is hidden.
    @ObservationIgnored public var onAttention: ((_ peer: TradeTrainer, _ text: String) -> Void)?

    @ObservationIgnored private let link: BattleLink
    @ObservationIgnored private let appVersion: String
    @ObservationIgnored private let game: () -> TrainerGame
    @ObservationIgnored private let apply: (_ command: String, _ change: (inout TrainerGame) -> Void) -> Bool
    @ObservationIgnored private let timing: TradeCenter.Timing
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// The reconciliation wait and answer timeout, apart from `timer` so hiding or showing the panel cannot drop them.
    @ObservationIgnored private var questionTimer: Task<Void, Never>?
    /// The unconfirmed battle being asked about over a connection opened only for that.
    @ObservationIgnored private var asking: UUID?
    /// Battles already asked about since `open()`: one whose answer could not be saved is not asked again in a loop.
    @ObservationIgnored private var asked: Set<UUID> = []
    /// Battles this side let the other trainer ask about first (it has the larger trainer ID).
    @ObservationIgnored private var waited: Set<UUID> = []
    /// The battle whose result is saved here; `peerRecorded` confirms it only after that.
    @ObservationIgnored private var savedHere: UUID?
    @ObservationIgnored private var confirmed: UUID?

    public init(link: BattleLink, appVersion: String, timing: TradeCenter.Timing = .init(), game: @escaping () -> TrainerGame,
                apply: @escaping (_ command: String, _ change: (inout TrainerGame) -> Void) -> Bool) {
        self.link = link
        self.appVersion = appVersion
        self.timing = timing
        self.game = game
        self.apply = apply
    }

    /// Whether `peer` runs this same app version and build. Their advertised value is only compared, never shown.
    public func versionMatches(_ peer: TradeTrainer) -> Bool { link.peerVersions[peer.id] == appVersion }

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
        if blocked, session?.phase == .incoming { answer(false) }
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
            self.askAboutUnconfirmedBattle()
        }
        link.onMessage = { [weak self] in self?.receive($0) }
        link.onDisconnect = { [weak self] in self?.peerDisconnected() }
        link.onStatus = { [weak self] in self?.status = $0 }
        // Another trainer asks while this one is connected: tell them so, as an answer, not a dropped connection.
        link.onBusyMessage = { [weak self] message in
            guard let self, case .request(let trainer, _, _, _, _, _) = message else { return nil }
            return .decline(self.game().isBlocked(trainer.id) ? .unavailable : .busy)
        }
        link.start(as: me)
    }

    /// The player left the battle screen. Leaving a running battle forfeits it; an earlier step is cancelled.
    public func close() {
        if session?.phase == .battling { forfeit() }
        cancelTimer(); questionTimer?.cancel(); questionTimer = nil
        if let lines = session?.cancel() { send(lines) }
        if admit == nil { link.stop() }
        else { link.disconnect(); link.setBrowsing(false) }
        asked = []; waited = []
        isOpen = false; isHidden = admit != nil; nearby = []; session = nil; asking = nil; notice = nil; pendingSteps = []
        savedFirstRecord = false; savedBattlePoints = 0
    }

    /// The panel was hidden or shown again with the battle screen on it. Hidden, the battle goes on;
    /// without a session the screen closes by itself after `Timing.hiddenIdle`.
    public func setHidden(_ hidden: Bool) {
        guard isOpen, isHidden != hidden else { return }
        isHidden = hidden
        if admit != nil {
            link.setBrowsing(!hidden)
            if hidden { nearby = [] }
        }
        if hidden, !hasLiveSession { setIdleTimer() } else if !hidden, !hasLiveSession { cancelTimer() }
        if !hidden { askAboutUnconfirmedBattle() }
    }

    /// `seedHalf` is this side's half of the battle seed; tests fix it, the app draws it.
    public func request(_ peer: TradeTrainer, rule: LinkBattleRule, size: LinkBattleSize, seedHalf: UInt64 = .random(in: .min ... .max)) {
        let current = game()
        guard !otherBusy() else { notice = L10n.t("진행 중인 통신을 먼저 마쳐 주세요."); return }
        guard peers.contains(where: { $0.id == peer.id }) else {
            notice = L10n.t("상대가 목록에서 사라졌어요.")
            return
        }
        guard isOpen, session == nil, current.linkBattleBlocker == nil, !current.isBlocked(peer.id), versionMatches(peer),
              size.allowsParty(count: current.pokemon.count), let me = current.tradeTrainer, peer.id != me.id else { return }
        // Drop whatever connection is held (a reconciliation, or the one a declined request came in on):
        // the request must go to this peer, not over an older connection.
        asking = nil
        link.disconnect()
        notice = nil
        let started = LinkBattleSession(requesting: peer, as: me, rule: rule, size: size, appVersion: appVersion, seedHalf: seedHalf)
        session = started
        link.connect(to: peer)
        if let message = started.requestMessage { link.send(message) }
        scheduleAnswerTimeout()
    }

    /// Answers an incoming request. A save that cannot battle now, or a party too small for the size, says no for the player.
    public func answer(_ accept: Bool, seedHalf: UInt64 = .random(in: .min ... .max)) {
        guard let current = session, current.phase == .incoming else { return }
        let game = game()
        let before = session
        cancelTimer()
        let reason: LinkBattleDecline? = if game.isBlocked(current.peer.id) || !preferences.visible || !preferences.battles {
            .unavailable
        } else if !accept { .refused }
        else if game.linkBattleBlocker != nil { .busy }
        else {
            current.size.allowsParty(count: game.pokemon.count) ? nil : .notEnoughPokemon
        }
        if let reason {
            session = nil
            link.sendFinal(.decline(reason))
            if reason == .notEnoughPokemon {
                notice = L10n.t("{name}의 신청을 받을 수 없었어요.", ["name": current.peer.name]) + "\n" + Self.partyNeeded(current.size)
            }
            if isHidden { setIdleTimer() }
            return
        }
        if let me = game.tradeTrainer { send(session?.accept(as: me, seedHalf: seedHalf) ?? []) }
        settle(after: before)
    }

    /// The chosen entries, in order (the entry screen calls this).
    public func enter(_ entries: [GamePokemon]) { step { $0.enter(entries) } }

    public func choose(_ action: BattleLinkAction) { step { $0.choose(action) } }

    public func forfeit() { step { $0.forfeit() } }

    /// Withdraws a request or leaves before the battle starts.
    public func cancel() {
        cancelTimer()
        step { $0.cancel() }
    }

    /// Back to the list after an ended session or a shown result.
    public func dismissEnding() {
        switch session?.phase {
        case .ended, .finished(.some): break
        default: return
        }
        link.disconnect()
        session = nil; pendingSteps = []; savedFirstRecord = false; savedBattlePoints = 0
        if isHidden { setIdleTimer() }
        askAboutUnconfirmedBattle()
    }

    // MARK: Messages

    private func step(_ change: (inout LinkBattleSession) -> [BattleLinkMessage]) {
        guard var current = session else { return }
        let before = session
        let lines = change(&current)
        session = current
        send(lines)
        settle(after: before)
    }

    private func send(_ lines: [BattleLinkMessage]) { for line in lines { link.send(line) } }

    private func receive(_ message: BattleLinkMessage) {
        switch message {
        case .battleOutcome(let id, nil):
            // Asked from the list, outside any session: answer from the save and let them hang up.
            if let answer = LinkBattleSession.answer(message, in: game()) { link.send(answer) }
            // They only ask about a battle they saved; if it waits here too, both sides have it.
            if game().unconfirmedLinkBattles.contains(where: { $0.id == id }) {
                _ = apply("link-battle-confirm") { $0.confirmLinkBattle(id) }
            }
            return
        case .battleOutcome(let id, let recorded?):
            // Only the asked trainer's answer: the question went out on a connection opened to them alone.
            guard asking == id else { return }
            asking = nil
            link.disconnect()
            if recorded { _ = apply("link-battle-confirm") { $0.confirmLinkBattle(id) } }
            else if apply("link-battle-retract", { $0.retractLinkBattle(id) }) {
                notice = L10n.t("지난 대전이 상대에게 기록되지 않아 전적에서 뺐어요.")
            }
            askAboutUnconfirmedBattle()
            return
        case .request(let trainer, _, _, _, _, _):
            let current = game()
            // A second request on a live stream cannot replace its active session.
            guard !blocksNewRequest else {
                switch session?.phase {
                case .ended, .finished(.some): link.sendFinal(.decline(.busy))
                default: break
                }
                return
            }
            session = nil
            guard preferences.visible, preferences.battles, !current.isBlocked(trainer.id) else {
                link.sendFinal(.decline(.unavailable)); return
            }
            guard !otherBusy(), trainer.id != current.trainer?.id,
                  var incoming = LinkBattleSession(incoming: message, appVersion: appVersion) else {
                link.sendFinal(.decline(.busy)); return
            }
            asking = nil
            cancelTimer()
            if current.linkBattleBlocker != nil { link.sendFinal(.decline(.busy)); return }
            // Another version: accepting only tells the asking app so; both end without asking the player.
            if !incoming.peerVersionMatches, let me = current.tradeTrainer {
                if let reply = incoming.accept(as: me).first { link.sendFinal(reply) }; return
            }
            if !incoming.size.allowsParty(count: current.pokemon.count) {
                link.sendFinal(.decline(.notEnoughPokemon))
                notice = L10n.t("{name}의 신청을 받을 수 없었어요.", ["name": trainer.name]) + "\n" + Self.partyNeeded(incoming.size)
                if isHidden, admit == nil, let notice { onAttention?(trainer, notice) }
                return
            }
            let before = session
            guard admit?(trainer.id) != false else { link.sendFinal(.decline(.retryLater)); return }
            notice = nil
            session = incoming
            if admit != nil {
                schedule(after: timing.answer) { center in
                    guard center.session?.phase == .incoming else { return }
                    center.session = nil
                    center.link.sendFinal(.cancel)
                    center.notice = L10n.t("신청 시간이 지났어요.")
                }
            }
            settle(after: before)
        default:
            guard var current = session else { return }
            let before = session
            let lines = current.receive(message)
            session = current
            send(lines)
            settle(after: before)
        }
    }

    private func peerDisconnected() {
        asking = nil
        guard var current = session else { return }
        let before = session
        current.disconnected()
        session = current
        settle(after: before)
    }

    /// After any change to the session: stop the answer timer, hand new steps to the screen, save the result,
    /// confirm it once both sides saved, block a trainer whose party was refused, and tell a hidden panel.
    private func settle(after before: LinkBattleSession?) {
        guard let current = session else { return }
        // Only a step forward ends a wait; later lines (the other side's `recorded`) leave the idle timer running.
        if current.phase != before?.phase, current.phase != .requesting, current.phase != .incoming { cancelTimer() }
        if let engine = current.engine, before?.engine == nil { pendingSteps = engine.startSteps }
        else if current.lastSteps != before?.lastSteps {
            let continuesTurn = (before?.engine?.step ?? 0) > 0
            pendingSteps = (continuesTurn ? pendingSteps : []) + current.lastSteps
        }
        if let result = current.resultToSave {
            let recordedBefore = Self.recordCount(game()), pointsBefore = game().battlePoints
            let ok = apply("link-battle") {
                $0.recordLinkBattle(id: result.id, peer: result.peer, outcome: result.outcome, at: Date(), battlePoints: result.battlePoints)
            }
            if ok {
                savedHere = result.id; savedFirstRecord = recordedBefore == 0 && Self.recordCount(game()) > 0
                savedBattlePoints = game().battlePoints - pointsBefore
            }
            if var saving = session { send(saving.saved(ok)); session = saving }
        }
        if let id = session?.peerRecorded, id == savedHere, confirmed != id,
           apply("link-battle-confirm", { $0.confirmLinkBattle(id) }) {
            confirmed = id
        }
        if case .ended(.refusedParty) = current.phase, before?.phase != current.phase {
            _ = apply("link-battle-block") { $0.blockTrader(current.peer.id, name: current.peer.name) }
        }
        if (isHidden || (admit != nil && current.phase == .incoming)), before?.phase != .incoming || admit == nil,
           current.phase != before?.phase, let text = attention(for: current, after: before) {
            onAttention?(current.peer, text)
        }
        if isHidden, let text = turnAttention(for: current, after: before) { onAttention?(current.peer, text) }
        // With nothing left to play (ended, or a result already shown), a hidden panel stops announcing in time.
        if isHidden, !hasLiveSession, current.phase != before?.phase {
            if case .ended = current.phase, before?.phase == .incoming { dismissEnding() } else { setIdleTimer() }
        }
    }

    private var hasLiveSession: Bool {
        switch session?.phase {
        case nil, .ended, .finished(.some): false
        default: true
        }
    }

    private func attention(for session: LinkBattleSession, after before: LinkBattleSession?) -> String? {
        let name = session.peer.name
        switch session.phase {
        case .incoming: return L10n.t("{name|이/가} 대전을 신청했어요.", names: ["name"], ["name": name])
        case .choosingEntries where before?.phase == .requesting: return L10n.t("{name|이/가} 대전을 수락했어요.", names: ["name"], ["name": name])
        case .finished(let outcome?): return HGSSLinkBattleScreen.resultText(outcome, peer: session.peer, me: game().trainer?.name ?? "")
        case .ended(.disconnected) where session.engine != nil: return L10n.t("연결이 끊어져 대전을 기록하지 않았어요.")
        case .ended(let ending): return HGSSLinkBattleScreen.text(for: ending, session: session)
        default: return nil
        }
    }

    /// The battle waits on this side's choice again: it started, the other trainer chose, or a turn resolved.
    private func turnAttention(for session: LinkBattleSession, after before: LinkBattleSession?) -> String? {
        guard session.phase == .battling, let engine = session.engine, engine.awaiting.contains(session.side) else { return nil }
        if before?.phase == .battling, let old = before?.engine,
           old.awaiting == engine.awaiting, old.turn == engine.turn, old.step == engine.step { return nil }
        return L10n.t("{name|과/와}의 대전에서 행동을 고를 차례예요.", names: ["name"], ["name": session.peer.name])
    }

    private static func recordCount(_ game: TrainerGame) -> Int {
        let totals = game.linkBattleTotals
        return totals.wins + totals.losses + totals.draws
    }

    /// The original "Three Pokémon are needed." line for a size the party is too small for.
    static func partyNeeded(_ size: LinkBattleSize) -> String {
        size == .six ? L10n.t("포켓몬이 6마리 필요합니다.") : L10n.t("포켓몬이 3마리 필요합니다.")
    }

    /// A result saved here whose other half is unknown, and that trainer is on the list again: ask them.
    /// Only while the battle screen is on screen (spec), and never about the battle still in progress.
    private func askAboutUnconfirmedBattle() {
        guard isOpen, !isHidden, session == nil, asking == nil else { return }
        let current = game()
        guard let me = current.tradeTrainer,
              let entry = current.unconfirmedLinkBattles.first(where: { entry in
                  !asked.contains(entry.id) && nearby.contains { $0.id == entry.peer } }),
              let peer = nearby.first(where: { $0.id == entry.peer }) else { return }
        // Both apps may hold the same battle and see each other at once: the smaller trainer ID asks first,
        // the other waits a moment and is usually answered (and confirmed) by the question it receives.
        if peer.id.uuidString < me.id.uuidString, !waited.contains(entry.id) {
            waited.insert(entry.id)
            schedule(after: timing.reconcileWait, on: \.questionTimer) { $0.askAboutUnconfirmedBattle() }
            return
        }
        asking = entry.id
        asked.insert(entry.id)
        // A held connection (a request declined here that its sender has not dismissed) would carry the question
        // to the wrong trainer, whose "not recorded" would take back a good result: drop it, as `request` does.
        // The answer is then read only from this connection, opened to the trainer asked.
        link.disconnect()
        link.connect(to: peer)
        link.send(.battleOutcome(entry.id, recorded: nil))
        // An unanswered question gives up, so the list is not held by a silent connection.
        schedule(after: timing.reconcileAnswer, on: \.questionTimer) { center in
            guard center.asking == entry.id else { return }
            center.asking = nil
            center.link.disconnect()
            center.askAboutUnconfirmedBattle()
        }
    }

    // MARK: Waits

    /// Only the asking side keeps time; the asked side hears the withdrawal as a cancel.
    private func scheduleAnswerTimeout() {
        schedule(after: timing.answer) { center in
            guard center.session?.phase == .requesting else { return }
            let before = center.session
            center.session?.timeOut()
            center.link.sendFinal(.cancel)
            center.settle(after: before)
        }
    }

    private func setIdleTimer() {
        guard isOpen else { return }
        schedule(after: timing.hiddenIdle) { $0.close() }
    }
    private func cancelTimer() { timer?.cancel(); timer = nil }

    private func schedule(after delay: Duration, on slot: ReferenceWritableKeyPath<LinkBattleCenter, Task<Void, Never>?> = \.timer,
                          _ action: @escaping (LinkBattleCenter) -> Void) {
        self[keyPath: slot]?.cancel()
        self[keyPath: slot] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self[keyPath: slot] = nil
            action(self)
        }
    }
}
