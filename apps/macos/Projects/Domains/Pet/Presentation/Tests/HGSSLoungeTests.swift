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
            for (x, cell) in row.enumerated() where cell == "." {
                #expect(LoungeWalker.route(from: LoungePlace.entrance.tile, to: .init(x: x, z: z), floor: .first, layout: layout) != nil)
            }
        }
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

    @Test func clickingStaffWalksAroundTheCounterAndUsesItOnce() throws {
        let layout = try layout()
        var walker = LoungeWalker(place: .entrance)
        let clerk = try #require(LoungeSpot.all.first { $0.service == .shop })
        #expect(walker.walk(to: clerk.target, layout: layout) == nil)
        #expect(settle(&walker, layout) == [.use(clerk)])
        #expect(walker.place == LoungePlace(floor: .first, tile: clerk.stand, facing: .left))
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

    /// The nurse by keyboard: every Enter moves the talk one page, arrows during it do not walk, NO heals nothing,
    /// YES heals exactly once, and after the talk the arrows walk again.
    @Test func theNurseTalkOwnsTheKeysAndHealsOncePerYes() throws {
        final class Box { var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 39, z: 13), facing: .up)) }
        let box = Box()
        var heals = 0
        let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
            playerName: "골드", healProgress: { 1 }, onHeal: { heals += 1; return .healed }, onUse: { _ in Issue.record("no service") },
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
                               onHeal: { .healed }, onUse: { _ in Issue.record("no service") }, onLeave: onLeave)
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
                playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, onUse: { box.used.append($0) }, onLeave: {})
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
        let walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 42, z: 15), facing: .down))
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
}
