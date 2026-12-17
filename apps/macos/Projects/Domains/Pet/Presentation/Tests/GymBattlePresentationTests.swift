import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class GymFixtureResources: NSObject {}

@MainActor
@Suite(.serialized)
struct GymBattlePresentationTests {
    @Test(arguments: [false, true]) func escapeInBattlePartyStaysInTheBattleWindow(forced: Bool) throws {
        let pet = GamePokemon(species: "Pikachu", level: 18)
        var cancellations = 0
        var reachedWindow = false
        let picker = HGSSGymPartyPicker(pokemon: [pet], activeID: pet.id, selectedIndex: 0,
            forced: forced, busy: false, menuIcon: { _ in nil }, isGym: false,
            onSwitch: { _ in Issue.record("Escape switched Pokémon") },
            onCancel: { cancellations += 1 }, onExit: { Issue.record("Escape exited the battle") })
            .gameKeyboard { _ in reachedWindow = true; return true }
        let host = NSHostingView(rootView: picker)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        #expect(GameKeyboardRouter.shared.route(escape, in: window))
        #expect(!reachedWindow)
        #expect(cancellations == (forced ? 0 : 1))
    }

    @Test func healthyBatonPassReplacementDoesNotClaimTheActorFainted() {
        var active = GamePokemon(species: "Bulbasaur", level: 30)
        let reserve = GamePokemon(species: "Squirtle", level: 30)
        func picker(forced: Bool) -> HGSSGymPartyPicker {
            HGSSGymPartyPicker(pokemon: [active, reserve], activeID: active.id, selectedIndex: 1,
                forced: forced, busy: false, menuIcon: { _ in nil }, isGym: true, onSwitch: { _ in }, onCancel: {}, onExit: {})
        }
        // battle_party line 6: the original asks the same "Choose a Pokémon." for every switch, fainted or not.
        #expect(picker(forced: true).selectionPrompt == "포켓몬을 선택해 주십시오")
        active.hp = 0
        #expect(picker(forced: true).selectionPrompt == "포켓몬을 선택해 주십시오")
        #expect(picker(forced: false).selectionPrompt == "포켓몬을 선택해 주십시오")
    }

    @Test func wildBattleSwitchOffersRunInsteadOfGymForfeit() {
        let active = GamePokemon(species: "Charmeleon", level: 19)
        func picker(isGym: Bool) -> HGSSGymPartyPicker {
            HGSSGymPartyPicker(pokemon: [active], activeID: active.id, selectedIndex: 0, forced: false, busy: false,
                menuIcon: { _ in nil }, isGym: isGym, onSwitch: { _ in }, onCancel: {}, onExit: {})
        }
        #expect(picker(isGym: false).exitTitle == "도망")
        #expect(picker(isGym: true).exitTitle == "포기")
    }

    @Test func terminalReceiptPreservesTrainerIdentityWithoutAnActiveBattle() throws {
        let player = try HGSSBattleFixture.pokemon("Bulbasaur", level: 16, moves: ["Vine Whip"])
        let opponent = try HGSSBattleFixture.pokemon("Onix", level: 14, moves: ["Rock Throw"])
        let receipt = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: opponent.hp, hpAfter: 0, maxHP: opponent.maxHP, move: "Vine Whip"),
            .init(kind: "faint", side: "opponent", hpBefore: 0, hpAfter: 0, maxHP: opponent.maxHP),
        ], gymId: "boulder")
        let restored = try JSONDecoder().decode(BattlePresentation.self, from: JSONEncoder().encode(receipt))
        #expect(restored.gymId == "boulder")
        #expect(restored.isPlayable)
        let timeline = BattleTimeline(restored, catalog: BattleAnimationCatalog.load(), reducedMotion: true)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.hp == 0)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.id == opponent.id)
    }

    @Test func nextGymCaseAndForcedSwitchFitTheirExistingSurfaces() throws {
        let bundle = try resources()
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        // Same budget as GymBadgeCaseVisualTests: the menu panel's scroll area between its title and prompt bars.
        func caseImage(_ game: TrainerGame) throws -> CGImage {
            try capture(HGSSGymChallengeView(game: game, signedIn: true, busy: false, onStart: { _ in })
                .padding(8).frame(width: 492, height: 294, alignment: .top).background(HGSS.aqua)
                .environment(\.hgssAssetBundle, bundle))
        }
        let first = try caseImage(game)
        #expect(first.width == 492 && first.height == 294)
        try write(first, name: "gym-next-brock")
        func earning(_ count: Int) -> TrainerGame {
            var copy = game
            for badge in GymBadge.allCases.prefix(count) {
                _ = copy.applyGymBattleResult(.init(badge: badge, outcome: .victory, resolvedAt: Date(timeIntervalSince1970: 1_000)))
            }
            return copy
        }
        #expect(earning(3).gymBadgeTier == 3)
        try write(try caseImage(earning(3)), name: "gym-next-surge")
        try write(try caseImage(earning(8)), name: "gym-case-complete")
        var fainted = GamePokemon(species: "Bulbasaur", level: 16)
        fainted.hp = 0
        let members = [fainted, GamePokemon(species: "Pikachu", level: 18), GamePokemon(species: "Oddish", level: 14)]
        let picker = HGSSGymPartyPicker(pokemon: members, activeID: fainted.id, selectedIndex: 1,
            forced: true, busy: false, menuIcon: { _ in nil }, isGym: true, onSwitch: { _ in }, onCancel: {}, onExit: {})
            .environment(\.hgssAssetBundle, bundle)
        let partyImage = try capture(picker)
        #expect(partyImage.width == 512 && partyImage.height == 384)
        try write(partyImage, name: "gym-forced-switch")
    }

    @Test func partySwitchShowsTheContextMenuSourceMarkAndSlideOffsets() throws {
        let bundle = try resources()
        let party = ["Bulbasaur", "Pikachu", "Oddish", "Geodude"].map { GamePokemon(species: $0, level: 12) }
        func screen(source: Int?, menu: Bool, offsets: [Int: CGFloat]) -> some View {
            VStack(spacing: 4) {
                HGSSPartyGrid(maximum: 6) { index in
                    if party.indices.contains(index) {
                        HGSSPartyCard(pokemon: party[index], isSelected: index == 2, isActive: index == 0, isLead: index == 0,
                                      isSwapSource: index == source) { Color.clear }
                            .offset(x: offsets[index] ?? 0)
                    } else {
                        HGSSPartyArtwork(name: "party-empty").frame(width: HGSS.ds(128), height: HGSS.ds(48))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if menu {
                        HGSSPartyContextMenu(options: [.summary, .swap, .quit], selectedIndex: 1, onSelect: { _ in })
                            .padding(HGSS.Metrics.gap)
                    }
                }
                HGSSPromptBar(text: menu ? "이상해씨를 어떻게 할까요?" : "어디로 이동할까요?", onBack: {})
            }
            .padding(4).frame(width: 520).background(HGSS.aqua)
            .environment(\.hgssAssetBundle, bundle)
        }
        try write(capture(screen(source: nil, menu: true, offsets: [:])), name: "party-switch-menu")
        try write(capture(screen(source: 1, menu: false, offsets: [:])), name: "party-switch-target")
        try write(capture(screen(source: 1, menu: false, offsets: [1: HGSS.ds(64), 2: -HGSS.ds(64)])), name: "party-switch-slide")
    }

    @Test func resumedGymVictoryKeepsBothScreensUntilTheBadgeIsDismissed() async throws {
        let store = try FakeRecoveryStore(party: [], item: .potion)
        store.game.chooseLocalStarter("Squirtle", seed: 8)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let player = try #require(store.game.active)
        store.localBattleSteps = [.init(player: player, opponent: GamePokemon(species: "Onix", level: 14),
                                        message: "웅에게 승리했다!", gymID: GymBadge.boulder.rawValue)]
        let existing = Set(NSApplication.shared.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, try resources()))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))
        let panel = try #require(NSApplication.shared.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        let battleHeight = panel.frame.height
        let earned = store.game.applyGymBattleResult(.init(badge: .boulder, outcome: .victory))
        #expect(earned)
        try await Task.sleep(for: .milliseconds(300))
        store.localBattleSteps.removeAll()
        try await Task.sleep(for: .milliseconds(500))
        #expect(panel.frame.height == battleHeight)
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
        #expect(GameKeyboardRouter.shared.route(enter, in: panel))
        try await Task.sleep(for: .milliseconds(500))
        #expect(panel.frame.height < battleHeight)
    }

    @Test func badgeAwardLandsTheBadgeThenOffersGymLeadersAndMenu() throws {
        let bundle = try resources()
        #expect(BadgeAwardTimeline.scale(0) < 1 && BadgeAwardTimeline.scale(BadgeAwardTimeline.settled) == 1)
        #expect(BadgeAwardTimeline.flash(BadgeAwardTimeline.landing) > 0 && BadgeAwardTimeline.flash(BadgeAwardTimeline.settled) == 0)
        for (tick, name) in [(12, "drop"), (BadgeAwardTimeline.landing + 1, "flash"), (36, "glint"), (BadgeAwardTimeline.settled, "settled")] {
            let view = HGSSBadgeAwardScreen(badge: .thunder, earnedCount: 3, partyCount: 2, onGyms: {}, onMenu: {}, fixedTick: tick)
                .environment(\.hgssAssetBundle, bundle)
            let image = try capture(view)
            #expect(image.width == 512 && image.height == 768)
            try write(image, name: "badge-award-\(name)")
        }
    }

    /// The app's 32×32 menu icons, as on the party screen.
    private func menuIconImage(_ name: String) -> NSImage? {
        let number = KantoSpecies.species(named: name)?.dexNumber ?? 0
        return NSImage(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../App/Resources/PokemonMenuIcons/menu-\(number).png").standardized)
    }

    private func encounterParty() -> HGSSEncounterParty {
        var members = ["Gyarados", "Eevee", "Onix", "Pikachu", "Kadabra"].map { GamePokemon(species: $0, level: 30) }
        members[2].hp = 0
        members[3].hp = members[3].maxHP / 3
        return HGSSEncounterParty(members: members, maximum: 6, activeID: members[0].id, cursor: 0, icon: menuIconImage,
                                  onSelect: { _ in }, onBack: {})
    }

    /// Spec 2026-12-02-wild-waiting-field-and-party: one menu-sized pixel scene. The lead stands in the grass, the bush
    /// appears only once AI work has counted, and the live badge changes while the agent works.
    @Test func encounterFieldIsOneLivePixelScreen() throws {
        let bundle = try resources()
        let party = encounterParty()
        func render(lead: GamePokemon?, progress: Double = 0.5, working: Bool = true, wild: GamePokemon? = nil) throws -> CGImage {
            let question = wild.map { HGSSEncounterQuestion(wild: $0, cursor: 0, canBattle: true, onBattle: {}, onLater: {}) }
            return try capture(HGSSEncounterField(lead: lead, encounterProgress: progress, isWorking: working, question: question,
                                                  party: party, frozenTime: 1).environment(\.hgssAssetBundle, bundle))
        }
        let waiting = try render(lead: party.members[0])
        #expect(waiting.width == 512 && waiting.height == 384)
        func differs(_ a: CGImage, _ b: CGImage, _ rect: CGRect) -> Bool {
            let pa = PixelMeasure(a), pb = PixelMeasure(b)
            return (Int(rect.minX)..<Int(rect.maxX)).contains { x in (Int(rect.minY)..<Int(rect.maxY)).contains { pa.color(x: x, y: $0) != pb.color(x: x, y: $0) } }
        }
        // The lead stands at its feet point (grid 80, 94 → 160, 188).
        #expect(differs(waiting, try render(lead: nil), CGRect(x: 110, y: 110, width: 100, height: 70)))
        // The bush is absent before any work counts.
        let bush = WildWaitScene.bushX(progress: 0.5) * 2
        #expect(differs(waiting, try render(lead: party.members[0], progress: 0), CGRect(x: bush - 30, y: 130, width: 60, height: 50)))
        // The live badge at the top right, clear of the lead.
        #expect(differs(waiting, try render(lead: party.members[0], working: false), CGRect(x: 400, y: 8, width: 104, height: 28)))
        try write(waiting, name: "encounter-waiting")
        // A wild Pokémon that came out shakes the bush there, and the question replaces the party.
        let asking = try render(lead: party.members[0], wild: GamePokemon(species: "Psyduck", level: 27))
        #expect(differs(asking, waiting, CGRect(x: WildWaitScene.wildX * 2 - 30, y: 120, width: 60, height: 60)))
        #expect(differs(asking, waiting, CGRect(x: 0, y: 192, width: 512, height: 192)))
        // Its identity stays hidden: another species asks with the very same pixels.
        let other = try render(lead: party.members[0], wild: GamePokemon(species: "Pikachu", level: 5))
        #expect(!differs(asking, other, CGRect(x: 0, y: 0, width: 512, height: 384)))
        try write(asking, name: "encounter-question")
    }

    /// 배틀하기's HGSS grass transition over the field: a white flash, bars from the corners, then a black screen.
    @Test func encounterTransitionCoversTheField() throws {
        let bundle = try resources()
        let party = encounterParty()
        let question = HGSSEncounterQuestion(wild: GamePokemon(species: "Psyduck", level: 27), cursor: 0, canBattle: true,
                                             onBattle: {}, onLater: {})
        let transition = HGSSWildEncounterTransition(night: false)
        func render(_ tick: Int) throws -> PixelMeasure {
            let image = try capture(HGSSEncounterField(lead: party.members[0], encounterProgress: 1, question: question, party: party,
                frozenTime: 1, hour: 12, transition: transition.frame(at: tick)).environment(\.hgssAssetBundle, bundle))
            try write(image, name: "encounter-transition-\(tick)")
            return PixelMeasure(image)
        }
        // Brightness 16: the whole screen is white at the flash's peak.
        func red(_ pixels: PixelMeasure, _ x: Int, _ y: Int) -> CGFloat { pixels.color(x: x, y: y)?.redComponent ?? -1 }
        let flash = try render(5)
        #expect([(4, 4), (300, 300), (160, 140)].allSatisfy { red(flash, $0.0, $0.1) > 0.99 })
        // Mid-wipe: the top-left cell (2×) is black, the centre is still the field.
        let wipe = try render(36)
        #expect(red(wipe, 32, 32) == 0 && red(wipe, 256, 200) > 0.01)
        // The last frame is black from corner to corner.
        let black = try render(HGSSWildEncounterTransition.totalFrames)
        #expect([(0, 0), (511, 0), (256, 192), (0, 383), (511, 383)].allSatisfy { red(black, $0.0, $0.1) == 0 })
    }

    /// User request 2026-12-04: a full gauge says a trainer is coming when the next encounter is one; the plate stays in the
    /// scene's top-right corner in both languages.
    @Test(arguments: [AppLanguage.korean, .english])
    func fullGaugeNamesAComingTrainer(language: AppLanguage) throws {
        let bundle = try resources()
        let party = encounterParty()
        func render(trainer: Bool) throws -> PixelMeasure {
            let image = try L10n.with(language) {
                try MainActor.assumeIsolated {
                    try capture(HGSSEncounterField(lead: party.members[0], encounterProgress: 1, party: party, frozenTime: 1, hour: 12,
                                                   isTrainerNext: trainer).environment(\.hgssAssetBundle, bundle))
                }
            }
            if trainer { try write(image, name: "encounter-gauge-trainer-\(language == .english ? "en" : "ko")") }
            return PixelMeasure(image)
        }
        let wild = try render(trainer: false), trainer = try render(trainer: true)
        func changed(_ rows: Range<Int>, _ columns: Range<Int>) -> Bool {
            rows.contains { y in columns.contains { x in
                guard let a = wild.color(x: x, y: y), let b = trainer.color(x: x, y: y) else { return false }
                return abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent) > 0.05
            } }
        }
        // Only the caption under the percentage changes; the meadow's left half and the party tray stay the same.
        #expect(changed(40..<110, 200..<512))
        #expect(!changed(0..<192, 0..<150) && !changed(192..<384, 0..<512))
    }

    /// A trainer's question takes the trainer transition (`HGSSTrainerEncounterTransition`): Poké Balls, then black.
    @Test func trainerTransitionDrawsTheBallsAndOpensBlackWindows() throws {
        let bundle = try resources()
        let party = encounterParty()
        let question = HGSSEncounterQuestion(wild: GamePokemon(species: "Psyduck", level: 27), cursor: 0, canBattle: true,
                                             trainerName: "불놀이꾼", onBattle: {}, onLater: {})
        func render(night: Bool, _ tick: Int) throws -> PixelMeasure {
            let frame = HGSSTrainerEncounterTransition(night: night).frame(at: tick)
            let image = try capture(HGSSEncounterField(lead: party.members[0], encounterProgress: 1, question: question, party: party,
                frozenTime: 1, hour: 12, transition: frame).environment(\.hgssAssetBundle, bundle))
            try write(image, name: "encounter-trainer-transition-\(night ? "night" : "day")-\(tick)")
            return PixelMeasure(image)
        }
        func isBallRed(_ pixels: PixelMeasure, _ x: Int, _ y: Int) -> Bool {
            guard let color = pixels.color(x: x, y: y) else { return false }
            return color.redComponent > 0.8 && color.greenComponent < 0.4
        }
        func isBlack(_ pixels: PixelMeasure, _ x: Int, _ y: Int) -> Bool { pixels.color(x: x, y: y)?.redComponent == 0 }
        // Day, mid-roll: both balls cross the centre line, red tops 20 DS px above their centres (128, 64) and (128, 128).
        let roll = try render(night: false, 28)
        #expect(isBallRed(roll, 256, 88) && isBallRed(roll, 256, 216))
        // Night, splitting by 78 px: black right of the upper half and left of the lower half; the upper ball half moved left.
        let split = try render(night: true, 39)
        #expect(isBlack(split, 480, 40) && isBlack(split, 40, 340) && !isBlack(split, 200, 300))
        #expect(isBallRed(split, 60, 120))
        for night in [false, true] {
            let black = try render(night: night, HGSSTrainerEncounterTransition.totalFrames)
            #expect([(0, 0), (511, 0), (256, 192), (0, 383), (511, 383)].allSatisfy { isBlack(black, $0.0, $0.1) })
        }
    }

    /// User request 2026-12-03: the question's empty lower area shows the lead's state (what the battle is fought with).
    @Test func encounterQuestionShowsTheLeadsState() throws {
        let bundle = try resources()
        let party = encounterParty()
        let wild = GamePokemon(species: "Psyduck", level: 27)
        func render(_ lead: GamePokemon) throws -> CGImage {
            let question = HGSSEncounterQuestion(wild: wild, cursor: 0, canBattle: lead.hp > 0, onBattle: {}, onLater: {})
            return try capture(HGSSEncounterField(lead: lead, encounterProgress: 1, question: question, party: party, frozenTime: 1)
                .environment(\.hgssAssetBundle, bundle))
        }
        func differs(_ a: CGImage, _ b: CGImage) -> Bool {
            let pa = PixelMeasure(a), pb = PixelMeasure(b)
            // The lead card: below the scene, above the question line.
            return (0..<512).contains { x in (200..<292).contains { pa.color(x: x, y: $0) != pb.color(x: x, y: $0) } }
        }
        let gyarados = party.members[0]
        let healthy = try render(gyarados)
        var hurt = gyarados
        hurt.hp = gyarados.maxHP / 3
        var poisoned = gyarados
        poisoned.status = .poison
        var fainted = gyarados
        fainted.hp = 0
        #expect(differs(healthy, try render(party.members[1])), "species")
        #expect(differs(healthy, try render(hurt)), "hp")
        #expect(differs(healthy, try render(poisoned)), "status")
        #expect(differs(healthy, try render(fainted)), "fainted")
        try write(healthy, name: "encounter-question-lead")
        try write(try render(fainted), name: "encounter-question-lead-fainted")
    }

    /// Spec 2026-12-04-local-trainer-battles: a gauge trainer asks with its class name; every name keeps the layout.
    @Test(arguments: [AppLanguage.korean, .english])
    func encounterQuestionNamesTheTrainer(language: AppLanguage) throws {
        let bundle = try resources()
        let party = encounterParty()
        func render(_ trainer: LocalTrainerClass?) throws -> CGImage {
            try L10n.with(language) {
                try MainActor.assumeIsolated {
                    let question = HGSSEncounterQuestion(wild: GamePokemon(species: "Psyduck", level: 27), cursor: 0, canBattle: true,
                                                         trainerName: trainer?.name, onBattle: {}, onLater: {})
                    return try capture(HGSSEncounterField(lead: party.members[0], encounterProgress: 1, question: question,
                        party: party, frozenTime: 1).environment(\.hgssAssetBundle, bundle))
                }
            }
        }
        let wild = PixelMeasure(try render(nil))
        for trainer in LocalTrainerClass.all {
            let image = try render(trainer)
            if trainer.id == "firebreather" { try write(image, name: "encounter-question-trainer-\(language.rawValue)") }
            // The title changes; the question line below it and the two buttons stay where the wild question has them.
            // Text antialiasing varies by 1/255 between renders, so only visible changes count.
            let b = PixelMeasure(image)
            func changed(_ x: Int, _ y: Int) -> Bool {
                guard let p = wild.color(x: x, y: y), let q = b.color(x: x, y: y) else { return true }
                return max(abs(p.redComponent - q.redComponent), abs(p.greenComponent - q.greenComponent), abs(p.blueComponent - q.blueComponent)) > 0.05
            }
            #expect((0..<300).contains { x in (300..<336).contains { changed(x, $0) } }, "\(trainer.id)")
            #expect(!(0..<512).contains { x in (336..<384).contains { changed(x, $0) } }, "\(trainer.id)")
            #expect(!(360..<512).contains { x in (292..<384).contains { changed(x, $0) } }, "\(trainer.id)")
        }
    }

    /// Spec 2026-12-03-field-time-of-day: dawn, dusk and night change the sky and ground, never the lead or the tray.
    @Test func encounterFieldFollowsTheTimeOfDay() throws {
        let bundle = try resources()
        let party = encounterParty()
        func render(hour: Double) throws -> CGImage {
            try capture(HGSSEncounterField(lead: party.members[0], encounterProgress: 0.5, party: party, frozenTime: 1, hour: hour)
                .environment(\.hgssAssetBundle, bundle))
        }
        let noon = PixelMeasure(try render(hour: 12))
        for (hour, name) in [(5.0, "encounter-dawn"), (18.5, "encounter-dusk"), (23.0, "encounter-night")] {
            let image = try render(hour: hour)
            let scene = PixelMeasure(image)
            // Sky (top left corner) and meadow (left of the lead) change.
            #expect(scene.color(x: 4, y: 4) != noon.color(x: 4, y: 4), "\(name) sky")
            #expect(scene.color(x: 20, y: 150) != noon.color(x: 20, y: 150), "\(name) meadow")
            // The lead's body (grid 80, 70 → 160, 140) and the party tray stay as they are at noon.
            #expect(scene.color(x: 160, y: 140) == noon.color(x: 160, y: 140), "\(name) lead")
            #expect(scene.color(x: 2, y: 382) == noon.color(x: 2, y: 382), "\(name) tray")
            try write(image, name: name)
        }
    }

    /// The party tray keeps the same 8 pt margin on every side, and each icon's drawn pixels sit in the middle of its
    /// 64 pt square (user report 2026-12-03: uneven left/right gap, icons off-centre vertically).
    @Test func waitingPartyTrayHasEvenMarginsAndCentredIcons() throws {
        let image = try capture(HGSSEncounterField(lead: nil, encounterProgress: 0, party: encounterParty(), frozenTime: 1)
            .environment(\.hgssAssetBundle, try resources()))
        let pixels = PixelMeasure(image)
        let tray = pixels.color(x: 2, y: 382)
        func plate(x: Int, y: Int) -> Bool { pixels.color(x: x, y: y) != tray }
        let row = 192 + 8 + 42
        let left = (0..<40).first { plate(x: $0, y: row) } ?? -1
        let right = 511 - ((472..<512).reversed().first { plate(x: $0, y: row) } ?? -1)
        let top = (192..<240).first { plate(x: 80, y: $0) }.map { $0 - 192 } ?? -1
        let bottom = 383 - ((336..<384).reversed().first { plate(x: 80, y: $0) } ?? -1)
        #expect(left == 8 && right == 8 && top == 8 && bottom == 8, "left \(left) right \(right) top \(top) bottom \(bottom)")
        for name in ["Gyarados", "Eevee", "Pikachu"] {
            let icon = try #require(menuIconImage(name))
            let offset = WildWaitIcon.offset(icon)
            let data = try #require(icon.tiffRepresentation)
            let rep = try #require(NSBitmapImageRep(data: data))
            let rows = (0..<rep.pixelsHigh).filter { y in (0..<rep.pixelsWide).contains { (rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.1 } }
            let cols = (0..<rep.pixelsWide).filter { x in (0..<rep.pixelsHigh).contains { (rep.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.1 } }
            let scale = 64 / CGFloat(rep.pixelsWide)
            let centreY = CGFloat(rows.first! + rows.last! + 1) / 2 * scale + offset.height
            let centreX = CGFloat(cols.first! + cols.last! + 1) / 2 * scale + offset.width
            #expect(abs(centreY - 32) <= 1 && abs(centreX - 32) <= 1, "\(name) centre \(centreX), \(centreY)")
        }
    }

    /// The bush walks from the right edge to where the wild Pokémon comes out as progress fills.
    @Test func bushWalksTowardsTheLead() {
        let xs = [0, 0.25, 0.5, 0.75, 1].map { WildWaitScene.bushX(progress: $0) }
        #expect(xs == xs.sorted(by: >))
        #expect(xs.last == WildWaitScene.wildX)
    }

    /// The encounter field's party screen: → picks the next slot and Enter opens that Pokémon's party menu
    /// (its second entry is "대표 펫으로"); ↓ reaches Back, whose Enter opens the main menu.
    @Test func waitingPartyRowOpensThePartyMenuAndReachesBack() async throws {
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: ["Squirtle", "Pikachu"].map { GamePokemon(species: $0, level: 6) }, item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let first = store.game.pokemon[0].id, second = store.game.pokemon[1].id
        store.game.chooseActive(first)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ codes: UInt16..., command: String? = nil) async throws {
            for code in codes {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                    charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
                #expect(GameKeyboardRouter.shared.route(event, in: panel))
                try await settle()
            }
        }
        let right: UInt16 = 124, down: UInt16 = 125, enter: UInt16 = 36
        try await press(19, command: "2") // The encounter field, cursor on the lead.
        try await press(right, enter) // Pikachu's party menu: 능력 보기, 대표 펫으로, …
        try await press(down, enter)
        #expect(store.game.activeID == second)
        try await press(19, command: "2")
        try await press(down, enter) // Back opens the main menu, whose cursor rests on 배틀.
        try await press(enter)
        // The cursor starts on the new lead, so one step towards Squirtle picks it.
        let leadIndex = try #require(store.game.pokemon.firstIndex { $0.id == second })
        try await press(leadIndex == 0 ? right : 123, enter)
        try await press(down, enter)
        #expect(store.game.activeID == first)
    }

    /// A nickname question left from an earlier capture must not leave the wild-encounter question nowhere to go: the
    /// menu-sized waiting screen still asks, in either theme (user report 2026-12-03: the battle commands squeezed into the
    /// menu-sized panel, and Enter started the battle without asking).
    @Test(arguments: EncounterWaitingTheme.allCases)
    func aPendingNicknameOfferStillAsksTheWildEncounter(theme: EncounterWaitingTheme) async throws {
        UserDefaults.standard.set(theme.rawValue, forKey: EncounterWaitingTheme.storageKey)
        defer { UserDefaults.standard.removeObject(forKey: EncounterWaitingTheme.storageKey) }
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6), GamePokemon(species: "Pidgey", level: 3)],
                                          item: .potion, encounter: GamePokemon(species: "Rattata", level: 5))
        store.game.setTrainer(name: "Gold", appearance: .male)
        var fixture = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.game)) as? [String: Any])
        fixture["nicknameOfferID"] = store.game.pokemon[1].id.uuidString
        store.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fixture))
        #expect(store.game.nicknameOfferID != nil && store.game.pendingEncounter != nil)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        let menu = panel.frame.height
        func press(_ code: UInt16, command: String? = nil, wait: TimeInterval = 0.3) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle(wait)
        }
        try await press(19, command: "2", wait: 1) // 배틀 asks on the menu-sized waiting screen.
        #expect(panel.frame.height == menu && store.startedBattles == 0)
        try await press(36, wait: 3)
        switch theme {
        case .field: // 배틀하기 starts the battle on the battle screens.
            #expect(store.startedBattles == 1)
            #expect(panel.frame.height > menu)
        case .classic: // 예 starts the battle, as in 0.3.2.
            #expect(store.startedBattles == 1)
        }
    }

    /// The nickname question draws the battle's HGSS front sprite, never the desktop pet's Black/White frame.
    @Test func nicknameQuestionUsesTheBattleSprite() async throws {
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6), GamePokemon(species: "Aerodactyl", level: 30)],
                                          item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        var fixture = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.game)) as? [String: Any])
        fixture["nicknameOfferID"] = store.game.pokemon[1].id.uuidString
        store.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fixture))
        // The desktop pet's sprite set, painted magenta so any use of it shows up in the render.
        let magenta = NSImage(size: NSSize(width: 80, height: 80), flipped: false) { rect in
            NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1).setFill(); rect.fill(); return true
        }
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store, sprite: { _ in magenta }).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(0.3))
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await Task.sleep(for: .seconds(1))
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        let menu = panel.frame.height
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, characters: "2", charactersIgnoringModifiers: "2", isARepeat: false, keyCode: 19))
        #expect(GameKeyboardRouter.shared.route(key, in: panel)) // 배틀 opens the question on the battle screens.
        try await Task.sleep(for: .seconds(1.5))
        #expect(panel.frame.height > menu)
        let view = try #require(panel.contentView)
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        var magentaPixels = 0, opaqueTopPixels = 0
        for y in stride(from: 0, to: rep.pixelsHigh / 2, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.8, color.greenComponent < 0.4, color.blueComponent > 0.8 { magentaPixels += 1 }
                if color.alphaComponent > 0.9 { opaqueTopPixels += 1 }
            }
        }
        #expect(opaqueTopPixels > 0)
        #expect(magentaPixels == 0)
    }

    /// Spec 2026-12-03-lounge-setting: 끄기 is reached by the arrows alone, saves once, records once and turns the menu
    /// into the one without the Lounge.
    @Test func settingsTurnTheLoungeOff() async throws {
        let saved = UserDefaults.standard.object(forKey: LoungeSetting.storageKey)
        UserDefaults.standard.removeObject(forKey: LoungeSetting.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: LoungeSetting.storageKey) }
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6)], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ code: UInt16, command: String? = nil) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle()
        }
        let numberKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let settings = try #require(PopoverDestination.menuOrder.firstIndex(of: .account))
        #expect(settings == 7)
        try await press(numberKeys[settings], command: "\(settings + 1)")
        // 알림 설정, the languages, the two waiting screens, then the Lounge switch; Enter turns it off.
        for _ in 0..<(LanguagePreference.all.count + EncounterWaitingTheme.allCases.count + 1) { try await press(125) }
        try await press(36)
        #expect(UserDefaults.standard.object(forKey: LoungeSetting.storageKey) as? Bool == false)
        #expect(store.loungeChoices == [false])
        #expect(PopoverDestination.menuOrder.firstIndex(of: .account) == 9)
        try await press(123) // ← is off: already off, nothing recorded.
        #expect(store.loungeChoices == [false])
        // Reported crash: off, open settings (10th of 10, past the number keys), turn it on and go back to the 8-entry menu.
        try await press(53) // Esc puts the menu cursor on settings; Enter opens it again.
        try await press(36)
        try await press(124) // The settings cursor is kept on the switch; → turns it on.
        #expect(store.loungeChoices == [false, true])
        // Mouse 돌아가기 keeps the old menu cursor; Esc recomputes it. The button sits at (578, 52) of a 665×540 render
        // of the settings panel, lower right in the prompt bar.
        panel.orderFrontRegardless()
        let bounds = try #require(panel.contentView).bounds
        let back = NSPoint(x: bounds.width * 578 / 665, y: bounds.height * 52 / 540)
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: back, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle()
        #expect(PopoverDestination.menuOrder.count == 8)
        try await press(36) // The cursor stays on 계정, the last of the 8 entries.
        #expect(PopoverDestination.menuOrder.firstIndex(of: .account) == 7)
    }

    /// Spec 2026-12-17-pet-menu-discoverability item 4: the page's stage draws the pet the way the desktop does, so a
    /// tall, a tiny and a wide Pokémon, the mini pet and a bigger size each keep their own proportions. Renders the
    /// real panel (`pet-page-<case>.png`) for review.
    @Test func thePetPageStageDrawsEachPetAsTheDesktopDoes() async throws {
        let keys = [PetPage.seenKey, PetDisplayPreferences.miniPetKey, PetDisplayPreferences.petScaleKey, LoungeSetting.storageKey]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        UserDefaults.standard.removeObject(forKey: LoungeSetting.storageKey)
        let bundle = try resources()
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cases: [(name: String, species: String, mini: Bool, scale: Double)] = [
            ("gengar", "Gengar", false, 1), ("diglett", "Diglett", false, 1), ("onix", "Onix", false, 1),
            ("squirtle-mini", "Squirtle", true, 1), ("charizard-150", "Charizard", false, 1.5),
        ]
        for item in cases {
            UserDefaults.standard.set(item.mini, forKey: PetDisplayPreferences.miniPetKey)
            UserDefaults.standard.set(item.scale, forKey: PetDisplayPreferences.petScaleKey)
            let store = try FakeRecoveryStore(party: [GamePokemon(species: item.species, level: 30)], item: .potion)
            store.game.setTrainer(name: "Gold", appearance: .male)
            let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
            let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFront(nil)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(0.3))
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            try await Task.sleep(for: .seconds(1))
            let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: "7", charactersIgnoringModifiers: "7", isARepeat: false, keyCode: 26))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await Task.sleep(for: .seconds(0.6))
            let view = try #require(panel.contentView)
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("pet-page-\(item.name).png"))
            panel.close()
            window.close()
        }
    }

    /// Spec 2026-12-17-pet-menu-discoverability items 3–4: the 펫 entry opens the page and marks it seen; Enter flips
    /// the row's switch and records the press from the page; ← and → change only what is not already so; ↓ from the
    /// last row reaches 돌아가기, which returns to the menu with the cursor on 펫.
    @Test func thePetPageChoicesChangeOnlyWhatTheySay() async throws {
        let keys = [PetPage.seenKey, PetDisplayPreferences.walkingKey, LoungeSetting.storageKey]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        UserDefaults.standard.set(false, forKey: PetDisplayPreferences.walkingKey)
        UserDefaults.standard.set(false, forKey: PetPage.seenKey)
        UserDefaults.standard.removeObject(forKey: LoungeSetting.storageKey)
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6)], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ code: UInt16, command: String? = nil) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle()
        }
        let pet = try #require(PopoverDestination.menuOrder.firstIndex(of: .pet))
        #expect(pet == 6)
        try await press(26, command: "7") // 펫, 7th of the menu.
        #expect(UserDefaults.standard.bool(forKey: PetPage.seenKey))
        try await press(124) // → is on: 펫 고정 already is, nothing to change.
        #expect(!UserDefaults.standard.bool(forKey: PetDisplayPreferences.walkingKey))
        #expect(store.petMenuUses.isEmpty)
        try await press(36) // Enter flips the switch: the pet walks again.
        #expect(UserDefaults.standard.bool(forKey: PetDisplayPreferences.walkingKey))
        #expect(store.petMenuUses == ["pin/page"])
        try await press(123) // ← is off: already off.
        #expect(store.petMenuUses == ["pin/page"])
        for _ in 0..<5 { try await press(125) } // The four rows below, then 돌아가기.
        try await press(36)
        try await press(36) // The menu cursor is on 펫: the page again, on 펫 고정.
        try await press(124)
        #expect(!UserDefaults.standard.bool(forKey: PetDisplayPreferences.walkingKey))
        #expect(store.petMenuUses == ["pin/page", "pin/page"])
    }

    /// Report 2026-12-13: the arrows walked the settings cursor below the panel's edge (끄기, 업데이트 확인) and the list
    /// stayed put, so the cursor vanished. The list follows the cursor.
    @Test func settingsListFollowsTheCursorBelowTheEdge() async throws {
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6)], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ code: UInt16, command: String? = nil) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle()
        }
        let numberKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let settings = try #require(PopoverDestination.menuOrder.firstIndex(of: .account))
        try await press(numberKeys[settings], command: "\(settings + 1)")
        func scrollViews(_ view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
        }
        let content = try #require(panel.contentView)
        let list = try #require(scrollViews(content).first {
            ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height
        })
        let top = list.contentView.bounds
        // Down to 업데이트 확인, the last control.
        for _ in 1..<LocalSettingsRow.all.count { try await press(125) }
        // The list scrolls with an animation; a busy run needs longer than one settle for it to end.
        func scrolled(_ done: (CGFloat) -> Bool) async throws -> CGFloat {
            for _ in 0..<20 where !done(list.contentView.bounds.minY) { try await settle(0.1) }
            return list.contentView.bounds.minY
        }
        let bottom = try await scrolled { $0 != top.minY }
        #expect(bottom != top.minY, "the list did not move from \(top.minY)")
        // Back up to 알림 설정 brings the top back.
        for _ in 1..<LocalSettingsRow.all.count { try await press(126) }
        let back = try await scrolled { abs($0 - top.minY) < 1 }
        #expect(abs(back - top.minY) < 1, "the list stopped at \(back), not \(top.minY)")
    }

    /// Spec 2026-12-11-lounge-usage-analytics: choosing 라운지 on the menu records one visit.
    @Test func openingTheLoungeFromTheMenuRecordsOneVisit() async throws {
        let saved = UserDefaults.standard.object(forKey: LoungeSetting.storageKey)
        UserDefaults.standard.removeObject(forKey: LoungeSetting.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: LoungeSetting.storageKey) }
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6)], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ code: UInt16, command: String) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command,
                charactersIgnoringModifiers: command, isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle()
        }
        let numberKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let lounge = try #require(PopoverDestination.menuOrder.firstIndex(of: .lounge))
        #expect(store.loungeVisits == 0)
        try await press(numberKeys[lounge], command: "\(lounge + 1)")
        #expect(store.loungeVisits == 1)
    }

    /// Spec 2026-12-03-encounter-waiting-theme: settings reach the waiting-screen options by arrow keys, choosing 기존
    /// records the choice, and the battle menu then asks with the 0.3.2 panel (예 starts the battle on the menu-sized panel).
    @Test func settingsSwitchToTheClassicWaitingScreen() async throws {
        UserDefaults.standard.removeObject(forKey: EncounterWaitingTheme.storageKey)
        defer { UserDefaults.standard.removeObject(forKey: EncounterWaitingTheme.storageKey) }
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6)], item: .potion,
                                          encounter: GamePokemon(species: "Rattata", level: 5))
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        let menu = panel.frame.height
        func press(_ code: UInt16, command: String? = nil, wait: TimeInterval = 0.3) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle(wait)
        }
        let numberKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let settings = try #require(PopoverDestination.menuOrder.firstIndex(of: .account))
        try await press(numberKeys[settings], command: "\(settings + 1)")
        // 알림 설정, the languages, then 기존 (first) and 들판.
        for _ in 0..<(LanguagePreference.all.count + 1) { try await press(125) }
        try await press(36)
        #expect(UserDefaults.standard.string(forKey: EncounterWaitingTheme.storageKey) == EncounterWaitingTheme.classic.rawValue)
        #expect(store.themeChoices.count == 1 && store.themeChoices.first?.0 == .classic && store.themeChoices.first?.1 == .field)

        try await press(19, command: "2", wait: 1) // 배틀 asks with the 0.3.2 YES/NO panel.
        #expect(panel.frame.height == menu && store.startedBattles == 0)
        try await press(36, wait: 1) // 예
        #expect(store.startedBattles == 1)
    }

    /// A wild encounter is asked about first; 배틀하기 opens the battle as HGSS does. Its commands are 싸운다, 가방, 도망,
    /// 포켓몬: Esc opens the menu and
    /// keeps the encounter, 도망 runs from it, the bag closes back to the encounter, and 싸운다 starts the battle.
    @Test func wildEncounterOpensTheBattleWithFightOrRun() async throws {
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 6)], item: .potion,
                                          encounter: GamePokemon(species: "Rattata", level: 5))
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        let menu = panel.frame.height
        func press(_ code: UInt16, command: String? = nil, wait: TimeInterval = 0.3) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle(wait)
        }
        let down: UInt16 = 125, enter: UInt16 = 36
        try await press(19, command: "2", wait: 1) // 배틀: the wild Pokémon is asked about on the menu-sized screen.
        #expect(panel.frame.height == menu && store.startedBattles == 0)
        try await press(enter, wait: 0.3) // 배틀하기: HGSS's grass transition covers the field first (51 frames)...
        #expect(panel.frame.height == menu && store.startedBattles == 0)
        try await settle(6) // ...then the battle starts: the entrance plays, then the commands wait.
        #expect(panel.frame.height > menu && store.startedBattles == 1)
        let content = try #require(panel.contentView), battle = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: battle)
        try write(try #require(battle.cgImage), name: "encounter-offer")
        try await press(53) // Esc opens the menu; the encounter waits.
        #expect(panel.frame.height == menu && store.runs == 0 && store.game.pendingEncounter != nil)
        try await press(19, command: "2", wait: 1) // The same Pokémon waits without a second entrance.
        try await press(down) // 싸운다 → 도망
        try await press(enter)
        #expect(store.runs == 1 && store.startedBattles == 1)
        // The fake store keeps the encounter, so the commands stay: 도망 → 가방, the field bag, whose Esc returns here.
        try await press(123)
        try await press(enter)
        try await press(53)
        #expect(store.game.pendingEncounter != nil && store.startedBattles == 1)
        try await press(126) // Back on 가방, ↑ is 싸운다.
        try await press(enter)
        #expect(store.startedBattles == 2 && store.runs == 1)
    }

    @Test func trainerBattleKeepsTheTwoScreenLayoutAndUsesForfeitInsteadOfCaptureOrEscape() throws {
        let bundle = try resources()
        let player = try HGSSBattleFixture.pokemon("Bulbasaur", level: 16, moves: ["Vine Whip"])
        let opponent = try HGSSBattleFixture.pokemon("Geodude", level: 12, moves: ["Rock Throw"])
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.message = "웅이 꼬마돌을 내보냈다!"
        let view = VStack(spacing: 0) {
            HGSSBattleScene(frame: frame, sprite: { _ in nil }, mode: .trainer, partyCount: 3, bundle: bundle)
            HGSSBattleCommandScreen(mode: .main, moves: player.moves, partyCount: 3,
                opponentPartyCount: 2, canRun: true, runTitle: "포기", partyHelp: "포켓몬을 교대합니다.")
        }
        .frame(width: 512, height: 768)
        .environment(\.hgssAssetBundle, bundle)
        let image = try capture(view)
        #expect(image.width == 512 && image.height == 768)
        try write(image, name: "gym-brock-battle")
    }

    /// Closing the panel abandons the badge case's challenge question: the panel reopens on the main menu
    /// without it, so its Enter cannot start the gym battle behind the menu.
    @Test func closingThePanelDropsTheChallengeQuestion() async throws {
        let bundle = try resources()
        let store = try FakeRecoveryStore(party: [], item: .potion)
        store.game = TrainerGame()
        store.game.chooseLocalStarter("Squirtle", seed: 8)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        func clickPet() async throws {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            try await settle(1)
        }
        try await settle()
        try await clickPet()
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ codes: UInt16..., command: String? = nil) async throws {
            for code in codes {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                    charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
                #expect(GameKeyboardRouter.shared.route(event, in: panel))
                try await settle()
            }
        }
        let enter: UInt16 = 36, up: UInt16 = 126

        try await press(23, command: "5") // Badges.
        try await press(enter, enter) // The challenge button asks "Challenge Falkner?".
        try await clickPet() // Closes the panel with the question open.
        #expect(!panel.isVisible)
        try await clickPet() // Reopens on the main menu.
        try await press(up, enter) // On a leftover question this picks "Challenge".
        #expect(store.startedGyms.isEmpty)
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: GymFixtureResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }

    private func capture<V: View>(_ view: V) throws -> CGImage {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = 1
        return try #require(renderer.cgImage)
    }

    private func write(_ image: CGImage, name: String) throws {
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
