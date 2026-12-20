import AppKit
import CoreText
import Foundation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Johto stage 6 Task 2 (docs/plans/2026-12-19-johto-stage6-expansion.md): the Lounge egg keeper, the party's egg,
/// its memo and the hatch scene. PNGs go to the audit folder for `make ui-check`.
@MainActor
struct JohtoEggScreenTests {
    private final class Anchor {}
    private let bundle = Bundle(for: Anchor.self)

    private func registerFonts() throws {
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private func directory() throws -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @discardableResult
    private func render<V: View>(_ view: V, name: String) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: view.environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light)
            .buttonStyle(HGSSButtonStyle()).frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: try directory().appendingPathComponent("\(name).png"))
        return bitmap
    }

    private func window<V: View>(_ view: V) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: HGSS.Metrics.canvas), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return window
    }

    private func press(_ code: UInt16, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: code))
        #expect(GameKeyboardRouter.shared.route(event, in: window))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    /// The keeper stands on floor no guest walks into and off every counter stand; nobody walks through him.
    @Test func theEggKeeperStandsOutOfEveryonesWay() throws {
        let layout = try #require(LoungeLayout.load(bundle: bundle))
        let keeper = LoungeWanderer.eggKeeper
        #expect(layout.isFloor(.first, keeper.home) && !layout.isMat(.first, keeper.home))
        for other in LoungeWanderer.slots + [LoungeWanderer.residents[1].home] {
            #expect(abs(other.x - keeper.home.x) > LoungeWanderer.range || abs(other.z - keeper.home.z) > LoungeWanderer.range, "\(other)")
        }
        #expect(!LoungeSpot.all.contains { $0.stand == keeper.home || $0.target == keeper.home })
        #expect(!LoungeGuide.guests.contains(.eggKeeper) && keeper.sheet == "lounge-actor-gsoldman1")
        #expect(!LoungeGuide.allCases.contains { $0 != .eggKeeper && $0.sheet == keeper.sheet })
        var walker = LoungeWalker(place: .init(floor: .first, tile: keeper.home.moved(.left), facing: .right), guides: [keeper])
        #expect(walker.facingSpot?.service == .guide(.eggKeeper))
        walker.press(.right, layout: layout)
        for _ in 0..<60 { _ = walker.advance(layout: layout, held: { $0 == .right }) }
        #expect(walker.place.tile == keeper.home.moved(.left))
    }

    /// Talk → greeting → question → YES takes the egg; the asking frame is rendered in both languages.
    @Test(arguments: [AppLanguage.korean, .english]) func theKeeperHandsTheEggOverOnYes(language: AppLanguage) throws {
        try registerFonts()
        try L10n.with(language) {
            var walker = LoungeWalker(place: .init(floor: .first, tile: LoungeWanderer.eggKeeper.home.moved(.left), facing: .right),
                                      guides: [LoungeWanderer.eggKeeper])
            var taken = 0
            let view = HGSSLoungeView(walker: Binding(get: { walker }, set: { walker = $0 }), playerSheet: "lounge-actor-hero",
                playerName: "골드", healProgress: { 1 }, onHeal: { .notReady }, money: { 0 }, onVend: { _ in .notSaved },
                onUse: { _ in }, onLeave: {}, eggOffer: { .ready }, onEgg: { taken += 1; return true })
            let window = window(view)
            defer { window.close() }
            try press(36, in: window) // talk
            try press(36, in: window) // greeting → question
            let content = try #require(window.contentView)
            let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:]))
                .write(to: try directory().appendingPathComponent("lounge-egg-keeper-ask-\(language.rawValue).png"))
            #expect(taken == 0)
            try press(36, in: window) // YES
            #expect(taken == 1)
        }
    }

    /// Real app 2026-12-19: the local store always holds a (closed) trade center, and a ready egg never hatched.
    @Test func aReadyEggHatchesOnTheMenuBesideAClosedTradeCenter() async throws {
        try registerFonts()
        let store = try FakeRecoveryStore(party: [], item: .potion)
        store.game = TrainerGame()
        store.game.chooseLocalStarter("Chikorita", seed: 8)
        store.game.setTrainer(name: "Gold", appearance: .male)
        var egg = GameEgg(dexNumber: 175, receivedAt: .distantPast)
        egg.remainingTokens = 0
        store.game.egg = egg
        store.tradeCenter = TradeCenter(link: PairedTradeLink(), game: { TrainerGame() }, apply: { _, _ in true })
        #expect(store.tradeCenter?.isOpen == false)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(0.3))
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] { // the pet
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await Task.sleep(for: .seconds(1))
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        #expect(store.hatchRequests == 1)
    }

    @Test func theHatchFollowsTheOriginalTimeline() throws {
        let timeline = try #require(HGSSEggHatchTimeline.load(bundle: bundle))
        #expect(timeline.framesPerSecond == 30 && timeline.cry == 187 && timeline.frames.count == 188)
        #expect(timeline.frame(at: 0)?.cell == 0 && timeline.frame(at: 56)?.cell == 3 && timeline.frame(at: 113)?.cell == 5)
        #expect(timeline.frame(at: 120)?.show == false && timeline.frame(at: 150)?.pokemon == true)
        #expect(timeline.particles(at: 55).isEmpty && !timeline.particles(at: 56).isEmpty && !timeline.particles(at: 113).isEmpty)
    }

    /// `HatchEggApp` draws the evolution scene's BG3 behind the egg (the asset record, 2026-12-17); the panel's menu
    /// must not show through anywhere, and between the black bands the scene is that background.
    @Test func theHatchDrawsTheOriginalBackgroundOverThePanel() throws {
        var baby = GamePokemon(species: "Togepi", level: 1), random = LocalBattleRandom(state: 1)
        baby.refreshLocalStats(random: &random)
        func snapshot<V: View>(_ view: V) throws -> NSBitmapImageRep {
            let window = window(view)
            defer { window.close() }
            let content = try #require(window.contentView)
            let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: rep)
            return rep
        }
        let hatch = try snapshot(HGSSEggHatchScreen(baby: baby, startTick: 0) { _ in }.background(Color(red: 1, green: 0, blue: 0)))
        let background = try #require(HGSSEvolutionArtwork.shared(in: bundle).background)
        let reference = try snapshot(Image(nsImage: background).resizable().interpolation(.none)
            .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height))
        // Both edges of the middle band, clear of the egg and the black bands: the scene's background, not the panel.
        for x in [8, hatch.pixelsWide - 8] {
            let y = hatch.pixelsHigh / 2
            #expect(hatch.colorAt(x: x, y: y) == reference.colorAt(x: x, y: y), "x \(x)")
        }
    }

    /// Key frames rendered; the last one waits for Enter, then asks for a nickname, and YES opens the naming.
    @Test(arguments: [AppLanguage.korean, .english]) func theHatchEndsWithTheNicknameQuestion(language: AppLanguage) throws {
        try registerFonts()
        var baby = GamePokemon(species: "Togepi", level: 1), random = LocalBattleRandom(state: 1)
        baby.refreshLocalStats(random: &random)
        try L10n.with(language) {
            for tick in [0, 56, 113, 145, 187] {
                try render(HGSSEggHatchScreen(baby: baby, startTick: tick) { _ in }.background(Color(white: 0.55)),
                           name: "egg-hatch-\(tick)-\(language.rawValue)")
            }
            var answers: [Bool] = []
            let window = window(HGSSEggHatchScreen(baby: baby, startTick: 187) { answers.append($0) })
            defer { window.close() }
            try press(36, in: window) // "Togepi hatched from the Egg!" → question
            let content = try #require(window.contentView)
            let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:]))
                .write(to: try directory().appendingPathComponent("egg-hatch-ask-\(language.rawValue).png"))
            #expect(answers.isEmpty)
            try press(36, in: window)
            #expect(answers == [true])
        }
    }

    /// The egg memo and the party's egg slot, both languages; every Egg Watch line stays on the paper.
    @Test(arguments: [AppLanguage.korean, .english]) func theEggMemoAndSlotRender(language: AppLanguage) throws {
        try registerFonts()
        try L10n.with(language) {
            for (name, remaining) in [("long", 0), ("soon", GameEgg.tokensPerCycle)] {
                // 41 cycles is past the babies' 25 but shows the longest memo line.
                var egg = GameEgg(dexNumber: 236, receivedAt: .distantPast)
                egg.remainingTokens = name == "long" ? 41 * GameEgg.tokensPerCycle : remaining
                try render(HGSSEggSummaryView(egg: egg, onBack: {}), name: "egg-summary-\(name)-\(language.rawValue)")
            }
            try render(HGSSPartyEggCard(isSelected: true).padding(8).background(HGSS.aqua), name: "party-egg-card-\(language.rawValue)")
        }
    }
}
