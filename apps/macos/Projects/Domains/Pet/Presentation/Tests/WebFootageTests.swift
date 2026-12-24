import AppKit
import AVFoundation
import CoreText
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class WebFootageResources: NSObject {}

/// The website's in-game clips, drawn offscreen by the app's own screens and timelines (`make web-footage`).
/// docs/specs/2026-12-25-web-release-notes-and-footage.md: popular Pokémon, never shiny. Not part of the normal run.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["POKEAILDAY_WEB_FOOTAGE"] != nil))
struct WebFootageTests {
    private static let framesPerSecond: Int32 = 30

    @Test(arguments: [AppLanguage.korean, .english])
    func battle(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("battle", language, height: 768) { film in
            let player = try pokemon("Pikachu", level: 50, moves: ["Thunderbolt", "Quick Attack", "Thunder Wave", "Slam"])
            let foe = try pokemon("Gyarados", level: 48, moves: ["Hydro Pump"])
            func screen(_ frame: BattleAnimationFrame, _ mode: HGSSBattleCommandScreen.Mode = .waiting, selected: Int = 0) -> some View {
                VStack(spacing: 0) {
                    HGSSBattleScene(frame: frame, sprite: { _ in nil }, partyCount: 6, bundle: bundle)
                    HGSSBattleCommandScreen(mode: mode, moves: player.moves, selectedIndex: selected, partyCount: 6)
                }
            }
            let idle = LocalBattleIdlePresentation.frame(player: player, opponent: foe)
            try film.hold(screen(idle, .main), frames: 40)
            try film.hold(screen(idle, .moves), frames: 34)
            try film.still()
            var struck = foe
            struck.hp = foe.maxHP / 6
            try play(film, move: player.moves[0], playerActs: true, player: player, foe: struck, before: (player.hp, foe.hp), bundle: bundle) { screen($0) }
            var effective = LocalBattleIdlePresentation.frame(player: player, opponent: struck)
            effective.message = L10n.t("효과가 굉장했다!")
            try film.hold(screen(effective), frames: 36)
            var hurt = player
            hurt.hp = player.maxHP / 3
            try play(film, move: foe.moves[0], playerActs: false, player: hurt, foe: struck, before: (player.hp, struck.hp), bundle: bundle) { screen($0) }
            try film.hold(screen(LocalBattleIdlePresentation.frame(player: hurt, opponent: struck), .main), frames: 40)
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func encounter(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("encounter", language) { film in
            let party = ["Pikachu", "Charizard", "Eevee", "Lapras", "Gengar", "Dragonite"].map { GamePokemon(species: $0, level: 50) }
            let wild = GamePokemon(species: "Snorlax", level: 45)
            let members = HGSSEncounterParty(members: party, maximum: 6, activeID: party[0].id, cursor: 0, icon: menuIcon, onSelect: { _ in }, onBack: {})
            func field(_ tick: Int, progress: Double = 1, asks: Bool = true, transition: HGSSWildEncounterTransition.Frame? = nil) -> some View {
                HGSSEncounterField(lead: party[0], encounterProgress: progress, isWorking: true,
                    question: asks ? .init(wild: wild, cursor: 0, canBattle: true, onBattle: {}, onLater: {}) : nil,
                    party: members, frozenTime: Double(tick) / 30, hour: 12, transition: transition)
            }
            for tick in 0..<45 { try film.add(field(tick, progress: 0.7 + Double(tick) / 150, asks: false)) }
            for tick in 45..<90 { try film.add(field(tick)) }
            try film.still()
            let wipe = HGSSWildEncounterTransition(night: false)
            for tick in 0...HGSSWildEncounterTransition.totalFrames { try film.add(field(90, transition: wipe.frame(at: tick))) }
            let entrance = BattleEntranceTimeline(player: party[0], opponent: wild, reducedMotion: false, entryCatalog: HGSSPokemonEntry.load(bundle: bundle))
            for tick in stride(from: 0, through: entrance.totalFrames, by: 2) { try film.add(scene(entrance.frame(at: tick), bundle)) }
            try film.hold(scene(LocalBattleIdlePresentation.frame(player: party[0], opponent: wild), bundle), frames: 30)
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func evolution(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("evolution", language) { film in
            let from = PokemonDisplayName.name(for: "Eevee"), to = PokemonDisplayName.name(for: "Umbreon")
            let messages = HGSSEvolutionScene.Messages(evolving: L10n.t("오잉..? {pokemon}의 상태가...!", ["pokemon": from]),
                congratulations: L10n.t("축하합니다! {pokemon|으로/로} 진화했습니다!", ["pokemon": to]), stopped: "")
            let timeline = HGSSEvolutionScreen.timeline(sourceName: "Eevee", targetName: "Umbreon", messages: messages, reduced: false, bundle: bundle)
            func view(_ tick: Int) -> some View {
                HGSSEvolutionScene(frame: timeline.frame(at: tick), sourceName: "Eevee", targetName: "Umbreon", messages: messages, showsPrompt: false)
            }
            for tick in 0...timeline.endFrame { try film.add(view(tick)) }
            try film.hold(view(timeline.endFrame), frames: 30)
            try film.still()
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func gym(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("gym", language) { film in
            let player = GamePokemon(species: "Charizard", level: 60), foe = GamePokemon(species: "Gengar", level: 58)
            let badge = JohtoGymBadge.fog
            let art = try #require(HGSSGymLeaderArtwork.load(bundle: bundle))
            let intro = art.leaders[badge.rawValue]?.front.sequences
            let gym = BattleEntranceTimeline.Gym(gymId: badge.rawValue, leaderName: badge.leaderName,
                intro: intro.flatMap { $0.count > 1 ? $0[1] : $0.first },
                opponentBalls: HGSSPartyGauge.balls(for: [], count: 4),
                playerBalls: HGSSPartyGauge.balls(for: Array(repeating: player, count: 6)))
            let entrance = BattleEntranceTimeline(player: player, opponent: foe, reducedMotion: false, mode: .trainer, gym: gym,
                                                  entryCatalog: HGSSPokemonEntry.load(bundle: bundle))
            func view(_ frame: BattleAnimationFrame, cutIn: HGSSGymCutInTimeline.Frame? = nil) -> some View {
                HGSSBattleScene(frame: frame, sprite: { _ in nil }, mode: .trainer, partyCount: 6, bundle: bundle,
                                cutIn: cutIn.map { ($0, badge.rawValue, badge.leaderName) })
            }
            let cutIn = HGSSGymCutInTimeline(reducedMotion: false)
            for tick in stride(from: 0, through: cutIn.totalFrames, by: 2) { try film.add(view(entrance.frame(at: 0), cutIn: cutIn.frame(at: tick))) }
            for tick in stride(from: 0, through: entrance.totalFrames, by: 2) { try film.add(view(entrance.frame(at: tick))) }
            try film.hold(view(LocalBattleIdlePresentation.frame(player: player, opponent: foe)), frames: 30)
            try film.still()
        }
    }

    @Test(arguments: [AppLanguage.korean, .english])
    func hatch(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("hatch", language) { film in
            let baby = GamePokemon(species: "Togepi", level: 1)
            let timeline = try #require(HGSSEggHatchTimeline.load(bundle: bundle))
            #expect(timeline.framesPerSecond == 30)
            for tick in 0...timeline.cry { try film.add(HGSSEggHatchScreen(baby: baby, startTick: tick) { _ in }) }
            try film.hold(HGSSEggHatchScreen(baby: baby, startTick: timeline.cry) { _ in }, frames: 45)
            try film.still()
        }
    }

    // MARK: - Guide page (docs/specs/2026-12-25-web-guide-page.md)

    @Test(arguments: [AppLanguage.korean, .english])
    func starter(language: AppLanguage) async throws {
        let bundle = try resources()
        try await record("starter", language) { film in
            @MainActor func view(_ state: StarterSelectionState, _ tick: Int) -> some View {
                StarterBriefcaseView(initialState: state, snapshotElapsed: Double(tick) / 30, reducedMotion: false,
                                     sprite: { HGSSBattleSpriteStore.image(name: $0, back: false, bundle: bundle) }, onChoose: { _ in false })
            }
            var state = StarterSelectionState(johto: true)
            for tick in 0..<36 { try film.add(view(state, tick)) }
            state.moveCase(to: 1)
            for tick in 0..<30 { try film.add(view(state, tick)) }
            state.moveCase(to: 0)
            for tick in 0..<24 { try film.add(view(state, tick)) }
            try film.still()
            state.openCase(at: 0)
            for tick in 0...Int(StarterCaseOpening.duration * 30) { try film.add(view(state, tick)) }
            state.skipTransition()
            for ball in [0, 1, 2, 1] {
                state.move(to: ball)
                for tick in 0..<30 { try film.add(view(state, tick)) }
            }
            state.preview(at: 0)
            for tick in 0..<60 { try film.add(view(state, tick)) }
        }
    }

    /// The menu, then the bag: a potion on the hurt lead.
    @Test(arguments: [AppLanguage.korean, .english])
    func bag(language: AppLanguage) async throws {
        try await recordPanel("bag", language) { stage in
            try await stage.wait(1)
            try await stage.press(.right, .down, .left, .down, .up, .up)
            try await stage.open("3", keyCode: 20)
            try await stage.wait(0.8)
            try await stage.press(.right, .down, .left, .up)
            stage.still()
            try await stage.press(.confirm, after: 0.9) // The item's menu: USE.
            try await stage.press(.confirm, after: 0.9) // The party.
            try await stage.press(.confirm, after: 0.9) // YES/NO.
            try await stage.press(.confirm, after: 2.4) // The HP rises.
        }
    }

    /// The 펫 page: unpinned, mini and back, then larger.
    @Test(arguments: [AppLanguage.korean, .english])
    func pet(language: AppLanguage) async throws {
        try await recordPanel("pet", language) { stage in
            try await stage.open("7", keyCode: 26)
            try await stage.wait(1)
            try await stage.press(.confirm, after: 3)
            stage.still()
            try await stage.press(.down, after: 0.5)
            try await stage.press(.confirm, after: 2.5)
            try await stage.press(.confirm, after: 1)
            try await stage.press(.down, .down, .down)
            try await stage.press(.right, .right, after: 0.8)
            try await stage.wait(1.5)
        }
    }

    /// The Lounge: from the door to the nurse, who heals the party.
    @Test(arguments: [AppLanguage.korean, .english])
    func lounge(language: AppLanguage) async throws {
        try await recordPanel("lounge", language) { stage in
            try await stage.open("4", keyCode: 21)
            try await stage.wait(1.2)
            try stage.click(CGPoint(x: 196, y: 38)) // The nurse, straight above the door.
            try await stage.wait(3)
            stage.still()
            for _ in 0..<3 { try await stage.press(.confirm, after: 1.4) }
            try await stage.wait(8)
            for _ in 0..<2 { try await stage.press(.confirm, after: 1.6) }
        }
    }

    private enum Key: UInt16 { case left = 123, right = 124, down = 125, up = 126, confirm = 36 }

    /// The real game panel over a test save, played by key presses and filmed at 30 Hz.
    @MainActor private final class Stage {
        let panel: NSWindow, film: Film
        init(panel: NSWindow, film: Film) { self.panel = panel; self.film = film }

        func wait(_ seconds: TimeInterval) async throws {
            let view = try #require(panel.contentView)
            let start = ContinuousClock.now
            for tick in 1...max(1, Int(seconds * 30)) {
                view.layoutSubtreeIfNeeded()
                try film.add(view)
                try await Task.sleep(until: start + .seconds(Double(tick) / 30), clock: .continuous)
            }
        }
        func press(_ keys: Key..., after seconds: TimeInterval = 0.45) async throws {
            for key in keys {
                try send(key.rawValue)
                try await wait(seconds)
            }
        }
        func open(_ digit: String, keyCode: UInt16) async throws { try send(keyCode, command: digit) }
        /// `point` from the panel's top left.
        func click(_ point: CGPoint) throws {
            let height = try #require(panel.contentView).bounds.height
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                panel.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: height - point.y), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }
        func still() { try? film.still() }

        private func send(_ code: UInt16, command: String? = nil) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
        }
    }

    private func recordPanel(_ name: String, _ language: AppLanguage, _ play: (Stage) async throws -> Void) async throws {
        let bundle = try resources()
        let fresh: [String: Any] = [PetPage.seenKey: true, LoungeIntro.seenKey: true, PetDisplayPreferences.walkingKey: false,
            PetDisplayPreferences.miniPetKey: false, PetDisplayPreferences.petScaleKey: 1.0]
        let keys = Array(fresh.keys) + [LoungeSetting.storageKey, PetDisplayPreferences.panelZoomKey]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        for key in keys { UserDefaults.standard.set(fresh[key], forKey: key) }
        // The window draws outside this task, so the task-scoped override does not reach it.
        let spoken = L10n.language
        defer { L10n.language = spoken }
        L10n.language = language
        var party = ["Pikachu", "Charizard", "Eevee", "Lapras", "Gengar", "Dragonite"].map { GamePokemon(species: $0, level: 24) }
        party[0].hp = party[0].maxHP / 4
        let store = try FakeRecoveryStore(party: party, item: .potion)
        for item in [InventoryItem.superPotion, .fullHeal, .ether, .pokeBall, .greatBall] { store.game.inventory.add(item, count: 5) }
        store.game.inventory.add(.potion, count: 4)
        store.game.setTrainer(name: "Gold", appearance: .male)
        store.onUseItem = { item, _ in _ = store.game.useItem(item) }
        store.onHeal = { store.game.healAtCenter(now: Date()) }
        // The app's desktop picture of the lead: the sheet's first frame (25.json), as PokemonSpriteLoader crops it.
        let sheet = try #require(bundle.url(forResource: "25", withExtension: "png").flatMap(NSImage.init(contentsOf:)))
        let frame = try #require(sheet.cgImage(forProposedRect: nil, context: nil, hints: nil)?.cropping(to: CGRect(x: 0, y: 0, width: 46, height: 46)))
        let pikachu = NSImage(cgImage: frame, size: NSSize(width: 46, height: 46))
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store,
            sprite: { _ in pikachu }, menuIcon: { self.menuIcon($0) }).environment(\.hgssAssetBundle, bundle))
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
        let size = try #require(panel.contentView).bounds.size
        print("panel \(name) \(size) @\(panel.backingScaleFactor)")
        let film = try Film(url: folder().appendingPathComponent("\(name)-\(language.rawValue).mp4"),
            pixels: CGSize(width: Int(size.width) * 2 / 2 * 2, height: Int(size.height) * 2 / 2 * 2), bitRate: 700_000,
            framesPerSecond: Self.framesPerSecond, bundle: bundle)
        try await play(Stage(panel: panel, film: film))
        try await film.finish()
    }

    // MARK: - Playback

    /// One move page as `PetView.playLocalMove` plays it: the original HGSS animation, then the HP scroll, at 30 Hz.
    private func play<V: View>(_ film: Film, move: GameMove, playerActs: Bool, player: GamePokemon, foe: GamePokemon,
                               before: (player: Int, foe: Int), bundle: Bundle, view: (BattleAnimationFrame) -> V) throws {
        let actor = playerActs ? player : foe, target = playerActs ? foe : player
        let moveID = try #require(move.moveId)
        let original = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID, actorIsPlayer: playerActs,
            actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: actor, back: playerActs, bundle: bundle),
            targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: target, back: !playerActs, bundle: bundle),
            movePower: move.power,
            actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: actor, back: playerActs, bundle: bundle),
            targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: target, back: !playerActs, bundle: bundle),
            actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: actor, back: playerActs, bundle: bundle),
            targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: target, back: !playerActs, bundle: bundle),
            actorDex: KantoSpecies.species(named: actor.battleAppearanceName)?.dexNumber,
            targetDex: KantoSpecies.species(named: target.battleAppearanceName)?.dexNumber, bundle: bundle))
        let name = PokemonDisplayName.name(of: actor)
        let message = L10n.t("{name}의 {move}!", ["name": playerActs ? name : L10n.t("야생 {pokemon}", ["pokemon": name]),
                                                 "move": MoveDisplayName.name(for: move)])
        let step = LocalBattleStep(player: player, opponent: foe, message: message, initialPlayerHP: before.player,
                                   initialOpponentHP: before.foe, move: move, playerActs: playerActs)
        let timeline = try #require(LocalMoveTimeline(step: step, original: original, reducedMotion: false))
        for tick in 0...timeline.duration { try film.add(view(timeline.frame(at: tick))) }
    }

    private func scene(_ frame: BattleAnimationFrame, _ bundle: Bundle) -> some View {
        HGSSBattleScene(frame: frame, sprite: { _ in nil }, partyCount: 6, bundle: bundle)
    }

    private func pokemon(_ species: String, level: Int, moves: [String]) throws -> GamePokemon {
        try HGSSBattleFixture.pokemon(species, level: level, moves: moves)
    }

    private func menuIcon(_ name: String) -> NSImage? {
        let number = KantoSpecies.species(named: name)?.dexNumber ?? 0
        return NSImage(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../App/Resources/PokemonMenuIcons/menu-\(number).png").standardized)
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: WebFootageResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }

    // MARK: - Recording

    private func folder() throws -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let folder = root.appendingPathComponent("docs/generated/web-footage")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func record(_ name: String, _ language: AppLanguage, height: Int = 384, _ shoot: (Film) throws -> Void) async throws {
        let film = try Film(url: folder().appendingPathComponent("\(name)-\(language.rawValue).mp4"),
                            pixels: CGSize(width: 1024, height: height * 2), bitRate: height > 384 ? 1_000_000 : 600_000,
                            framesPerSecond: Self.framesPerSecond, bundle: Bundle(for: WebFootageResources.self))
        try L10n.with(language) { try shoot(film) }
        try await film.finish()
    }

    /// Writes 512-point-wide views, or a window's content, as an H.264 film at 2×, so 4:2:0 colour keeps the pixel edges.
    @MainActor private final class Film {
        private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
        private let width: Int, height: Int, framesPerSecond: Int32, bundle: Bundle
        private var count: Int64 = 0
        private var last: CGImage?

        init(url: URL, pixels: CGSize, bitRate: Int, framesPerSecond: Int32, bundle: Bundle) throws {
            width = Int(pixels.width)
            height = Int(pixels.height)
            self.framesPerSecond = framesPerSecond
            self.bundle = bundle
            try? FileManager.default.removeItem(at: url)
            writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            writer.shouldOptimizeForNetworkUse = true
            input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitRate,
                                                  AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                                                  AVVideoMaxKeyFrameIntervalKey: 90],
            ])
            adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ])
            writer.add(input)
            guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            writer.startSession(atSourceTime: .zero)
        }

        func add(_ view: some View) throws { try hold(view, frames: 1) }

        func hold(_ view: some View, frames: Int) throws {
            try autoreleasepool {
                let renderer = ImageRenderer(content: view.environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light))
                renderer.scale = 2 // As on a Retina screen, so the lettering is drawn as finely as in the app.
                let image = try #require(renderer.cgImage)
                try #require(image.width == width && image.height == height)
                try append(image, frames: frames)
            }
        }

        /// A window's content as it stands on screen.
        func add(_ view: NSView) throws {
            try autoreleasepool {
                let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try append(try #require(bitmap.cgImage), frames: 1)
            }
        }

        private func append(_ image: CGImage, frames: Int) throws {
            do {
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
                let pixels = try #require(buffer)
                CVPixelBufferLockBaseAddress(pixels, [])
                let context = try #require(CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
                context.setFillColor(.black)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.interpolationQuality = .none
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                last = image
                CVPixelBufferUnlockBaseAddress(pixels, [])
                for _ in 0..<frames {
                    while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
                    guard adaptor.append(pixels, withPresentationTime: CMTime(value: count, timescale: framesPerSecond)) else {
                        throw writer.error ?? CocoaError(.fileWriteUnknown)
                    }
                    count += 1
                }
            }
        }

        /// Keeps the frame just added as the clip's still (before it plays, and under reduced motion).
        func still() throws {
            let image = try #require(last)
            let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: writer.outputURL.deletingPathExtension().appendingPathExtension("png"))
        }

        func finish() async throws {
            input.markAsFinished()
            writer.endSession(atSourceTime: CMTime(value: count, timescale: framesPerSecond))
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        }
    }
}
