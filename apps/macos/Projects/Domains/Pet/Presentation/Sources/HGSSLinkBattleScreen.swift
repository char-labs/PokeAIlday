import AppKit
import PetDomain
import SwiftUI

/// Nearby battle (spec 2026-11-28-local-network-battle, screens 2–4): the list of trainers with the score against each,
/// the Colosseum's rule windows, the wait for an answer, and the incoming request.
/// The entry choice draws the original party screen (`HGSSLinkBattleEntryScreen`); the battle plays on the battle screen
/// (`PetView+LinkBattle`) once both parties are in.
struct HGSSLinkBattleScreen: View {
    let center: LinkBattleCenter
    let game: TrainerGame
    /// Whether the panel is on screen. A hidden panel keeps the battle; leaving this screen ends it.
    var isPanelVisible: () -> Bool = { true }
    /// Party icons for the entry screen, as on the trade screen.
    var menuIcon: (String) -> NSImage? = { _ in nil }
    let onClose: () -> Void

    /// What the rule windows ask, before anything is sent.
    enum Picking: Equatable {
        case level(TradeTrainer)
        case size(TradeTrainer, LinkBattleRule)
    }

    @State private var managingBlocks = false
    @State private var cursor = 0
    @State private var picking: Picking?
    /// Dialogue pages the player reads through before going back to `picking` (or the list).
    @State private var pages: [String] = []
    /// The result page being read, when this list shows the result: after a first record the Trainer Card line follows.
    @State private var resultPage = 0
    /// The trainer last picked from the list; it stays marked while the windows ask about the battle.
    @State private var chosen: TradeTrainer?

    init(center: LinkBattleCenter, game: TrainerGame, isPanelVisible: @escaping () -> Bool = { true },
         menuIcon: @escaping (String) -> NSImage? = { _ in nil },
         onClose: @escaping () -> Void, picking: Picking? = nil, pages: [String] = []) {
        self.center = center; self.game = game; self.isPanelVisible = isPanelVisible; self.menuIcon = menuIcon; self.onClose = onClose
        _picking = State(initialValue: picking); _pages = State(initialValue: pages)
        // As `pick` does: the size window starts on the first size the party can enter.
        if case .size = picking {
            _cursor = State(initialValue: [LinkBattleSize.three, .six, .free].firstIndex { $0.allowsParty(count: game.pokemon.count) } ?? 0)
        }
        if center.session?.phase == .incoming { _cursor = State(initialValue: Self.incomingCursor) }
    }

    /// An incoming question starts on No, as the forfeit question does: it can replace a window the player was
    /// pressing Enter in.
    static let incomingCursor = 1

    private var session: LinkBattleSession? { center.session }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSTrainerCardArt(name: "lower-background")
            content
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        .onAppear { center.open() }
        // The battle itself moves to the battle screen; leaving that asks to forfeit there.
        .onDisappear { if isPanelVisible(), center.engine == nil { center.close() } }
        .onChange(of: session?.phase) { _, phase in
            managingBlocks = false
            cursor = phase == .incoming ? Self.incomingCursor : 0; picking = nil; pages = []; resultPage = 0
        }
        .onChange(of: lobbyIDs) { old, new in
            guard session == nil, !managingBlocks, !isAsking else { return }
            cursor = NearbyPage.relocated(cursor, from: old, to: new)
        }
        .gameKeyboard(priority: 20, handle: handle)
    }

    @ViewBuilder private var content: some View {
        if managingBlocks {
            NearbyBlockPanel(nearby: center.nearby, blocked: game.blockedTraders, names: game.blockedTrainerNames,
                             incoming: session?.phase == .incoming ? session?.peer : nil,
                             save: center.setBlocked) {
                managingBlocks = false
                cursor = session?.phase == .incoming ? 1 : 0
            }
        } else if let block = game.linkBattleBlocker, session == nil {
            dialogue(block.message, buttons: [(L10n.t("돌아가기"), onClose)])
        } else if let session {
            switch session.phase {
            case .requesting:
                dialogue(L10n.t("{name}의 응답을 기다리고 있습니다...", ["name": session.peer.name]), peer: session.peer,
                         buttons: [(L10n.t("그만두기"), center.cancel)])
            case .incoming:
                dialogue(Self.incomingText(session), peer: session.peer,
                         buttons: [(L10n.t("예"), { center.answer(true) }), (L10n.t("아니요"), { center.answer(false) }),
                                   (L10n.t("차단"), { managingBlocks = true })])
            case .choosingEntries:
                HGSSLinkBattleEntryScreen(party: game.pokemon, size: session.size, rule: session.rule, waiting: session.isReady,
                                          menuIcon: menuIcon, onConfirm: center.enter, onCancel: center.cancel)
            case .exchangingParties, .battling, .finished(nil):
                // Until the parties arrive; the battle screen takes over from the first turn.
                dialogue(L10n.t("통신 중입니다.\n잠시 기다려 주십시오..."), peer: session.peer, buttons: [])
            case .finished(let outcome?):
                let lines = resultLines(outcome, session: session)
                dialogue(lines[min(resultPage, lines.count - 1)], peer: session.peer,
                         buttons: [(L10n.t("확인"), { readResult(outcome, session: session) })])
            case .ended(let ending):
                dialogue(Self.text(for: ending, session: session), peer: session.peer,
                         buttons: [(L10n.t("확인"), center.dismissEnding)])
            }
        } else {
            lobby
            if let page = pages.first {
                dialogueBox(page, buttons: []).background(Color.black.opacity(0.001))
            } else if let picking {
                ruleWindow(picking)
            }
        }
    }

    // MARK: Words

    static func ruleName(_ rule: LinkBattleRule) -> String {
        rule == .single ? L10n.t("싱글배틀") : L10n.t("플랫배틀")
    }

    static func sizeName(_ size: LinkBattleSize) -> String {
        switch size {
        case .three: "3vs3"
        case .six: "6vs6"
        case .free: L10n.t("자유")
        }
    }

    static func incomingText(_ session: LinkBattleSession) -> String {
        L10n.t("{name}에게서 연락이 왔습니다.\n{mode}({size})을 시작하겠습니까?",
               ["name": session.peer.name, "mode": ruleName(session.rule), "size": sizeName(session.size)])
    }

    /// "3승 1패", with draws "3승 1패 1무"; nothing yet is "첫 대전".
    static func recordText(_ record: LinkBattleRecord?) -> String {
        guard let record, record.wins + record.losses + record.draws > 0 else { return L10n.t("첫 대전") }
        return totalsText(wins: record.wins, losses: record.losses, draws: record.draws)
    }

    static func totalsText(wins: Int, losses: Int, draws: Int) -> String {
        draws > 0 ? L10n.t("{wins}승 {losses}패 {draws}무", ["wins": "\(wins)", "losses": "\(losses)", "draws": "\(draws)"])
                  : L10n.t("{wins}승 {losses}패", ["wins": "\(wins)", "losses": "\(losses)"])
    }

    static func resultText(_ outcome: LinkBattleOutcome, peer: TradeTrainer, me: String) -> String {
        switch outcome {
        case .win: L10n.t("{me|은/는} {name}에게 이겼다!", names: ["me", "name"], ["me": me, "name": peer.name])
        case .loss: L10n.t("{me|은/는} {name}에게 졌다!", names: ["me", "name"], ["me": me, "name": peer.name])
        case .draw: L10n.t("{me|은/는} {name|과/와} 비겼다!", names: ["me", "name"], ["me": me, "name": peer.name])
        }
    }

    static func text(for ending: LinkBattleSession.Ending, session: LinkBattleSession) -> String {
        let name = session.peer.name
        switch ending {
        case .declined:
            switch session.declineReason {
            case .notEnoughPokemon: return L10n.t("{name}의 포켓몬 수가 이 규칙에 맞지 않아요.", ["name": name])
            case .busy: return L10n.t("{name|은/는} 지금 대전할 수 없어요.", names: ["name"], ["name": name])
            case .unavailable: return L10n.t("지금은 신청할 수 없어요.")
            case .retryLater: return L10n.t("잠시 후 다시 신청해 주세요.")
            case .refused, nil: return L10n.t("{name}에게 거절당했습니다...", ["name": name])
            }
        case .cancelled: return L10n.t("대전을 그만두었어요.")
        case .peerCancelled: return L10n.t("{name|이/가} 대전을 그만두었어요.", names: ["name"], ["name": name])
        case .disconnected:
            return session.engine == nil ? L10n.t("연결이 끊어졌어요.\n아무것도 바뀌지 않았어요.")
                                         : L10n.t("연결이 끊어졌어요. 이번 대전은 기록하지 않았어요.")
        case .timedOut: return L10n.t("답이 없어서 신청을 거두었어요.")
        case .versionMismatch: return L10n.t("대전하려면 두 Mac 모두 같은 버전으로 업데이트해 주세요.")
        case .desynced: return L10n.t("두 Mac의 대전 결과가 달라 이번 대전은 기록하지 않았어요.")
        case .refusedParty: return L10n.t("{name}의 포켓몬이 규칙에 맞지 않아요.\n대전을 끝내고 이 트레이너를 차단했어요.", ["name": name])
        case .peerVoided: return L10n.t("{name}의 Mac에서 대전을 이어 갈 수 없어 이번 대전은 기록하지 않았어요.", ["name": name])
        }
    }

    /// The Colosseum explanation (msg_0046 6, Single and Flat only) and one line for each size.
    static var explanation: [String] {
        [L10n.t("싱글배틀은 포켓몬을 1마리 이상 가진\n두 트레이너가 하는 배틀입니다."),
         L10n.t("트레이너마다 한 번에\n포켓몬 1마리로 싸웁니다."),
         L10n.t("플랫배틀은 레벨 50을 넘는\n포켓몬을 위한 배틀입니다."),
         L10n.t("모든 포켓몬이 배틀 동안\n레벨 50이 됩니다."),
         L10n.t("3vs3은 각자 포켓몬 3마리로 배틀합니다."),
         L10n.t("6vs6은 각자 포켓몬 6마리로 배틀합니다."),
         L10n.t("자유는 각자 포켓몬 1~6마리로 배틀합니다.\n두 트레이너의 수가 달라도 됩니다.")]
    }

    // MARK: Lobby

    /// Keep the selected Trainer Card on screen while choosing rules and party size.
    private var lobbyIDs: [UUID] { center.peers.map(\.id) }
    private var page: NearbyPage { NearbyPage(count: lobbyIDs.count, cursor: isAsking ? (lobbyIDs.firstIndex { $0 == focusedPeer?.id } ?? 0) : cursor) }

    private var shownPeers: [TradeTrainer] { Array(center.peers.dropFirst(page.start).prefix(NearbyPage.size)) }

    private var lobby: some View {
        let shown = shownPeers
        let totals = game.linkBattleTotals
        return ZStack(alignment: .topLeading) {
            heading(L10n.t("대전"))
            if !isAsking { NearbyPageButtons(page: page, cursor: $cursor) }
            if let me = game.tradeTrainer {
                HGSSTradeTrainerRow(trainer: me, caption: L10n.t("나"),
                                    record: Self.totalsText(wins: totals.wins, losses: totals.losses, draws: totals.draws))
                    .frame(width: 496).offset(x: 8, y: 36)
            }
            // An empty list says so once, in its own box below.
            if !center.peers.isEmpty { label(L10n.t("근처 트레이너")).offset(x: 12, y: 104) }
            ForEach(rowSlots, id: \.index) { slot, index in
                let peer = shown[index]
                let matches = center.versionMatches(peer)
                Button { choose(peer) } label: {
                    HGSSTradeTrainerRow(trainer: peer, selected: isAsking ? peer.id == focusedPeer?.id : cursor == page.start + index,
                                        record: matches ? Self.recordText(game.linkBattleRecords[peer.id]) : L10n.t("버전 다름"),
                                        dimmed: !matches)
                        .frame(width: 496)
                }
                .buttonStyle(.plain)
                // Not `.disabled`: that greys every row, the chosen one too.
                .allowsHitTesting(!isAsking)
                .onHover { if $0, !isAsking { cursor = page.start + index } }
                .offset(x: 8, y: CGFloat(126 + 68 * slot))
            }
            if center.peers.isEmpty {
                HGSSDialogueText(text: Self.emptyText(for: center.status), lines: 3)
                    .hgssDialoguePanel(height: HGSS.Metrics.dialogueLine * 3).frame(width: HGSS.Metrics.canvas.width)
                    .offset(y: 150)
            }
            if !isAsking {
                strip(text: center.notice ?? (center.peers.count > shown.count
                        ? L10n.t("← →로 목록을 넘겨요.")
                        : center.peers.isEmpty ? "" : L10n.t("대전할 트레이너를 골라 주세요.")),
                      buttons: lobbyButtons, firstIndex: lobbyIDs.count)
            }
        }
    }

    @MainActor static func emptyText(for status: TradeLinkStatus) -> String {
        switch status {
        case .searching where HGSSTradeScreen.guidesFirewall:
            L10n.t("근처에 대전할 수 있는 트레이너가 없어요.\n같은 Wi‑Fi인지, 시스템 설정 > 네트워크 > 방화벽에서\nPokeAIlday 연결이 허용됐는지 확인해 주세요.")
        case .searching: L10n.t("근처에 대전할 수 있는 트레이너가 없어요.\n같은 Wi‑Fi에서 상대가 앱을 켰는지 확인해 주세요.")
        default: HGSSTradeScreen.emptyText(for: status)
        }
    }

    private var lobbyButtons: [(String, () -> Void)] {
        let back = (L10n.t("돌아가기"), onClose)
        let manage: (String, () -> Void) = (L10n.t("차단 관리"), { managingBlocks = true })
        guard center.peers.isEmpty, let open = HGSSTradeScreen.settingsAction(for: center.status) else { return [manage, back] }
        return [(L10n.t("설정 열기"), open), manage, back]
    }

    private func choose(_ peer: TradeTrainer) {
        chosen = peer
        if center.versionMatches(peer) { pick(.level(peer)) }
        else { cursor = 0; pages = [L10n.t("대전하려면 두 Mac 모두 같은 버전으로 업데이트해 주세요.")] }
    }

    /// A window or a message box is open over the list.
    private var isAsking: Bool { picking != nil || !pages.isEmpty }

    private var focusedPeer: TradeTrainer? {
        switch picking {
        case .level(let peer)?, .size(let peer, _)?: peer
        case nil: chosen
        }
    }

    /// Which list row sits in which slot. With a box open it covers the third slot, so two rows show,
    /// keeping the chosen trainer in view.
    private var rowSlots: [(slot: Int, index: Int)] {
        let shown = shownPeers
        guard isAsking, shown.count > 2 else { return shown.indices.map { ($0, $0) } }
        let focus = shown.firstIndex { $0.id == focusedPeer?.id } ?? 0
        let start = max(0, focus - 1)
        return [(0, start), (1, start + 1)]
    }

    // MARK: Rule windows

    private struct Option {
        let title: String
        var dimmed = false
        let action: () -> Void
    }

    private func options(_ picking: Picking) -> [Option] {
        switch picking {
        case .level(let peer):
            [Option(title: Self.ruleName(.single)) { pick(.size(peer, .single)) },
             Option(title: Self.ruleName(.flat)) { pick(.size(peer, .flat)) },
             Option(title: L10n.t("설명 듣기")) { pages = Self.explanation },
             Option(title: L10n.t("그만두기")) { pick(nil) }]
        case .size(let peer, let rule):
            [LinkBattleSize.three, .six, .free].map { size in
                let fits = size.allowsParty(count: game.pokemon.count)
                return Option(title: Self.sizeName(size), dimmed: !fits) {
                    if fits { pick(nil); center.request(peer, rule: rule, size: size) }
                    else { pages = [LinkBattleCenter.partyNeeded(size)] }
                }
            } + [Option(title: L10n.t("그만두기")) { pick(nil) }]
        }
    }

    /// Opens a window with the cursor on its first option that can be chosen.
    private func pick(_ next: Picking?) {
        let previous = focusedPeer?.id
        picking = next
        cursor = next.flatMap { options($0).firstIndex { !$0.dimmed } } ?? previous.flatMap { lobbyIDs.firstIndex(of: $0) } ?? 0
    }

    /// The field list window at the right above the dialogue box, as at the Colosseum counter.
    private func ruleWindow(_ picking: Picking) -> some View {
        let options = options(picking)
        let question: String = if case .level = picking { L10n.t("어떤 배틀 모드로 하겠습니까?") } else { L10n.t("몇 마리로 배틀하겠습니까?") }
        return ZStack(alignment: .topLeading) {
            HGSSContextMenuWindow(titles: options.map(\.title), selectedIndex: cursor,
                                  isDimmed: { options[$0].dimmed }, width: HGSS.ds(84),
                                  accessibilityLabel: question) { options[$0].action() }
                .frame(width: 512, height: 280, alignment: .bottomTrailing)
                .padding(.trailing, 12)
            dialogueBox(question, buttons: [])
        }
    }

    // MARK: Shared pieces (the trade screen's)

    private func heading(_ text: String) -> some View {
        label(text, size: 11).offset(x: 12, y: 8)
    }

    private func label(_ text: String, size: CGFloat = 9) -> some View {
        Text(text).font(HGSS.font(HGSS.ds(size))).foregroundStyle(Color.white)
            .shadow(color: HGSSTrainerCardScreen.ink, radius: 0, x: 2, y: 2)
    }

    private func dialogue(_ text: String, peer: TradeTrainer? = nil, buttons: [(String, () -> Void)]) -> some View {
        ZStack(alignment: .topLeading) {
            heading(L10n.t("대전"))
            if let peer {
                HGSSTradeTrainerRow(trainer: peer, record: Self.recordText(game.linkBattleRecords[peer.id]))
                    .frame(width: 496).offset(x: 8, y: 100)
            }
            dialogueBox(text, buttons: buttons)
        }
    }

    private func dialogueBox(_ text: String, buttons: [(String, () -> Void)]) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            HGSSDialogueText(text: text).hgssDialoguePanel()
            if !buttons.isEmpty {
                HGSSContextMenuWindow(titles: buttons.map(\.0), selectedIndex: cursor, width: HGSS.ds(44),
                                      accessibilityLabel: text) { buttons[$0].1() }
            }
        }
        // Edge to edge like `HGSSDialogueWindow` (user report 2026-12-06: gaps on both sides).
        .frame(width: 512, height: 384, alignment: .bottom)
    }

    private func strip(text: String, buttons: [(String, () -> Void)], firstIndex: Int) -> some View {
        HStack(spacing: 8) {
            label(text).hgssFit(lines: 2).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(buttons.enumerated()), id: \.offset) { index, button in
                Button(button.0, action: button.1)
                    .buttonStyle(HGSSButtonStyle(selected: cursor == firstIndex + index, minimumHeight: HGSS.ds(18)))
                    .onHover { if $0 { cursor = firstIndex + index } }
            }
        }
        .frame(width: 496, height: 44).offset(x: 8, y: 336)
    }

    // MARK: Keyboard

    /// Every step is one column of choices; arrows walk it and Enter picks.
    private var actions: [() -> Void] {
        if game.linkBattleBlocker != nil, session == nil { return [onClose] }
        guard let session else {
            if !pages.isEmpty { return [{ pages.removeFirst() }] }
            if let picking { return options(picking).map(\.action) }
            return center.peers.map { peer in { choose(peer) } } + lobbyButtons.map(\.1)
        }
        switch session.phase {
        case .requesting, .choosingEntries: return [center.cancel]
        case .incoming: return [{ center.answer(true) }, { center.answer(false) }, { managingBlocks = true }]
        case .exchangingParties, .battling, .finished(nil): return []
        case .finished(let outcome?): return [{ readResult(outcome, session: session) }]
        case .ended: return [center.dismissEnding]
        }
    }

    /// The result pages (a forfeit first), then the Trainer Card line once after this save's first record, as on the
    /// battle screen.
    private func resultLines(_ outcome: LinkBattleOutcome, session: LinkBattleSession) -> [String] {
        LinkBattlePresentation.resultPages(outcome, peer: session.peer, me: game.trainer?.name ?? "",
                                           peerForfeited: LinkBattlePresentation.peerForfeited(session))
            + LinkBattlePresentation.battlePointsPage(center.savedBattlePoints, me: game.trainer?.name ?? "")
            + (center.savedFirstRecord ? LinkBattlePresentation.recordNotice : [])
    }

    private func readResult(_ outcome: LinkBattleOutcome, session: LinkBattleSession) {
        if resultPage + 1 < resultLines(outcome, session: session).count { resultPage += 1 } else { center.dismissEnding() }
    }

    private func handle(_ key: GameKey) -> Bool {
        if managingBlocks { return false }
        if session == nil, !isAsking, game.linkBattleBlocker == nil, page.last > 0,
           key == .left || key == .right {
            cursor = page.next(key == .left ? -1 : 1)
            return true
        }
        // The entry screen and the summary it opens take every key of this phase.
        if session?.phase == .choosingEntries { return false }
        let actions = actions
        switch key {
        case .up, .left, .down, .right:
            guard !actions.isEmpty else { return true }
            let step = key == .up || key == .left ? actions.count - 1 : 1
            cursor = (min(cursor, actions.count - 1) + step) % actions.count
        case .confirm:
            if !actions.isEmpty { actions[min(cursor, actions.count - 1)]() }
        case .cancel, .back:
            if !pages.isEmpty { pages.removeFirst() }
            else if picking != nil { pick(nil) }
            else if let session {
                switch session.phase {
                case .requesting, .choosingEntries: center.cancel()
                case .incoming: center.answer(false)
                case .finished(let outcome?): readResult(outcome, session: session)
                case .ended: center.dismissEnding()
                default: break
                }
            } else { onClose() }
        default: return false
        }
        return true
    }
}
