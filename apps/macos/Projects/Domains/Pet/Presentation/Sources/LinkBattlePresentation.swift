import PetDomain
import SwiftUI

/// What the battle screen plays during a nearby battle (spec 2026-11-28-local-network-battle, screen 5). `PetView`
/// keeps one: the center hands over each resolution's steps, the screen plays them, then reads the ending lines.
struct LinkBattlePlayback: Equatable {
    /// Steps still to play from the latest resolution (at the start, the entry abilities).
    private(set) var steps: [LocalBattleStep] = []
    /// The ending line being read: the other trainer's forfeit, then the result.
    private(set) var page = 0
    /// A line a command answered with (the Bag's), until the next command.
    var notice: String?
    /// The forfeit question (Run, or leaving the screen) is open over the commands. New steps to play close it,
    /// as does the battle no longer running, so nothing plays under it.
    var asksToForfeit = false
    private var taken: Set<UUID> = []

    /// Queues the center's steps not taken yet behind the unread ones, each once. A battle that ends without a result
    /// (lost connection, digests that differ, the other side leaving) stops what is playing at once.
    mutating func sync(pending: [LocalBattleStep], phase: LinkBattleSession.Phase?) {
        if phase != .battling { asksToForfeit = false }
        if case .ended = phase { steps = []; notice = nil; return }
        let new = pending.filter { !taken.contains($0.id) }
        guard !new.isEmpty else { return }
        taken.formUnion(new.map(\.id))
        steps += new
        notice = nil
        asksToForfeit = false
    }

    /// What the screen plays now: the queue, then the center's steps not taken yet. The battle the screen draws
    /// (`engine.viewerGame`) changes in the same update as `pending`, before `sync` runs, so reading only `steps`
    /// would show a new opponent with nothing to play for a moment.
    func queue(pending: [LocalBattleStep], phase: LinkBattleSession.Phase?) -> [LocalBattleStep] {
        if case .ended = phase { return [] }
        return steps + pending.filter { !taken.contains($0.id) }
    }

    /// Enter or a click on the message box. True once the last ending line is read: back to the battle list.
    mutating func advance(endingPages: Int) -> Bool {
        if !steps.isEmpty { steps.removeFirst(); return false }
        guard endingPages > 0 else { return false }
        if page + 1 < endingPages { page += 1; return false }
        return true
    }
}

enum LinkBattlePresentation {
    /// msg_0197 923, while the other trainer chooses or the last turn's result is compared.
    static var communicating: String { L10n.t("통신 중입니다.\n잠시 기다려 주십시오...") }
    /// msg_0197 593, for the Bag.
    static var itemsCannotBeUsed: String { L10n.t("여기서는 도구를 사용할 수 없습니다.") }
    /// msg_0197 955, for Run and for leaving the battle screen.
    static var forfeitQuestion: String { L10n.t("기권하시겠습니까?") }

    /// The message box once nothing is left to play: the ending (with the Trainer Card line after a first record),
    /// a command's answer, the wait for the other trainer, or nil for the usual "What will {pokemon} do?".
    static func message(_ session: LinkBattleSession, playback: LinkBattlePlayback, me: String, firstRecord: Bool = false,
                        battlePoints: Int = 0) -> String? {
        let pages = endingPages(session, me: me, firstRecord: firstRecord, battlePoints: battlePoints)
        if !pages.isEmpty { return pages[min(playback.page, pages.count - 1)] }
        if let notice = playback.notice { return notice }
        return isWaiting(session) ? communicating : nil
    }

    /// This side has chosen (or sent its last digest) and waits on the other trainer.
    static func isWaiting(_ session: LinkBattleSession) -> Bool {
        switch session.phase {
        case .battling: session.engine.map { !$0.awaiting.contains(session.side) } ?? false
        case .finished(nil): true
        default: false
        }
    }

    /// The lines read before the battle closes. Empty while it goes on.
    /// `firstRecord`: this result is the save's first nearby battle record, so the Trainer Card line follows it.
    /// `battlePoints`: what this saved win paid, read after the result.
    static func endingPages(_ session: LinkBattleSession, me: String, firstRecord: Bool = false, battlePoints: Int = 0) -> [String] {
        switch session.phase {
        case .finished(let outcome?):
            resultPages(outcome, peer: session.peer, me: me, peerForfeited: peerForfeited(session))
                + battlePointsPage(battlePoints, me: me) + (firstRecord ? recordNotice : [])
        case .ended(let ending): [HGSSLinkBattleScreen.text(for: ending, session: session)]
        default: []
        }
    }

    /// msg_0583 0, the second sentence: shown once, after the first result this save records (spec screen 6).
    static var recordNotice: [String] {
        [L10n.t("통신대전 횟수와 결과 같은 대전 기록은"), L10n.t("트레이너 카드 뒷면에 기록됩니다.")]
    }

    /// The BP a won link battle paid (app rule; the original pays BP only in Frontier facilities).
    static func battlePointsPage(_ points: Int, me: String) -> [String] {
        points > 0 ? [L10n.t("{me|은/는} {points} BP를 받았다!", names: ["me"], ["me": me, "points": "\(points)"])] : []
    }

    /// msg_0197 785, 787, 789; a win by forfeit says so first (956).
    static func resultPages(_ outcome: LinkBattleOutcome, peer: TradeTrainer, me: String, peerForfeited: Bool) -> [String] {
        let result = HGSSLinkBattleScreen.resultText(outcome, peer: peer, me: me)
        return peerForfeited ? [L10n.t("{name|이/가} 승부를 포기했다!", names: ["name"], ["name": peer.name]), result] : [result]
    }

    /// A win the battle itself did not decide: the other trainer forfeited.
    static func peerForfeited(_ session: LinkBattleSession) -> Bool {
        guard case .finished(.win?) = session.phase, let engine = session.engine else { return false }
        // `engine.outcome` is the requester's.
        let decided = engine.outcome.map { outcome -> LinkBattleOutcome in
            guard session.side == .accepter else { return outcome }
            return outcome == .win ? .loss : outcome == .loss ? .win : .draw
        }
        return decided != .win
    }

    enum Command: Equatable { case fight(slot: Int), bag, run, switchTo(UUID) }
    enum Reply: Equatable { case send(BattleLinkAction), say(String), askToForfeit }

    /// A battle command in a nearby battle: moves and switches go to the other trainer, the Bag is refused and
    /// Run asks to forfeit, as in the original link battle.
    static func reply(to command: Command, in game: TrainerGame) -> Reply {
        switch command {
        // -1 is Struggle or a recharge turn: any slot stands for it.
        case .fight(let slot): return .send(.move(slot: max(0, slot)))
        case .bag: return .say(itemsCannotBeUsed)
        case .run: return .askToForfeit
        case .switchTo(let id):
            guard let battle = game.battle else { return .say(L10n.t("지금은 교대할 수 없습니다.")) }
            if battle.awaitsPlayerSwitch { return .send(.replacement(id)) }
            return canSwitch(game) ? .send(.switchTo(id)) : .say(L10n.t("지금은 교대할 수 없습니다."))
        }
    }

    /// HGSS skips the command menu while a move holds the Pokémon (recharge, Outrage, a charged move), so no switch
    /// is offered then. The engine would take one, so the screen must not.
    static func canSwitch(_ game: TrainerGame) -> Bool {
        guard let battle = game.battle, let active = game.active else { return false }
        return battle.awaitsPlayerSwitch
            || LocalBattleMoveAvailability.forcedAction(pokemon: active, conditions: battle.playerConditions ?? [:]) == nil
    }

    /// The other trainer's front picture: the protagonist they chose (`gym-leader-artwork-manifest.json` leaders).
    static func trainerArt(_ peer: TradeTrainer) -> String {
        peer.appearance == .female ? "link-trainer-female" : "link-trainer-male"
    }

    /// The other trainer's Pokémon still able to battle, the one out included (the viewer's bench is alive only).
    static func opponentCount(_ game: TrainerGame) -> Int? {
        game.battle.map { ($0.gym?.remainingOpponents.count ?? 0) + ($0.wild.hp > 0 ? 1 : 0) }
    }
}

/// The lower screen while the message box asks "Would you like to forfeit the match and quit now?" (msg_0197 955):
/// the original YES/NO list window, as the battle rule question uses, over the disabled command screen
/// (`backdrop`), as item confirmations sit over their screen. The cursor starts on No.
struct HGSSLinkForfeitConfirmation<Backdrop: View>: View {
    let backdrop: Backdrop
    let onYes: () -> Void
    let onNo: () -> Void
    @State var cursor = 1

    var body: some View {
        HGSSContextMenuWindow(titles: [L10n.t("예"), L10n.t("아니요")], selectedIndex: cursor, width: HGSS.ds(44),
                              accessibilityLabel: LinkBattlePresentation.forfeitQuestion) { $0 == 0 ? onYes() : onNo() }
            .padding(12)
            .frame(width: 512, height: 384, alignment: .bottomTrailing)
            .background { backdrop }
            .gameKeyboard(priority: 80) { key in
                switch key {
                case .up: cursor = 0
                case .down: cursor = 1
                case .cancel, .back: onNo()
                case .confirm: if cursor == 0 { onYes() } else { onNo() }
                default: break
                }
                return true
            }
    }
}
