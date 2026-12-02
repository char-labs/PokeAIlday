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

    @Test func encounterWaitingScreenKeepsTheBattleLayoutWithOnlyTheMenuCommand() throws {
        let bundle = try resources()
        let view = HGSSEncounterWaitingScreen(partyCount: 2, encounterProgress: 0.42, pet: {
            Rectangle().fill(HGSS.coral).frame(width: 96, height: 96)
        }, onMenu: {})
        .environment(\.hgssAssetBundle, bundle)
        let image = try capture(view)
        #expect(image.width == 512 && image.height == 768)
        try write(image, name: "encounter-waiting")
    }

    @Test func encounterPanelFitsBetweenTheHeadingAndThePromptBar() throws {
        let bundle = try resources()
        func height<V: View>(_ view: V) -> CGFloat {
            NSHostingView(rootView: view.frame(width: 504).font(HGSS.font(16)).environment(\.hgssAssetBundle, bundle)).fittingSize.height
        }
        // Same pieces as the non-canvas status panel: 4pt outer padding, 4pt between heading, scroll area and prompt bar.
        let heading = HStack {
            HGSSMenuHeading(title: "배틀", icon: "hgss-menu-battle")
            Spacer()
            Button("메뉴") {}.buttonStyle(HGSSButtonStyle(minimumHeight: HGSS.Metrics.menuButtonHeight))
        }
        .padding(.horizontal, 6)
        let room = HGSS.Metrics.canvas.height - 16 - height(heading) - height(HGSSPromptBar(text: "Esc", onBack: {}).padding(4))
        for offer in [nil, WildBattleOffer(canBattle: true, onYes: {}, onNo: {})] {
            let panel = HGSSEncounterWaitingPanel(encounterProgress: 0.5, offer: offer,
                alertOrigin: offer == nil ? nil : CGPoint(x: 60, y: 1), pet: {
                Rectangle().fill(HGSS.coral).frame(width: 112, height: 112)
            })
            #expect(height(panel) <= room, "panel would scroll: \(height(panel)) > \(room)")
            let image = try capture(panel.frame(width: 504).background(HGSS.aqua).environment(\.hgssAssetBundle, bundle))
            let pixels = PixelMeasure(image)
            for edge in [0, image.height - 1] {
                let background = try #require(pixels.color(x: 0, y: edge))
                #expect((1..<image.width).allSatisfy { pixels.color(x: $0, y: edge) == background })
            }
            try write(image, name: offer == nil ? "encounter-waiting-panel" : "encounter-offer-panel")
        }
    }

    @Test func fieldAlertKeepsTheSameGapAboveSmallAndLargePokemon() throws {
        let bundle = try resources()
        for name in ["Charmander", "Gyarados", "Onix"] {
            let image = try #require(HGSSBattleSpriteStore.image(name: name, back: false, bundle: bundle))
            let origin = HGSSFieldExclamation.panelOrigin(image: image, scale: 1)
            let box = HGSSFieldExclamation.panelPetSide
            let unit = min(box / image.size.width, box / image.size.height)
            let under = HGSSBattleSpriteStore.columnTops(image).map {
                CGPoint(x: box / 2 + ($0.x - image.size.width / 2) * unit,
                        y: HGSSFieldExclamation.panelHeadroom + box / 2 + ($0.y - image.size.height / 2) * unit)
            }.filter { $0.x + unit > origin.x && $0.x < origin.x + HGSSFieldExclamation.side }
            let bubbleBottom = origin.y + HGSSFieldExclamation.side - HGSSFieldExclamation.margin
            // The headroom fits the bubble, so the top limit never pushes it into the sprite: the full gap stays free.
            #expect((under.map(\.y).min() ?? .infinity) - bubbleBottom >= HGSSFieldExclamation.gap - 1, "\(name)")
        }
    }

    @Test func encounterGaugeFillsWithinCellsAndReservesTheLastPixelForAnOffer() throws {
        func greenWidth(_ progress: Double, ready: Bool = false) throws -> Int {
            let gauge = HGSSEncounterGauge(progress: progress, isReady: ready)
            let pixels = PixelMeasure(try capture(gauge))
            return pixels.columns(inRows: (pixels.height - 12)..<(pixels.height - 5)) {
                $0.greenComponent > 0.6 && $0.redComponent < 0.55 && $0.blueComponent < 0.5
            }.count
        }
        #expect(try greenWidth(0) == 0)
        #expect(try greenWidth(0.0125) == 2)
        #expect(try greenWidth(1) == 159)
        #expect(try greenWidth(1, ready: true) == 160)
    }

    @Test func encounterOfferWaitsForInputAndRoutesBothAnswers() throws {
        let bundle = try resources()
        let sprite = try #require(HGSSBattleSpriteStore.image(name: "Gyarados", back: false, bundle: bundle))
        var started = 0, returned = 0
        let panel = HGSSEncounterWaitingPanel(encounterProgress: 1,
            offer: WildBattleOffer(canBattle: true, onYes: { started += 1 }, onNo: { returned += 1 }),
            alertOrigin: HGSSFieldExclamation.panelOrigin(image: sprite, scale: 1),
            pet: { Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit().frame(width: 112, height: 112) })
            .frame(width: 512).background(HGSS.aqua)
            .environment(\.hgssAssetBundle, bundle)
        try write(capture(panel), name: "encounter-waiting-choice")
        let host = NSHostingView(rootView: panel)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 300),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            settle()
        }
        settle()
        #expect(started == 0 && returned == 0)
        try press(124) // Right, Enter: keep the encounter and return.
        try press(36)
        #expect(started == 0 && returned == 1)
        try press(123) // Left, Enter: start.
        try press(36)
        #expect(started == 1 && returned == 1)
        try press(53)
        #expect(started == 1 && returned == 2)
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
