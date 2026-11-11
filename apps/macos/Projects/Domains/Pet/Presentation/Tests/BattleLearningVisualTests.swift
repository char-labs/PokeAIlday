import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

private final class LearningVisualResources: NSObject {}

@MainActor
struct BattleLearningVisualTests {
    @Test func detailPaneOutsidePixelsRemainTransparent() throws {
        let bundle = Bundle(for: LearningVisualResources.self)
        let url = try #require(bundle.url(forResource: "summary-move-details", withExtension: "png"))
        let bitmap = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
        #expect(try #require(bitmap.colorAt(x: 0, y: bitmap.pixelsHigh - 1)).alphaComponent == 0)
        #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh - 1)).alphaComponent == 0)
        #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh - 2)).alphaComponent == 1)
        #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)).alphaComponent == 1)
    }

    @Test func originalBattleWindowsAndFiveMoveRowsRenderAtNativeCanvasSize() throws {
        let bundle = Bundle(for: LearningVisualResources.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        for asset in ["summary-learn-moves", "summary-learn-info", "summary-move-details", "move-category-physical", "move-category-special", "move-category-status"] {
            #expect(bundle.url(forResource: asset, withExtension: "png") != nil)
        }
        var pokemon = GamePokemon(species: "Bulbasaur", level: 7)
        var random = LocalBattleRandom(state: 1)
        pokemon.refreshLocalStats(random: &random)
        pokemon.moves = [33, 45, 150, 129].compactMap { id in LocalMoveCatalog.data.moves.first { $0.moveId == id } }
        let move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 73 })
        var foe = GamePokemon(species: "Rattata", level: 10); foe.hp = 0
        let step = LocalBattleStep(player: pokemon, opponent: foe, message: "이상해씨는\n레벨 7이 되었다!",
            experienceRecipient: pokemon, experienceDisplayLevel: 7)
        let frame = LocalBattleDialoguePresentation.frame(step: step, completed: true, pendingFaints: [], reducedMotion: false)
        let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
        var longDescriptionPokemon = pokemon
        longDescriptionPokemon.moves = [79, 77, 36, 75].compactMap { id in LocalMoveCatalog.data.moves.first { $0.moveId == id } }
        let views: [(String, AnyView)] = [
            ("forget-takedown", AnyView(MoveLearningPanel(pokemon: longDescriptionPokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .replacement, selectedSlot: 2)))),
            ("stat-increases", AnyView(scene.overlay(alignment: .topTrailing) {
                HGSSLevelUpStats(summary: LocalBattleLevelUp(pokemon: pokemon, level: 7, showsTotals: false))
                    .padding(.top, 64).padding(.trailing, 8)
            })),
            ("stat-totals", AnyView(scene.overlay(alignment: .topTrailing) {
                HGSSLevelUpStats(summary: LocalBattleLevelUp(pokemon: pokemon, level: 7, showsTotals: true))
                    .padding(.top, 64).padding(.trailing, 8)
            })),
            ("learn-invitation", AnyView(scene.overlay {
                MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {}, inBattle: true)
            })),
            ("forget-move", AnyView(MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .replacement)))),
            ("forget-new-move", AnyView(MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .replacement, selectedSlot: 4)))),
            ("forget-battle", AnyView(HGSSGameShell(onClose: {}, dualScreen: true, displayScale: 1) {
                VStack(spacing: 0) {
                    scene.overlay(alignment: .top) {
                        MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                            inBattle: true, flow: MoveLearningFlow(inBattle: true, phase: .replacement))
                    }.zIndex(1)
                    HGSSBattleCommandScreen(mode: .waiting, canAct: false)
                }
                .frame(width: 512, height: 768)
            }))
        ]
        let folder = URL(fileURLWithPath: "/tmp/pokeailday-battle-learning-visuals")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, view) in views {
            let host = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
            let size = name == "forget-battle" ? CGSize(width: 532, height: 816) : CGSize(width: 512, height: 384)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            host.displayIfNeeded()
            #expect(host.bounds.origin == .zero)
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            #expect(host.bounds.size == size)
            #expect(CGFloat(bitmap.pixelsWide) * size.height == CGFloat(bitmap.pixelsHigh) * size.width)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
            window.close()
        }
    }
}
