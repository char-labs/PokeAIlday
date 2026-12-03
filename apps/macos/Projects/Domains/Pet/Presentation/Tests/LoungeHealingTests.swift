import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class LoungeHealingResources: NSObject {}

/// The nurse's heal as HGSS plays it (docs/specs/2026-12-01-lounge-center-heal-animation.md): scr_seq_0003 _01AA…_02B2
/// and PokecenterAnimRun, counted in the field's 30 Hz frames, two Lounge ticks each.
@MainActor
struct LoungeHealingTests {
    private let bundle = Bundle(for: LoungeHealingResources.self)
    private let counter = LoungePlace(floor: .first, tile: .init(x: 15, z: 6), facing: .up)

    private func layout() throws -> LoungeLayout { try #require(LoungeLayout.load(bundle: bundle)) }

    /// Ticks until the healing waits or ends; returns each event with the tick it came on.
    private func run(_ walker: inout LoungeWalker, _ layout: LoungeLayout) -> [(tick: Int, event: LoungeWalker.Event)] {
        var ticks = 0, events: [(tick: Int, event: LoungeWalker.Event)] = []
        while walker.healing?.isRunning == true, ticks < 10_000 {
            ticks += 1
            if let event = walker.advance(layout: layout) { events.append((ticks, event)) }
        }
        return events
    }

    /// PlayerGive 21 frames, then 14 frames a ball, then 73 frames of the balls' and the monitor's patterns (the
    /// longer of pc_moni's 73, pc_mb's 68 and SEQ_ME_ASA's ~64); PlayerReceive 21, NurseJoyBow 8 and Delay4.
    @Test(arguments: [1, 3, 6])
    func eachStageTakesTheOriginalsFrames(_ balls: Int) throws {
        let layout = try layout()
        var walker = LoungeWalker(place: counter, guides: [])
        walker.startHealing(balls: balls)
        // "OK, I'll take your Pokémon" is printed without waiting for a button: the machine follows at once.
        let events = run(&walker, layout)
        #expect(events.map(\.event) == [.healTaken, .healDone])
        #expect(events.map(\.tick) == [2 * 21, 2 * (21 + 14 * balls + 73)])
        #expect(walker.healing?.stage == .result && walker.healing?.isRunning == false)
        // The result line waits for the player; the field does not move on.
        _ = walker.advance(layout: layout)
        #expect(walker.healing?.stage == .result)
        walker.handBack()
        let bowed = run(&walker, layout)
        #expect(bowed.map(\.event) == [.healBowed] && bowed.map(\.tick) == [2 * (21 + 8 + 4)])
        #expect(walker.healing == nil && walker.place == counter)
    }

    /// The heal pose: give shows sheet pictures 1…6 four frames each (banzaihero.1…6, BTP 291 keys 0…20), receive 7…12;
    /// the nurse faces the player, west during the machine, south for the result, and bows (pcwoman1.17) for 8 frames.
    @Test func theHealPoseAndTheNurseFollowTheOriginalsPictures() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: counter, guides: [])
        walker.startHealing(balls: 2)
        var give: [Int] = []
        while walker.healing?.stage == .give {
            give.append(try #require(walker.healing?.playerPicture))
            #expect(walker.healing?.nursePicture == LoungeFacing.down.rawValue * 4)
            _ = walker.advance(layout: layout)
        }
        #expect(give == (0..<42).map { min($0 / 8, 5) })
        #expect(walker.healing?.nursePicture == LoungeFacing.left.rawValue * 4)
        #expect(walker.healing?.playerPicture == 5)
        _ = run(&walker, layout)
        #expect(walker.healing?.nursePicture == LoungeFacing.down.rawValue * 4)
        walker.handBack()
        var receive: [Int] = [], nurse: [Int] = []
        while let healing = walker.healing {
            if healing.stage == .receive { receive.append(try #require(healing.playerPicture)) }
            if healing.stage == .bow { #expect(healing.playerPicture == nil); nurse.append(healing.nursePicture) }
            _ = walker.advance(layout: layout)
        }
        #expect(receive == (0..<42).map { 6 + min($0 / 8, 5) })
        #expect(nurse == Array(repeating: 16, count: 16) + Array(repeating: LoungeFacing.down.rawValue * 4, count: 8))
    }

    /// One ball per Pokémon goes on the tray every 14 frames; during the machine stage all show and blink with pc_mb's
    /// pattern, the monitor with pc_moni's; afterwards the balls are gone and the monitor shows its first picture.
    @Test func theBallsAndTheMonitorFollowPokecenterAnimRun() throws {
        let layout = try layout()
        let heal = try #require(HGSSLoungeHeal.load(bundle: bundle))
        // machine_pc02 keeps its Pokémon Center place beside the nurse (15, 4): 22 left of and 18 behind her centre.
        #expect(heal.offsets.count == 6 && heal.anchor == [226, 0, 54])
        #expect(LoungeHealing.machineFrames == max(heal.ball.frames, heal.monitor.frames))
        var walker = LoungeWalker(place: counter, guides: [])
        walker.startHealing(balls: 3)
        while walker.healing?.stage == .give { _ = walker.advance(layout: layout) }
        var shown: [Int] = []
        while walker.healing?.stage == .balls {
            shown.append(try #require(walker.healing?.ballsShown))
            #expect(walker.healing?.ballFrame == nil && walker.healing?.monitorFrame == nil)
            _ = walker.advance(layout: layout)
        }
        #expect(shown == (0..<(2 * 14 * 3)).map { min($0 / 28 + 1, 3) })
        var balls: [Int] = [], monitor: [Int] = []
        while walker.healing?.stage == .machine {
            #expect(walker.healing?.ballsShown == 3)
            balls.append(heal.ball.texture(at: try #require(walker.healing?.ballFrame)))
            monitor.append(heal.monitor.texture(at: try #require(walker.healing?.monitorFrame)))
            _ = walker.advance(layout: layout)
        }
        let frames = Array(0..<73)
        #expect(balls == frames.flatMap { frame in [heal.ball.texture(at: frame), heal.ball.texture(at: frame)] })
        #expect(monitor == frames.flatMap { frame in [heal.monitor.texture(at: frame), heal.monitor.texture(at: frame)] })
        #expect(heal.ball.texture(at: 5) == 1 && heal.ball.texture(at: 67) == 0)
        #expect(heal.monitor.texture(at: 0) == 0 && heal.monitor.texture(at: 9) == 3 && heal.monitor.texture(at: 13) == 2)
        #expect(walker.healing?.ballsShown == 0 && walker.healing?.monitorFrame == nil)
    }

    /// Renders the heal's moments for review: the hand-over, the balls on the tray, the machine blinking and the bow.
    @Test func theHealRenders() throws {
        let layout = try layout()
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: counter, guides: [])
        walker.startHealing(balls: 6)
        for _ in 0..<20 { _ = walker.advance(layout: layout) }
        try write(renderer.render(walker, sheet: "lounge-actor-hero"), "lounge-heal-give")
        while walker.healing?.stage == .give { _ = walker.advance(layout: layout) }
        for _ in 0..<(2 * 14 * 4) { _ = walker.advance(layout: layout) }
        try write(renderer.render(walker, sheet: "lounge-actor-hero"), "lounge-heal-balls")
        while walker.healing?.stage == .balls { _ = walker.advance(layout: layout) }
        for _ in 0..<18 { _ = walker.advance(layout: layout) } // Frame 9: ball picture 3, monitor picture 4.
        try write(renderer.render(walker, sheet: "lounge-actor-hero"), "lounge-heal-machine")
        _ = run(&walker, layout)
        try write(renderer.render(walker, sheet: "lounge-actor-hero"), "lounge-heal-result")
        walker.handBack()
        while walker.healing?.stage == .receive { _ = walker.advance(layout: layout) }
        try write(renderer.render(walker, sheet: "lounge-actor-heroine"), "lounge-heal-bow")
    }

    private func write(_ image: NSImage?, _ name: String) throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let rep = try #require(image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
