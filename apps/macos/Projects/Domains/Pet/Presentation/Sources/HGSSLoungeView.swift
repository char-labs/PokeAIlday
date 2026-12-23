import AppKit
import PetDomain
import SwiftUI

/// The Lounge field (docs/specs/2026-12-01-lounge-one-room.md): walk the one room with the arrow keys or the mouse,
/// and use the staff, the PC, the TV and the vending machine; the link counters walk you in first. Services open the
/// existing screens; the walker keeps the place for the return.
struct HGSSLoungeView: View {
    @Binding var walker: LoungeWalker
    /// `lounge-actor-hero` or `lounge-actor-heroine`, from the Trainer Card.
    let playerSheet: String
    let playerName: String
    let healProgress: () -> Double
    let onHeal: () -> CenterHealOutcome
    let money: () -> Int
    /// The Mart's vending machine; the cans and the money are saved together.
    let onVend: (InventoryItem) -> VendingOutcome
    let onUse: (LoungeService) -> Void
    /// Left through a doormat that leads out of the Lounge; the field is black by now.
    let onLeave: () -> Void
    /// The first visit's note is still owed on this Mac; `onIntroShown` records it once it shows.
    var introPending = false
    var onIntroShown: () -> Void = {}
    /// The balls the heal puts on the machine: the party's size (spec 2026-12-01-lounge-center-heal-animation).
    var partyCount: () -> Int = { 1 }
    /// The egg keeper (Johto stage 6): what he offers, and taking the egg (true when saved).
    var eggOffer: () -> EggOffer = { .unavailable }
    var onEgg: () -> Bool = { false }
    /// Talking to a facility, before its conversation (spec 2026-12-11-lounge-usage-analytics).
    var onFacility: (LoungeService) -> Void = { _ in }

    @Environment(\.hgssAssetBundle) private var bundle
    @State private var renderer: HGSSLoungeRenderer?
    @State private var frame: NSImage?
    @State private var dialogue: LoungeDialogue?

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let frame {
                    Image(nsImage: frame).resizable().interpolation(.none)
                } else {
                    Color.black
                }
            }
            .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
            .overlay { Color.black.opacity(walker.darkness).allowsHitTesting(false) }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in click(location) }
            .accessibilityLabel(L10n.t("라운지"))
            if let dialogue { dialogueView(dialogue) }
            if let dialogue { fieldWindows(dialogue) }
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
        .clipped()
        // The ▶ cursors take the default ink; in Dark Mode they vanished on the white windows.
        .environment(\.colorScheme, .light)
        .onAppear {
            if renderer == nil { renderer = HGSSLoungeRenderer(bundle: bundle) }
            // A heal cut short by closing the panel does not resume without its conversation.
            if dialogue == nil { walker.healing = nil }
            redraw()
            showIntroIfDue()
        }
        // Restarts whenever frames are needed again and stops with the view, so an idle arrow never ticks offscreen.
        .task(id: needsFrames) { if needsFrames { await tick() } }
        .gameKeyboard(priority: 20, handle: handle)
    }

    // MARK: Field

    private func redraw() {
        frame = renderer?.render(walker, sheet: playerSheet, healCharge: healProgress(),
                                 pcOn: dialogue?.then == .open(.pc)) ?? frame
    }

    private func handle(_ key: GameKey) -> Bool {
        // The escort and the heal take no input, Esc included (docs/specs/2026-12-01-lounge-one-room.md).
        if walker.escort != nil || walker.healing?.isRunning == true { return true }
        if dialogue != nil { return handleDialogue(key) }
        guard let layout = renderer?.layout else { return false }
        if let facing = LoungeFacing(key) {
            walker.press(facing, layout: layout, running: isRunHeld())
            afterInput()
            return true
        }
        // Space talks as Enter does, and held with an arrow it runs (docs/specs/2026-12-01-lounge-interactions-and-news.md).
        if key == .confirm {
            if !walker.isWalking, let spot = walker.facingSpot { use(spot) }
            return true
        }
        return false
    }

    private func click(_ location: CGPoint) {
        if walker.healing?.isRunning == true { return }
        if let current = dialogue { advance(current); return }
        guard let renderer else { return }
        let point = CGPoint(x: location.x / HGSS.ds(1), y: location.y / HGSS.ds(1))
        guard let tile = renderer.tile(at: point, walker: walker) else { return }
        if let event = walker.walk(to: tile, layout: renderer.layout) { handle(event) }
        afterInput()
    }

    private func afterInput() { redraw() }

    /// A conversation stops the field, the guides included, as the original's scripts lock every field object; the
    /// heal plays on during its own lines. The loop stays up through the heal's result line, so an Enter that hands the
    /// balls back before SwiftUI draws the line cannot leave `.task(id:)` without a loop.
    private var needsFrames: Bool {
        (dialogue == nil || walker.healing != nil) && (renderer.map { walker.needsFrames(layout: $0.layout) } ?? false)
    }

    private func tick() async {
        // Frames follow the clock, so a late wake-up catches up instead of slowing the walk.
        let start = Date()
        var done = 0
        while !Task.isCancelled, needsFrames {
            try? await Task.sleep(nanoseconds: 1_000_000_000 / 120)
            // A loop cancelled by a conversation must not wake to the heal it started and replay the time since `start`.
            guard !Task.isCancelled else { return }
            let due = Int(Date().timeIntervalSince(start) * 60)
            let look = walker.look
            while done < due, needsFrames, let layout = renderer?.layout {
                done += 1
                if let event = walker.advance(layout: layout, held: isHeld, running: isRunHeld) { handle(event) }
            }
            if walker.look != look { redraw() }
            showIntroIfDue()
        }
    }

    /// Once the entry fade is over, the first visit's note shows in the message box.
    private func showIntroIfDue() {
        guard introPending, dialogue == nil, !walker.isWarping else { return }
        dialogue = LoungeDialogue(pages: LoungeIntro.pages)
        onIntroShown()
    }

    private func handle(_ event: LoungeWalker.Event) {
        switch event {
        case .use(let spot): use(spot)
        case .left: onLeave()
        case .enteredLink(let service): onUse(service)
        // scr_seq_0003 _0216: msg_0040_00001 prints, and the machine runs under it.
        case .healTaken: dialogue = LoungeDialogue(pages: [L10n.t("그럼 포켓몬을 잠시 맡겠습니다.")])
        case .healDone:
            let line: String = switch onHeal() {
            case .healed: L10n.t("오래 기다리셨습니다!\n맡기신 포켓몬은 모두 건강해졌습니다.")
            case .alreadyHealthy: L10n.t("맡기신 포켓몬은 모두 건강합니다.")
            case .notReady: L10n.t("지금은 회복을 준비하고 있습니다.\n다음에 다시 와 주십시오.")
            case .notSaved: L10n.t("회복을 저장하지 못했습니다.\n포켓몬은 맡기기 전 그대로입니다.")
            }
            dialogue = LoungeDialogue(pages: [line], then: .handBack)
        // _02B2: NurseJoyBow, then msg_0040_00003.
        case .healBowed: dialogue = LoungeDialogue(pages: [L10n.t("또 오십시오!")])
        }
    }

    /// Holding an arrow keeps walking; a hidden panel, or one that lost the keyboard, lets go.
    private func isHeld(_ facing: LoungeFacing) -> Bool {
        let codes: [LoungeFacing: CGKeyCode] = [.up: 126, .down: 125, .left: 123, .right: 124]
        guard hasKeyboard, let code = codes[facing] else { return false }
        return CGEventSource.keyState(.combinedSessionState, key: code)
    }

    /// Running shoes: Space or Shift held, in place of HGSS's B.
    private func isRunHeld() -> Bool {
        hasKeyboard && (NSEvent.modifierFlags.contains(.shift) || CGEventSource.keyState(.combinedSessionState, key: 49))
    }

    /// The game panel is non-activating, so `NSApp.isActive` stays false while it takes the keys; ask for a key window.
    private var hasKeyboard: Bool { NSApp.windows.contains(where: \.isKeyWindow) }

    // MARK: Staff and PCs

    private func use(_ spot: LoungeSpot) {
        onFacility(spot.service)
        switch spot.service {
        case .guide(let guide):
            walker.turnGuide(toward: spot)
            redraw()
            dialogue = guide == .eggKeeper ? eggDialogue() : LoungeDialogue(pages: guide.pages)
        case .heal:
            let progress = healProgress()
            let ready = progress >= 1
            dialogue = LoungeDialogue(pages: [L10n.t("안녕하세요! 포켓몬센터입니다.\n지친 포켓몬의 체력을 회복시켜 드립니다."),
                                             ready ? L10n.t("포켓몬을 쉬게 하겠습니까?") : LoungeHealing.chargeLine(progress)]
                                      + (ready ? [] : [L10n.t("회복 기계는 시간이 지나거나\n트레이너님이 AI 작업을 하시면 충전됩니다."),
                                                       L10n.t("회복 기계 화면이 환하게 켜지면\n다시 와 주십시오.")]),
                                      asks: ready, then: ready ? .heal : .close)
        case .shop:
            dialogue = LoungeDialogue(pages: [L10n.t("어서 오세요!\n무엇을 도와드릴까요?")], then: .open(.shop))
        case .drinks:
            dialogue = vendingMenu()
        case .pc:
            dialogue = LoungeDialogue(pages: [L10n.t("{name|은/는} PC의 전원을 켰다!", ["name": playerName])], then: .open(.pc))
            redraw()
        case .tv:
            // Before any news, the original's line (std_tv, msg_0733_00033).
            dialogue = LoungeDialogue(pages: AppVersionNotice.news(upTo: HGSSVersionNoticeView.currentVersion) ?? [L10n.t("TV가 있다…")])
        case .trade, .battle:
            // Which room this is, as the Colosseum greeting does (msg_0046_00000) but in the app's own names, then the
            // Union Room's question (msg_0046_00071). YES leads to the escort (spec D3, docs/specs/2026-12-01-lounge-one-room.md).
            let greeting = spot.service == .trade
                ? L10n.t("교환 코너입니다.\n근처 트레이너와 교환할 수 있습니다.")
                : L10n.t("대전 코너입니다.\n근처 트레이너와 대전할 수 있습니다.")
            dialogue = LoungeDialogue(pages: [greeting, L10n.t("방에 들어가시겠습니까?")], asks: true, then: .escort(spot))
        case .exchange(let counter):
            // msg_0100_D32_00021, the greeting of both exchange clerks (scr_seq_D32_022 / 024).
            let greeting = L10n.t("교환 서비스 코너입니다.\n모으신 BP를 상품과 교환해 드립니다.")
            dialogue = LoungeDialogue(pages: [greeting], then: .open(.exchange(counter)))
        }
    }

    private func handleDialogue(_ key: GameKey) -> Bool {
        guard let current = dialogue else { return false }
        if current.isChoosing {
            switch key {
            case .confirm: choose(current.cursor)
            case .cancel, .back: choose(current.menu.count - 1)
            case .up, .down: dialogue?.cursor = GameListNavigation.move(key, index: current.cursor, selectable: Array(current.menu.indices))
            case .left, .right, .number, .pocket, .previousPage, .nextPage, .active, .heal, .help: break
            default: return false
            }
            return true
        }
        switch key {
        case .confirm: advance(current)
        case .cancel, .back: if current.then == .handBack { advance(current) } else { answer(false, current) }
        case .up, .down: if current.isAsking { dialogue?.yes.toggle() }
        // Field keys stay with the dialogue; the menu and Command-number shortcuts still work.
        case .left, .right, .number, .pocket, .previousPage, .nextPage, .active, .heal, .help: break
        default: return false
        }
        return true
    }

    private func advance(_ current: LoungeDialogue) {
        if current.isChoosing { choose(current.cursor); return }
        if current.isAsking { answer(current.yes, current); return }
        if walker.healing?.isRunning == true { return }
        if current.page + 1 < current.pages.count { dialogue?.page += 1; return }
        if current.then == .handBack {
            // The result line stays while the player takes the balls back and the nurse bows (PlayerReceive).
            dialogue?.then = .close
            walker.handBack()
            redraw()
            return
        }
        dialogue = nil
        if current.then == .vending { dialogue = vendingMenu() }
        if case .open(let service) = current.then { onUse(service) }
        if case .escort(let spot) = current.then { walker.startEscort(spot); redraw() }
    }

    // MARK: Vending machine (HGSS scr_seq_0794_T07R0106 script 3)

    private func vendingMenu() -> LoungeDialogue {
        let drinks = StoreCatalog.drinkOffers.map { LoungeChoice(title: $0.item.displayName, detail: L10n.t("{money}원", ["money": "\($0.price)"])) }
        // msg_0499_T07R0106_00003, the menu msg_0191_00209…00212 and ShowMoneyBox.
        return LoungeDialogue(pages: [L10n.t("자판기다.\n어떤 음료를 살까?")], menu: drinks + [LoungeChoice(title: L10n.t("그만둔다"))],
                              money: money())
    }

    private func choose(_ index: Int) {
        guard index < StoreCatalog.drinkOffers.count else {
            dialogue = LoungeDialogue(pages: [L10n.t("음료를 사지 않기로 했다.")])
            return
        }
        let item = StoreCatalog.drinkOffers[index].item
        let name = item.displayName
        let full = L10n.t("안타깝게도\n가방이 가득 찼다...")
        let dropped = [L10n.t("덜컹!"), L10n.t("{item|이/가} 나왔다!", ["item": name])]
        let bonus = [L10n.t("덜컹!"), L10n.t("덤으로 {item|이/가}\n하나 더 나왔다!", ["item": name])]
        let pages: [String], then: LoungeDialogue.Then
        switch onVend(item) {
        case .notEnoughMoney: (pages, then) = ([L10n.t("돈이 모자란다...")], .close)
        case .bagFull: (pages, then) = ([full], .close)
        case .notSaved: (pages, then) = ([L10n.t("구입을 저장하지 못했다.\n돈과 가방은 그대로다.")], .close)
        case .dropped(.none): (pages, then) = (dropped, .vending)
        case .dropped(.bagFull): (pages, then) = (dropped + bonus + [full], .close)
        case .dropped(.given):
            // std_give_item_verbose: msg_0040_00025, then 00089 with the pocket's name.
            let put = L10n.t("{name|은/는} {item|을/를}\n{pocket} 포켓에 넣었다.",
                             ["name": playerName, "item": name, "pocket": item.bagPocket.displayName])
            (pages, then) = (dropped + bonus + [L10n.t("{item|을/를} 얻었다!", ["item": name]), put], .vending)
        }
        dialogue = LoungeDialogue(pages: pages, money: money(), then: then)
    }

    /// The egg keeper (app's own lines; the original Day-Care Man hands an egg over with a YES/NO question).
    private func eggDialogue() -> LoungeDialogue {
        let greeting = L10n.t("나는 포켓몬 알을 맡아 두고 있단다.")
        return switch eggOffer() {
        case .ready:
            LoungeDialogue(pages: [greeting, L10n.t("일하는 동안 품어 주면 태어나는 알이야.\n하나 데려가 주겠니?")], asks: true, then: .egg)
        case .holding: LoungeDialogue(pages: [L10n.t("알은 잘 품고 있니?"), L10n.t("AI 작업을 하는 동안\n알도 조금씩 자란단다.")])
        case .partyFull: LoungeDialogue(pages: [greeting, L10n.t("데리고 다니는 포켓몬이 가득하구나.\nPC에 한 마리를 맡기고 다시 오렴.")])
        case .needsBadges, .unavailable: LoungeDialogue(pages: LoungeGuide.eggKeeper.pages)
        }
    }

    private func answer(_ yes: Bool, _ current: LoungeDialogue) {
        if current.then == .egg, current.isAsking {
            dialogue = !yes ? LoungeDialogue(pages: [L10n.t("그래, 마음이 바뀌면 다시 오렴.")])
                : onEgg() ? LoungeDialogue(pages: [L10n.t("{name|은/는} 알을 받았다!", ["name": playerName]), L10n.t("소중히 품어 주렴.")])
                : LoungeDialogue(pages: [L10n.t("알을 받지 못했다.\n파티와 가방은 그대로다.")])
            return
        }
        if case .escort = current.then, current.isAsking {
            dialogue = yes ? LoungeDialogue(pages: [L10n.t("이쪽으로 들어오세요.")], then: current.then)
                : LoungeDialogue(pages: [L10n.t("또 이용해 주십시오.")]) // msg_0046_00029
            return
        }
        guard current.isAsking, yes else {
            dialogue = current.then == .heal && current.isAsking ? LoungeDialogue(pages: [L10n.t("또 오십시오!")]) : nil
            return
        }
        // scr_seq_0003 _01AA: the question stays up while the heal pose hands the balls over; the heal is saved when
        // the machine stops (healDone).
        dialogue = LoungeDialogue(pages: [current.pages[current.page]])
        walker.startHealing(balls: partyCount())
        redraw()
    }

    /// The menu window at tile (1, 1) and the money box at tile (20, 2), framed one tile outside as in the original.
    private func fieldWindows(_ current: LoungeDialogue) -> some View {
        ZStack(alignment: .topLeading) {
            if current.isChoosing {
                VStack(spacing: 0) {
                    ForEach(Array(current.menu.enumerated()), id: \.offset) { index, choice in
                        menuButton(choice, index: index, selected: current.cursor == index)
                    }
                }
                .frame(width: HGSS.Metrics.loungeMenuWidth)
                .hgssFieldWindow()
            }
            if let money = current.money {
                // FieldSystem_ShowMoneyBox: a 10x4-tile window, "Money" at (0, 0), the amount right-aligned on line 2.
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.t("소지금")).hgssDialogue().lineLimit(1)
                        .frame(height: HGSS.Metrics.dialogueLine)
                    Text(L10n.t("{money}원", ["money": "\(money)"])).hgssDialogue().lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: HGSS.Metrics.dialogueLine, alignment: .trailing)
                }
                .frame(width: HGSS.Metrics.moneyBox.width, height: HGSS.Metrics.moneyBox.height, alignment: .topLeading)
                .hgssFieldWindow()
                .offset(x: HGSS.Metrics.moneyBox.minX, y: HGSS.Metrics.moneyBox.minY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func menuButton(_ choice: LoungeChoice, index: Int, selected: Bool) -> some View {
        Button { choose(index) } label: {
            HStack(spacing: HGSS.ds(2)) {
                Text("▶").font(HGSS.text(.secondary)).frame(width: HGSS.ds(9))
                    .opacity(selected ? 1 : 0).accessibilityHidden(true)
                Text(choice.title).hgssDialogue().lineLimit(1)
                Spacer(minLength: 0)
                Text(choice.detail).hgssDialogue().lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: HGSS.Metrics.dialogueLine, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dialogueView(_ current: LoungeDialogue) -> some View {
        VStack(alignment: .trailing, spacing: HGSS.Metrics.gap) {
            if current.isAsking {
                HGSSFieldChoices(titles: [L10n.t("예"), L10n.t("아니요")], selected: current.yes ? 0 : 1) {
                    answer($0 == 0, current)
                }
                .padding(.trailing, HGSS.Metrics.gap)
            }
            Button { advance(current) } label: {
                HGSSDialogueWindow(text: current.pages[current.page],
                                   showsContinue: !current.isAsking && !current.isChoosing && walker.healing?.isRunning != true)
            }
            .buttonStyle(.plain)
        }
    }
}

/// Pages of one conversation; the last may ask YES/NO.
struct LoungeDialogue: Equatable {
    /// `vending` opens the vending machine's menu again; `escort` walks the player in through a link counter;
    /// `handBack` plays the player taking the balls back and the nurse's bow.
    enum Then: Equatable { case close, heal, open(LoungeService), vending, escort(LoungeSpot), handBack, egg }
    var pages: [String]
    var page = 0
    var asks = false
    /// A menu on the last page, and the money window while the conversation lasts.
    var menu: [LoungeChoice] = []
    var cursor = 0
    var money: Int?
    var then: Then = .close
    var yes = true

    var isLast: Bool { page == pages.count - 1 }
    var isAsking: Bool { asks && isLast }
    var isChoosing: Bool { !menu.isEmpty && isLast }
}

/// One line of a field menu: a name and, right-aligned, its price.
struct LoungeChoice: Equatable {
    var title: String
    var detail = ""
}
