import AppKit
import CoreText
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class StarterCaseResources: NSObject {}

/// Acceptance criteria 1-6 of docs/specs/2026-12-18-starter-briefcase-redesign.md.
@MainActor
@Suite(.serialized)
struct StarterCaseTests {
    private let bundle = Bundle(for: StarterCaseResources.self)

    // Criterion 1 (and the one way back, criterion 4's input path): every starter of both cases can be chosen with
    // the keyboard, after going back out of the case once with Esc or the menu key.
    @Test(arguments: [(0, 0, "Bulbasaur"), (0, 1, "Charmander"), (0, 2, "Squirtle"),
                      (1, 0, "Chikorita"), (1, 1, "Cyndaquil"), (1, 2, "Totodile")])
    func eachOfTheSixStartersCanBeChosen(caseIndex: Int, ball: Int, species: String) throws {
        var chosen: [String] = []
        let window = host(StarterBriefcaseView(initialState: StarterSelectionState(johto: true), reducedMotion: false) {
            chosen.append($0); return true
        })
        defer { window.close() }
        for _ in 0..<caseIndex { try press(124, window) }
        try press(36, window) // open the case
        try press(36, window) // Enter skips the opening to its last frame
        for _ in 0..<2 { try press(124, window) }
        try press(caseIndex == 0 ? 53 : 46, window) // Esc / menu key: the lid closes
        try press(36, window) // skip the closing
        try press(36, window) // open the same case again
        try press(36, window)
        for _ in 0..<2 { try press(123, window) } // the cursor stayed on the third ball
        for _ in 0..<ball { try press(124, window) }
        try press(36, window) // the confirmation
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        try press(36, window) // 함께하기
        #expect(chosen == [species])
    }

    // Criterion 3.
    @Test func openingTimeAndEnterSkip() {
        #expect((1.4...1.8).contains(StarterCaseOpening.duration(reducedMotion: false)))
        #expect(StarterCaseOpening.duration(reducedMotion: true) <= 0.3)
        for reduced in [false, true] {
            let end = StarterCaseOpening.frame(elapsed: StarterCaseOpening.duration(reducedMotion: reduced), reducedMotion: reduced)
            #expect(end.plate == .open && end.bloom == 0 && end.balls == [1, 1, 1])
            #expect(StarterCaseOpening.frame(elapsed: 0, reducedMotion: reduced).balls == [0, 0, 0])
        }
        // Each plate cut stays fully under the light for at least 50 ms on both sides (a late or early frame never
        // shows the swap).
        for cut in StarterCaseOpening.cuts {
            for time in [cut - 0.05, cut, cut + 0.05] {
                #expect(StarterCaseOpening.frame(elapsed: time, reducedMotion: false).bloom == 1, "\(time)")
            }
        }
        var state = StarterSelectionState(johto: true)
        state.openCase(at: 10)
        #expect(state.phase == .opening)
        state.skipTransition()
        #expect(state.phase == .choosing)
    }

    // Criterion 5 (screen side; the domain tests cover "only once" and "a full party goes to the PC").
    @Test func laterReturnsOnTheNextOpeningAndEachClaimHasItsMessage() {
        var session = RedRewardSession()
        #expect(session.region(pending: .johto, blocked: false) == .johto)
        #expect(session.region(pending: .johto, blocked: true) == nil)
        session.later()
        #expect(session.region(pending: .johto, blocked: false) == nil)
        session.panelOpened()
        #expect(session.region(pending: .johto, blocked: false) == .johto)
        session.claiming(.johto)
        #expect(session.region(pending: nil, blocked: false) == .johto) // the result stays on screen after the claim
        #expect(session.region(pending: nil, blocked: true) == nil) // until a trade or an encounter needs the panel

        let results: [RedRewardResult] = [.received(species: "Chikorita", claim: .party(1), boxName: nil),
            .received(species: "Chikorita", claim: .box(2), boxName: "박스 3"),
            .received(species: "Chikorita", claim: .noRoom, boxName: nil),
            .received(species: "Chikorita", claim: .refused, boxName: nil), .failed]
        L10n.with(.korean) {
            #expect(Set(results.map(\.message)).count == results.count)
            #expect(results[1].message.contains("박스 3"))
        }
        #expect(results.map(\.tookReward) == [true, true, false, false, false])
    }

    // Criteria 1, 4 and 5 by mouse: a case, 돌아가기, the other case, a ball; and 나중에 받기 on the reward. Enter skips
    // each opening and closing, as in the keyboard test. First, no cursor goes past its list (crash-safety).
    @Test func theMousePathReachesEveryStep() async throws {
        var clamped = StarterSelectionState(johto: true)
        clamped.moveCase(to: 5)
        #expect(clamped.regionIndex == 1)
        clamped.moveCase(to: -3)
        #expect(clamped.regionIndex == 0)
        clamped.openCase(at: 0)
        clamped.skipTransition()
        clamped.move(to: 9)
        #expect(clamped.index == 2)

        var chosen: [String] = []
        // Full motion, so each transition is surely still running when Enter skips it.
        let window = host(StarterBriefcaseView(initialState: StarterSelectionState(johto: true), reducedMotion: false) {
            chosen.append($0); return true
        }, front: true)
        defer { window.close() }
        func center(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
        try await click(center(StarterCasePlates.caseFootprint(.johto)), window)
        try press(36, window)
        try await click(Self.backButton, window) // 돌아가기 closes the Johto case
        try press(36, window)
        try await click(center(StarterCasePlates.caseFootprint(.kanto)), window)
        try press(36, window)
        let ball = StarterCasePlates.openLoops[2]
        try await click(CGPoint(x: ball.x, y: ball.y - StarterBallRow.seat), window)
        try await Task.sleep(for: .milliseconds(600)) // the confirmation's input gate
        try press(36, window) // 함께하기
        #expect(chosen == ["Squirtle"])

        var later = 0
        let reward = host(RedRewardView(initialState: RedRewardState(region: .johto), reducedMotion: true,
            onClaim: { _ in nil }, onLater: { later += 1 }, onClose: { _ in }), front: true)
        defer { reward.close() }
        try await click(Self.backButton, reward)
        #expect(later == 1)
    }

    // Criterion 5 by keyboard: Esc is 나중에 받기; Enter then 예 claims the selected species; any key closes the result.
    @Test func rewardKeysLaterClaimAndClose() throws {
        var later = 0, claimed: [String] = [], closed: [RedRewardResult] = []
        let window = host(RedRewardView(initialState: RedRewardState(region: .johto), reducedMotion: true,
            onClaim: { claimed.append($0); return .received(species: $0, claim: .party(1), boxName: nil) },
            onLater: { later += 1 }, onClose: { closed.append($0) }))
        defer { window.close() }
        try press(53, window)
        #expect(later == 1 && claimed.isEmpty)
        try press(124, window)
        try press(36, window) // the question
        try press(36, window) // 예
        #expect(claimed == ["Cyndaquil"])
        try press(36, window)
        #expect(closed.count == 1 && closed.first?.tookReward == true)
    }

    // The reward takes over only the home state: an open trade, a waiting wild Pokémon or a move to learn (a status
    // modal) keeps its own screen.
    @Test(arguments: ["trade", "encounter", "learnMove"])
    func theRewardWaitsBehindATradeOrAnEncounter(blocker: String) throws {
        var game = TrainerGame()
        game.setTrainer(name: "Gold", appearance: .male)
        game.chooseLocalStarter("Squirtle", seed: 7, johto: true)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["defeatedSpecialTrainers"] = ["green", "red"]
        let home = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(PetView(tokenUsageStore: FakeLinkStore(game: home, center: nil)).redRewardRegion == .johto)
        // Home is the party or the main menu (a panel opens on it), whatever destination is behind the menu.
        #expect(PetView.isRewardHome(destination: .bag, showsMainMenu: true))
        #expect(!PetView.isRewardHome(destination: .bag, showsMainMenu: false))

        let store: FakeLinkStore
        if blocker == "trade" {
            store = FakeLinkStore(game: home, center: nil)
            let center = TradeCenter(link: PairedTradeLink(), game: { home }, apply: { _, _ in true })
            center.open()
            try #require(center.isOpen)
            store.tradeCenter = center
        } else if blocker == "learnMove" {
            var pet = try #require(home.pokemon.first)
            pet.learning = MoveLearningState(catalogVersion: "hgss-local-v1", level: 7, species: 7, processed: [],
                pending: [GameMove(name: "Bubble", power: 20, pp: 30, maxPP: 30, moveId: 145)])
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pet]))
            store = FakeLinkStore(game: try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json)), center: nil)
        } else {
            json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
                WildEncounter(pokemon: GamePokemon(species: "Rattata", level: 5), createdAt: Date(timeIntervalSince1970: 1_000))))
            store = FakeLinkStore(game: try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json)), center: nil)
        }
        let view = PetView(tokenUsageStore: store)
        #expect(view.redRewardRegion == nil)
        switch blocker {
        case "trade": #expect(store.tradeCenter?.isOpen == true)
        case "encounter": #expect(view.localEncounterOffer != nil)
        default: #expect(view.presentsStatusModal)
        }
    }

    // Criterion 2: every still screen's text fits its window in Korean and English without shrinking; the renders
    // go to docs/generated/hgss-audit for review against docs/design/assets/starter-briefcase/.
    @Test(arguments: [AppLanguage.korean, .english])
    func stillScreensFitAndRender(language: AppLanguage) throws {
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let suffix = language.rawValue
        try L10n.with(language) {
            let secondary = try #require(NSFont(name: "Galmuri9-Regular", size: HGSS.ds(9)))
            let body = try #require(NSFont(name: "Galmuri11-Regular", size: HGSS.ds(11)))
            let prompt = try #require(NSFont(name: "Galmuri11-Regular", size: HGSS.ds(9)))
            let dialogue = try #require(NSFont(name: "Galmuri11-Regular", size: HGSS.ds(10)))
            func width(_ text: String, _ font: NSFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
            // Prompt bar: the text box shares the row with the back button (its label plus the button's insets).
            func promptRoom(_ back: String) -> CGFloat { 512 - 2 * HGSS.Metrics.inset - HGSS.Metrics.gap - (width(back, dialogue) + 40) - 2 * HGSS.Metrics.gap }
            #expect(width(L10n.t("어느 가방을 열까요?"), dialogue) <= 464)
            // Hints with keycaps are measured as laid out.
            func hint(_ text: String, _ font: Font) -> CGFloat { NSHostingView(rootView: HGSSKeyHint(text: text).font(font)).fittingSize.width }
            let promptFont = Font.custom("Galmuri11-Regular", fixedSize: HGSS.ds(9))
            #expect(hint(L10n.t("← → 가방 고르기 · Enter 열기"), HGSS.text(.secondary)) <= 464)
            #expect(hint(L10n.t("← → 고르기 · Enter 볼 열기"), promptFont) <= promptRoom(L10n.t("돌아가기")))
            #expect(hint(L10n.t("← → 고르기 · Enter 받기"), promptFont) <= promptRoom(L10n.t("나중에 받기")))
            let tagFont = try #require(NSFont(name: "Galmuri11-Bold", size: HGSS.ds(10)))
            #expect(width(L10n.t("레드에게 승리한 기념 선물"), body) + 2 * HGSS.ds(14) + 2 * HGSS.ds(10) <= 512)
            #expect(width(L10n.t("고르지 않은 지방의 포켓몬 한 마리를 데려갈 수 있어요"), secondary) + 8 <= 512)
            let label = StarterSelectionState(johto: true).regions.map { width(StarterRegionLabel.title($0), secondary) + 2 * HGSS.Metrics.gap }.reduce(0, +)
            let entryFont = try #require(NSFont(name: "Galmuri11-Regular", size: 12))
            let cardText = StarterDexCard.width - 2 * HGSS.Metrics.gap
            #expect(label + 8 + HGSS.Metrics.gap + StarterDexCard.width <= 512)
            for region in StarterRegion.allCases {
                for candidate in StarterSelectionState.candidates(for: region) {
                    let entry = try #require(StarterDexEntry.entry(for: candidate.species))
                    let lines = (entry.entry as NSString).boundingRect(with: CGSize(width: cardText, height: 1000),
                        options: [.usesLineFragmentOrigin], attributes: [.font: entryFont]).height / entryFont.boundingRectForFont.height
                    #expect(lines <= 2.5, "\(candidate.species) entry takes \(lines) lines")
                    let head = width(String(format: "No.%03d", candidate.dex), secondary) + 2 * HGSS.ds(3) + HGSS.Metrics.gap + width(candidate.name, body)
                    let facts = width(entry.size, secondary)
                        + candidate.types.map { width(PokemonTypeName.name(for: $0) ?? $0, secondary) + 2 * HGSS.ds(3) }.reduce(0, +)
                        + HGSS.Metrics.gap * CGFloat(candidate.types.count)
                    #expect(head <= cardText && width(candidate.classification, secondary) <= cardText && facts <= cardText,
                            "\(candidate.species) card facts")
                    #expect(width(L10n.t("{pokemon|을/를} 데려갈까요?", ["pokemon": candidate.name]), dialogue) <= 512 - 2 * HGSS.Metrics.dialogueInset)
                    #expect(width(String(format: "No.%03d  ", candidate.dex) + candidate.name, tagFont) + 2 * HGSS.Metrics.gap <= 512 - 2 * HGSS.Metrics.gap)
                }
            }
            let results: [RedRewardResult] = [.received(species: "Totodile", claim: .party(1), boxName: nil),
                .received(species: "Totodile", claim: .box(17), boxName: L10n.t("박스 {number}", ["number": "18"])),
                .received(species: "Totodile", claim: .noRoom, boxName: nil), .received(species: "Totodile", claim: .refused, boxName: nil), .failed]
            for result in results {
                for line in result.message.split(separator: "\n") {
                    #expect(width(String(line), dialogue) <= 512 - 2 * HGSS.Metrics.dialogueInset, "\(line)")
                }
            }

            // Renders.
            for (index, region) in StarterRegion.allCases.enumerated() {
                var state = StarterSelectionState(johto: true)
                state.moveCase(to: index)
                try capture(StarterBriefcaseView(initialState: state, snapshotElapsed: 0, onChoose: { _ in false }), "starter-case-choose-\(region.rawValue)-\(suffix)")
                state.openCase(at: 0)
                // Shake, camera, the first cut, light fading over the half-open plate, the second cut, light fading.
                for time in [0.2, 0.6] + StarterCaseOpening.cuts.flatMap({ [$0 - 0.1, $0 - 0.05, $0, $0 + 0.05, $0 + 0.1] }) {
                    try capture(StarterBriefcaseView(initialState: state, snapshotElapsed: time, onChoose: { _ in false }),
                                "starter-case-opening-\(region.rawValue)-\(Int((time * 100).rounded()))-\(suffix)")
                }
                state.skipTransition()
                for ball in 0..<3 {
                    state.move(to: ball)
                    try capture(StarterBriefcaseView(initialState: state, snapshotElapsed: 0.3, onChoose: { _ in false }), "starter-case-open-\(region.rawValue)-\(ball)-\(suffix)")
                }
                var reward = RedRewardState(region: region)
                try capture(rewardView(reward), "starter-reward-\(region.rawValue)-\(suffix)")
                reward.move(to: 1)
                reward.ask()
                try capture(rewardView(reward), "starter-reward-confirm-\(region.rawValue)-\(suffix)")
            }
            var preview = StarterSelectionState(johto: true)
            preview.moveCase(to: 1)
            preview.openCase(at: 0)
            preview.skipTransition()
            preview.preview(at: 0)
            try capture(StarterBriefcaseView(initialState: preview, snapshotElapsed: 0.5,
                sprite: { HGSSBattleSpriteStore.image(name: $0, back: false, bundle: bundle) }, onChoose: { _ in false }), "starter-case-confirm-\(suffix)")
            // The desktop invitation (Johto on) on a dark and a light desktop, at 1× and 2×.
            for (backdrop, color) in [("dark", Color(white: 0.12)), ("light", Color(red: 0.85, green: 0.88, blue: 0.92))] {
                for scale in [1, 2] {
                    try capture(ZStack { color; StarterInvitationView(johto: true) }.frame(width: 180, height: 136),
                                "starter-invitation-cases-\(backdrop)-\(scale)x-\(suffix)", size: CGSize(width: 180, height: 136), scale: CGFloat(scale))
                }
            }
            for (index, result) in results.enumerated() {
                var reward = RedRewardState(region: .johto)
                reward.move(to: 2)
                reward.show(result)
                try capture(rewardView(reward), "starter-reward-result-\(index)-\(suffix)")
            }
        }
    }

    // The plates ship as lossless WebP (2026-12-20, smaller download); every one of them still loads at 1024×768.
    @Test func everyPlateLoads() throws {
        let kinds: [StarterCasePlates.Kind] = [.choose, .opening, .open, .reward]
        for kind in kinds {
            for region in [StarterRegion.kanto, .johto] {
                let image = try #require(StarterCasePlates.image(kind, region, bundle: bundle), "\(kind) \(region)")
                #expect(image.representations.first?.pixelsWide == 1024)
            }
        }
        #expect(StarterCasePlates.artwork("starter-case-invitation", folder: "StarterBriefcaseArtwork", bundle: bundle) != nil)
    }

    // A checkout without private-assets has no plates: the screens still draw.
    @Test func missingPlatesDrawTheFallback() throws {
        let empty = Bundle(for: NSObject.self)
        var state = StarterSelectionState(johto: true)
        state.openCase(at: 0)
        state.skipTransition()
        let image = try #require(ImageRenderer(content: StarterBriefcaseView(initialState: state, snapshotElapsed: 0.3, onChoose: { _ in false })
            .environment(\.hgssAssetBundle, empty)).cgImage)
        #expect(image.width == 512 && image.height == 384)
        #expect(ImageRenderer(content: rewardView(RedRewardState(region: .kanto)).environment(\.hgssAssetBundle, empty)).cgImage != nil)
    }

    private func rewardView(_ state: RedRewardState) -> some View {
        RedRewardView(initialState: state, snapshotElapsed: 0.8, reducedMotion: false,
            sprite: { HGSSBattleSpriteStore.image(name: $0, back: false, bundle: bundle) },
            onClaim: { _ in .failed }, onLater: {}, onClose: { _ in })
    }

    /// Inside the prompt bar's back button (돌아가기 / 나중에 받기), in panel points from the top left.
    private static let backButton = CGPoint(x: 480, y: 362)

    /// Async like BattleSelectPokemonClickTests: with RunLoop waits only the first click reached the view.
    private func click(_ point: CGPoint, _ window: NSWindow) async throws {
        let location = CGPoint(x: point.x, y: 384 - point.y) // window points start at the bottom left
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await Task.sleep(for: .milliseconds(100))
    }

    /// `front`: mouse events reach the hosted view only in a window on screen (tried without; no click landed).
    private func host<V: View>(_ view: V, front: Bool = false) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        if front { window.orderFrontRegardless() }
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return window
    }

    private func press(_ keyCode: UInt16, _ window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        #expect(GameKeyboardRouter.shared.route(event, in: window))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    private func capture<V: View>(_ view: V, _ name: String, size: CGSize = CGSize(width: 512, height: 384), scale: CGFloat = 1) throws {
        let renderer = ImageRenderer(content: view.environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light))
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(size.width * scale) && image.height == Int(size.height * scale), "\(name)")
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
