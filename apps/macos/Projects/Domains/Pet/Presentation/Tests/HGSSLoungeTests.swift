import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class LoungeResources: NSObject {}

/// The Lounge field (docs/specs/2026-11-30-lounge-v1.md, one room since docs/specs/2026-12-01-lounge-one-room.md):
/// walking, boundaries, counters and the camera.
@MainActor
struct HGSSLoungeTests {
    private let bundle = Bundle(for: LoungeResources.self)

    private func layout() throws -> LoungeLayout { try #require(LoungeLayout.load(bundle: bundle)) }
    /// One tile in from the doormat (the entrance), facing the heal counter.
    private let inside = LoungePlace(floor: .first, tile: .init(x: 15, z: 10), facing: .up)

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
        #expect(walker.place.tile == LoungeTile(x: 16, z: 10))
        for frame in 1..<16 {
            _ = walker.advance(layout: layout)
            #expect(abs(walker.position.x - (15 + Float(frame) / 16)) < 0.0001)
        }
        _ = walker.advance(layout: layout)
        #expect(!walker.isWalking && walker.position.x == 16)
    }

    @Test func wallsDoorsAndTheOutsideStayClosed() throws {
        let layout = try layout()
        // Past the doormat, the black outside, the counter gates and the room behind the link counters. The mat itself
        // is stood on and left by pressing down (`aDoormatFadesOutWithoutAStepAndLeavesTheLounge`).
        for tile in [LoungeTile(x: 15, z: 12), .init(x: 0, z: 0), .init(x: 19, z: 8), .init(x: 8, z: 5), .init(x: 12, z: 5),
                     .init(x: 8, z: 3), .init(x: 12, z: 3)] {
            #expect(!layout.isFloor(.first, tile))
            #expect(LoungeWalker.route(from: LoungePlace.entrance.tile, to: tile, floor: .first, layout: layout) == nil)
        }
        #expect(layout.isMat(.first, LoungePlace.entrance.tile))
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
        // Three visits bring every guide once, each with its own sheet.
        #expect(Set((0..<3).flatMap { LoungeWanderer.visitors(round: $0).map(\.guide) }) == Set(LoungeGuide.guests))
        #expect(Set(LoungeGuide.allCases.map(\.sheet)).count == LoungeGuide.allCases.count)
        for round in 0..<3 {
            let guests = LoungeWanderer.visitors(round: round)
            for home in guests {
                var walker = LoungeWalker(place: .entrance, guides: guests)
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
                    var neighbor = LoungeWalker(place: .init(floor: home.floor, tile: adjacent, facing: side.opposite), guides: guests)
                    neighbor.press(side.opposite, layout: layout)
                    #expect(neighbor.place.tile == adjacent && neighbor.facingSpot?.service == .guide(home.guide))
                }
                #expect(!home.guide.pages.isEmpty)
            }
        }
    }

    /// HGSS type-3 walkers (MV_RND): a wait of 16, 32, 48 or 64 frames, a turn, then an 8-frame step unless it would
    /// leave the start tile's range of 1 or enter a taken tile. Those are the field's 30 Hz frames; the Lounge ticks at
    /// 60 Hz, so each count doubles (the guides moved twice as often and fast before, user report 2026-11-30).
    @Test func guidesWanderWithinOneTileOfTheirStartLikeHGSS() throws {
        let layout = try layout()
        // Parked inside a guest's range, so that guest has to keep off the player's tile.
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 9, z: 8), facing: .up), seed: 7)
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
        // Every guest but the seated one (spec D13) walks about.
        #expect(moved == Set(walker.guides.filter { $0.home != LoungeWanderer.seat }.map(\.guide)))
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
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 12, z: 7), facing: .left))
        walker.guides = []
        #expect(pictures(&walker, .left) == [0, 1])
        #expect(pictures(&walker, .left) == [2, 3])
        #expect(pictures(&walker, .left) == [0, 1])
        #expect(pictures(&walker, .down) == [0, 1])
        // The guides walk the same way.
        var lounge = LoungeWalker(place: .init(floor: .first, tile: .init(x: 9, z: 8), facing: .up), seed: 7)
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
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 3, z: 9), facing: .right))
        let guest = try #require(walker.guides.firstIndex { $0.guide == .centerStroll })
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        walker.guides[guest].tile = .init(x: 6, z: 8)
        _ = walker.walk(to: .init(x: 8, z: 9), layout: layout)
        _ = walker.advance(layout: layout)
        walker.guides[guest].tile = .init(x: 6, z: 9) // Now on the planned row.
        _ = settle(&walker, layout)
        #expect(walker.place.tile == LoungeTile(x: 8, z: 9))
    }

    @Test func aGuideTurnsToThePlayerWhoTalksToIt() throws {
        let home = try #require(LoungeWanderer.visitors(round: 0).first { $0.guide == .martSleep })
        var walker = LoungeWalker(place: .init(floor: home.floor, tile: home.home.moved(.left), facing: .right))
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        let spot = try #require(walker.facingSpot)
        walker.turnGuide(toward: spot)
        #expect(walker.guides.first { $0.guide == .martSleep }?.facing == .left)
    }

    /// The link room's floor is one flat BDHC plate: the emblem in the plaza is a decal on it, so walking over it does
    /// not lift the player.
    @Test func theFloorIsFlatAcrossTheEmblem() throws {
        let layout = try layout()
        let rows = try #require(layout.floors["1F"]?.rows)
        for z in rows.indices {
            for x in 0..<rows[z].count where layout.isFloor(.first, .init(x: x, z: z)) {
                #expect(layout.height(.first, .init(x: x, z: z)) == 0, "(\(x), \(z))")
            }
        }
    }

    /// Down on the doormat, whichever way the player faced: no step, the 6-frame fade to black with input held
    /// (sub_02056004), then `.left` and the field stays black.
    @Test(arguments: [LoungePlace.entrance, .init(floor: .first, tile: .init(x: 15, z: 11), facing: .left)])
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
        var walker = LoungeWalker.entry(round: 0)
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
        let doorway = LoungeTile(x: 15, z: 12)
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

    /// The two BP clerks stand behind the Frontier counter on the left wall, facing the plaza; the player talks across
    /// the counter facing left. Clicking the TM clerk from the entrance walks across the plaza and talks once.
    @Test func theBPClerksStandAcrossTheFrontierCounter() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let layout = renderer.layout
        for (counter, z) in [(BattlePointCounter.items, 6), (.technicalMachines, 8)] {
            let spot = try #require(LoungeSpot.all.first { $0.service == .exchange(counter) })
            #expect((spot.target, spot.stand, spot.facing) == (LoungeTile(x: 1, z: z), LoungeTile(x: 3, z: z), .left))
            #expect(!layout.isFloor(.first, LoungeTile(x: 2, z: z))) // The counter between them.
        }
        var walker = LoungeWalker(place: .entrance)
        walker.guides = [] // A wandering guest may cross the route; the route itself is what this checks.
        let clerk = try #require(LoungeSpot.all.first { $0.service == .exchange(.technicalMachines) })
        #expect(walker.walk(to: clerk.target, layout: layout) == nil)
        #expect(settle(&walker, layout) == [.use(clerk)])
        #expect(walker.place == LoungePlace(floor: .first, tile: clerk.stand, facing: .left))
        // The frames for review: each clerk from its stand.
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for spot in LoungeSpot.all where spot.sheet == "lounge-actor-bp-clerk" {
            let image = try #require(renderer.render(LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: .left)),
                                                     sheet: "lounge-actor-hero"))
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent("lounge-bp-clerk-\(spot.target.z).png"))
        }
    }

    /// The heal's wait shows on the heal machine's wall screen, not as a widget or on the tray
    /// (docs/specs/2026-12-03-lounge-heal-machine-charge.md): pc_moni's dim, middle and brightest pictures for under
    /// half, at least half and ready. The tray stays empty as in the original.
    @Test func theHealMachineScreenBrightensWithTheCharge() throws {
        #expect([0, 0.49, 0.5, 0.99, 1, 1.5].map(LoungeHealing.idleMonitorPicture) == [1, 1, 2, 2, 3, 3])
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let nurse = try #require(LoungeSpot.all.first { $0.service == .heal })
        var walker = LoungeWalker(place: .init(floor: .first, tile: nurse.stand, facing: nurse.facing))
        walker.guides = []
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var frames: [[UInt8]] = []
        for (name, charge) in [("0", 0.0), ("50", 0.5), ("ready", 1.0)] {
            let image = try #require(renderer.render(walker, sheet: "lounge-actor-hero", healCharge: charge))
            frames.append(try pixels(image))
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent("lounge-heal-machine-\(name).png"))
        }
        #expect(Set(frames).count == 3)
        // Only the screen changes: the charge never puts balls on the tray, so half and ready change the same pixels.
        func changed(_ a: [UInt8], _ b: [UInt8]) -> Set<Int> { Set(a.indices.filter { a[$0] != b[$0] }.map { $0 / 4 }) }
        #expect(!changed(frames[0], frames[2]).isEmpty && changed(frames[0], frames[2]) == changed(frames[0], frames[1]))
        // A running heal shows its own balls and screen, whatever the charge was.
        walker.startHealing(balls: 2)
        #expect(try pixels(try #require(renderer.render(walker, sheet: "lounge-actor-hero", healCharge: 1)))
            == pixels(try #require(renderer.render(walker, sheet: "lounge-actor-hero", healCharge: 0))))
    }

    /// The PC's screen shares pc_moni with the heal machine's but not its charge: it stays off until the player turns
    /// the PC on (docs/specs/2026-12-03-lounge-heal-machine-charge.md).
    @Test func thePCScreenLightsOnlyWhenTurnedOn() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let pc = try #require(LoungeSpot.all.first { $0.service == .pc })
        var walker = LoungeWalker(place: .init(floor: .first, tile: pc.stand, facing: pc.facing))
        walker.guides = []
        func frame(_ charge: Double, _ on: Bool) throws -> NSImage {
            try #require(renderer.render(walker, sheet: "lounge-actor-hero", healCharge: charge, pcOn: on))
        }
        let off = try pixels(try frame(0, false)), on = try pixels(try frame(0, true))
        let screen = off.indices.filter { off[$0] != on[$0] }
        #expect(!screen.isEmpty)
        let ready = try pixels(try frame(1, false))
        #expect(screen.allSatisfy { ready[$0] == off[$0] })
    }

    /// Pixels of the player's sprite that show at this place: the frames facing up and down differ only there.
    private func visiblePlayerPixels(_ renderer: HGSSLoungeRenderer, at place: LoungePlace) throws -> Int {
        var up = LoungeWalker(place: .init(floor: place.floor, tile: place.tile, facing: .up)), down = up
        up.guides = []; down.guides = []
        down.place.facing = .down
        let a = try pixels(try #require(renderer.render(up, sheet: "lounge-actor-hero")))
        let b = try pixels(try #require(renderer.render(down, sheet: "lounge-actor-hero")))
        // One RGB comparison per pixel; the chained `||` over six subscripts timed out the type checker on CI.
        let differs: (Int) -> Bool = { i in a[i..<i + 3] != b[i..<i + 3] }
        return stride(from: 0, to: a.count, by: 4).filter(differs).count
    }

    /// No floor tile hides the player completely behind a counter, prop or wall.
    @Test func noFloorTileHidesThePlayer() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let rows = try #require(renderer.layout.floors["1F"]?.rows)
        for z in rows.indices {
            for x in 0..<rows[z].count where renderer.layout.isFloor(.first, .init(x: x, z: z)) {
                let place = LoungePlace(floor: .first, tile: .init(x: x, z: z), facing: .up)
                #expect(try visiblePlayerPixels(renderer, at: place) > 0, "(\(x), \(z))")
            }
        }
    }

    /// Running shoes: with the run key held a step takes 8 frames at 60 Hz (HGSS dash, MapObjectMovementCmd088…091:
    /// 4 frames at 30 Hz) and draws the sheet's running rows 4…7; standing, the walking rows return. Walking stays 16.
    @Test func theRunKeyDashesATileInEightFramesOnTheRunningRows() throws {
        let layout = try layout()
        func step(running: Bool) -> (frames: Int, rows: Set<Int>, walker: LoungeWalker) {
            var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 12, z: 9), facing: .up))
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
        #expect(run.walker.place.tile == LoungeTile(x: 11, z: 9))
        #expect(run.walker.frameRow == LoungeFacing.left.rawValue && run.walker.frameColumn == 0)
        #expect(walk.frames == LoungeWalker.framesPerStep && walk.rows == [LoungeFacing.left.rawValue])

        // Held: the next step reads the run key when it starts.
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 12, z: 9), facing: .up))
        walker.guides = []
        walker.press(.left, layout: layout)
        for _ in 0..<LoungeWalker.framesPerStep { _ = walker.advance(layout: layout, held: { $0 == .left }, running: { true }) }
        #expect(walker.place.tile == LoungeTile(x: 10, z: 9) && walker.frameRow == LoungeFacing.left.rawValue + 4)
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
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 16, z: 7), facing: .left))
        walker.guides = []
        #expect(columns(&walker, steps: 5, facing: .left, running: true) == [[0], [1], [2], [3], [0]])
        // Stopped after the fifth (cycle at frame 20, rounded to 16): the next dash starts on the first picture again.
        #expect(walker.frameColumn == 0 && walker.frameRow == LoungeFacing.left.rawValue)
        #expect(columns(&walker, steps: 2, facing: .left, running: true) == [[0], [1]])
        // A turn restarts the cycle.
        #expect(columns(&walker, steps: 1, facing: .down, running: true) == [[0]])
        // A walk step moves the cycle 8 frames: the dash after it shows the third picture.
        var walked = LoungeWalker(place: .init(floor: .first, tile: .init(x: 16, z: 7), facing: .left))
        walked.guides = []
        #expect(columns(&walked, steps: 1, facing: .left, running: false) == [[1, 0]])
        #expect(columns(&walked, steps: 1, facing: .left, running: true) == [[2]])
    }

    /// Shift held with an arrow still moves: Shift is a run key.
    @Test func shiftWithAnArrowDecodesToTheArrow() {
        #expect(GameKey.decode(code: 123, modifiers: .shift) == .left)
        #expect(GameKey.decode(code: 126, modifiers: [.shift, .numericPad, .function]) == .up)
    }

    @Test func clickingStaffWalksAroundTheCounterAndUsesItOnce() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: .entrance)
        walker.guides = []
        // The Mart clerk stands behind the counter on the right wall; the player talks across it facing right.
        let clerk = try #require(LoungeSpot.all.first { $0.service == .shop })
        #expect(walker.walk(to: clerk.target, layout: layout) == nil)
        #expect(settle(&walker, layout) == [.use(clerk)])
        #expect(walker.place == LoungePlace(floor: .first, tile: clerk.stand, facing: .right))
        #expect(walker.facingSpot == clerk)
        // Clicking it again from its stand tile uses it at once.
        #expect(walker.walk(to: clerk.target, layout: layout) == .use(clerk))
    }

    @Test func anArrowMidRouteFinishesTheStepThenTakesOver() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: inside)
        walker.guides = []
        _ = walker.walk(to: .init(x: 15, z: 6), layout: layout) // Four steps north.
        for _ in 0..<8 { _ = walker.advance(layout: layout) }
        walker.press(.right, layout: layout)
        #expect(walker.place.tile == LoungeTile(x: 15, z: 9)) // The step under way keeps going.
        _ = settle(&walker, layout)
        #expect(walker.place.tile == LoungeTile(x: 16, z: 9))
    }

    @Test func everyStaffStandTileIsReachableAndFacesItsTarget() throws {
        let layout = try layout()
        for spot in LoungeSpot.all {
            #expect(LoungeWalker.route(from: LoungePlace.entrance.tile, to: spot.stand, floor: spot.floor, layout: layout) != nil)
            #expect(!layout.isFloor(spot.floor, spot.target))
        }
    }

    /// Camera tracking, from consecutive rendered frames rather than stills: walking east along the counter row, the
    /// room must slide exactly one DS pixel left every frame (16 px per 16-frame step). The frames are written to the
    /// audit folder as a sequence.
    @Test(arguments: [("counters", LoungeTile(x: 3, z: 6), 16)])
    func theCameraFollowsEveryFrame(_ name: String, _ start: LoungeTile, _ endX: Int) throws {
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
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 9, z: 8), facing: .down))
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = try #require(renderer.render(walker, sheet: "lounge-actor-hero"))
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try #require(rep.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("lounge-shadow-day.png"))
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
        let guests = LoungeWalker.entry(round: (LoungeGuide.guests.firstIndex(of: guide) ?? 0) / LoungeWanderer.homes.count).guides
        let home = try #require(guests.first { $0.guide == guide })
        let spot = LoungeSpot(floor: home.floor, target: home.home, stand: home.home.moved(.down), facing: .up,
                              service: .guide(guide), sheet: home.sheet, staffFacing: .down)
        var walker = LoungeWalker(place: .init(floor: spot.floor, tile: spot.stand, facing: spot.facing), guides: guests)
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

    /// 2026-12-23 user request: the nurse says how far the charge is, each stage from its own share on, in two lines of
    /// the message box in both languages.
    @Test func theNurseSaysHowFarTheChargeIs() throws {
        for language in [AppLanguage.korean, .english] {
            try L10n.with(language) {
                let lines = [0, 0.19, 0.2, 0.49, 0.5, 0.79, 0.8, 0.99].map(LoungeHealing.chargeLine)
                #expect(lines[0] == lines[1] && lines[2] == lines[3] && lines[4] == lines[5] && lines[6] == lines[7])
                #expect(Set(lines).count == 4)
                for (index, line) in Set(lines).sorted().enumerated() {
                    let image = try #require(ImageRenderer(content: HGSSDialogueWindow(text: line, showsContinue: true)).nsImage)
                    let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
                    var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                    while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
                    let directory = AuditOutput.directory(root: root)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try rep.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("lounge-nurse-charge-\(language)-\(index).png"))
                }
            }
        }
    }

    /// The nurse by keyboard: every Enter moves the talk one page, arrows during it do not walk, NO heals nothing,
    /// YES plays the heal and heals exactly once, and after the talk the arrows walk again.
    @Test func theNurseTalkOwnsTheKeysAndHealsOncePerYes() async throws {
        final class Box { var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 15, z: 6), facing: .up)) }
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
        let stand = LoungeTile(x: 15, z: 6)
        // Greeting, then the question; ↓ moves the cursor to NO, not the player.
        try press(enter); try press(down); try press(enter); try press(down)
        #expect(box.walker.place.tile == stand && !box.walker.isWalking)
        try press(enter) // NO → "또 오십시오!"
        try press(enter) // Close.
        #expect(heals == 0)
        try press(enter); try press(enter)
        let yes = Date()
        try press(enter) // Greeting, question, YES.
        // The heal plays first (spec 2026-12-01-lounge-center-heal-animation): keys do nothing until the machine stops.
        #expect(heals == 0 && box.walker.healing != nil)
        try press(down); try press(53)
        #expect(box.walker.place.tile == stand && box.walker.healing != nil)
        // Awaiting, not RunLoop.run: the frame task's sleeps resume on the main actor only once the test yields it.
        func wait(until done: () -> Bool) async throws {
            let end = Date().addingTimeInterval(8)
            while !done(), Date() < end { try await Task.sleep(for: .milliseconds(50)) }
        }
        try await wait { heals == 1 }
        // One ball: PlayerGive 21, one ball 14 and the machine 73 frames at 30 Hz.
        #expect(Date().timeIntervalSince(yes) >= Double(21 + 14 + 73) / 30 - 0.1, "\(Date().timeIntervalSince(yes))")
        #expect(heals == 1 && box.walker.healing?.stage == .result)
        try press(enter) // The result line: the player takes the balls back and the nurse bows.
        try await wait { box.walker.healing == nil }
        #expect(box.walker.healing == nil)
        try press(enter) // Close "또 오십시오!".
        #expect(heals == 1 && box.walker.place.tile == stand)
        try press(down) // The field has the keys again.
        #expect(box.walker.place.tile == LoungeTile(x: 15, z: 7))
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

    /// Space talks as Enter does (docs/specs/2026-12-01-lounge-interactions-and-news.md): the PC opens the PC after
    /// its line, and the TV holds the keys with its news.
    @Test func spaceTalksToThePCAndTV() throws {
        // The PC stands beside the heal counter's end (spec D16); the TV's two tiles stand against the top-left corner's
        // back wall (spec D9), both used from the right one's front, as the boy watching it stands before the left one.
        for (service, target, stand) in [(LoungeService.pc, LoungeTile(x: 17, z: 5), LoungeTile(x: 17, z: 6)),
                                         (.tv, .init(x: 2, z: 3), .init(x: 3, z: 4)), (.tv, .init(x: 3, z: 3), .init(x: 3, z: 4))] {
            let spot = try #require(LoungeSpot.all.first { $0.floor == .first && $0.target == target })
            #expect(spot.service == service && spot.stand == stand && spot.facing == .up)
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
            func press(_ code: UInt16) throws {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: code == 49 ? " " : "", charactersIgnoringModifiers: code == 49 ? " " : "",
                    isARepeat: false, keyCode: code))
                #expect(GameKeyboardRouter.shared.route(event, in: window))
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
            try press(49) // Talk.
            try press(125) // The open dialogue keeps ↓ from the field.
            #expect(box.walker.place.tile == spot.stand)
            if service == .pc {
                try press(49)
                #expect(box.used == [.pc])
            } else {
                #expect(box.used.isEmpty)
            }
        }
    }

    /// Each page of the newest TV news in the field window, for review in Korean and English before each release.
    @Test func theTVNewsRendersForReview() throws {
        let pages = try #require(AppVersionNotice.news(upTo: "999"))
        // The game font, so the review sees the real line width.
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = bundle.url(forResource: name, withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (index, page) in pages.enumerated() {
            let image = try #require(ImageRenderer(content: HGSSDialogueWindow(text: page, showsContinue: index < pages.count - 1)).nsImage)
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("lounge-tv-news-\(index + 1).png"))
        }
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
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 10, z: 8), facing: .down))
        walker.guides = [] // Floor tiles only; a guest's card would take the click.
        for point in [CGPoint(x: 121, y: 91), CGPoint(x: 135, y: 101), CGPoint(x: 128, y: 96)] {
            #expect(renderer.tile(at: point, walker: walker) == LoungeTile(x: 10, z: 8), "\(point)")
        }
        #expect(renderer.tile(at: CGPoint(x: 138, y: 96), walker: walker) == LoungeTile(x: 11, z: 8))
        #expect(renderer.tile(at: CGPoint(x: 118, y: 96), walker: walker) == LoungeTile(x: 9, z: 8))
        #expect(renderer.tile(at: CGPoint(x: 128, y: 105), walker: walker) == LoungeTile(x: 10, z: 9))
    }

    /// Report 2026-12-13: a click on the TV talked to the boy standing before it, as his card took his whole 32×32 cell
    /// and covered most of the screen. A card takes the clicks on its drawn pixels only.
    @Test func aClickOnTheTVBehindTheWatcherReachesTheTV() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 4, z: 6), facing: .up))
        walker.guides = LoungeWanderer.residents
        let tv: Set<LoungeTile> = [.init(x: 2, z: 3), .init(x: 3, z: 3)]
        // The middle of the TV's screen, above the boy's head (x 94…114, y 45…57 of this frame).
        for point in [CGPoint(x: 104, y: 49), CGPoint(x: 98, y: 50)] {
            #expect(renderer.tile(at: point, walker: walker).map(tv.contains) == true, "\(point)")
        }
        // His drawn head still talks to him.
        #expect(renderer.tile(at: CGPoint(x: 94, y: 61), walker: walker) == LoungeTile(x: 2, z: 4))
    }

    /// The original draws every field sprite 6 units south of its tile centre (ov5_021EDEB4 in Platinum, the same
    /// add after ov01_021F93AC in HGSS), while the camera keeps following the tile centre. Under the type 4 camera
    /// that puts the feet 6·sin 49.9° ≈ 4.6 px below the screen centre, and the nurse's feet below the counter's
    /// back edge, as in the original Center capture.
    @Test func spritesStandSixUnitsSouthOfTheirTileLikeTheOriginal() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let tile = LoungeTile(x: 15, z: 6)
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
        #expect(renderer.tile(at: CGPoint(x: 128, y: 42), walker: walker) != LoungeTile(x: 15, z: 4))
    }
}
