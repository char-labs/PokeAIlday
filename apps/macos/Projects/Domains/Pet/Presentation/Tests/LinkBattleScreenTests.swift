import AppKit
import Foundation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// A nearby battle on the battle screen (spec 2026-11-28-local-network-battle, screen 5): what the message box says,
/// what commands send, and which side the screen reads.
@MainActor
struct LinkBattleScreenTests {
    typealias Player = LinkBattleCenterTests.Player

    /// Gold (requester) and Lyra (accepter) at their first turn.
    static func battling(gold: [(String, Int)] = [("Charizard", 50)],
                         lyra: [(String, Int)] = [("Blastoise", 50), ("Pikachu", 50)]) throws -> (Player, Player) {
        let (goldParty, lyraParty) = (gold, lyra)
        let (gold, lyra) = LinkBattleCenterTests.pair(gold: gold, lyra: lyra)
        // Fixed IDs: gender follows the ID, so renders in each language match.
        for (player, party, base) in [(gold, goldParty, 0), (lyra, lyraParty, 8)] {
            player.game.pokemon = party.enumerated().map { index, entry in
                var pet = GamePokemon(species: entry.0, level: entry.1,
                                      id: UUID(uuidString: "00000000-0000-0000-0000-0000000000\(10 + base + index)")!)
                var random = LocalBattleRandom(state: 1 + UInt64(base + index))
                pet.refreshLocalStats(random: &random)
                return pet
            }
        }
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(true)
        PairedBattleLink.flush()
        gold.center.enter(gold.game.pokemon); lyra.center.enter(lyra.game.pokemon)
        PairedBattleLink.flush()
        try #require(gold.center.session?.phase == .battling && lyra.center.session?.phase == .battling)
        return (gold, lyra)
    }

    /// The top screen's message box (HGSSBattleLayout.message) with `line`, or the usual question when nil.
    static func box(_ line: String?, _ game: TrainerGame) throws -> Data? {
        let player = try #require(game.active), opponent = try #require(game.battle?.wild)
        let scene = HGSSBattleScene(frame: LocalBattleIdlePresentation.frame(player: player, opponent: opponent), sprite: { _ in nil },
                                    message: line ?? LocalBattleIdlePresentation.message(for: player), mode: .trainer,
                                    bundle: Bundle(for: PairedBattleLink.self))
            .frame(width: 512, height: 384).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: scene)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        return image.cropping(to: HGSSBattleLayout.message).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    @Test func waitingShowsTheCommunicatingLine() throws {
        let (gold, lyra) = try Self.battling()
        let playback = LinkBattlePlayback()
        #expect(LinkBattlePresentation.message(try #require(gold.center.session), playback: playback, me: "Gold") == nil)
        gold.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        let line = LinkBattlePresentation.message(try #require(gold.center.session), playback: playback, me: "Gold")
        #expect(line == "통신 중입니다.\n잠시 기다려 주십시오...")
        let game = try #require(gold.center.engine?.viewerGame)
        #expect(try Self.box(line, game) == Self.box("통신 중입니다.\n잠시 기다려 주십시오...", game))
        #expect(try Self.box(line, game) != Self.box(nil, game))
        // Lyra still chooses and is asked as usual.
        #expect(LinkBattlePresentation.message(try #require(lyra.center.session), playback: playback, me: "Lyra") == nil)
        #expect(L10n.t("통신 중입니다.\n잠시 기다려 주십시오...", in: .english) == "Communicating.\nPlease stand by...")
    }

    @Test func bagShowsItemsCannotBeUsed() throws {
        let (gold, lyra) = try Self.battling()
        let game = try #require(gold.center.engine?.viewerGame)
        let reply = LinkBattlePresentation.reply(to: .bag, in: game)
        #expect(reply == .say("여기서는 도구를 사용할 수 없습니다."))
        var playback = LinkBattlePlayback()
        playback.notice = LinkBattlePresentation.itemsCannotBeUsed
        let line = LinkBattlePresentation.message(try #require(gold.center.session), playback: playback, me: "Gold")
        #expect(line == "여기서는 도구를 사용할 수 없습니다.")
        #expect(try Self.box(line, game) != Self.box(nil, game))
        #expect(L10n.t("여기서는 도구를 사용할 수 없습니다.", in: .english) == "Items can’t be used here.")
        // The next resolution replaces the line.
        gold.center.choose(.move(slot: 0)); lyra.center.choose(.move(slot: 0)); PairedBattleLink.flush()
        playback.sync(pending: gold.center.pendingSteps, phase: .battling)
        #expect(playback.notice == nil)
    }

    @Test func runAsksToForfeit() throws {
        let (gold, lyra) = try Self.battling()
        #expect(LinkBattlePresentation.reply(to: .run, in: try #require(gold.center.engine?.viewerGame)) == .askToForfeit)
        var noes = 0
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HGSSLinkForfeitConfirmation(backdrop: Color.clear, onYes: { gold.center.forfeit() }, onNo: { noes += 1 }))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        func key(_ code: UInt16, _ character: String) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                          context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code))
        }
        // The cursor starts on No: Enter stays in the battle.
        #expect(GameKeyboardRouter.shared.route(try key(36, "\r"), in: window))
        #expect(noes == 1 && gold.center.session?.phase == .battling)
        #expect(GameKeyboardRouter.shared.route(try key(126, String(UnicodeScalar(NSUpArrowFunctionKey)!)), in: window))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        #expect(GameKeyboardRouter.shared.route(try key(36, "\r"), in: window))
        PairedBattleLink.flush()
        window.close()
        let goldSession = try #require(gold.center.session), lyraSession = try #require(lyra.center.session)
        #expect(goldSession.phase == .finished(.loss) && lyraSession.phase == .finished(.win))
        #expect(LinkBattlePresentation.endingPages(goldSession, me: "Gold") == ["Gold은(는) Lyra에게 졌다!"])
        #expect(LinkBattlePresentation.endingPages(lyraSession, me: "Lyra") == ["Gold이(가) 승부를 포기했다!", "Lyra은(는) Gold에게 이겼다!"])
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.losses == 1 && lyra.game.linkBattleRecords[gold.card.id]?.wins == 1)
        #expect(L10n.t("기권하시겠습니까?", in: .english) == "Would you like to forfeit the match\nand quit now?")
        #expect(L10n.t("{name|이/가} 승부를 포기했다!", in: .english, ["name": "Gold"]) == "Gold\nforfeited the match!")
    }

    /// Gold asked to forfeit while waiting for Lyra; her choice resolves the turn. Its lines must not play under the
    /// question, so the question closes and the turn plays.
    @Test func theOtherTrainersChoiceClosesTheForfeitQuestion() throws {
        // Gold brings a second Pokémon: each session draws a random seed, and a critical hit can knock out a lone
        // Charizard in the first turn, which would end the battle before the step this test checks.
        let (gold, lyra) = try Self.battling(gold: [("Charizard", 50), ("Venusaur", 50)])
        var playback = LinkBattlePlayback()
        playback.sync(pending: gold.center.pendingSteps, phase: .battling)
        while !playback.steps.isEmpty { _ = playback.advance(endingPages: 0) }
        gold.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        playback.asksToForfeit = true
        // Nothing new to play keeps it open.
        playback.sync(pending: gold.center.pendingSteps, phase: gold.center.session?.phase)
        #expect(playback.asksToForfeit)
        lyra.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        playback.sync(pending: gold.center.pendingSteps, phase: gold.center.session?.phase)
        #expect(!playback.steps.isEmpty && !playback.asksToForfeit)
        #expect(gold.center.session?.phase == .battling)
    }

    /// While this side waits for the other trainer ("통신 중입니다."), Run stays on: it asks to forfeit, as the
    /// controls guide says, instead of leaving only the ⌘ shortcuts.
    @Test func runStaysOnWhileWaitingForTheOtherTrainer() throws {
        let (gold, lyra) = try Self.battling()
        let view = PetView(tokenUsageStore: FakeLinkStore(game: gold.game, center: gold.center))
        #expect(!view.linkBattleWaitsForPeer)
        gold.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        #expect(view.linkBattleWaitsForPeer)
        // Once the turn resolves there are lines to read, and Run waits for them as every command does.
        lyra.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        #expect(!view.linkBattleWaitsForPeer)

        func runs(in mode: HGSSBattleCommandScreen.Mode) throws -> Int {
            var runs = 0
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: HGSSBattleCommandScreen(mode: mode, trainerBattle: true, selectedIndex: 2,
                                                                                 partyCount: 1, opponentPartyCount: 2, onRun: { runs += 1 }))
            window.orderFrontRegardless()
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            // The middle of the three lower buttons (RUN): x 180–332, y 270–346 from the top, so (256, 384 - 308).
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 256, y: 76), modifierFlags: [], timestamp: 0,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                window.sendEvent(event)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            return runs
        }
        #expect(try runs(in: .linkWaiting) == 1)
        #expect(try runs(in: .waiting) == 0)
    }

    /// The question keeps the battle's lower screen (the original backdrop, as while text plays) and lays the
    /// YES/NO window over its corner, as item confirmations do.
    @Test func theForfeitQuestionKeepsTheCommandBackdrop() throws {
        func image(_ view: some View) throws -> NSBitmapImageRep {
            let renderer = ImageRenderer(content: view.frame(width: 512, height: 384).environment(\.colorScheme, .light)
                .environment(\.hgssAssetBundle, Bundle(for: PairedBattleLink.self)))
            renderer.scale = 1
            return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        }
        let commands = HGSSBattleCommandScreen(mode: .waiting, trainerBattle: true, partyCount: 2, opponentPartyCount: 1, canAct: false)
        let below = try image(commands)
        let asked = try image(HGSSLinkForfeitConfirmation(backdrop: commands, onYes: {}, onNo: {}))
        let bare = try image(HGSSLinkForfeitConfirmation(backdrop: Color.clear, onYes: {}, onNo: {}))
        func pixels(_ rep: NSBitmapImageRep, _ rect: CGRect) -> [NSColor?] {
            stride(from: Int(rect.minY), to: Int(rect.maxY), by: 2).flatMap { y in
                stride(from: Int(rect.minX), to: Int(rect.maxX), by: 2).map { rep.colorAt(x: $0, y: y) } }
        }
        // The backdrop away from the window is the command screen's.
        let gauges = CGRect(x: 0, y: 0, width: 512, height: 60), fight = CGRect(x: 80, y: 80, width: 300, height: 120)
        #expect(pixels(asked, gauges) == pixels(below, gauges) && pixels(asked, fight) == pixels(below, fight))
        #expect(pixels(bare, fight) != pixels(below, fight))
        // The YES/NO window covers the lower-right corner.
        let corner = CGRect(x: 420, y: 300, width: 60, height: 60)
        #expect(pixels(asked, corner) != pixels(below, corner))
    }

    @Test func theAccepterSeesItsOwnPokemonAtTheBottom() throws {
        let (gold, lyra) = try Self.battling(gold: [("Gyarados", 50)])
        let view = PetView(tokenUsageStore: FakeLinkStore(game: lyra.game, center: lyra.center))
        let shown = view.battleGame
        #expect(view.linkBattle != nil)
        #expect(shown.active?.id == lyra.game.pokemon[0].id && shown.pokemon.map(\.id) == lyra.game.pokemon.map(\.id))
        #expect(shown.battle?.wild.id == gold.game.pokemon[0].id)
        // The opening (Gyarados's Intimidate) is mirrored too: Lyra's Pokémon is the player side.
        let opening = try #require(lyra.center.pendingSteps.first)
        #expect(opening.player.id == lyra.game.pokemon[0].id && opening.opponent.id == gold.game.pokemon[0].id)
        let requesterSide = try #require(lyra.center.engine?.game)
        #expect(try Self.box(nil, shown) != Self.box(nil, requesterSide))
        #expect(PetView(tokenUsageStore: FakeLinkStore(game: gold.game, center: gold.center)).battleGame.active?.id == gold.game.pokemon[0].id)
    }

    /// Not in a nearby battle the screen reads the save, so wild and Gym battles are unchanged.
    @Test func withoutANearbyBattleTheScreenReadsTheSave() throws {
        let game = LinkBattleCenterTests.Player("Gold", party: [("Squirtle", 5)]).game
        let store = FakeLinkStore(game: game, center: nil)
        let view = PetView(tokenUsageStore: store)
        #expect(view.linkBattle == nil && view.battleGame == store.game && view.battleSteps == store.localBattleSteps)
        let idle = LinkBattleCenterTests.Player("Gold", party: [("Pikachu", 10)])
        let open = PetView(tokenUsageStore: FakeLinkStore(game: game, center: idle.center))
        #expect(open.linkBattle == nil && open.battleGame == game)
    }

    @Test func disconnectStopsPlaybackAndShowsTheNotice() throws {
        // Gold brings a second Pokémon: each session draws a random seed, and a critical hit can knock out a lone
        // Charizard in the first turn, which would end the battle before the step this test checks.
        let (gold, lyra) = try Self.battling(gold: [("Charizard", 50), ("Venusaur", 50)])
        var playback = LinkBattlePlayback()
        gold.center.choose(.move(slot: 0)); lyra.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        playback.sync(pending: lyra.center.pendingSteps, phase: lyra.center.session?.phase)
        #expect(!playback.steps.isEmpty)
        let game = try #require(lyra.center.engine?.viewerGame)
        gold.link.disconnect()
        let session = try #require(lyra.center.session)
        #expect(session.phase == .ended(.disconnected))
        playback.sync(pending: lyra.center.pendingSteps, phase: session.phase)
        #expect(playback.steps.isEmpty)
        let line = LinkBattlePresentation.message(session, playback: playback, me: "Lyra")
        #expect(line == "연결이 끊어졌어요. 이번 대전은 기록하지 않았어요.")
        #expect(try Self.box(line, game) == Self.box("연결이 끊어졌어요. 이번 대전은 기록하지 않았어요.", game))
        // OK returns to the list, with nothing recorded.
        let closes = playback.advance(endingPages: LinkBattlePresentation.endingPages(session, me: "Lyra").count)
        #expect(closes)
        lyra.center.dismissEnding()
        #expect(lyra.center.session == nil && lyra.game.linkBattleRecords.isEmpty)
    }

    /// During a battle the other app sends `cancel` when it read an impossible line from this side or refused this
    /// side's party: this side shows a void notice true for both, not "{name} stopped the battle" or a digest mismatch.
    @Test func aCancelDuringTheBattleShowsItWasNotRecorded() throws {
        let (gold, lyra) = try Self.battling()
        gold.link.send(.cancel)
        PairedBattleLink.flush()
        let session = try #require(lyra.center.session)
        #expect(LinkBattlePresentation.endingPages(session, me: "Lyra") == ["Gold의 Mac에서 대전을 이어 갈 수 없어 이번 대전은 기록하지 않았어요."])
        #expect(lyra.game.linkBattleRecords.isEmpty)
    }

    /// Requests, enters every Pokémon and plays to the end; returns Gold's finished session.
    static func finishedBattle(_ gold: LinkBattleCenterTests.Player, _ lyra: LinkBattleCenterTests.Player) throws -> LinkBattleSession {
        gold.center.request(lyra.card, rule: .single, size: .free)
        PairedBattleLink.flush()
        lyra.center.answer(true)
        PairedBattleLink.flush()
        gold.center.enter(gold.game.pokemon); lyra.center.enter(lyra.game.pokemon)
        PairedBattleLink.flush()
        LinkBattleCenterTests.play(gold, lyra)
        let session = try #require(gold.center.session)
        try #require(session.phase == .finished(.win))
        return session
    }

    /// The first nearby battle recorded on this save is followed by the original Trainer Card line (msg_0583 0),
    /// once, after the result; the battle screen reads it as `PetView` does.
    @Test func theFirstRecordedBattleExplainsTheTrainerCard() throws {
        let (gold, lyra) = LinkBattleCenterTests.pair()
        _ = try Self.finishedBattle(gold, lyra)
        let view = PetView(tokenUsageStore: FakeLinkStore(game: gold.game, center: gold.center))
        // The winner reads the BP it was paid between the result and the Trainer Card line.
        let points = gold.center.savedBattlePoints
        #expect((3...9).contains(points) && gold.game.battlePoints == points)
        let expected = ["Gold은(는) Lyra에게 이겼다!", "Gold은(는) \(points) BP를 받았다!", "통신대전 횟수와 결과 같은 대전 기록은", "트레이너 카드 뒷면에 기록됩니다."]
        #expect(view.linkEndingPages == expected)
        // The message box reads the same pages as Enter steps through (`linkBattleMessage`, then `advance`).
        #expect(view.linkBattleMessage == expected[0])
        let session = try #require(gold.center.session)
        var playback = LinkBattlePlayback()
        var shown: [String?] = []
        for _ in expected {
            shown.append(LinkBattlePresentation.message(session, playback: playback, me: "Gold", firstRecord: gold.center.savedFirstRecord,
                                                        battlePoints: points))
            _ = playback.advance(endingPages: view.linkEndingPages.count)
        }
        #expect(shown == expected)
        // The accepter saved its first record too.
        #expect(lyra.center.savedFirstRecord)
        let lyraView = PetView(tokenUsageStore: FakeLinkStore(game: lyra.game, center: lyra.center))
        #expect(lyra.center.savedBattlePoints == 0 && lyra.game.battlePoints == 0)
        #expect(lyraView.linkEndingPages == ["Lyra은(는) Gold에게 졌다!"] + expected.dropFirst(2))
    }

    /// Opens the battle list on `player`'s finished battle and presses Enter until it closes. Returns how many
    /// different screens were read before the list came back (nil if it never did).
    static func readListResult(_ player: LinkBattleCenterTests.Player) throws -> Int? {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: HGSSLinkBattleScreen(center: player.center, game: player.game, onClose: {})
            .environment(\.hgssAssetBundle, Bundle(for: PairedBattleLink.self)))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        func image() throws -> Data? {
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            return rep.representation(using: .png, properties: [:])
        }
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        var screens: Set<Data> = []
        for _ in 0..<8 {
            guard player.center.session != nil else { return screens.count }
            if let shown = try image() { screens.insert(shown) }
            #expect(GameKeyboardRouter.shared.route(enter, in: window))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        return nil
    }

    /// A request that arrives while this side's rule window is open must not take the Enter meant for the window:
    /// the question starts on No, as the forfeit question does, both when it replaces a window and when the screen
    /// opens on it.
    @Test func anIncomingQuestionStartsOnNo() throws {
        let (gold, lyra) = LinkBattleCenterTests.pair()
        func onScreen(_ test: (NSWindow) throws -> Void) throws {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let host = NSHostingView(rootView: HGSSLinkBattleScreen(center: gold.center, game: gold.game, onClose: {})
                .environment(\.hgssAssetBundle, Bundle(for: PairedBattleLink.self)))
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            try test(window)
        }
        func enter(_ window: NSWindow) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        func lyraAsks() {
            lyra.center.request(gold.card, rule: .single, size: .free)
            PairedBattleLink.flush()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        func declined() -> Bool {
            PairedBattleLink.flush()
            defer { lyra.center.dismissEnding() }
            return gold.center.session == nil && lyra.center.session?.phase == .ended(.declined) && lyra.center.session?.declineReason == .refused
        }
        try onScreen { window in
            // Lyra's row, then Single Battle: the size window is open when her request comes in.
            try enter(window); try enter(window)
            lyraAsks()
            try #require(gold.center.session?.phase == .incoming)
            try enter(window)
            #expect(declined())
        }
        lyraAsks()
        try #require(gold.center.session?.phase == .incoming)
        try onScreen { window in
            try enter(window)
            #expect(declined())
        }
    }

    /// The battle list shows the result when the battle screen did not: Enter reads the Trainer Card line there too
    /// before going back to the list.
    @Test func theListReadsTheNoticeAfterTheResult() throws {
        let (gold, lyra) = LinkBattleCenterTests.pair()
        _ = try Self.finishedBattle(gold, lyra)
        try #require(gold.center.savedFirstRecord)
        #expect(try Self.readListResult(gold) == 4)
    }

    /// A win by the other trainer's forfeit reads "{name} forfeited the match!" first on the list too, as on the
    /// battle screen (`resultPages`), then the result and the Trainer Card line.
    @Test func theListReadsAForfeitBeforeTheResult() throws {
        let (gold, lyra) = try Self.battling()
        lyra.center.forfeit()
        PairedBattleLink.flush()
        let session = try #require(gold.center.session)
        try #require(session.phase == .finished(.win) && gold.center.savedFirstRecord)
        #expect(LinkBattlePresentation.endingPages(session, me: "Gold", firstRecord: true,
                                                   battlePoints: gold.center.savedBattlePoints).count == 5)
        #expect(try Self.readListResult(gold) == 5)
    }

    /// A battle decided on its very first turn, with fixed seeds: a Lv.100 Charizard against a Lv.1 Magikarp.
    /// Both sides finish, save opposite records, and read the result and the Trainer Card line on the message box.
    @Test func aBattleDecidedOnTheFirstTurnRecordsAndExplainsOnBothSides() throws {
        let (gold, lyra) = LinkBattleCenterTests.pair(gold: [("Charizard", 100)], lyra: [("Magikarp", 1)])
        gold.center.request(lyra.card, rule: .single, size: .free, seedHalf: 0x1234_5678)
        PairedBattleLink.flush()
        lyra.center.answer(true, seedHalf: 0x9ABC_DEF0)
        PairedBattleLink.flush()
        gold.center.enter(gold.game.pokemon); lyra.center.enter(lyra.game.pokemon)
        PairedBattleLink.flush()
        try #require(gold.center.session?.phase == .battling && lyra.center.session?.phase == .battling)
        gold.center.choose(LinkBattleCenterTests.autoAction(try #require(gold.center.engine)))
        lyra.center.choose(LinkBattleCenterTests.autoAction(try #require(lyra.center.engine)))
        PairedBattleLink.flush()
        #expect(gold.center.session?.phase == .finished(.win) && lyra.center.session?.phase == .finished(.loss))
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.wins == 1 && lyra.game.linkBattleRecords[gold.card.id]?.losses == 1)
        let notice = LinkBattlePresentation.recordNotice
        for (player, result, me) in [(gold, "Gold은(는) Lyra에게 이겼다!", "Gold"), (lyra, "Lyra은(는) Gold에게 졌다!", "Lyra")] {
            #expect(player.center.savedFirstRecord)
            let session = try #require(player.center.session)
            let points = player.center.savedBattlePoints
            let pages = LinkBattlePresentation.endingPages(session, me: me, firstRecord: player.center.savedFirstRecord, battlePoints: points)
            #expect(pages == [result] + (me == "Gold" ? ["Gold은(는) \(points) BP를 받았다!"] : []) + notice)
            let view = PetView(tokenUsageStore: FakeLinkStore(game: player.game, center: player.center))
            #expect(view.linkEndingPages == pages && view.linkBattleMessage == result)
            var playback = LinkBattlePlayback()
            var shown: [String?] = []
            for _ in pages {
                shown.append(LinkBattlePresentation.message(session, playback: playback, me: me, firstRecord: player.center.savedFirstRecord,
                                                            battlePoints: points))
                _ = playback.advance(endingPages: pages.count)
            }
            #expect(shown == pages)
        }
    }

    @Test func theSecondRecordedBattleShowsOnlyTheResult() throws {
        let (gold, lyra) = LinkBattleCenterTests.pair()
        _ = try Self.finishedBattle(gold, lyra)
        gold.center.dismissEnding(); lyra.center.dismissEnding()
        _ = try Self.finishedBattle(gold, lyra)
        #expect(gold.game.linkBattleRecords[lyra.card.id]?.wins == 2)
        let view = PetView(tokenUsageStore: FakeLinkStore(game: gold.game, center: gold.center))
        #expect(view.linkEndingPages == ["Gold은(는) Lyra에게 이겼다!", "Gold은(는) \(gold.center.savedBattlePoints) BP를 받았다!"])
    }

    /// A nearby opponent keeps its save ID from one battle to the next, and `enteredOpponents` lives as long as the
    /// panel. Each nearby battle remembers its opponents apart, so a rematch against the same trainer plays the intro
    /// again; outside a nearby battle the key stays the Pokémon's ID (wild and Gym battles unchanged).
    @Test func aRematchAgainstTheSameTrainerPlaysTheIntroAgain() throws {
        let (gold, lyra) = LinkBattleCenterTests.pair()
        let lead = try #require(lyra.game.pokemon.first)
        _ = try Self.finishedBattle(gold, lyra)
        let view = PetView(tokenUsageStore: FakeLinkStore(game: gold.game, center: gold.center))
        let first = view.enteredOpponentKey(lead)
        gold.center.dismissEnding(); lyra.center.dismissEnding()
        _ = try Self.finishedBattle(gold, lyra)
        let second = view.enteredOpponentKey(lead)
        #expect(first != second)
        let wild = PetView(tokenUsageStore: FakeLinkStore(game: gold.game, center: nil))
        #expect(wild.enteredOpponentKey(lead) == lead.id)
    }

    /// The battle screen's steps never trail the battle it draws. When the other trainer's replacement arrives,
    /// `battleGame` already shows the new Pokémon; its send-out must be in `battleSteps` in that same read, before
    /// `syncLinkPlayback` runs, or `playBattleEntrance` sees a new opponent with nothing to play and replays the
    /// opening ("{name} would like to battle!").
    @Test func aReplacementArrivesWithItsSendOut() throws {
        let (gold, lyra) = try Self.battling(gold: [("Charizard", 90)], lyra: [("Caterpie", 2), ("Weedle", 2)])
        gold.center.choose(.move(slot: 0)); lyra.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        try #require(lyra.center.engine?.awaiting == [.accepter])
        let view = PetView(tokenUsageStore: FakeLinkStore(game: gold.game, center: gold.center))
        let before = try #require(view.battleGame.battle?.wild.id)
        lyra.center.choose(LinkBattleCenterTests.autoAction(try #require(lyra.center.engine)))
        PairedBattleLink.flush()
        let sendOut = try #require(gold.center.session?.lastSteps)
        #expect(view.battleGame.battle?.wild.id != before)
        #expect(!sendOut.isEmpty && Set(sendOut.map(\.id)).isSubset(of: view.battleSteps.map(\.id)))
        // Once synced, the queue is the same and nothing plays twice.
        var playback = LinkBattlePlayback()
        playback.sync(pending: gold.center.pendingSteps, phase: .battling)
        #expect(playback.queue(pending: gold.center.pendingSteps, phase: .battling).map(\.id) == playback.steps.map(\.id))
    }

    @Test func eachResolutionPlaysOnce() throws {
        let (gold, lyra) = try Self.battling()
        var playback = LinkBattlePlayback()
        gold.center.choose(.move(slot: 0)); lyra.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        let steps = gold.center.pendingSteps
        playback.sync(pending: steps, phase: .battling)
        #expect(playback.steps.count == steps.count)
        let closes = playback.advance(endingPages: 0)
        #expect(!closes)
        playback.sync(pending: steps, phase: .battling)
        #expect(playback.steps.count == steps.count - 1)
    }

    /// Only the side whose Pokémon fainted chooses a replacement. Arriving while the other side still reads that turn's
    /// attack and faint lines, its send-out queues behind them instead of replacing them.
    @Test func aOneSidedReplacementKeepsTheUnreadLines() throws {
        let (gold, lyra) = try Self.battling(gold: [("Charizard", 90)], lyra: [("Caterpie", 2), ("Weedle", 2)])
        var playback = LinkBattlePlayback()
        playback.sync(pending: gold.center.pendingSteps, phase: .battling)
        while !playback.steps.isEmpty { _ = playback.advance(endingPages: 0) }
        gold.center.choose(.move(slot: 0)); lyra.center.choose(.move(slot: 0))
        PairedBattleLink.flush()
        let turn = gold.center.pendingSteps.map(\.id)
        try #require(lyra.center.engine?.awaiting == [.accepter] && !turn.isEmpty)
        playback.sync(pending: gold.center.pendingSteps, phase: .battling)
        _ = playback.advance(endingPages: 0)
        let unread = Array(turn.dropFirst())
        lyra.center.choose(LinkBattleCenterTests.autoAction(try #require(lyra.center.engine)))
        PairedBattleLink.flush()
        let sendOut = try #require(gold.center.session?.lastSteps.map(\.id))
        #expect(!sendOut.isEmpty && Set(sendOut).isDisjoint(with: turn))
        #expect(gold.center.pendingSteps.map(\.id) == turn + sendOut)
        playback.sync(pending: gold.center.pendingSteps, phase: .battling)
        #expect(playback.steps.map(\.id) == unread + sendOut)
    }

    @Test func resultLinesMatchTheOriginal() throws {
        let lyra = LinkBattleCenterTests.Player("Lyra", party: [("Caterpie", 2)]).card
        let lines: [(LinkBattleOutcome, String, String)] = [
            (.win, "Gold은(는) Lyra에게 이겼다!", "Gold defeated Lyra!"),
            (.loss, "Gold은(는) Lyra에게 졌다!", "Gold lost against Lyra!"),
            (.draw, "Gold은(는) Lyra와(과) 비겼다!", "Gold battled to a draw against Lyra!")]
        var boxes: [Data?] = []
        let game = try Self.battling().0.center.engine!.viewerGame
        for (outcome, korean, english) in lines {
            #expect(LinkBattlePresentation.resultPages(outcome, peer: lyra, me: "Gold", peerForfeited: false) == [korean])
            #expect(L10n.with(.english) { LinkBattlePresentation.resultPages(outcome, peer: lyra, me: "Gold", peerForfeited: false) } == [english])
            boxes.append(try Self.box(korean, game))
        }
        let idle = try Self.box(nil, game)
        #expect(Set(boxes).count == 3 && !boxes.contains(idle))
        // A battle played to the end shows its own result, with no forfeit line.
        let (gold, other) = try Self.battling(gold: [("Charizard", 90)], lyra: [("Caterpie", 2)])
        LinkBattleCenterTests.play(gold, other)
        let session = try #require(gold.center.session)
        guard case let .finished(outcome?) = session.phase else { Issue.record("not finished"); return }
        #expect(LinkBattlePresentation.endingPages(session, me: "Gold")
                == LinkBattlePresentation.resultPages(outcome, peer: other.card, me: "Gold", peerForfeited: false))
    }

    /// A Latin trainer name has no single Korean reading, so link lines give both particles (ruling R12); labels such
    /// as HP and Hangul names keep the one particle.
    @Test func latinTrainerNamesTakeBothParticles() throws {
        let gold = LinkBattleCenterTests.Player("Gold", party: [("Caterpie", 2)]).card
        let hangul = LinkBattleCenterTests.Player("금빛", party: [("Caterpie", 2)]).card
        #expect(LinkBattlePresentation.resultPages(.win, peer: hangul, me: "Lyra", peerForfeited: true)
                == ["금빛이 승부를 포기했다!", "Lyra은(는) 금빛에게 이겼다!"])
        #expect(LinkBattlePresentation.resultPages(.draw, peer: gold, me: "은빛", peerForfeited: false) == ["은빛은 Gold와(과) 비겼다!"])
        #expect(BattleEntranceTimeline.challengeMessage(gymId: "link-trainer-male", name: "Gold") == "Gold이(가) 승부를 걸어왔다!")
        #expect(LearningText.attachToName("을/를", to: "Gold") == "Gold을(를)" && LearningText.attachToName("으로/로", to: "Gold") == "Gold(으)로")
        #expect(LearningText.attachToName("이/가", to: "Red2") == "Red2가" && LearningText.attachToName("이/가", to: "Gold♂") == "Gold♂이(가)")
        // The shared path still reads Latin labels letter by letter.
        #expect(L10n.t("{name|이/가} 승부를 포기했다!", ["name": "HP"]) == "HP가 승부를 포기했다!")
        #expect(L10n.t("{name|이/가} 승부를 포기했다!", in: .english, names: ["name"], ["name": "Gold"]) == "Gold\nforfeited the match!")
    }

    /// HGSS offers no switch while a move holds the Pokémon; the engine would take one, so the screen refuses it.
    @Test func aForcedMoveOffersNoSwitch() throws {
        let (gold, _) = try Self.battling(gold: [("Charizard", 50), ("Pikachu", 50)])
        var game = try #require(gold.center.engine?.viewerGame)
        let bench = gold.game.pokemon[1].id
        #expect(LinkBattlePresentation.canSwitch(game))
        #expect(LinkBattlePresentation.reply(to: .switchTo(bench), in: game) == .send(.switchTo(bench)))
        game.battle?.playerConditions = ["recharge": 1]
        #expect(!LinkBattlePresentation.canSwitch(game))
        #expect(LinkBattlePresentation.reply(to: .switchTo(bench), in: game) == .say("지금은 교대할 수 없습니다."))
        #expect(LinkBattlePresentation.reply(to: .fight(slot: -1), in: game) == .send(.move(slot: 0)))
        // The command screen greys the POKéMON button then.
        func screen(_ canSwitch: Bool) throws -> Data? {
            let renderer = ImageRenderer(content: HGSSBattleCommandScreen(mode: .main, canSwitch: canSwitch).environment(\.colorScheme, .light))
            renderer.scale = 1
            return NSBitmapImageRep(cgImage: try #require(renderer.cgImage)).representation(using: .png, properties: [:])
        }
        #expect(try screen(false) != screen(true))
    }
}

final class FakeLinkStore: TokenUsageViewState {
    var game: TrainerGame
    let center: LinkBattleCenter?
    init(game: TrainerGame, center: LinkBattleCenter?) { self.game = game; self.center = center }
    var linkBattleCenter: LinkBattleCenter? { center }
    var localBattleSteps: [LocalBattleStep] { [] }
    var online: (any OnlineViewState)? { nil }
    var tradeCenter: TradeCenter?
    func advanceLocalBattleDialogue() {}
    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {}
    func exportLocalSave() {}
    func retryLocalSave() {}
    func resetLocalAdventure() {}
    func importLocalSave() {}
    var notificationStatus: String { "" }
    var notificationRoute: GameNotificationRoute? { nil }
    func consumeNotificationRoute() {}
    var notificationMessage: String? { nil }
    func refreshNotificationPermission(request: Bool) async {}
    func openNotificationSettings() {}
    var syncStatus: String? { nil }
    var connectionIssue: String? { nil }
    var canChooseStarter: Bool { false }
    var savedAdventureUnreadable: Bool { false }
    var firstPokemonGuide: String? { nil }
    func dismissFirstPokemonGuide() {}
    func dismissConnectionIssue() {}
    var rosterMaximumPokemonCount: Int { 6 }
    var isAgentActive: Bool { false }
    var accountMessage: String? { nil }
    var serverStoreOffers: [StoreOffer] { [] }
    var gameCommandInFlight: Bool { false }
    var recoveryOptions: RecoveryItemOptions? { nil }
    var isLoadingRecoveryOptions: Bool { false }
    var recoveryMessage: String? { nil }
    var gymEntranceOpponentID: UUID? { nil }
    func acknowledgeGymEntrance(_ id: UUID) {}
    var battleFeedback: String? { nil }
    func dismissBattleFeedback() {}
    func refreshLearnedMoves() {}
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {}
    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool { false }
    func useEvolutionStone(_ item: InventoryItem, pokemonID: UUID, expecting targetID: Int) -> Bool { false }
    func relearnMove(_ moveID: Int, pokemonID: UUID, replacing slot: Int) -> Bool { false }
    func resolveRosterRelease(releasing id: UUID) {}
    func prepareStarter(_ species: String) async {}
    func claimRedReward(_ species: String) -> RedRewardClaim? { nil }
    func chooseStarter(_ species: String) {}
    func chooseActive(_ id: UUID) {}
    func swapPokemon(_ first: UUID, _ second: UUID) {}
    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection? { nil }
    func changeHeldItem(_ change: (inout TrainerGame) -> HeldItemRejection?) -> HeldItemRejection? { nil }
    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection? { nil }
    func dismissNicknameOffer() {}
    func startBattle() {}
    func startGym(_ badge: GymBadge) {}
    func rematchGym(_ badge: GymBadge) {}
    func startJohtoBattle(_ command: GameCommand) {}
    func startTrainerBattle(_ trainer: SpecialTrainer) {}
    func switchGym(to id: UUID) {}
    func forfeitGym() {}
    func runAway() {}
    func useMove(at slot: Int) {}
    func resolveVictory(capture: Bool) {}
    func takeEvolutionStoneShopNotice() -> String? { nil }
    func purchase(_ item: InventoryItem, quantity: Int) {}
    func useItem(_ item: InventoryItem, moveSlot: Int?) {}
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?) {}
    func loadRecoveryOptions(for item: InventoryItem) async {}
    func throwBall(_ ball: InventoryItem) {}
    func usePotion() {}
    func useEther() {}
    func healAtCenter() -> CenterHealOutcome { .notReady }
    func receiveEgg() -> Bool { false }
    func hatchEgg() -> GamePokemon? { nil }
    func exchangeBattlePoints(for item: InventoryItem, quantity: Int) -> Bool { false }
    func vend(_ item: InventoryItem) -> VendingOutcome { .notSaved }
    func acceptPendingEvolution(of pokemonID: UUID) {}
    func cancelPendingEvolution(of pokemonID: UUID) {}
    func recordDisplay(_ display: AnalyticsDisplay) {}
}
