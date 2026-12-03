import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

private final class LoungeMartResources: NSObject {}

/// The Lounge Poké Mart on the right wall (docs/specs/2026-12-01-lounge-one-room.md): the clerk talks across the
/// counter, and the HGSS vending machine (prop dispenser01, from the Pokéathlon Dome) stands north of the counter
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

    /// Space talks as Enter does; held with an arrow it still runs (spec 2026-12-01-lounge-interactions-and-news).
    @Test func spaceTalksInTheField() throws {
        let clerk = try #require(LoungeSpot.all.first { $0.service == .shop })
        #expect(try talk(from: .init(floor: .first, tile: clerk.stand, facing: clerk.facing), keyCode: 49) == [.shop])
    }

    @Test func theClerkTalksAcrossTheCounterAndIsDrawnOnce() throws {
        let layout = try layout()
        let clerk = LoungeSpot.all.filter { $0.service == .shop }
        #expect(clerk.map(\.target) == [LoungeTile(x: 18, z: 9)])
        #expect(clerk.map(\.stand) == [LoungeTile(x: 16, z: 9)])
        #expect(clerk.map(\.facing) == [.right])
        #expect(!layout.isFloor(.first, LoungeTile(x: 17, z: 9))) // The counter between them.
        #expect(clerk.compactMap(\.sheet) == ["lounge-actor-mart-clerk"])
        for spot in clerk {
            #expect(LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: spot.facing)).facingSpot == spot)
            #expect(try talk(from: .init(floor: .first, tile: spot.stand, facing: spot.facing)) == [.shop])
        }
    }

    /// The vending machine is the original's own model (dispenser01, prop 86, texture bender), one tile at (17, 6)
    /// against the back counter, clear of the room's cut east edge (x 18); the player faces it from (17, 7). The Mart
    /// shelf (shelf_fs04) that stood there, cut by that edge, is gone (user report 2026-12-01).
    @Test func theVendingMachineStandsWhole() throws {
        let layout = try layout()
        let machine = LoungeSpot.all.filter { $0.service == .drinks }
        #expect(machine.map(\.target) == [LoungeTile(x: 17, z: 5), LoungeTile(x: 18, z: 5)])
        #expect(machine.allSatisfy { $0.stand == LoungeTile(x: $0.target.x, z: 6) && $0.facing == .up && $0.sheet == nil })
        #expect(machine.allSatisfy { !layout.isFloor(.first, $0.target) && layout.isFloor(.first, $0.stand) })
        // The heal counter ends before them, so nothing stands behind the machines; x 18 is open before the second one,
        // and the Mart counter turns to the wall above its clerk (user reports 2026-12-03).
        #expect(layout.isFloor(.first, .init(x: 18, z: 6)) && layout.isFloor(.first, .init(x: 18, z: 7)))
        #expect(!layout.isFloor(.first, .init(x: 18, z: 8)))
        #expect(LoungeWalker(place: .init(floor: .first, tile: .init(x: 17, z: 6), facing: .up)).facingSpot?.service == .drinks)
        // The machine sells in the field: no screen opens.
        #expect(try talk(from: .init(floor: .first, tile: .init(x: 17, z: 6), facing: .up)).isEmpty)
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 17, z: 6), facing: .up))
        walker.guides = []
        try write(renderer.render(walker, sheet: "lounge-actor-hero"), "lounge-mart-vending")
        try write(renderer.render(LoungeWalker(place: .init(floor: .first, tile: .init(x: 16, z: 9), facing: .right)),
                                  sheet: "lounge-actor-hero"), "lounge-mart-clerk")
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
                let box = Box(LoungeWalker(place: .init(floor: .first, tile: .init(x: 17, z: 6), facing: .up)))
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
                #expect(box.used.isEmpty && box.walker.place.tile == LoungeTile(x: 17, z: 6))
            }
        }
    }

    /// A click on the vending machine's, the TV's or the PC's body, not only on its foot on the floor, walks up and talks (user report
    /// 2026-12-01: a click on the coolers did nothing). From the plaza, the topmost point that maps to the object is
    /// well above its floor tile, and clicking it walks to the stand and talks once.
    @Test(arguments: [LoungeTile(x: 17, z: 5), LoungeTile(x: 18, z: 5), LoungeTile(x: 2, z: 3), LoungeTile(x: 3, z: 3)])
    func clickingTheMachinesBodyWalksUpToItAndTalks(_ target: LoungeTile) throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 10, z: 7), facing: .up))
        walker.guides = []
        let hits = (0..<192).flatMap { y in (0..<256).map { CGPoint(x: $0, y: y) } }
            .filter { renderer.tile(at: $0, walker: walker) == target }
        let top = try #require(hits.min { $0.y < $1.y }), bottom = try #require(hits.max { $0.y < $1.y })
        // A floor tile projects about 12 px tall here; the body adds to that.
        #expect(bottom.y - top.y > 16, "\(target): \(top.y)…\(bottom.y)")
        #expect(walker.walk(to: target, layout: renderer.layout) == nil)
        let spot = try #require(LoungeSpot.all.first { $0.target == target })
        #expect(settle(&walker, renderer.layout) == [.use(spot)])
        #expect(walker.place == LoungePlace(floor: .first, tile: spot.stand, facing: spot.facing))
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
