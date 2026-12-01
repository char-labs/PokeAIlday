import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

private final class EscortResources: NSObject {}

/// The link counters' escort (docs/specs/2026-12-01-lounge-one-room.md, HGSS scr_seq_0004 _0ABA…_0C04 and _0222):
/// a sidestep, the counter gate, two steps, the back door, then the screen; coming back walks out the same way.
@MainActor
struct LoungeEscortTests {
    private func spot(_ service: LoungeService) throws -> LoungeSpot { try #require(LoungeSpot.all.first { $0.service == service }) }

    /// A walker at the counter's stand with no guests, the escort started.
    private func escorted(_ service: LoungeService) throws -> LoungeWalker {
        let spot = try spot(service)
        var walker = LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: spot.facing), guides: [])
        walker.startEscort(spot)
        return walker
    }

    /// Frames until the walker reports an event (nil after `limit`).
    private func frames(_ walker: inout LoungeWalker, layout: LoungeLayout, limit: Int = 1_000) -> (Int, LoungeWalker.Event)? {
        for frame in 1...limit {
            if let event = walker.advance(layout: layout) { return (frame, event) }
        }
        return nil
    }

    private let layout = LoungeLayout(floors: [:])

    @Test func enteringTakesTheOriginalStepsAndOpensTheScreenOnce() throws {
        var walker = try escorted(.battle)
        let step = LoungeWalker.framesPerStep, door = LoungeEscort.doorFrames, fade = LoungeWalker.fadeOut.count
        // Sidestep, turn on the spot, gate, two steps, gate, a step, door, a step in, door, fade.
        let expected = step + step + door + 2 * step + door + step + door + step + door + fade
        let (frame, event) = try #require(frames(&walker, layout: layout))
        #expect(frame == expected)
        #expect(event == .enteredLink(.battle))
        #expect(walker.place.tile == LoungeTile(x: 12, z: 2) && !walker.isPlayerVisible && walker.darkness == 1)
        // Nothing more happens until the screen closes.
        #expect(frames(&walker, layout: layout, limit: 200) == nil)
        #expect(walker.escort?.stage == .inside)
    }

    @Test func theTradeCounterUsesItsOwnColumn() throws {
        var walker = try escorted(.trade)
        let (_, event) = try #require(frames(&walker, layout: layout))
        #expect(event == .enteredLink(.trade) && walker.place.tile == LoungeTile(x: 8, z: 2))
        #expect(walker.escort?.column == 8)
    }

    @Test func theGateTurnsTenDegreesAFrameAndTheDoorSlides() throws {
        var walker = try escorted(.battle)
        func run(until stage: LoungeEscort.Stage) {
            for _ in 0..<1_000 where walker.escort?.stage != stage { _ = walker.advance(layout: layout) }
        }
        run(until: .gateOpening)
        #expect(walker.gateAngle == 0)
        for _ in 0..<4 { _ = walker.advance(layout: layout) }
        #expect(walker.gateAngle == 40)
        for _ in 0..<5 { _ = walker.advance(layout: layout) }
        #expect(walker.gateAngle == 90)
        run(until: .gateClosing)
        #expect(walker.gateAngle == 90)
        for _ in 0..<9 { _ = walker.advance(layout: layout) }
        #expect(walker.gateAngle == 0)
        run(until: .doorOpening)
        for _ in 0..<4 { _ = walker.advance(layout: layout) }
        #expect(walker.doorFrame == 4 && walker.gateAngle == 0)
    }

    @Test func inputDuringTheEscortIsIgnored() throws {
        var walker = try escorted(.trade)
        for _ in 0..<40 { _ = walker.advance(layout: layout) }
        let before = walker
        walker.press(.left, layout: layout)
        #expect(walker.walk(to: .init(x: 3, z: 9), layout: layout) == nil)
        #expect(walker == before && walker.isWarping)
    }

    @Test func comingOutWalksBackThroughBothDoors() throws {
        var walker = try escorted(.battle)
        _ = frames(&walker, layout: layout)
        walker.comeOut()
        #expect(walker.place.tile == LoungeTile(x: 12, z: 2) && walker.place.facing == .down)
        var gateOpened = false, doorOpened = false
        for _ in 0..<1_000 where walker.escort != nil {
            _ = walker.advance(layout: layout)
            gateOpened = gateOpened || walker.gateAngle == 90
            doorOpened = doorOpened || walker.doorFrame == LoungeEscort.doorFrames - 1
        }
        #expect(gateOpened && doorOpened)
        #expect(walker.escort == nil && walker.place == LoungePlace(floor: .first, tile: .init(x: 12, z: 6), facing: .down))
        #expect(walker.isPlayerVisible && walker.darkness == 0 && !walker.isWarping)
        #expect(walker.gateAngle == 0 && walker.doorFrame == 0)
    }

    @Test func comingOutWithoutGoingInDoesNothing() {
        var walker = LoungeWalker(place: .entrance, guides: [])
        walker.comeOut()
        #expect(walker == LoungeWalker(place: .entrance, guides: []))
    }

    /// From the field: the receptionist names the room (one page, as msg_0046_00000), asks "방에 들어가시겠습니까?"
    /// (msg_0046_00071), YES gives "이쪽으로 들어오세요." and Enter walks in; only once the fade ends does the battle
    /// screen open, once.
    @Test func talkingToTheReceptionistWalksInThenOpensTheScreen() async throws {
        final class Box { var walker: LoungeWalker; var used: [LoungeService] = []; init(_ w: LoungeWalker) { walker = w } }
        let spot = try spot(.battle)
        let box = Box(LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: spot.facing), guides: []))
        let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
            playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, money: { 0 }, onVend: { _ in .notSaved },
            onUse: { box.used.append($0) }, onLeave: {})
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: HGSS.Metrics.canvas), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, Bundle(for: EscortResources.self)))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        for index in 0...3 {
            #expect(box.walker.escort == nil, "Enter \(index)")
            let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(enter, in: window))
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(box.walker.escort != nil && box.used.isEmpty)
        // 158 frames at 60 Hz.
        for _ in 0..<60 where box.used.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(box.used == [.battle])
        #expect(box.walker.escort?.stage == .inside)
    }

    /// NO at the question gets "또 이용해 주십시오." (msg_0046_00029) and the player stays on the field.
    @Test(arguments: [true, false])
    func answeringNoStaysOutside(trade: Bool) async throws {
        final class Box { var walker: LoungeWalker; var used: [LoungeService] = []; init(_ w: LoungeWalker) { walker = w } }
        let spot = try spot(trade ? .trade : .battle)
        let box = Box(LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: spot.facing), guides: []))
        let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
            playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, money: { 0 }, onVend: { _ in .notSaved },
            onUse: { box.used.append($0) }, onLeave: {})
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: HGSS.Metrics.canvas), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, Bundle(for: EscortResources.self)))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        // Talk, the greeting page, ↓ to NO, Enter, then Enter on the farewell.
        for code: UInt16 in [36, 36, 125, 36, 36] {
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(key, in: window), "\(code)")
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(box.walker.escort == nil && box.used.isEmpty)
    }

    /// A link screen opened by a notification mid walk-in (before `.inside`) still walks out when it closes, instead
    /// of finishing the walk-in later and opening the screen a second time (final review M1).
    @Test func comingOutMidWalkInWalksBackOut() throws {
        var walker = try escorted(.trade)
        for _ in 0..<40 { _ = walker.advance(layout: layout) } // Mid gate, before the door.
        walker.comeOut()
        var events: [LoungeWalker.Event] = []
        for _ in 0..<1_000 where walker.escort != nil {
            if let event = walker.advance(layout: layout) { events.append(event) }
        }
        #expect(events.isEmpty)
        #expect(walker.escort == nil && walker.place == LoungePlace(floor: .first, tile: .init(x: 8, z: 6), facing: .down))
        #expect(walker.isPlayerVisible && !walker.isWarping && !walker.isWalking)
    }

    /// The view owns the keys for the whole escort: Esc does not fall through to the main menu, and Enter does not
    /// talk to a guest beside the path (final review I1, I2). Here the walk-out's gate is closing with a guest just
    /// below the player.
    @Test func keysDuringTheEscortAreSwallowed() async throws {
        final class Box { var walker: LoungeWalker; var used: [LoungeService] = []; init(_ w: LoungeWalker) { walker = w } }
        var guest = LoungeWanderer.visitors(round: 0)[3]
        guest.tile = .init(x: 12, z: 7)
        guest.wait = .max
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 12, z: 6), facing: .down), guides: [guest])
        walker.escort = LoungeEscort(service: .battle, column: 12, script: LoungeEscort.comingOut,
                                     index: LoungeEscort.comingOut.firstIndex(of: .gateClosing) ?? 0, gateFrame: 9)
        let box = Box(walker)
        let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
            playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, money: { 0 }, onVend: { _ in .notSaved },
            onUse: { box.used.append($0) }, onLeave: {})
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: HGSS.Metrics.canvas), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, Bundle(for: EscortResources.self)))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        for code: UInt16 in [53, 36] {
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(key, in: window), "\(code)")
        }
        // No conversation froze the field: the gate finishes closing and the escort ends.
        for _ in 0..<20 where box.walker.escort != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(box.walker.escort == nil && box.used.isEmpty)
    }

    @Test func theEntryStartsVisibleOnTheMatEvenAfterLeavingInside() throws {
        var walker = try escorted(.trade)
        _ = frames(&walker, layout: layout)
        walker = .entry(round: 0)
        #expect(walker.escort == nil && walker.place == .entrance && walker.isPlayerVisible)
    }
}
