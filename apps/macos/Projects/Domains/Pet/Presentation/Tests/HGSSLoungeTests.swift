import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class LoungeResources: NSObject {}

/// Lounge v1 (docs/specs/2026-11-30-lounge-v1.md): walking, boundaries, stairs, counters and the camera.
@MainActor
struct HGSSLoungeTests {
    private let bundle = Bundle(for: LoungeResources.self)

    private func layout() throws -> LoungeLayout { try #require(LoungeLayout.load(bundle: bundle)) }
    /// One tile in from the Center's doormat (the entrance), facing the counter.
    private let inside = LoungePlace(floor: .first, tile: .init(x: 39, z: 18), facing: .up)

    /// Walks until the step and the plan are done; returns the events on the way.
    private func settle(_ walker: inout LoungeWalker, _ layout: LoungeLayout) -> [LoungeWalker.Event] {
        var events: [LoungeWalker.Event] = []
        for _ in 0..<10_000 where walker.isWalking {
            if let event = walker.advance(layout: layout) { events.append(event) }
        }
        return events
    }

    @Test func aStepTakesSixteenFramesAndMovesOneTile() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: inside)
        walker.press(.right, layout: layout)
        #expect(walker.place.tile == LoungeTile(x: 40, z: 18))
        for frame in 1..<16 {
            _ = walker.advance(layout: layout)
            #expect(abs(walker.position.x - (39 + Float(frame) / 16)) < 0.0001)
        }
        _ = walker.advance(layout: layout)
        #expect(!walker.isWalking && walker.position.x == 40)
    }

    @Test func theThreeFacilitiesConnectBothWays() throws {
        let layout = try layout()
        // Center → Mart through the east passage (Center rows 12–13 meet Mart rows 8–9).
        var walker = LoungeWalker(place: .entrance)
        #expect(walker.walk(to: .init(x: 56, z: 12), layout: layout) == nil)
        _ = settle(&walker, layout)
        #expect(walker.place.tile == LoungeTile(x: 56, z: 12))
        // Mart → Tower through the Center and the west passage, then back to the entrance.
        _ = walker.walk(to: .init(x: 15, z: 16), layout: layout)
        _ = settle(&walker, layout)
        #expect(walker.place.tile == LoungeTile(x: 15, z: 16))
        _ = walker.walk(to: LoungePlace.entrance.tile, layout: layout)
        _ = settle(&walker, layout)
        #expect(walker.place.tile == LoungePlace.entrance.tile)
    }

    @Test func wallsDoorsAndTheOutsideStayClosed() throws {
        let layout = try layout()
        // Past the front doormats (Center (8, 19), Mart (4, 11) in room tiles) and the black outside. The mats
        // themselves are stood on and left by pressing down (`aDoormatFadesOutWithoutAStepAndLeavesTheLounge`).
        for tile in [LoungeTile(x: 39, z: 20), .init(x: 52, z: 16), .init(x: 0, z: 0), .init(x: 61, z: 12)] {
            #expect(!layout.isFloor(.first, tile) && !layout.isStairs(.first, tile))
            #expect(LoungeWalker.route(from: LoungePlace.entrance.tile, to: tile, floor: .first, layout: layout) == nil)
        }
        #expect(layout.isMat(.first, LoungePlace.entrance.tile) && layout.isMat(.first, .init(x: 52, z: 15)))
        var walker = LoungeWalker(place: .entrance)
        // Every floor tile is reachable from the entrance: nothing walkable is cut off or outside.
        let rows = try #require(layout.floors["1F"]?.rows)
        for (z, row) in rows.enumerated() {
            for x in 0..<row.count where layout.isFloor(.first, .init(x: x, z: z)) {
                #expect(LoungeWalker.route(from: LoungePlace.entrance.tile, to: .init(x: x, z: z), floor: .first, layout: layout) != nil)
            }
        }
    }

    @Test func guidesAreReachableAndBlockTheirOwnTile() throws {
        let layout = try layout()
        #expect(Set(LoungeWanderer.all.map(\.guide)) == Set(LoungeGuide.allCases))
        for home in LoungeWanderer.all {
            let start: LoungePlace = home.floor == .first ? .entrance : .arrival(from: .first)
            var walker = LoungeWalker(place: start)
            // A click walks up to the guide, who waits there, and talks once.
            _ = walker.walk(to: home.home, layout: layout)
            let events = settle(&walker, layout)
            let guide = try #require(walker.guides.first { $0.guide == home.guide })
            #expect(guide.tile == home.home)
            #expect(walker.place.tile.moved(walker.place.facing) == home.home)
            #expect(events == [.use(guide.spot(talkedFrom: walker.place))])
            #expect(walker.facingSpot?.service == .guide(home.guide))
            for side in LoungeFacing.allCases {
                let adjacent = home.home.moved(side)
                guard layout.isFloor(home.floor, adjacent) else { continue }
                var neighbor = LoungeWalker(place: .init(floor: home.floor, tile: adjacent, facing: side.opposite))
                neighbor.press(side.opposite, layout: layout)
                #expect(neighbor.place.tile == adjacent && neighbor.facingSpot?.service == .guide(home.guide))
            }
            #expect(!home.guide.pages.isEmpty)
        }
    }

    @Test func guestsKeepTheirRangesClearOfCountersStairsAndEachOther() throws {
        let layout = try layout()
        let stands = LoungeSpot.all.map { ($0.floor, $0.stand) } + [(LoungeFloor.basement, LoungePlace.arrival(from: .first).tile),
                                                                     (.first, LoungePlace.arrival(from: .basement).tile)]
        func range(_ guest: LoungeWanderer) -> Set<LoungeTile> {
            Set((-1...1).flatMap { dx in (-1...1).map { dz in LoungeTile(x: guest.home.x + dx, z: guest.home.z + dz) } })
        }
        for guest in LoungeWanderer.all {
            #expect(layout.isFloor(guest.floor, guest.home) && !layout.isMat(guest.floor, guest.home))
            for tile in range(guest) {
                #expect(!layout.isStairs(guest.floor, tile) && !layout.isMat(guest.floor, tile), "\(guest.guide) \(tile)")
                #expect(!stands.contains { $0.0 == guest.floor && $0.1 == tile }, "\(guest.guide) \(tile)")
            }
            for other in LoungeWanderer.all where other.guide != guest.guide && other.floor == guest.floor {
                #expect(range(guest).isDisjoint(with: range(other)), "\(guest.guide) \(other.guide)")
            }
        }
        // Each facility has more than one guest.
        #expect(LoungeWanderer.all.count == 11 && Set(LoungeWanderer.all.map(\.sheet)).count == 11)
    }

    /// HGSS type-3 walkers (MV_RND): a wait of 16, 32, 48 or 64 frames, a turn, then an 8-frame step unless it would
    /// leave the start tile's range of 1 or enter a taken tile. Those are the field's 30 Hz frames; the Lounge ticks at
    /// 60 Hz, so each count doubles (the guides moved twice as often and fast before, user report 2026-11-30).
    @Test func guidesWanderWithinOneTileOfTheirStartLikeHGSS() throws {
        let layout = try layout()
        // Parked inside a Center guest's range, so that guest has to keep off the player's tile.
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 37, z: 16), facing: .up), seed: 7)
        var moved = Set<LoungeGuide>()
        var stepFrames: [LoungeGuide: Int] = [:]
        for _ in 0..<3_600 {
            let before = walker.guides
            _ = walker.advance(layout: layout)
            for (old, guide) in zip(before, walker.guides) {
                #expect(abs(guide.tile.x - guide.home.x) <= 1 && abs(guide.tile.z - guide.home.z) <= 1)
                #expect(layout.isFloor(guide.floor, guide.tile) && !layout.isMat(guide.floor, guide.tile))
                #expect(!(guide.floor == walker.place.floor && guide.tile == walker.place.tile))
                #expect(walker.guides.filter { $0.floor == guide.floor && $0.tile == guide.tile }.count == 1)
                if guide.tile != guide.home { moved.insert(guide.guide) }
                if guide.isWalking { stepFrames[guide.guide, default: 0] += 1 }
                if old.isWalking, !guide.isWalking {
                    #expect(stepFrames[guide.guide] == LoungeWanderer.framesPerStep)
                    #expect(LoungeWanderer.waits.contains(guide.wait))
                    stepFrames[guide.guide] = 0
                }
            }
        }
        #expect(LoungeWanderer.framesPerStep == 16 && LoungeWanderer.waits == [32, 64, 96, 128])
        #expect(moved == Set(LoungeGuide.allCases))
    }

    /// HGSS walk (ov01_021F79DC for the guides, ov01_021F7FC8 for the player): the 16-frame cycle advances a frame a
    /// tick and shows a picture for 4 frames, so a walk step shows a standing picture, then a foot. A turn restarts it.
    @Test func aWalkStepShowsStandingThenAFootLikeHGSS() throws {
        let layout = try layout()
        func pictures(_ walker: inout LoungeWalker, _ facing: LoungeFacing) -> [Int] {
            walker.press(facing, layout: layout)
            var shown = [Int]()
            while walker.isWalking {
                if shown.last != walker.frameColumn { shown.append(walker.frameColumn) }
                _ = walker.advance(layout: layout)
            }
            return shown
        }
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 20, z: 17), facing: .left))
        walker.guides = []
        #expect(pictures(&walker, .left) == [0, 1])
        #expect(pictures(&walker, .left) == [2, 3])
        #expect(pictures(&walker, .left) == [0, 1])
        #expect(pictures(&walker, .down) == [0, 1])
        // The guides walk the same way.
        var lounge = LoungeWalker(place: .init(floor: .first, tile: .init(x: 37, z: 16), facing: .up), seed: 7)
        var steps = [LoungeGuide: (facing: LoungeFacing, shown: [Int])]()
        var checked = 0
        for _ in 0..<3_600 {
            let before = Dictionary(uniqueKeysWithValues: lounge.guides.map { ($0.guide, $0) })
            _ = lounge.advance(layout: layout)
            for guide in lounge.guides {
                guard guide.isWalking else {
                    if let step = steps.removeValue(forKey: guide.guide) {
                        #expect(step.shown == [0, 1] || step.shown == [2, 3], "\(guide.guide): \(step.shown)")
                        checked += 1
                    }
                    continue
                }
                if steps[guide.guide] == nil {
                    // A turn restarts the cycle on the standing picture.
                    if before[guide.guide]?.facing != guide.facing { #expect(guide.frameColumn == 0) }
                    steps[guide.guide] = (guide.facing, [])
                }
                if steps[guide.guide]?.shown.last != guide.frameColumn { steps[guide.guide]?.shown.append(guide.frameColumn) }
            }
        }
        #expect(checked > 20)
    }

    @Test func aGuideThatStepsIntoTheRouteIsWalkedAround() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 33, z: 16), facing: .right))
        let center = try #require(walker.guides.firstIndex { $0.guide == .centerStroll })
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        walker.guides[center].tile = .init(x: 36, z: 15)
        _ = walker.walk(to: .init(x: 38, z: 16), layout: layout)
        _ = walker.advance(layout: layout)
        walker.guides[center].tile = .init(x: 36, z: 16) // Now on the planned row.
        _ = settle(&walker, layout)
        #expect(walker.place.tile == LoungeTile(x: 38, z: 16))
    }

    @Test func aGuideTurnsToThePlayerWhoTalksToIt() throws {
        let home = try #require(LoungeWanderer.all.first { $0.guide == .martSleep })
        var walker = LoungeWalker(place: .init(floor: home.floor, tile: home.home.moved(.left), facing: .right))
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        let spot = try #require(walker.facingSpot)
        walker.turnGuide(toward: spot)
        #expect(walker.guides.first { $0.guide == .martSleep }?.facing == .left)
    }

    @Test func theCenterStairsLeadToB1FAndBack() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: .entrance)
        _ = walker.walk(to: .init(x: 45, z: 17), layout: layout)
        #expect(settle(&walker, layout) == [.changedFloor])
        #expect(walker.place == LoungePlace(floor: .basement, tile: .init(x: 13, z: 10), facing: .left))
        walker.press(.right, layout: layout)
        #expect(settle(&walker, layout) == [.changedFloor])
        #expect(walker.place == LoungePlace(floor: .first, tile: .init(x: 44, z: 17), facing: .left))
    }

    /// Heights come from the BDHC plates, as in the original: the Center's Poké Ball emblem (37–41, 13–16) is a
    /// decal on the flat floor, so walking over it does not lift the player. Only the stairs slope.
    @Test func theCenterFloorIsFlatAcrossTheEmblem() throws {
        let layout = try layout()
        for z in 12...18 {
            for x in 34...44 where layout.isFloor(.first, .init(x: x, z: z)) {
                #expect(layout.height(.first, .init(x: x, z: z)) == 0, "(\(x), \(z))")
            }
        }
    }

    /// Frame by frame: the step onto the stair, a 6-frame fade to black (input held), then the B1F stair tile
    /// stepping out to (13, 10) while the 6-frame fade-in runs.
    @Test func stairsFadeToBlackThenWalkOutWhileFadingIn() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 44, z: 17), facing: .right))
        walker.press(.right, layout: layout)
        for _ in 1..<LoungeWalker.framesPerStep { #expect(walker.advance(layout: layout) == nil && walker.darkness == 0) }
        var levels: [Int] = []
        var event: LoungeWalker.Event?
        while event == nil {
            event = walker.advance(layout: layout)
            if event == nil { levels.append(Int(walker.darkness * 16)) }
            walker.press(.left, layout: layout) // Ignored until the arrival step ends.
        }
        #expect(levels == LoungeWalker.fadeOut && event == .changedFloor)
        #expect(walker.place == LoungePlace(floor: .basement, tile: .init(x: 13, z: 10), facing: .left))
        #expect(walker.position.x == 14 && walker.darkness == 13.0 / 16)
        levels = []
        for _ in 0..<LoungeWalker.framesPerStep {
            _ = walker.advance(layout: layout)
            levels.append(Int(walker.darkness * 16))
        }
        #expect(Array(levels.prefix(5)) == Array(LoungeWalker.fadeIn.dropFirst()) && levels.allSatisfy { $0 <= 13 })
        #expect(!walker.isWalking && !walker.isWarping && walker.position.x == 13)
    }

    /// Down on any doormat (Center, Mart, Battle Frontier lobby): no step, the 6-frame fade to black with input held
    /// (sub_02056004), then `.left` and the field stays black.
    @Test(arguments: [LoungePlace.entrance, .init(floor: .first, tile: .init(x: 52, z: 15), facing: .left),
                      .init(floor: .first, tile: .init(x: 15, z: 21), facing: .down)])
    func aDoormatFadesOutWithoutAStepAndLeavesTheLounge(_ place: LoungePlace) throws {
        let layout = try layout()
        var walker = LoungeWalker(place: place)
        walker.press(.down, layout: layout)
        #expect(walker.place.tile == place.tile && walker.place.facing == .down && walker.isWarping)
        var levels = [Int(walker.darkness * 16)] // The press frame already shows the first level.
        var event: LoungeWalker.Event?
        while event == nil {
            event = walker.advance(layout: layout)
            if event == nil { levels.append(Int(walker.darkness * 16)) }
            walker.press(.up, layout: layout) // Ignored.
        }
        #expect(event == .left && levels == LoungeWalker.fadeOut)
        #expect(walker.place.tile == place.tile && walker.darkness == 1 && walker.isWarping && !walker.needsFrames(layout: layout))
    }

    /// Opening the Lounge: on the entrance mat facing the counter while the 6-frame fade-in runs, input held.
    @Test func theEntryFadesInOnTheMat() throws {
        let layout = try layout()
        var walker = LoungeWalker.entry
        #expect(walker.place == .entrance && walker.darkness == 13.0 / 16)
        var levels: [Int] = []
        while walker.isWarping {
            walker.press(.down, layout: layout) // Ignored, so it does not leave straight away.
            _ = walker.advance(layout: layout)
            levels.append(Int(walker.darkness * 16))
        }
        #expect(levels == Array(LoungeWalker.fadeIn.dropFirst()) && walker.place == .entrance)
    }

    /// Stepping onto the doormat facing out shows the arrow on the doorway tile, nudged south on every other
    /// 16-frame phase (ov01_02200A08, ov01_02209354); facing in hides it.
    @Test func theExitArrowShowsOnTheDoorwayWhileFacingOut() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let layout = renderer.layout
        var walker = LoungeWalker(place: inside)
        for index in walker.guides.indices { walker.guides[index].wait = .max } // Only the arrow changes between frames.
        walker.press(.down, layout: layout)
        #expect(walker.exitArrow(layout: layout) == nil) // Not mid-step.
        _ = settle(&walker, layout)
        let doorway = LoungeTile(x: 39, z: 20)
        var phases: [Bool] = []
        var frames: [NSImage] = []
        for frame in 0..<48 {
            let arrow = try #require(walker.exitArrow(layout: layout))
            #expect(arrow.tile == doorway)
            phases.append(arrow.nudged)
            if frame % 16 == 0 { frames.append(try #require(renderer.render(walker, sheet: "lounge-actor-hero"))) }
            _ = walker.advance(layout: layout)
        }
        #expect(phases == Array(repeating: false, count: 16) + Array(repeating: true, count: 16) + Array(repeating: false, count: 16))
        #expect(try pixels(frames[0]) != pixels(frames[1]) && pixels(frames[0]) == pixels(frames[2]))
        let facingIn = LoungeWalker(place: .entrance)
        #expect(facingIn.exitArrow(layout: layout) == nil)
        #expect(try pixels(frames[0]) != pixels(try #require(renderer.render(facingIn, sheet: "lounge-actor-hero"))))
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (index, image) in frames.prefix(2).enumerated() {
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("lounge-exit-arrow-\(index).png"))
        }
    }

    /// The two BP clerks stand in the Pokéathlon Dome shop booths on both sides of the lobby emblem, as the dome's
    /// clerks do (D49R0101): behind the counter, the player one tile beyond it, facing up. Clicking the TM clerk
    /// from the entrance walks across the Center into the lobby and talks once, facing the clerk.
    @Test func theBPClerksStandInThePokeathlonBooths() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let layout = renderer.layout
        for (counter, x) in [(BattlePointCounter.items, 11), (.technicalMachines, 20)] {
            let spot = try #require(LoungeSpot.all.first { $0.service == .exchange(counter) })
            #expect((spot.target, spot.stand, spot.facing) == (LoungeTile(x: x, z: 15), LoungeTile(x: x, z: 17), .up))
            #expect(!layout.isFloor(.first, LoungeTile(x: x, z: 16))) // The booth counter between them.
        }
        var walker = LoungeWalker(place: .entrance)
        let clerk = try #require(LoungeSpot.all.first { $0.service == .exchange(.technicalMachines) })
        #expect(walker.walk(to: clerk.target, layout: layout) == nil)
        #expect(settle(&walker, layout) == [.use(clerk)])
        #expect(walker.place == LoungePlace(floor: .first, tile: clerk.stand, facing: .up))
        // The frames for review: each clerk from its stand.
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for spot in LoungeSpot.all where spot.sheet == "lounge-actor-bp-clerk" {
            let image = try #require(renderer.render(LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: .up)),
                                                     sheet: "lounge-actor-hero"))
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent("lounge-bp-clerk-\(spot.target.x).png"))
        }
    }

    /// Pixels of the player's sprite that show at this place: the frames facing up and down differ only there.
    private func visiblePlayerPixels(_ renderer: HGSSLoungeRenderer, at place: LoungePlace) throws -> Int {
        var up = LoungeWalker(place: .init(floor: place.floor, tile: place.tile, facing: .up)), down = up
        up.guides = []; down.guides = []
        down.place.facing = .down
        let a = try pixels(try #require(renderer.render(up, sheet: "lounge-actor-hero")))
        let b = try pixels(try #require(renderer.render(down, sheet: "lounge-actor-hero")))
        return stride(from: 0, to: a.count, by: 4).filter { a[$0] != b[$0] || a[$0 + 1] != b[$0 + 1] || a[$0 + 2] != b[$0 + 2] }.count
    }

    /// The booths' tall back (the dome's back wall, the dark panels beside the screen and the screen hung at its dome
    /// height) hid the lobby rows behind them, so the walk from the west side past the TV to the east side vanished
    /// there. No lobby floor tile may hide the player completely.
    @Test func noFrontierLobbyTileHidesThePlayer() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let rows = try #require(renderer.layout.floors["1F"]?.rows)
        for z in rows.indices {
            for x in 0..<31 where renderer.layout.isFloor(.first, .init(x: x, z: z)) {
                let place = LoungePlace(floor: .first, tile: .init(x: x, z: z), facing: .up)
                #expect(try visiblePlayerPixels(renderer, at: place) > 0, "(\(x), \(z))")
            }
        }
    }

    /// By keyboard from the west side under the TV along the row behind both booths to the east side, with the
    /// Frontier guests in place: every step is taken and the player stays in sight.
    @Test func theWestSideWalksBehindTheBoothsToTheEastSideInSight() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let layout = renderer.layout
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 5, z: 12), facing: .right))
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        for x in 6...23 {
            walker.press(.right, layout: layout)
            _ = settle(&walker, layout)
            #expect(walker.place.tile == LoungeTile(x: x, z: 12))
            #expect(try visiblePlayerPixels(renderer, at: walker.place) > 0, "(\(x), 12)")
        }
    }

    /// Running shoes: with the run key held a step takes 8 frames at 60 Hz (HGSS dash, MapObjectMovementCmd088…091:
    /// 4 frames at 30 Hz) and draws the sheet's running rows 4…7; standing, the walking rows return. Walking stays 16.
    @Test func theRunKeyDashesATileInEightFramesOnTheRunningRows() throws {
        let layout = try layout()
        func step(running: Bool) -> (frames: Int, rows: Set<Int>, walker: LoungeWalker) {
            var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 15, z: 18), facing: .up))
            walker.guides = []
            walker.press(.left, layout: layout, running: running)
            var frames = 0, rows = Set<Int>()
            while walker.isWalking {
                rows.insert(walker.frameRow)
                _ = walker.advance(layout: layout)
                frames += 1
            }
            return (frames, rows, walker)
        }
        let run = step(running: true), walk = step(running: false)
        #expect(LoungeWalker.framesPerRunStep == 8)
        #expect(run.frames == 8 && run.rows == [LoungeFacing.left.rawValue + 4])
        #expect(run.walker.place.tile == LoungeTile(x: 14, z: 18))
        #expect(run.walker.frameRow == LoungeFacing.left.rawValue && run.walker.frameColumn == 0)
        #expect(walk.frames == LoungeWalker.framesPerStep && walk.rows == [LoungeFacing.left.rawValue])

        // Held: the next step reads the run key when it starts.
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 15, z: 18), facing: .up))
        walker.guides = []
        walker.press(.left, layout: layout)
        for _ in 0..<LoungeWalker.framesPerStep { _ = walker.advance(layout: layout, held: { $0 == .left }, running: { true }) }
        #expect(walker.place.tile == LoungeTile(x: 13, z: 18) && walker.frameRow == LoungeFacing.left.rawValue + 4)
    }

    /// HGSS dash (ov01_021F829C): the running row's 16-frame cycle advances a frame a tick and shows a texture for 4
    /// frames (mmodel_00000281), so each 4-tick dash step shows one picture whole and the next step the next one.
    /// The cycle carries on from the walk, a turn restarts it (ov01_021F8C3C), and a stop rounds it to 8 frames.
    @Test func eachDashStepShowsTheNextRunningPictureWhole() throws {
        let layout = try layout()
        func columns(_ walker: inout LoungeWalker, steps: Int, facing: LoungeFacing, running: Bool) -> [Set<Int>] {
            walker.press(facing, layout: layout, running: running)
            var shown = [Set<Int>]()
            for n in 0..<steps {
                var step = Set<Int>()
                while walker.isWalking, step.count < 99 {
                    step.insert(walker.frameColumn)
                    _ = walker.advance(layout: layout, held: { $0 == facing && n + 1 < steps }, running: { running })
                    if walker.stepFrame == 0 { break }
                }
                shown.append(step)
            }
            return shown
        }
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 20, z: 18), facing: .left))
        walker.guides = []
        #expect(columns(&walker, steps: 5, facing: .left, running: true) == [[0], [1], [2], [3], [0]])
        // Stopped after the fifth (cycle at frame 20, rounded to 16): the next dash starts on the first picture again.
        #expect(walker.frameColumn == 0 && walker.frameRow == LoungeFacing.left.rawValue)
        #expect(columns(&walker, steps: 2, facing: .left, running: true) == [[0], [1]])
        // A turn restarts the cycle.
        #expect(columns(&walker, steps: 1, facing: .down, running: true) == [[0]])
        // A walk step moves the cycle 8 frames: the dash after it shows the third picture.
        var walked = LoungeWalker(place: .init(floor: .first, tile: .init(x: 20, z: 18), facing: .left))
        walked.guides = []
        #expect(columns(&walked, steps: 1, facing: .left, running: false) == [[1, 0]])
        #expect(columns(&walked, steps: 1, facing: .left, running: true) == [[2]])
    }

    /// Shift held with an arrow still moves: Shift is a run key.
    @Test func shiftWithAnArrowDecodesToTheArrow() {
        #expect(GameKey.decode(code: 123, modifiers: .shift) == .left)
        #expect(GameKey.decode(code: 126, modifiers: [.shift, .numericPad, .function]) == .up)
    }

    /// South-west of the left booth the lobby ended in a block 62 units high. From this camera its black top hid the
    /// walkable row in front of it, so the walk from the booth's south side to the west side showed only the player's
    /// head (user report 2026-11-30). Along that row and the two opened below it the player shows as on open floor.
    @Test func theRowSouthOfTheLeftBoothShowsThePlayersFeet() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let layout = renderer.layout
        // On open floor in front of the emblem the player's rows give the box; its lower half holds legs and feet.
        let rows = try playerRows(renderer, at: .init(floor: .first, tile: .init(x: 15, z: 18), facing: .up))
        let drawn = try #require(rows.indices.first { rows[$0] > 0 })..<(try #require(rows.indices.last { rows[$0] > 0 }) + 1)
        let feet = (drawn.lowerBound + drawn.upperBound) / 2..<drawn.upperBound
        let open = rows[feet].reduce(0, +)
        #expect(open > 20)
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 9, z: 17), facing: .left))
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        for x in stride(from: 8, through: 1, by: -1) {
            walker.press(.left, layout: layout)
            _ = settle(&walker, layout)
            #expect(walker.place.tile == LoungeTile(x: x, z: 17))
            #expect(try playerRows(renderer, at: walker.place)[feet].reduce(0, +) * 4 >= open * 3, "(\(x), 17)")
        }
        // The two floor rows the block fronted are open: they show now.
        for z in 18...19 {
            walker.press(.down, layout: layout)
            _ = settle(&walker, layout)
            #expect(walker.place.tile == LoungeTile(x: 1, z: z))
            #expect(try playerRows(renderer, at: walker.place)[feet].reduce(0, +) * 4 >= open * 3, "(1, \(z))")
        }
        // The south-east block is the same: south of the right booth the player could not go down (user report
        // 2026-12-01). Its two fronted rows open and show, out to the wall by the Center's passage.
        walker.place = .init(floor: .first, tile: .init(x: 23, z: 17), facing: .down)
        for z in 18...19 {
            walker.press(.down, layout: layout)
            _ = settle(&walker, layout)
            #expect(walker.place.tile == LoungeTile(x: 23, z: z))
            #expect(try playerRows(renderer, at: walker.place)[feet].reduce(0, +) * 4 >= open * 3, "(23, \(z))")
        }
        for x in 24...29 {
            walker.press(.right, layout: layout)
            _ = settle(&walker, layout)
            #expect(walker.place.tile == LoungeTile(x: x, z: 19))
            #expect(try playerRows(renderer, at: walker.place)[feet].reduce(0, +) * 4 >= open * 3, "(\(x), 19)")
        }
    }

    /// Per frame row, the pixels where the player facing up and facing down differ. The camera follows the player, so
    /// on flat tiles the player covers the same rows.
    private func playerRows(_ renderer: HGSSLoungeRenderer, at place: LoungePlace) throws -> [Int] {
        var up = LoungeWalker(place: .init(floor: place.floor, tile: place.tile, facing: .up)), down = up
        up.guides = []; down.guides = []
        down.place.facing = .down
        let a = try pixels(try #require(renderer.render(up, sheet: "lounge-actor-hero")))
        let b = try pixels(try #require(renderer.render(down, sheet: "lounge-actor-hero")))
        return (0..<192).map { y in
            (0..<256).filter { x in
                let i = (y * 256 + x) * 4
                return a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]
            }.count
        }
    }

    /// The Frontier lobby for review: from the west side, the TV on the north wall, the emblem and the east side.
    @Test func theFrontierLobbyRendersForReview() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for tile in [LoungeTile(x: 4, z: 16), .init(x: 9, z: 18), .init(x: 5, z: 19), .init(x: 7, z: 12), .init(x: 15, z: 14), .init(x: 15, z: 10), .init(x: 24, z: 15), .init(x: 10, z: 12), .init(x: 10, z: 10), .init(x: 23, z: 19)] {
            let image = try #require(renderer.render(LoungeWalker(place: .init(floor: .first, tile: tile, facing: .up)),
                                                     sheet: "lounge-actor-hero"))
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent("lounge-frontier-lobby-\(tile.x)-\(tile.z).png"))
        }
    }

    @Test func clickingStaffWalksAroundTheCounterAndUsesItOnce() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: .entrance)
        // From the Center the stand below the counter is the nearer one (spec 2026-11-30-lounge-frontier-mart-additions).
        let clerk = try #require(LoungeSpot.all.first { $0.service == .shop && $0.facing == .up })
        #expect(walker.walk(to: clerk.target, layout: layout) == nil)
        #expect(settle(&walker, layout) == [.use(clerk)])
        #expect(walker.place == LoungePlace(floor: .first, tile: clerk.stand, facing: .up))
        #expect(walker.facingSpot == clerk)
        // Clicking it again from its stand tile uses it at once.
        #expect(walker.walk(to: clerk.target, layout: layout) == .use(clerk))
    }

    @Test func anArrowMidRouteFinishesTheStepThenTakesOver() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: inside)
        _ = walker.walk(to: .init(x: 39, z: 14), layout: layout) // Four steps north.
        for _ in 0..<8 { _ = walker.advance(layout: layout) }
        walker.press(.right, layout: layout)
        #expect(walker.place.tile == LoungeTile(x: 39, z: 17)) // The step under way keeps going.
        _ = settle(&walker, layout)
        #expect(walker.place.tile == LoungeTile(x: 40, z: 17))
    }

    @Test func everyStaffStandTileIsReachableAndFacesItsTarget() throws {
        let layout = try layout()
        for spot in LoungeSpot.all {
            let start = spot.floor == .first ? LoungePlace.entrance.tile : LoungePlace.arrival(from: .first).tile
            #expect(LoungeWalker.route(from: start, to: spot.stand, floor: spot.floor, layout: layout) != nil)
            #expect(!layout.isFloor(spot.floor, spot.target))
        }
    }

    /// Camera tracking, from consecutive rendered frames rather than stills: walking east, the room must slide
    /// exactly one DS pixel left every frame (16 px per 16-frame step), through the Tower–Center and Center–Mart
    /// passages too. The frames are written to the audit folder as a sequence.
    @Test(arguments: [("tower-center", LoungeTile(x: 26, z: 15), 36), ("center-mart", LoungeTile(x: 43, z: 12), 53)])
    func theCameraFollowsEveryFrameAcrossTheSeams(_ name: String, _ start: LoungeTile, _ endX: Int) throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: start, facing: .right))
        for index in walker.guides.indices { walker.guides[index].wait = .max } // Only the camera moves the room.
        _ = walker.walk(to: .init(x: endX, z: start.z), layout: renderer.layout)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root).appendingPathComponent("lounge-walk-\(name)", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var previous = try pixels(try #require(renderer.render(walker, sheet: "lounge-actor-hero")))
        var shifts: [Int] = []
        var frame = 0
        while walker.isWalking {
            _ = walker.advance(layout: renderer.layout)
            let image = try #require(renderer.render(walker, sheet: "lounge-actor-hero"))
            let current = try pixels(image)
            shifts.append(Self.bestShift(from: previous, to: current))
            previous = current
            frame += 1
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent(String(format: "%03d.png", frame)))
        }
        #expect(walker.place.tile == LoungeTile(x: endX, z: start.z))
        #expect(shifts.count == (endX - start.x) * LoungeWalker.framesPerStep)
        #expect(shifts.allSatisfy { $0 == 1 }, "per-frame scroll: \(shifts)")
    }

    /// The facilities are indoors, so the shadow keeps the original's daytime look at any hour (owner's call,
    /// 2026-12-01): after midnight HGSS's late-night alpha, halved, left nothing to see.
    @Test func fieldObjectsCastTheHGSSDaytimeShadowAtAnyHour() throws {
        #expect(HGSSLoungeRenderer.shadowLook == (9 / 31, 1.25, 1.25))
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 37, z: 15), facing: .down))
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = try #require(renderer.render(walker, sheet: "lounge-actor-hero"))
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try #require(rep.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("lounge-shadow-day.png"))
    }

    /// Below the Tower lobby floor hang the elevator shafts. Past the flattened south blocks their edges showed as
    /// one-pixel lines between the floor's edge and the black, at some camera positions (user report 2026-12-01, at
    /// (24, 19)). Along the south row nothing lit stands alone in the black.
    @Test func noShaftEdgeShowsBelowTheLobbyFloor() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        for x in 1...29 {
            var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: x, z: 19), facing: .up))
            walker.guides = []
            let p = try pixels(try #require(renderer.render(walker, sheet: "lounge-actor-hero")))
            let lit = { (x: Int, y: Int) in Int(p[(y * 256 + x) * 4]) + Int(p[(y * 256 + x) * 4 + 1]) + Int(p[(y * 256 + x) * 4 + 2]) }
            // Below the player's feet: the floor's last row and the black south of it.
            let lines = (101..<192).flatMap { y in (1..<255).filter { lit($0, y) > 60 && lit($0 - 1, y) < 15 && lit($0 + 1, y) < 15 } }
            #expect(lines.isEmpty, "(\(x), 19)")
        }
    }

    /// RGBA bytes of a 256×192 frame.
    private func pixels(_ image: NSImage) throws -> [UInt8] {
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        var bytes = [UInt8](repeating: 0, count: 256 * 192 * 4)
        let context = try #require(CGContext(data: &bytes, width: 256, height: 192, bitsPerComponent: 8, bytesPerRow: 256 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 256, height: 192))
        return bytes
    }

    /// The horizontal scroll (in pixels, positive = room moved left) that best maps one frame onto the next,
    /// ignoring the player's own column in the middle.
    private static func bestShift(from a: [UInt8], to b: [UInt8]) -> Int {
        var best = (shift: 0, error: Int.max)
        for shift in -3...3 {
            var error = 0
            for y in 0..<192 {
                for x in 8..<248 where !(104..<152).contains(x) {
                    for c in 0..<3 { error += abs(Int(b[(y * 256 + x) * 4 + c]) - Int(a[(y * 256 + x + shift) * 4 + c])) }
                }
            }
            if error < best.error { best = (shift, error) }
        }
        return best.shift
    }

    @Test(arguments: LoungeGuide.allCases)
    func guideConversationReturnsControlAfterItsLastPage(_ guide: LoungeGuide) throws {
        let home = try #require(LoungeWanderer.all.first { $0.guide == guide })
        let spot = LoungeSpot(floor: home.floor, target: home.home, stand: home.home.moved(.down), facing: .up,
                              service: .guide(guide), sheet: home.sheet, staffFacing: .down)
        var walker = LoungeWalker(place: .init(floor: spot.floor, tile: spot.stand, facing: spot.facing))
        for index in walker.guides.indices { walker.guides[index].wait = .max } // Keep the guide where it is.
        let view = HGSSLoungeView(walker: Binding(get: { walker }, set: { walker = $0 }),
            playerSheet: "lounge-actor-hero", playerName: "골드", healProgress: { 1 },
            onHeal: { Issue.record("Unexpected heal"); return .notReady },
            money: { 0 }, onVend: { _ in .notSaved }, onUse: { _ in Issue.record("Unexpected service") }, onLeave: { Issue.record("Unexpected exit") })
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: HGSS.Metrics.canvas),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        try press(36)
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: rep)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(rep.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("lounge-guide-\(guide).png"))
        try press(53) // Leave early, then start the same conversation again.
        try press(36)
        for _ in guide.pages {
            try press(123)
            #expect(walker.place.tile == spot.stand && walker.place.facing == spot.facing)
            try press(36)
        }
        try press(123)
        #expect(walker.place.facing == .left)
    }

    /// The nurse by keyboard: every Enter moves the talk one page, arrows during it do not walk, NO heals nothing,
    /// YES heals exactly once, and after the talk the arrows walk again.
    @Test func theNurseTalkOwnsTheKeysAndHealsOncePerYes() throws {
        final class Box { var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 39, z: 13), facing: .up)) }
        let box = Box()
        var heals = 0
        let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
            playerName: "골드", healProgress: { 1 }, onHeal: { heals += 1; return .healed }, money: { 0 }, onVend: { _ in .notSaved }, onUse: { _ in Issue.record("no service") },
            onLeave: { Issue.record("no exit") })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        let enter: UInt16 = 36, down: UInt16 = 125
        let stand = LoungeTile(x: 39, z: 13)
        // Greeting, then the question; ↓ moves the cursor to NO, not the player.
        try press(enter); try press(down); try press(enter); try press(down)
        #expect(box.walker.place.tile == stand && !box.walker.isWalking)
        try press(enter) // NO → "또 오십시오!"
        try press(enter) // Close.
        #expect(heals == 0)
        try press(enter); try press(enter); try press(enter) // Greeting, question, YES.
        #expect(heals == 1)
        try press(enter) // Close the result.
        #expect(heals == 1 && box.walker.place.tile == stand)
        try press(down) // The field has the keys again.
        #expect(box.walker.place.tile == LoungeTile(x: 39, z: 14))
    }

    /// ↓ on the entrance mat by keyboard: the field fades out and the view hands over to the menu exactly once.
    @Test func theDownArrowOnTheEntranceMatLeavesForTheMenu() async throws {
        final class Box { var left = 0 }
        // The walker lives in @State, as in PetView, so its changes re-render the view and drive the frame task.
        struct Host: View {
            @State var walker = LoungeWalker(place: .entrance)
            let onLeave: () -> Void
            var body: some View {
                HGSSLoungeView(walker: $walker, playerSheet: "lounge-actor-hero", playerName: "골드", healProgress: { 1 },
                               onHeal: { .healed }, money: { 0 }, onVend: { _ in .notSaved }, onUse: { _ in Issue.record("no service") }, onLeave: onLeave)
            }
        }
        let box = Box()
        let view = Host(onLeave: { box.left += 1 })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        // Awaiting, not RunLoop.run: the frame task's sleeps resume on the main actor only once the test yields it.
        try await Task.sleep(for: .milliseconds(200))
        let down = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125))
        #expect(GameKeyboardRouter.shared.route(down, in: window))
        try await Task.sleep(for: .milliseconds(500))
        #expect(box.left == 1)
    }

    /// The exchange clerks by keyboard: each greets, then Enter opens its counter's exchange.
    @Test func theExchangeClerksTalkThenOpenTheirCounter() throws {
        for counter in BattlePointCounter.allCases {
            let spot = try #require(LoungeSpot.all.first { $0.service == .exchange(counter) })
            final class Box { var walker: LoungeWalker; var used: [LoungeService] = []; init(_ w: LoungeWalker) { walker = w } }
            let box = Box(LoungeWalker(place: .init(floor: spot.floor, tile: spot.stand, facing: spot.facing)))
            let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
                playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, money: { 0 }, onVend: { _ in .notSaved }, onUse: { box.used.append($0) }, onLeave: {})
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
            defer { window.close() }
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            for _ in 0...1 { // Talk, then Enter past the greeting.
                #expect(GameKeyboardRouter.shared.route(enter, in: window))
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
            #expect(box.used == [.exchange(counter)])
            #expect(box.walker.place.tile == spot.stand)
        }
    }

    /// The camera centres the player's feet (the middle of their tile) on the 256×192 frame, so the tile under the
    /// screen centre spans 8 px either side horizontally and about 6 px (8·sin 50°) vertically.
    @Test func aClickMapsToTheTileDrawnUnderIt() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 42, z: 15), facing: .down))
        walker.guides = [] // Floor tiles only; a guest's card would take the click (41, 17) draws over.
        for point in [CGPoint(x: 121, y: 91), CGPoint(x: 135, y: 101), CGPoint(x: 128, y: 96)] {
            #expect(renderer.tile(at: point, walker: walker) == LoungeTile(x: 42, z: 15), "\(point)")
        }
        #expect(renderer.tile(at: CGPoint(x: 138, y: 96), walker: walker) == LoungeTile(x: 43, z: 15))
        #expect(renderer.tile(at: CGPoint(x: 118, y: 96), walker: walker) == LoungeTile(x: 41, z: 15))
        #expect(renderer.tile(at: CGPoint(x: 128, y: 105), walker: walker) == LoungeTile(x: 42, z: 16))
    }

    /// The original draws every field sprite 6 units south of its tile centre (ov5_021EDEB4 in Platinum, the same
    /// add after ov01_021F93AC in HGSS), while the camera keeps following the tile centre. Under the type 4 camera
    /// that puts the feet 6·sin 49.9° ≈ 4.6 px below the screen centre, and the nurse's feet below the counter's
    /// back edge, as in the original Center capture.
    @Test func spritesStandSixUnitsSouthOfTheirTileLikeTheOriginal() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let tile = LoungeTile(x: 39, z: 13)
        let up = try pixels(try #require(renderer.render(.init(place: .init(floor: .first, tile: tile, facing: .up)),
                                                          sheet: "lounge-actor-hero")))
        let down = try pixels(try #require(renderer.render(.init(place: .init(floor: .first, tile: tile, facing: .down)),
                                                            sheet: "lounge-actor-hero")))
        // Only the player's sprite changes between the two facings; its shoes match, so the last changed row sits
        // about 5 rows above the feet (91 with the feet on the tile centre).
        func changed(_ y: Int) -> Bool {
            (96..<160).contains { (x: Int) -> Bool in
                let i = (y * 256 + x) * 4
                return up[i] != down[i] || up[i + 1] != down[i + 1] || up[i + 2] != down[i + 2]
            }
        }
        let lowest = (0..<192).last(where: changed)
        #expect(lowest.map { $0 >= 95 } == true, "lowest sprite row \(String(describing: lowest))")
        // The nurse's card moves with her: the gap above her drawn head (y 42) no longer talks to her.
        let walker = LoungeWalker(place: .init(floor: .first, tile: tile, facing: .up))
        #expect(renderer.tile(at: CGPoint(x: 128, y: 42), walker: walker) != LoungeTile(x: 39, z: 11))
    }

    /// The Battle Tower lobby's three receptionists (D31R0201: BFSW1 (11, 5), BFSM (15, 5), WIFISF (19, 5), the room
    /// at global (0, 2)) stand behind their counters facing down; each is talked to from the tile below the counter,
    /// facing up, and a click from the entrance walks there and talks once.
    @Test(arguments: [(FrontierReception.multi, 11, "lounge-actor-frontier-female"),
                      (.singleDouble, 15, "lounge-actor-frontier-male"), (.wifi, 19, "lounge-actor-wifi-reception")])
    func theFrontierReceptionistsStandBehindTheLobbyCounters(_ reception: FrontierReception, _ x: Int, _ sheet: String) throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let layout = renderer.layout
        let spots = LoungeSpot.all.filter { $0.service == .reception(reception) }
        let spot = try #require(spots.first)
        #expect(spots.count == 1)
        #expect((spot.floor, spot.target, spot.stand, spot.facing) == (.first, LoungeTile(x: x, z: 7), LoungeTile(x: x, z: 8), .up))
        #expect(spot.sheet == sheet && spot.staffFacing == .down)
        // One card on the counter tile.
        #expect(LoungeSpot.all.filter { $0.floor == .first && $0.target == spot.target && $0.sheet != nil }.count == 1)
        var walker = LoungeWalker(place: .entrance)
        walker.guides = [] // A wandering guest may cross the route; the route itself is what this checks.
        #expect(walker.walk(to: spot.target, layout: layout) == nil)
        #expect(settle(&walker, layout) == [.use(spot)])
        #expect(walker.place == LoungePlace(floor: .first, tile: spot.stand, facing: .up))
        #expect(walker.facingSpot == spot)
        // A card stands on the counter: a click on the sprite's head, above the counter tile (over the wall), hits it.
        #expect(renderer.tile(at: CGPoint(x: 128, y: 64), walker: walker) == spot.target)
    }

    /// Talking to a receptionist by keyboard: the greeting pages only, no service, then the field has the keys again.
    @Test(arguments: FrontierReception.allCases)
    func aFrontierReceptionistTalksThenReturnsControl(_ reception: FrontierReception) throws {
        let spot = try #require(LoungeSpot.all.first { $0.service == .reception(reception) })
        #expect(reception.pages.count == 3)
        var walker = LoungeWalker(place: .init(floor: spot.floor, tile: spot.stand, facing: spot.facing))
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        let view = HGSSLoungeView(walker: Binding(get: { walker }, set: { walker = $0 }),
            playerSheet: "lounge-actor-hero", playerName: "골드", healProgress: { 1 },
            onHeal: { Issue.record("Unexpected heal"); return .notReady },
            money: { 0 }, onVend: { _ in .notSaved }, onUse: { _ in Issue.record("Unexpected service") }, onLeave: { Issue.record("Unexpected exit") })
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: HGSS.Metrics.canvas),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try press(36)
        try press(53) // Leave early, then start the same conversation again.
        try press(36)
        // Every page for review; the arrows stay with the talk.
        for page in reception.pages.indices {
            let content = try #require(window.contentView)
            content.layoutSubtreeIfNeeded()
            let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("lounge-reception-\(reception)-\(page + 1).png"))
            try press(123)
            #expect(walker.place.tile == spot.stand && walker.place.facing == spot.facing)
            try press(36)
        }
        try press(123)
        #expect(walker.place.facing == .left)
    }
}
