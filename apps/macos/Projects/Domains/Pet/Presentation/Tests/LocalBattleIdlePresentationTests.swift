import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class IdleTestResources: NSObject {}

@MainActor
struct LocalBattleIdlePresentationTests {
    @Test func faintReceiptToRestingAndReopenedEntranceNeverResurrectsActorOrHUD() {
        var player = GamePokemon(species: "Pidgey", level: 18); player.hp = 0
        let foe = GamePokemon(species: "Rattata", level: 24)
        let end = LocalFaintFeedback.frame(player: player, opponent: foe, message: "구구는 쓰러졌다!", isPlayer: true,
            tick: LocalFaintFeedback.duration(reducedMotion: false), reducedMotion: false)
        let idle = LocalBattleIdlePresentation.frame(player: player, opponent: foe)
        #expect(end.playerOpacity == 0 && idle.playerOpacity == 0)
        #expect(end.playerHUDX == 256 && idle.playerHUDX == 256)
        #expect(idle.opponentOpacity == 1 && idle.opponentHUDX == 0)
        #expect(idle.message == "구구는 쓰러졌다!")
        #expect(!idle.message.contains("무엇을"))
        for reduced in [false, true] {
            let entrance = BattleEntranceTimeline(player: player, opponent: foe, reducedMotion: reduced)
            for tick in 0...entrance.totalFrames {
                let value = entrance.frame(at: tick)
                #expect(value.playerOpacity == 0 && value.playerHUDX == 256)
                #expect(value.player == player && value.opponent == foe)
            }
        }
    }

    @Test func restingVisibilityDoesNotGloballyHideZeroHPImpactOrChangeTheChosenPokemon() {
        var player = GamePokemon(species: "Pidgey"); player.hp = 0
        var foe = GamePokemon(species: "Rattata"); foe.hp = 0
        let impact = BattleAnimationFrame(player: player, opponent: foe)
        #expect(impact.playerOpacity == 1 && impact.opponentOpacity == 1)
        let idle = LocalBattleIdlePresentation.frame(player: player, opponent: foe)
        #expect(idle.playerOpacity == 0 && idle.opponentOpacity == 0)
        #expect(idle.playerHUDX == 256 && idle.opponentHUDX == -256)
        #expect(idle.player.id == player.id && idle.player.hp == 0)
        let next = GamePokemon(species: "Ivysaur")
        let replacement = LocalBattleIdlePresentation.frame(player: next, opponent: foe)
        #expect(replacement.playerOpacity == 1 && replacement.playerHUDX == 0)
        #expect(replacement.message == "이상해풀은 무엇을 할까?")
    }

    @Test func faintBodyFinishesBeforeHUDSlidesOutIncludingReducedMotion() {
        let player = GamePokemon(species: "Pikachu"), foe = GamePokemon(species: "Pidgey")
        for isPlayer in [true, false] {
            let before = LocalFaintFeedback.frame(player: player, opponent: foe, message: "", isPlayer: isPlayer, tick: 0, reducedMotion: false)
            let bodyEnd = LocalFaintFeedback.frame(player: player, opponent: foe, message: "", isPlayer: isPlayer, tick: 30, reducedMotion: false)
            let final = LocalFaintFeedback.frame(player: player, opponent: foe, message: "", isPlayer: isPlayer, tick: 48, reducedMotion: false)
            #expect((isPlayer ? before.playerOpacity : before.opponentOpacity) == 1)
            #expect((isPlayer ? bodyEnd.playerOpacity : bodyEnd.opponentOpacity) == 0)
            #expect((isPlayer ? bodyEnd.playerHUDX : bodyEnd.opponentHUDX) == 0)
            #expect(abs(isPlayer ? final.playerHUDX : final.opponentHUDX) == 256)
            let reduced = LocalFaintFeedback.frame(player: player, opponent: foe, message: "", isPlayer: isPlayer, tick: 0, reducedMotion: true)
            #expect(abs(isPlayer ? reduced.playerHUDX : reduced.opponentHUDX) == 256)
        }
    }

    @Test func faintedIdleAndLivingReplacementRenderWithoutChangingHPOrPartyIdentity() throws {
        let bundle = Bundle(for: IdleTestResources.self)
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/fainted-idle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var fainted = GamePokemon(species: "Pidgey", level: 18); fainted.hp = 0
        let foe = GamePokemon(species: "Rattata", level: 24)
        for (label, player) in [("fainted", fainted), ("replaced", GamePokemon(species: "Ivysaur", level: 27))] {
            let frame = LocalBattleIdlePresentation.frame(player: player, opponent: foe)
            let cg = try #require(ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle)).cgImage)
            #expect(cg.width == 512 && cg.height == 384)
            try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("render-\(label).png"))
        }
    }
}
