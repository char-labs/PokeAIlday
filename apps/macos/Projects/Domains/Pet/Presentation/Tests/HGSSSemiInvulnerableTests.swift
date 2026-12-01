import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class SemiInvulnerableResources: NSObject {}

/// Fly, Dig, Dive, Bounce and Shadow Force: the charge animation ends on Func_HideBattler TRUE and the picture stays
/// hidden (subscript_0013_ChargedTurnVanish) until the strike's own Func_HideBattler FALSE (native task 40).
@MainActor
struct HGSSSemiInvulnerableTests {
    private var bundle: Bundle { Bundle(for: SemiInvulnerableResources.self) }

    @Test(arguments: [19, 91, 291, 340, 467], [true, false])
    func chargeEndsHiddenAndStrikeStartsHiddenUntilItsShowCommand(moveID: Int, playerActs: Bool) throws {
        let charge = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID, actorIsPlayer: playerActs, animationVariant: 0, bundle: bundle))
        #expect(!charge.actorStartsHidden)
        #expect(charge.visualFrame(at: 0).actorOpacity == 1)
        #expect(charge.visualFrame(at: charge.duration - 1).actorOpacity == 0)

        let strike = try #require(HGSSOriginalMovePlayback.cached(moveID: moveID, actorIsPlayer: playerActs, animationVariant: 1, bundle: bundle))
        #expect(strike.actorStartsHidden)
        let show = try #require(strike.script.tasks.first { !$0.sprite && $0.id == 40 && $0.arguments.count >= 2 && $0.arguments[1] == 0 })
        // Shadow Force blinks the hidden attacker (task 50) before showing it, so only the first frame is checked.
        #expect(strike.visualFrame(at: 0).actorOpacity == (show.frame == 0 ? 1 : 0))
        #expect(strike.visualFrame(at: strike.duration - 1).actorOpacity == 1)
    }

    /// Between the turns (dialogue, command menu) the scene draws a vanished Pokémon as nothing, shadow included.
    @Test func vanishedPokemonIsNotDrawnOutsideAnAnimation() throws {
        var dugtrio = GamePokemon(species: "Dugtrio", level: 26)
        let gyarados = GamePokemon(species: "Gyarados", level: 27)
        func render(_ frame: BattleAnimationFrame) throws -> [UInt32] {
            let image = try #require(ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
                .environment(\.hgssAssetBundle, bundle)).cgImage)
            let pixels = PixelMeasure(image)
            return (0..<image.height).flatMap { y in (0..<image.width).map { x in
                guard let c = pixels.color(x: x, y: y) else { return 0 }
                return UInt32(c.redComponent * 255) << 16 | UInt32(c.greenComponent * 255) << 8 | UInt32(c.blueComponent * 255)
            } }
        }
        let shown = try render(BattleAnimationFrame(player: gyarados, opponent: dugtrio))
        var empty = BattleAnimationFrame(player: gyarados, opponent: dugtrio)
        empty.opponentOpacity = 0
        let expected = try render(empty)
        dugtrio.battleVanished = true
        let vanished = try render(BattleAnimationFrame(player: gyarados, opponent: dugtrio))
        // The battle background shimmers between renders, so compare only where Dugtrio's picture and shadow are drawn.
        let body = shown.indices.filter { shown[$0] != expected[$0] }
        let left = body.filter { vanished[$0] != expected[$0] }
        #expect(body.count > 1000)
        #expect(left.count * 20 < body.count)
    }

    /// QA 2026-12-01: while the other side's move plays, a vanished Pokémon stays hidden; Func_HideBattler only
    /// ever shows the attacker, never the target.
    @Test func vanishedTargetStaysHiddenDuringTheOtherSidesAnimation() throws {
        var poliwag = GamePokemon(species: "Poliwag", level: 24)
        let machop = GamePokemon(species: "Machop", level: 25)
        let dig = try #require(HGSSOriginalMovePlayback.cached(moveID: 91, actorIsPlayer: true, animationVariant: 0, bundle: bundle))
        func frame(_ opponent: GamePokemon, opacity: Double = 1) -> BattleAnimationFrame {
            var frame = BattleAnimationFrame(player: machop, opponent: opponent)
            frame.originalMoveID = 91; frame.originalPlayerActs = true; frame.originalFrame = 10
            frame.originalVisuals = dig.visualFrame(at: 10); frame.opponentOpacity = opacity
            return frame
        }
        func render(_ frame: BattleAnimationFrame) throws -> [UInt32] {
            let image = try #require(ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
                .environment(\.hgssAssetBundle, bundle)).cgImage)
            let pixels = PixelMeasure(image)
            return (0..<image.height).flatMap { y in (0..<image.width).map { x in
                guard let c = pixels.color(x: x, y: y) else { return 0 }
                return UInt32(c.redComponent * 255) << 16 | UInt32(c.greenComponent * 255) << 8 | UInt32(c.blueComponent * 255)
            } }
        }
        let shown = try render(frame(poliwag)), expected = try render(frame(poliwag, opacity: 0))
        poliwag.battleVanished = true
        let vanished = try render(frame(poliwag))
        let body = shown.indices.filter { shown[$0] != expected[$0] }
        let left = body.filter { vanished[$0] != expected[$0] }
        #expect(body.count > 1000)
        #expect(left.count * 20 < body.count)
    }
}
