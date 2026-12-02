import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class SwitchTestResources: NSObject {}

@MainActor
struct HGSSSwitchTimelineTests {
    @Test func sendOutHidesIncomingUntilReleaseAndWaits72FramesForHUD() {
        let player = GamePokemon(species: "Charizard"), foe = GamePokemon(species: "Venusaur")
        for side in [true, false] {
            let timeline = HGSSSwitchTimeline(transition: .init(kind: .sendOut, isPlayer: side, ball: .ultraBall))
            let initial = timeline.frame(player: player, opponent: foe, message: "", at: 0)
            #expect((side ? initial.playerOpacity : initial.opponentOpacity) == 0)
            #expect(initial.pokemonTransition?.ball == .ultraBall)
            let before = timeline.frame(player: player, opponent: foe, message: "", at: 71)
            #expect(abs(side ? before.playerHUDX : before.opponentHUDX) == 256)
            let final = timeline.frame(player: player, opponent: foe, message: "", at: timeline.duration)
            #expect((side ? final.playerHUDX : final.opponentHUDX) == 0)
            #expect((side ? final.playerOpacity : final.opponentOpacity) == 1)
            #expect(final.player == player && final.opponent == foe)
        }
    }
    @Test func recallAndForcedExitRemoveOnlyTheOutgoingSideIncludingReducedMotion() {
        let player = GamePokemon(species: "Charizard"), foe = GamePokemon(species: "Venusaur")
        for side in [true, false] {
            for kind in [LocalPokemonTransition.Kind.recall, .forcedExit] {
                for reduced in [true, false] {
                    let timeline = HGSSSwitchTimeline(transition: .init(kind: kind, isPlayer: side), reducedMotion: reduced)
                    let final = timeline.frame(player: player, opponent: foe, message: "", at: timeline.duration)
                    #expect((side ? final.playerOpacity : final.opponentOpacity) == 0)
                    #expect((side ? final.opponentOpacity : final.playerOpacity) == 1)
                    #expect(abs(side ? final.playerHUDX : final.opponentHUDX) == 256)
                    // subscript_0091 already deleted a forced-out picture; only its HUD slides out.
                    let first = timeline.frame(player: player, opponent: foe, message: "", at: 0)
                    #expect((side ? first.playerOpacity : first.opponentOpacity) == (kind == .forcedExit ? 0 : 1))
                    #expect((side ? first.playerHUDX : first.opponentHUDX) == 0)
                    if reduced { #expect(final.pokemonTransition?.flash == 0 && final.pokemonTransition?.recallBeam == 0) }
                }
            }
        }
    }
    @Test func trainerRecallAndSendOutJoinWithoutShowingEitherOpponentEarly() {
        let player = GamePokemon(species: "Kadabra")
        let outgoing = GamePokemon(species: "Victreebel")
        let incoming = GamePokemon(species: "Tangela")
        for reduced in [true, false] {
            let recall = HGSSSwitchTimeline(transition: .init(kind: .recall, isPlayer: false), reducedMotion: reduced)
            let sendOut = HGSSSwitchTimeline(transition: .init(kind: .sendOut, isPlayer: false), reducedMotion: reduced)
            let first = recall.frame(player: player, opponent: outgoing, message: "", at: 0)
            let recalled = recall.frame(player: player, opponent: outgoing, message: "", at: recall.duration)
            let waiting = sendOut.frame(player: player, opponent: incoming, message: "", at: 0)
            let entered = sendOut.frame(player: player, opponent: incoming, message: "", at: sendOut.duration)

            #expect(first.opponent.id == outgoing.id && first.opponentOpacity == 1 && first.opponentHUDX == 0)
            #expect(recalled.opponent.id == outgoing.id && recalled.opponentOpacity == 0 && recalled.opponentHUDX == -256)
            #expect(waiting.opponent.id == incoming.id && waiting.opponentOpacity == 0 && waiting.opponentHUDX == -256)
            #expect(entered.opponent.id == incoming.id && entered.opponentOpacity == 1 && entered.opponentHUDX == 0)
            #expect([first, recalled, waiting, entered].allSatisfy { $0.playerOpacity == 1 && $0.playerHUDX == 0 })
        }
    }
    @Test func originalBallsAndSwitchScenesRender() throws {
        let bundle = Bundle(for: SwitchTestResources.self)
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/switch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for side in [true, false] {
            for kind in [LocalPokemonTransition.Kind.recall, .sendOut, .forcedExit] {
                let timeline = HGSSSwitchTimeline(transition: .init(kind: kind, isPlayer: side))
                let player = GamePokemon(species: side ? "Charizard" : "Kadabra")
                let opponent = GamePokemon(species: side ? "Venusaur" : (kind == .sendOut ? "Tangela" : "Victreebel"))
                let message = side ? "리자몽, 나와라!" : (kind == .sendOut ? "덩쿠리가 나왔다!" : "우츠보트, 돌아와!")
                for tick in [0, timeline.duration / 2, timeline.duration] {
                    let frame = timeline.frame(player: player, opponent: opponent, message: message, at: tick)
                    let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, mode: side ? .wild : .trainer, partyCount: 3, bundle: bundle).environment(\.hgssAssetBundle, bundle))
                    let cg = try #require(renderer.cgImage)
                    #expect(cg.width == 512 && cg.height == 384)
                    try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("render-\(side)-\(kind)-\(tick).png"))
                }
            }
        }
    }
}
