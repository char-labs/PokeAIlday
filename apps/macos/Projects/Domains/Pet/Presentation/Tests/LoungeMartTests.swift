import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

private final class LoungeMartResources: NSObject {}

/// The Lounge Poké Mart (docs/specs/2026-11-30-lounge-frontier-mart-additions.md B): the clerk talks from the right
/// and from below the counter, and the drink cooler (prop shelf_fs04 on the back wall) sells the HGSS vending drinks.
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
            playerName: "골드", healProgress: { 1 }, onHeal: { .healed }, onUse: { box.used.append($0) }, onLeave: {})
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
    /// (4–7, 2–3), global (52–55, 6–7); the player talks to its front row from (52–55, 8), facing up.
    @Test func theDrinkCoolerTalksThenOpensTheDrinkShop() throws {
        let layout = try layout()
        let cooler = LoungeSpot.all.filter { $0.service == .drinks }
        #expect(cooler.map(\.target) == (52...55).map { LoungeTile(x: $0, z: 7) })
        #expect(cooler.map(\.stand) == (52...55).map { LoungeTile(x: $0, z: 8) })
        #expect(cooler.allSatisfy { $0.facing == .up && $0.sheet == nil && !layout.isFloor(.first, $0.target) })
        #expect(try talk(from: .init(floor: .first, tile: .init(x: 53, z: 8), facing: .up)) == [.drinks])
        // The rest of the Mart is as before: the clerk and the cooler are its only spots.
        #expect(LoungeSpot.all.filter { $0.floor == .first && $0.target.x >= 48 }.map(\.service)
                == [.shop, .shop] + Array(repeating: LoungeService.drinks, count: 4))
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

    /// The cooler's shop lists only the three drinks, in the medicine pocket; the clerk's list is unchanged.
    @Test func theCoolerShopListsOnlyDrinks() throws {
        var game = LinkBattleCenterTests.Player("Gold", party: [("Bulbasaur", 5)]).game
        game.money = 5_000
        let view = PetView(tokenUsageStore: FakeLinkStore(game: game, center: nil))
        #expect(view.shopOffers(drinks: true) == StoreCatalog.drinkOffers)
        #expect(view.shopOffers(drinks: false) == StoreCatalog.visibleOffers(in: game))
        registerFonts()
        for language in [AppLanguage.korean, .english] {
            try L10n.with(language) {
                let drinks = try render(view.shopContent(drinks: true).environment(\.hgssAssetBundle, bundle))
                let clerk = try render(view.shopContent(drinks: false).environment(\.hgssAssetBundle, bundle))
                #expect(drinks.tiffRepresentation != clerk.tiffRepresentation)
                try write(drinks, "lounge-drink-shop-\(language.rawValue)")
                // Fixed name column: no drink name is wider than a name the clerk's shop already fits.
                let font = try #require(NSFont(name: "Galmuri11-Regular", size: HGSS.ds(10)))
                func width(_ item: InventoryItem) -> CGFloat { (item.displayName as NSString).size(withAttributes: [.font: font]).width }
                let widest = StoreCatalog.offers.map { width($0.item) }.max() ?? 0
                for offer in StoreCatalog.drinkOffers { #expect(width(offer.item) <= widest, "\(offer.item.displayName)") }
            }
        }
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
