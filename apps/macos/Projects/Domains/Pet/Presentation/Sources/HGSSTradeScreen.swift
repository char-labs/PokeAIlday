import PetDomain
import SwiftUI

/// A trainer as the trade screen lists them: the Trainer Card's picture, name and ID No. on a card-coloured strip.
struct HGSSTradeTrainerRow: View {
    let trainer: TradeTrainer
    var caption: String? = nil
    var selected = false
    /// The battle list's score against this trainer. With it the ID moves under the name so the score fits on the right.
    var record: String? = nil
    /// A trainer who cannot be asked (another app version) is drawn under a slate wash.
    var dimmed = false

    /// The card art's own reds (palette 0 of a/0/4/9).
    static let cardFill = Color(red: 255 / 255, green: 173 / 255, blue: 156 / 255)
    static let cardBand = Color(red: 255 / 255, green: 206 / 255, blue: 197 / 255)
    static let cardEdge = Color(red: 214 / 255, green: 82 / 255, blue: 41 / 255)

    var body: some View {
        HStack(spacing: 12) {
            // The picture frame of the card layer (x 170…238, y 48…120), shown from the head down.
            HGSSTrainerCardArt(name: trainer.appearance == .male ? "card-trainer-male" : "card-trainer-female")
                .frame(width: 512, height: 384).offset(x: -344, y: -100)
                .frame(width: 72, height: 52, alignment: .topLeading).clipped()
            VStack(alignment: .leading, spacing: 4) {
                if let caption, record == nil {
                    Text(caption).font(HGSS.font(HGSS.ds(8))).foregroundStyle(Self.cardEdge)
                }
                Text(trainer.name).font(HGSS.font(HGSS.ds(11))).foregroundStyle(HGSSTrainerCardScreen.ink)
                if record != nil {
                    HStack(spacing: 8) {
                        if let caption { Text(caption).foregroundStyle(Self.cardEdge) }
                        idNumber
                    }
                    .font(HGSS.font(HGSS.ds(8)))
                }
            }
            // Names are at most seven letters: they keep their width and the score shrinks instead.
            .fixedSize(horizontal: record != nil, vertical: false)
            Spacer(minLength: 0)
            if let record {
                Text(record).font(HGSS.font(HGSS.ds(10))).foregroundStyle(HGSSTrainerCardScreen.ink)
                    .hgssFit(minimumScale: HGSS.Fit.tight)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Self.cardBand, in: HGSSFrame(radius: 6))
            } else {
                idNumber
                    .font(HGSS.font(HGSS.ds(10)))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Self.cardBand, in: HGSSFrame(radius: 6))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 60)
        .background(Self.cardFill, in: HGSSFrame(radius: 6))
        .overlay { if dimmed { HGSSFrame(radius: 6).fill(HGSS.slate.opacity(0.6)) } }
        .overlay { HGSSFrame(radius: 6).stroke(selected ? Color.white : Self.cardEdge, lineWidth: selected ? 3 : 2) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("{name}, ID {id}", ["name": trainer.name, "id": trainer.idText]))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var idNumber: some View {
        HStack(spacing: 8) {
            Text("ID No.").foregroundStyle(HGSSTrainerCardScreen.ink.opacity(0.75))
            Text(trainer.idText).foregroundStyle(HGSSTrainerCardScreen.ink)
        }
    }
}

/// Nearby trade (spec 2026-11-22-local-network-trade): find a trainer by their card, put up one Pokémon each,
/// and settle once both confirm the pair.
struct HGSSTradeScreen: View {
    let center: TradeCenter
    let game: TrainerGame
    /// The species icon drawn at the given side length; the party row and the offer box use different sizes.
    let icon: (String, CGFloat) -> AnyView
    let sprite: (String) -> NSImage?
    /// Whether the panel is on screen. A hidden panel keeps the trade; leaving this screen ends it.
    var isPanelVisible: () -> Bool = { true }
    let onClose: () -> Void
    private enum CursorInput: Equatable { case mouse, keyboard }
    @State private var managingBlocks = false
    @State private var cursor = 0
    @State private var cursorInput: CursorInput?
    @State private var notice: String?

    private var session: TradeSession? { center.session }
    private var focusedPokemonID: UUID? {
        guard cursorInput != nil, !center.isHidden, game.tradeBlock == nil,
              session?.canOffer == true, game.pokemon.indices.contains(cursor) else { return nil }
        return game.pokemon[cursor].id
    }

    var body: some View {
        Group {
            if let done = center.completed {
                // The swap is saved; the original two-screen trade sequence plays it back.
                HGSSTradeSequenceView(sending: done.given, receiving: done.received, peerName: done.peer.name,
                                      sprite: sprite, onFinish: finishTrade)
                    .id(done.received.id)
            } else {
                ZStack(alignment: .topLeading) {
                    HGSSTrainerCardArt(name: "lower-background")
                    content
                }
                .frame(width: 512, height: 384, alignment: .topLeading)
                .clipped()
            }
        }
        .environment(\.colorScheme, .light)
        .onAppear { center.open() }
        .onDisappear { if isPanelVisible() { center.close() } }
        .onChange(of: session?.phase, initial: true) { _, phase in
            // As in a battle, Enter already in flight must not accept an unsolicited request.
            managingBlocks = false
            unblockID = nil
            cursor = phase == .incoming ? 1 : 0
            cursorInput = nil
            notice = nil
        }
        .onChange(of: center.isHidden) { _, hidden in if hidden { cursorInput = nil } }
        .onChange(of: focusedPokemonID) { _, id in center.previewFocus(on: id) }
        .onChange(of: lobbyIDs) { old, new in
            guard session == nil, !managingBlocks else { return }
            cursor = NearbyPage.relocated(cursor, from: old, to: new)
        }
        .gameKeyboard(priority: 20, handle: handle)
    }

    @ViewBuilder private var content: some View {
        if managingBlocks {
            NearbyBlockPanel(nearby: center.nearby, blocked: game.blockedTraders, names: game.blockedTrainerNames, directID: unblockID,
                             incoming: session?.phase == .incoming ? session?.peer : nil,
                             save: center.setBlocked) {
                managingBlocks = false
                unblockID = nil
                cursor = session?.phase == .incoming ? 1 : 0
            }
        } else if let block = game.tradeBlock {
            dialogue(block.message, buttons: [(L10n.t("돌아가기"), onClose)])
        } else if let session {
            switch session.phase {
            case .requesting:
                dialogue(L10n.t("{name}의 답을 기다리고 있어요…", ["name": session.peer.name]), peer: session.peer,
                         buttons: [(L10n.t("그만두기"), center.cancel)])
            case .incoming:
                dialogue(L10n.t("{name|이/가} 교환을 신청했어요.\n교환할까요?", ["name": session.peer.name]), peer: session.peer,
                         buttons: [(L10n.t("예"), center.accept), (L10n.t("아니요"), center.decline),
                                   (L10n.t("차단"), { managingBlocks = true })])
            case .choosing, .settled:
                choosing(session)
            case .ended(let ending):
                dialogue(Self.text(for: ending, peer: session.peer), peer: session.peer, buttons: [(L10n.t("확인"), center.dismissEnding)])
            }
        } else {
            lobby
        }
    }

    static func text(for ending: TradeSession.Ending, peer: TradeTrainer) -> String {
        switch ending {
        case .unavailable(.busy): L10n.t("상대가 지금 통신할 수 없어요.")
        case .unavailable(.unavailable): L10n.t("지금은 신청할 수 없어요.")
        case .unavailable(.retryLater): L10n.t("잠시 후 다시 신청해 주세요.")
        case .declined: L10n.t("{name|이/가} 교환을 거절했어요.", ["name": peer.name])
        case .cancelled: L10n.t("교환을 그만두었어요.")
        case .peerCancelled: L10n.t("{name|이/가} 교환을 그만두었어요.", ["name": peer.name])
        case .disconnected: L10n.t("연결이 끊어졌어요.\n아무것도 바뀌지 않았어요.")
        case .timedOut: L10n.t("답이 없어서 신청을 거두었어요.")
        // Their Pokémon broke the rules: the trade ended and this trainer is now blocked.
        case .failed(.illegalPokemon): L10n.t("{name}의 포켓몬이 규칙에 맞지 않아요.\n교환을 끝내고 이 트레이너를 차단했어요.", ["name": peer.name])
        case .failed(let rejection): rejection.message
        }
    }

    // MARK: Lobby

    @State private var unblockID: UUID?
    private var lobbyIDs: [UUID] { lobbyRows.map { $0.trainer.id } }
    private var page: NearbyPage { NearbyPage(count: lobbyIDs.count, cursor: cursor) }

    private var lobby: some View {
        let shown = lobbyRows.dropFirst(page.start).prefix(NearbyPage.size)
        let nearbyCount = center.peers.count + center.blockedPeers.count
        return ZStack(alignment: .topLeading) {
            heading(L10n.t("교환"))
            NearbyPageButtons(page: page, cursor: $cursor)
            if let me = game.tradeTrainer {
                HGSSTradeTrainerRow(trainer: me, caption: L10n.t("나")).frame(width: 496).offset(x: 8, y: 36)
            }
            label(nearbyCount > 0 ? L10n.t("근처 트레이너") : center.status == .searching ? L10n.t("근처 트레이너를 찾고 있어요…") : "")
                .offset(x: 12, y: 104)
            ForEach(Array(shown.enumerated()), id: \.element.trainer.id) { index, row in
                Button { choose(row) } label: {
                    HGSSTradeTrainerRow(trainer: row.trainer, caption: row.blocked ? L10n.t("차단한 트레이너") : nil, selected: cursor == page.start + index)
                        .frame(width: 496).opacity(row.blocked ? 0.6 : 1)
                }
                .buttonStyle(.plain)
                .disabled(game.unsettledTrade != nil && !row.blocked)
                .onHover { if $0 { cursor = page.start + index } }
                .offset(x: 8, y: CGFloat(126 + 68 * index))
            }
            if nearbyCount == 0 {
                HGSSDialogueText(text: Self.emptyText(for: center.status), lines: 3)
                    .hgssDialoguePanel(height: HGSS.Metrics.dialogueLine * 3).frame(width: HGSS.Metrics.canvas.width)
                    .offset(y: 150)
            }
            strip(text: game.unsettledTrade != nil ? TradeRejection.pendingTrade.message : center.notice ?? (nearbyCount > shown.count
                    ? L10n.t("← →로 목록을 넘겨요.")
                    : center.peers.isEmpty ? "" : L10n.t("교환할 상대를 골라 주세요.")),
                  buttons: lobbyButtons, firstIndex: lobbyIDs.count)
        }
    }

    /// Trainers to ask first, followed by blocked cards.
    private var lobbyRows: [(trainer: TradeTrainer, blocked: Bool)] {
        center.peers.map { ($0, false) } + center.blockedPeers.map { ($0, true) }
    }

    private func choose(_ row: (trainer: TradeTrainer, blocked: Bool)) {
        if row.blocked { unblockID = row.trainer.id; managingBlocks = true }
        else { center.request(row.trainer) }
    }

    /// macOS 14 has no local network permission (it came with macOS 15), but its firewall can refuse the link, so an
    /// empty lobby there points to the firewall instead (spec 2026-12-14-sonoma-link-lobby-guide).
    @MainActor static var guidesFirewall = !ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0))

    @MainActor static func emptyText(for status: TradeLinkStatus) -> String {
        switch status {
        case .searching where guidesFirewall:
            L10n.t("근처에 교환할 수 있는 트레이너가 없어요.\n같은 Wi‑Fi인지, 시스템 설정 > 네트워크 > 방화벽에서\nPokeAIlday 연결이 허용됐는지 확인해 주세요.")
        case .searching: L10n.t("근처에 교환할 수 있는 트레이너가 없어요.\n같은 Wi‑Fi에서 상대가 앱을 켰는지 확인해 주세요.")
        case .permissionDenied: L10n.t("로컬 네트워크 접근이 꺼져 있어요.\n개인정보 보호 및 보안 > 로컬 네트워크에서 켜 주세요.")
        case .unavailable: L10n.t("네트워크에 연결할 수 없어요.\nWi‑Fi 연결을 확인해 주세요.")
        }
    }

    private var lobbyButtons: [(String, () -> Void)] {
        let back = (L10n.t("돌아가기"), onClose)
        let manage: (String, () -> Void) = (L10n.t("차단 관리"), { managingBlocks = true })
        guard center.peers.isEmpty, let open = Self.settingsAction(for: center.status) else { return [manage, back] }
        return [(L10n.t("설정 열기"), open), manage, back]
    }

    /// What **설정 열기** beside an empty lobby opens, if settings can help: the local network permission, or on macOS
    /// 14 the Network settings that list the firewall (its own pane has no link there).
    @MainActor static func settingsAction(for status: TradeLinkStatus) -> (() -> Void)? {
        switch status {
        case .permissionDenied: { open("x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork") }
        case .searching where guidesFirewall: { open("x-apple.systempreferences:com.apple.Network-Settings.extension") }
        default: nil
        }
    }

    private static func open(_ settings: String) {
        if let url = URL(string: settings) { NSWorkspace.shared.open(url) }
    }

    // MARK: Choosing

    private func choosing(_ session: TradeSession) -> some View {
        let party = game.pokemon
        let peerStatus: String? = if session.phase != .choosing { nil }
        else if session.theirOffer == nil { L10n.t("고르는 중") }
        else if session.myOffer == nil { L10n.t("제시함") }
        else { L10n.t("확인 대기") }
        return ZStack(alignment: .topLeading) {
            heading(L10n.t("{name|과/와} 교환", ["name": session.peer.name]))
            ForEach(Array(party.enumerated()), id: \.element.id) { index, pokemon in
                let offered = session.myOffer?.id == pokemon.id
                Button { choose(pokemon) } label: {
                    HStack(spacing: 6) {
                        icon(pokemon.appearanceName, 40)
                        Text(PokemonDisplayName.name(of: pokemon)).hgssFit()
                        Spacer(minLength: 0)
                        Text("Lv.\(pokemon.progression.profile.level)")
                    }
                    .font(HGSS.font(HGSS.ds(9)))
                    .foregroundStyle(HGSS.ink)
                    .padding(.horizontal, 8)
                    .frame(width: 236, height: 44)
                    .background(offered ? HGSSTradeTrainerRow.cardBand : Color.white.opacity(0.92), in: HGSSFrame(radius: 4))
                    .overlay { HGSSFrame(radius: 4).stroke(cursor == index ? Color.white : HGSS.ink, lineWidth: cursor == index ? 3 : 1) }
                    .opacity(pokemon.hp > 0 && pokemon.followsGameRules && (session.peerAcceptsVoltTackle || !pokemon.knowsVoltTackle)
                              && (session.peerAcceptsJohto || pokemon.isReadableByKantoApps) ? 1 : 0.6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!session.canOffer)
                .onHover { hovering in
                    if hovering { cursor = index; cursorInput = .mouse }
                    else if cursor == index, cursorInput == .mouse { cursorInput = nil }
                }
                .accessibilityAddTraits(offered ? .isSelected : [])
                .offset(x: 8, y: CGFloat(36 + 48 * index))
            }
            offerBox(L10n.t("나"), pokemon: session.myOffer, confirmed: session.iConfirmed).offset(x: 256, y: 36)
            offerBox(session.peer.name, pokemon: session.theirOffer, confirmed: session.theyConfirmed,
                     focus: session.theirFocusPreview, status: peerStatus, iconSize: HGSS.ds(28)).offset(x: 256, y: 188)
            strip(text: notice ?? status(session),
                  buttons: session.phase == .settled ? [] : [(L10n.t("교환한다"), { if session.canConfirm { center.confirm() } }), (L10n.t("그만두기"), center.cancel)],
                  firstIndex: party.count, disabledFirst: !session.canConfirm)
        }
    }

    private func status(_ session: TradeSession) -> String {
        if session.phase == .settled { return L10n.t("교환하고 있어요…") }
        if session.myOffer == nil {
            return session.supportsFocusPreview
                ? L10n.t("가리키는 포켓몬은 상대에게 보여요.")
                : L10n.t("보낼 포켓몬을 골라 주세요.")
        }
        if session.theirOffer == nil { return L10n.t("{name|이/가} 포켓몬을 고르고 있어요…", ["name": session.peer.name]) }
        if session.iConfirmed { return L10n.t("{name}의 확인을 기다리고 있어요…", ["name": session.peer.name]) }
        // Spec 2026-12-17 Johto §3: say before confirming that the received Pokémon evolves and uses its item up.
        if let offer = session.theirOffer,
           let evolution = KantoSpecies.heldItemTradeEvolution(of: offer.name, holding: offer.heldItem) {
            return L10n.t("받으면 {target|으로/로} 진화하고\n{item|은/는} 없어져요.",
                          ["target": PokemonDisplayName.name(for: evolution.target.name), "item": evolution.item.displayName])
        }
        if session.theyConfirmed { return L10n.t("{name|이/가} 확인했어요. 교환할까요?", ["name": session.peer.name]) }
        return L10n.t("이 포켓몬들을 교환할까요?")
    }

    /// HGSS evolves a traded Pokémon right after the trade: leaving for the Lounge is what starts the evolution scene.
    private func finishTrade() {
        center.finishTrade()
        if game.pendingEvolutionPokemonID != nil { onClose() }
    }

    private func choose(_ pokemon: GamePokemon) {
        guard session?.canOffer == true else { return }
        notice = center.offer(pokemon.id)?.message
    }

    private func offerBox(_ title: String, pokemon: GamePokemon?, confirmed: Bool, focus: KantoSpecies? = nil,
                          status: String? = nil, iconSize: CGFloat = HGSS.ds(32)) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).hgssFit()
                Spacer(minLength: 0)
                if confirmed {
                    Text(L10n.t("확인!")).foregroundStyle(HGSSTradeTrainerRow.cardEdge)
                } else if let focus {
                    HStack(spacing: HGSS.Metrics.inset) {
                        icon(focus.name, HGSS.ds(8)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(L10n.t("보는 중")).font(HGSS.font(HGSS.ds(6)))
                            Text(PokemonDisplayName.name(for: focus.name)).hgssFit()
                        }
                    }
                    .foregroundStyle(HGSSTradeTrainerRow.cardEdge)
                    .layoutPriority(1)
                } else if let status {
                    Text(status).hgssFit().foregroundStyle(HGSSTradeTrainerRow.cardEdge)
                }
            }
            .font(HGSS.font(HGSS.ds(8)))
            if let pokemon {
                icon(pokemon.appearanceName, iconSize)
                Text(PokemonDisplayName.name(of: pokemon)).font(HGSS.font(HGSS.ds(10))).hgssFit()
                Text("Lv.\(pokemon.progression.profile.level)").font(HGSS.font(HGSS.ds(9)))
            } else {
                Spacer(minLength: 0)
                Text("?").font(HGSS.font(HGSS.ds(16))).foregroundStyle(HGSS.ink.opacity(0.4))
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(HGSS.ink)
        .padding(8)
        .frame(width: 248, height: 144)
        .background(Color.white.opacity(0.92), in: HGSSFrame(radius: 6))
        .overlay { HGSSFrame(radius: 6).stroke(confirmed ? HGSSTradeTrainerRow.cardEdge : HGSS.ink, lineWidth: 2) }
        .accessibilityElement(children: .combine)
    }

    // MARK: Shared pieces

    private func heading(_ text: String) -> some View {
        label(text, size: 11).offset(x: 12, y: 8)
    }

    private func label(_ text: String, size: CGFloat = 9) -> some View {
        Text(text).font(HGSS.font(HGSS.ds(size))).foregroundStyle(Color.white)
            .shadow(color: HGSSTrainerCardScreen.ink, radius: 0, x: 2, y: 2)
    }

    private func dialogue(_ text: String, peer: TradeTrainer? = nil, buttons: [(String, () -> Void)]) -> some View {
        ZStack(alignment: .topLeading) {
            heading(L10n.t("교환"))
            if let peer { HGSSTradeTrainerRow(trainer: peer).frame(width: 496).offset(x: 8, y: 100) }
            dialogueBox(text, buttons: buttons)
        }
    }

    private func dialogueBox(_ text: String, buttons: [(String, () -> Void)]) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            HGSSDialogueText(text: text).hgssDialoguePanel()
            VStack(spacing: HGSS.Metrics.inset) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { index, button in
                    Button(action: button.1) { Text(button.0).frame(maxWidth: .infinity) }
                        .buttonStyle(HGSSButtonStyle(selected: cursor == index))
                        .onHover { if $0 { cursor = index } }
                }
            }
            .frame(width: 112)
        }
        // Edge to edge like `HGSSDialogueWindow` (user report 2026-12-06: gaps on both sides).
        .frame(width: 512, height: 384, alignment: .bottom)
    }

    /// The bottom strip: a status line and the screen's buttons, which follow the list in cursor order.
    private func strip(text: String, buttons: [(String, () -> Void)], firstIndex: Int, disabledFirst: Bool = false) -> some View {
        HStack(spacing: 8) {
            label(text).hgssFit(lines: 2).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(buttons.enumerated()), id: \.offset) { index, button in
                Button(button.0, action: button.1)
                    .buttonStyle(HGSSButtonStyle(selected: cursor == firstIndex + index, minimumHeight: HGSS.ds(18)))
                    .disabled(index == 0 && disabledFirst)
                    .onHover { if $0 { cursor = firstIndex + index } }
            }
        }
        .frame(width: 496, height: 44).offset(x: 8, y: 336)
    }

    // MARK: Keyboard

    /// Every step is one column of choices followed by its buttons; arrows walk it and Enter picks.
    private var actions: [() -> Void] {
        if center.completed != nil { return [finishTrade] }
        if game.tradeBlock != nil { return [onClose] }
        guard let session else {
            return lobbyRows.map { row in { choose(row) } } + lobbyButtons.map(\.1)
        }
        switch session.phase {
        case .requesting: return [center.cancel]
        case .incoming: return [center.accept, center.decline, { managingBlocks = true }]
        case .ended: return [center.dismissEnding]
        case .choosing, .settled:
            if session.phase == .settled { return [{}] }
            return game.pokemon.map { pokemon in { choose(pokemon) } } + [{ if session.canConfirm { center.confirm() } }, center.cancel]
        }
    }

    private func handle(_ key: GameKey) -> Bool {
        if managingBlocks { return false }
        if session == nil, game.tradeBlock == nil, page.last > 0,
           key == .left || key == .right {
            cursor = page.next(key == .left ? -1 : 1)
            return true
        }
        let actions = actions
        switch key {
        case .up, .left:
            cursor = (min(cursor, actions.count - 1) + actions.count - 1) % actions.count
            cursorInput = .keyboard
        case .down, .right:
            cursor = (min(cursor, actions.count - 1) + 1) % actions.count
            cursorInput = .keyboard
        case .confirm: actions[min(cursor, actions.count - 1)]()
        case .cancel, .back:
            if center.completed != nil { finishTrade() }
            else if session?.phase == .settled { break }
            else if session?.phase == .incoming { center.decline() }
            else if let session, !session.isOver { center.cancel() }
            else if session != nil { center.dismissEnding() }
            else { onClose() }
        default: return false
        }
        return true
    }
}
