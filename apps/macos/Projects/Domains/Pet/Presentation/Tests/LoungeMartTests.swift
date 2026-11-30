import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

private final class LoungeMartResources: NSObject {}

/// The Lounge Poké Mart (docs/specs/2026-11-30-lounge-frontier-mart-additions.md B): the clerk talks from the right
/// and from below the counter, and the drink shelf (prop shelf_fs04) and the glass coolers are the HGSS vending machine
/// (docs/specs/2026-12-01-lounge-vending-machine.md).
@MainActor
struct LoungeMartTests {
    private let bundle = Bundle(for: LoungeMartResources.self)
    private func layout() throws -> LoungeLayout { try #require(LoungeLayout.load(bundle: bundle)) }

    private func settle(_ walker: inout LoungeWalker, _ layout: LoungeLayout) -> [LoungeWalker.Event] {
        var events: [LoungeWalker.Event] = []
        for _ in 0..<10_000 where walker.isWalking {
            if let event = walker.advance(layout: layout) { events.append(event) }
        }
        return events
    }

    /// Enter from `place` (and Enter past the line that follows); returns the services the Lounge opened.
    private func talk(from place: LoungePlace, keyCode: UInt16 = 36) throws -> [LoungeService] {
        final class Box { var walker: LoungeWalker; var used: [LoungeService] = []; init(_ w: LoungeWalker) { walker = w } }
        let box = Box(LoungeWalker(place: place))
        box.walker.guides = []
        let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
            playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, money: { 0 }, onVend: { _ in .notSaved }, onUse: { box.used.append($0) }, onLeave: {})
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        for _ in 0...1 {
            #expect(GameKeyboardRouter.shared.route(enter, in: window))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        #expect(box.walker.place == place)
        return box.used
    }

    /// In the field Space is the run key, as HGSS's B: it talks to nobody (spec 2026-11-30-lounge-running-shoes).
    @Test func spaceDoesNotTalkInTheField() throws {
        let clerk = try #require(LoungeSpot.all.first { $0.service == .shop })
        #expect(try talk(from: .init(floor: .first, tile: clerk.stand, facing: clerk.facing), keyCode: 49).isEmpty)
    }

    @Test func theClerkTalksFromTheRightAndFromBelowTheCounterAndIsDrawnOnce() throws {
        let layout = try layout()
        let clerk = LoungeSpot.all.filter { $0.service == .shop }
        #expect(clerk.map(\.target) == [LoungeTile(x: 50, z: 10), LoungeTile(x: 50, z: 10)])
        #expect(clerk.map(\.stand) == [LoungeTile(x: 52, z: 10), LoungeTile(x: 50, z: 12)])
        #expect(clerk.map(\.facing) == [.left, .up])
        #expect(!layout.isFloor(.first, LoungeTile(x: 50, z: 11))) // The counter between the clerk and the lower stand.
        #expect(clerk.compactMap(\.sheet) == ["lounge-actor-mart-clerk"])
        for spot in clerk {
            #expect(LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: spot.facing)).facingSpot == spot)
            #expect(try talk(from: .init(floor: .first, tile: spot.stand, facing: spot.facing)) == [.shop])
        }
    }

    /// A click on the clerk walks to the stand with the shorter route: below the counter from the Center, the right
    /// side from the back of the Mart.
    @Test func clickingTheClerkWalksToTheNearerStand() throws {
        let layout = try layout()
        let clerk = LoungeSpot.all.filter { $0.service == .shop }
        for (start, spot) in [(LoungePlace.entrance.tile, clerk[1]), (LoungeTile(x: 56, z: 9), clerk[0])] {
            var walker = LoungeWalker(place: .init(floor: .first, tile: start, facing: .up))
            walker.guides = []
            #expect(walker.walk(to: spot.target, layout: layout) == nil)
            #expect(settle(&walker, layout) == [.use(spot)])
            #expect(walker.place == LoungePlace(floor: .first, tile: spot.stand, facing: spot.facing))
        }
    }

    /// shelf_fs04 (prop 48, texture fs_s02 with the bottles) stands twice on the Mart's back wall at room tiles
    /// (4–7, 2–3), global (52–55, 6–7); the player talks to its front row from (52–55, 8), facing up. The glass
    /// coolers in the wall to its right, (56–59, 6), are talked to from (56–59, 7). Both are the vending machine.
    @Test func theShelfAndTheGlassCoolersAreTheVendingMachine() throws {
        let layout = try layout()
        let machine = LoungeSpot.all.filter { $0.service == .drinks }
        #expect(machine.map(\.target) == (52...55).map { LoungeTile(x: $0, z: 7) } + (56...59).map { LoungeTile(x: $0, z: 6) })
        #expect(machine.map(\.stand) == (52...55).map { LoungeTile(x: $0, z: 8) } + (56...59).map { LoungeTile(x: $0, z: 7) })
        #expect(machine.allSatisfy { $0.facing == .up && $0.sheet == nil && !layout.isFloor(.first, $0.target) && layout.isFloor(.first, $0.stand) })
        for spot in machine {
            #expect(LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: .up)).facingSpot == spot)
        }
        // The machine sells in the field: no screen opens.
        #expect(try talk(from: .init(floor: .first, tile: .init(x: 57, z: 7), facing: .up)).isEmpty)
        // The rest of the Mart is as before: the clerk and the machine are its only spots.
        #expect(LoungeSpot.all.filter { $0.floor == .first && $0.target.x >= 48 }.map(\.service)
                == [.shop, .shop] + Array(repeating: LoungeService.drinks, count: 8))
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 57, z: 7), facing: .up))
        walker.guides = []
        try write(renderer.render(walker, sheet: "lounge-actor-hero"), "lounge-mart-glass-cooler")
    }

    /// A click on the cooler's front, as drawn, walks to the tile in front of it and talks once.
    @Test func clickingTheCoolerWalksUpToItAndTalks() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 56, z: 12), facing: .up))
        walker.guides = []
        let target = LoungeTile(x: 54, z: 7)
        let point = (0..<192).reversed().lazy.flatMap { y in (0..<256).lazy.map { CGPoint(x: $0, y: y) } }
            .first { renderer.tile(at: $0, walker: walker) == target }
        let hit = try #require(point)
        let tile = try #require(renderer.tile(at: hit, walker: walker))
        #expect(walker.walk(to: tile, layout: renderer.layout) == nil)
        let spot = try #require(LoungeSpot.all.first { $0.target == target })
        #expect(settle(&walker, renderer.layout) == [.use(spot)])
        #expect(walker.place == LoungePlace(floor: .first, tile: .init(x: 54, z: 8), facing: .up))
        try write(renderer.render(walker, sheet: "lounge-actor-hero"), "lounge-mart-cooler")
        try write(renderer.render(LoungeWalker(place: .init(floor: .first, tile: .init(x: 50, z: 12), facing: .up)),
                                  sheet: "lounge-actor-hero"), "lounge-mart-clerk-below")
    }

    /// HGSS scr_seq_0794_T07R0106 script 3 with the keyboard: the menu and the money window open on talking, a can
    /// (and the bonus pages, msg_0040_00025 and 00089) comes back to the same menu, Esc buys nothing, and a refusal
    /// ends the conversation.
    @Test func theVendingMachineSellsOneCanAtATimeAndAsksAgain() throws {
        registerFonts()
        for language in [AppLanguage.korean, .english] {
            try L10n.with(language) {
                final class Box { var walker: LoungeWalker; var vended: [InventoryItem] = []; var used: [LoungeService] = []
                    var outcomes: [VendingOutcome] = [.dropped(bonus: .given), .notEnoughMoney]; init(_ w: LoungeWalker) { walker = w } }
                let box = Box(LoungeWalker(place: .init(floor: .first, tile: .init(x: 57, z: 7), facing: .up)))
                box.walker.guides = []
                let view = HGSSLoungeView(walker: Binding(get: { box.walker }, set: { box.walker = $0 }), playerSheet: "lounge-actor-hero",
                    playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, money: { 1_234 },
                    onVend: { box.vended.append($0); return box.outcomes.removeFirst() }, onUse: { box.used.append($0) }, onLeave: {})
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
                defer { window.close() }
                window.contentView?.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                @MainActor func press(_ code: UInt16) throws {
                    let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
                    #expect(GameKeyboardRouter.shared.route(key, in: window))
                    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                }
                let field = try snapshot(window)
                try press(36)
                let menu = try snapshot(window)
                #expect(menu.tiffRepresentation != field.tiffRepresentation)
                try write(menu, "lounge-vending-menu-\(language.rawValue)")
                // The ▶ on the first drink is drawn in ink, whatever the system appearance (Dark Mode hid it).
                let rep = try #require(menu.representations.first as? NSBitmapImageRep)
                let ink = (28..<48).flatMap { x in (45..<70).map { (x, $0) } }.filter { x, y in
                    (rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 1) < 0.4
                }
                #expect(ink.count > 20)
                // Soda Pop, then Clang!, the can, Clang!, the bonus, obtained and put away: the same menu again.
                try press(125); try press(36)
                #expect(box.vended == [.sodaPop])
                for _ in 0..<6 { try press(36) }
                #expect(try snapshot(window).tiffRepresentation == menu.tiffRepresentation)
                // Esc: "Decided not to buy a drink." and nothing more.
                try press(53); try press(36)
                #expect(try snapshot(window).tiffRepresentation == field.tiffRepresentation)
                // Not enough money ends the conversation after its line.
                try press(36); try press(36)
                #expect(box.vended == [.sodaPop, .freshWater])
                try write(try snapshot(window), "lounge-vending-no-money-\(language.rawValue)")
                try press(36)
                #expect(try snapshot(window).tiffRepresentation == field.tiffRepresentation)
                #expect(box.used.isEmpty && box.walker.place.tile == LoungeTile(x: 57, z: 7))
            }
        }
    }

    /// A click on the glass coolers' or the shelf's body, not only on its foot on the floor, walks up and talks
    /// (user report 2026-12-01: a click on the coolers from the middle of the Mart did nothing). The points are on the
    /// drawn bodies, from (55, 12): the coolers' glass and the shelf's bottles.
    @Test func clickingTheMachinesBodyWalksUpToItAndTalks() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        for (point, target) in [(CGPoint(x: 172, y: 6), LoungeTile(x: 58, z: 6)), (CGPoint(x: 90, y: 14), LoungeTile(x: 53, z: 7))] {
            var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 55, z: 12), facing: .right))
            walker.guides = []
            let tile = try #require(renderer.tile(at: point, walker: walker), "\(point)")
            #expect(tile == target)
            #expect(walker.walk(to: tile, layout: renderer.layout) == nil)
            let spot = try #require(LoungeSpot.all.first { $0.target == target })
            #expect(settle(&walker, renderer.layout) == [.use(spot)])
            #expect(walker.place == LoungePlace(floor: .first, tile: spot.stand, facing: .up))
        }
        // The body's click area rises three tiles; behind every such spot those tiles are wall, so no floor loses a click.
        let layout = renderer.layout
        for spot in LoungeSpot.all where spot.sheet == nil {
            for back in 1...3 {
                let tile = LoungeTile(x: spot.target.x, z: spot.target.z - back)
                #expect(!layout.isFloor(spot.floor, tile) && !layout.isStairs(spot.floor, tile), "\(spot.service) \(tile)")
            }
        }
    }

    private func snapshot(_ window: NSWindow) throws -> NSImage {
        let view = try #require(window.contentView)
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    private func registerFonts() {
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = bundle.url(forResource: name, withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
    }

    private func render<V: View>(_ view: V) throws -> NSImage {
        let renderer = ImageRenderer(content: view.frame(width: 512, height: 384).environment(\.colorScheme, .light))
        renderer.scale = 1
        return try #require(renderer.nsImage)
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
