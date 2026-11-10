import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

private final class LearningVisualResources: NSObject {}

@MainActor
struct BattleLearningVisualTests {
    @Test func originalBattleWindowsAndFiveMoveRowsRenderAtNativeCanvasSize() throws {
        let bundle = Bundle(for: LearningVisualResources.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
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
        let views: [(String, AnyView)] = [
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
                inBattle: true, flow: MoveLearningFlow(inBattle: true, phase: .replacement))))
        ]
        let folder = URL(fileURLWithPath: "/tmp/pokeailday-battle-learning-visuals")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, view) in views {
            let host = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
            host.frame = CGRect(x: 0, y: 0, width: 512, height: 384)
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            #expect(host.bounds.size == CGSize(width: 512, height: 384))
            #expect(bitmap.pixelsWide * 384 == bitmap.pixelsHigh * 512)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
        }
    }
}
