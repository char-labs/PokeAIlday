import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class PCFixtureResources: NSObject {}

@MainActor
@Suite(.serialized)
struct PCStoragePresentationTests {
    typealias View = HGSSPCStorageView

    @Test func arrowsWalkTheGridPartyHeaderAndButtons() {
        // Tray closed: the grid's bottom row leads to [지닌 포켓몬] … [돌아간다].
        let browse = { (focus: View.Focus, key: GameKey) in View.move(focus, key: key, columns: 6, rows: 5) }
        #expect(browse(.slot(0), .up) == .header)
        #expect(browse(.header, .down) == .slot(0))
        #expect(browse(.slot(5), .right) == .slot(5))
        #expect(browse(.slot(24), .down) == .bar(0))
        #expect(browse(.slot(26), .down) == .bar(0))
        #expect(browse(.slot(27), .down) == .bar(1))
        #expect(browse(.bar(1), .up) == .slot(29))
        #expect(browse(.bar(0), .left) == .bar(0))
        #expect(browse(.bar(0), .right) == .bar(1))
        #expect(browse(.slot(6), .left) == .slot(6))
        // Tray open: the right edge enters the staggered party columns and their button.
        let tray = { (focus: View.Focus, key: GameKey) in View.move(focus, key: key, columns: 6, rows: 5, partyOpen: true) }
        #expect(tray(.slot(5), .right) == .party(0))
        #expect(tray(.slot(29), .right) == .party(4))
        #expect(tray(.party(0), .right) == .party(1))
        #expect(tray(.party(1), .down) == .party(3))
        #expect(tray(.party(2), .left) == .slot(11))
        #expect(tray(.slot(24), .down) == .slot(24))
        #expect(tray(.party(5), .down) == .close)
        #expect(tray(.close, .up) == .party(4))
    }

    @Test func partyIconsCentreTheDrawnPokemonOnTheOval() throws {
        // A 32×32 icon whose Pokémon fills x 6...25, y 12...28 (Bulbasaur's frame 0).
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8,
                                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<32 { for x in 0..<32 { bitmap.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 0), atX: x, y: y) } }
        for y in 12...28 { for x in 6...25 { bitmap.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1), atX: x, y: y) } }
        let image = NSImage(size: NSSize(width: 32, height: 32))
        image.addRepresentation(bitmap)
        #expect(HGSSPCStorageView.centring(image) == CGSize(width: 0, height: -9))
        #expect(HGSSPCStorageView.centring(nil) == .zero)
    }

    /// Drag and drop lands on the box or party place under the pointer, or nowhere (put back).
    @Test func dragDropFindsThePlaceUnderThePointer() {
        #expect(View.place(at: View.slotCenter(7), partyOpen: false) == .slot(7))
        #expect(View.place(at: CGPoint(x: View.slotCenter(7).x + 20, y: View.slotCenter(7).y - 20), partyOpen: false) == .slot(7))
        #expect(View.place(at: View.partyCenter(3), partyOpen: true) == .party(3))
        #expect(View.place(at: View.partyCenter(3), partyOpen: false) == nil)
        #expect(View.place(at: CGPoint(x: 400, y: 110), partyOpen: true) == nil) // tray art between ovals
        #expect(View.place(at: View.closeCenter, partyOpen: true) == nil)
        #expect(View.place(at: CGPoint(x: 160, y: 20), partyOpen: false) == nil)
    }

    @Test func wallpaperPickerWrapsInsideItsFourByFourGrid() {
        #expect(HGSSPCStorageView.moveWallpaper(0, key: .left) == 3)
        #expect(HGSSPCStorageView.moveWallpaper(3, key: .right) == 0)
        #expect(HGSSPCStorageView.moveWallpaper(1, key: .up) == 13)
        #expect(HGSSPCStorageView.moveWallpaper(13, key: .down) == 1)
    }

    @Test func menuOffersDepositInThePartyAndWithdrawInABox() {
        let game = Self.game()
        var view = HGSSPCStorageView(game: game, sprite: { _ in nil }, menuIcon: { _ in nil }, apply: { _ in nil }, onClose: {})
        #expect(view.menuItems == [.move, .withdraw, .nickname, .release, .cancel])
        view = HGSSPCStorageView(game: game, sprite: { _ in nil }, menuIcon: { _ in nil }, apply: { _ in nil }, onClose: {}, focus: .party(0))
        #expect(view.menuItems == [.move, .deposit, .nickname, .release, .cancel])
    }

    @Test func screensRenderOnTheDualCanvas() throws {
        let bundle = try resources()
        let game = Self.game()
        let empty = { var copy = game; copy.selectBox(4); return copy }()
        let shots: [(String, TrainerGame, View.Focus, StorageLocation?, View.Overlay?, Bool)] = [
            ("pc-box-preview", game, .slot(1), nil, nil, false),
            ("pc-holding", game, .slot(8), .box(0, 1), nil, false),
            ("pc-holding-tray-button", game, .close, .box(0, 1), nil, true),
            ("pc-holding-bottom-bar", game, .bar(0), .box(0, 1), nil, false),
            ("pc-menu", game, .party(1), nil, .menu(0), true),
            ("pc-release-confirm", game, .slot(0), nil, .release(1), false),
            ("pc-box-list", game, .header, nil, .boxList(0), false),
            ("pc-party-focus", game, .party(1), nil, nil, true),
            ("pc-party-egg", try Self.gameWithEgg(), .party(4), nil, nil, true),
            ("pc-empty-box", empty, .slot(0), nil, nil, false),
            ("pc-bottom-bar", game, .bar(0), nil, nil, false),
            ("pc-box-menu", game, .header, nil, .boxMenu(1), false),
            ("pc-wallpaper", game, .header, nil, .wallpaper(9), false),
            ("pc-rename", game, .header, nil, .rename, false),
        ]
        for (name, state, focus, held, overlay, partyOpen) in shots {
            let view = HGSSPCStorageView(game: state, sprite: { _ in nil }, menuIcon: Self.menuIcon, apply: { _ in nil }, onClose: {},
                                         focus: focus, held: held, overlay: overlay, partyOpen: partyOpen)
                .environment(\.hgssAssetBundle, bundle)
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            #expect(image.width == 512 && image.height == 768)
            try write(image, name: name)
        }
    }

    /// RELEASE on a Pokémon holding the Exp. Share shows the refusal instead of the YES/NO question, and nothing is
    /// released (2026-12-06 user decision, like HGSS Mail).
    @Test func releasingAnExpShareHolderShowsTheRefusal() throws {
        let bundle = try resources()
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.game())) as? [String: Any])
        var party = try #require(object["pokemon"] as? [[String: Any]])
        party[1]["heldItem"] = InventoryItem.expShare.heldID
        object["pokemon"] = party
        let game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(game.pokemon[1].heldItem == InventoryItem.expShare.heldID)
        var applied = 0
        func window(_ view: HGSSPCStorageView) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 512, height: 768), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light))
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            return window
        }
        func snapshot(_ window: NSWindow) throws -> Data {
            let view = try #require(window.contentView)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }
        let release = try #require(HGSSPCStorageView(game: game, sprite: { _ in nil }, menuIcon: Self.menuIcon, apply: { _ in nil },
                                                     onClose: {}, focus: .party(1)).menuItems.firstIndex(of: .release))
        let pressed = window(HGSSPCStorageView(game: game, sprite: { _ in nil }, menuIcon: Self.menuIcon,
                                               apply: { _ in applied += 1; return nil }, onClose: {},
                                               focus: .party(1), overlay: .menu(release), partyOpen: true))
        defer { pressed.close() }
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: pressed.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
        #expect(GameKeyboardRouter.shared.route(enter, in: pressed))
        pressed.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let refusal = window(HGSSPCStorageView(game: game, sprite: { _ in nil }, menuIcon: Self.menuIcon, apply: { _ in nil }, onClose: {},
                                               focus: .party(1), notice: StorageRejection.holdsExpShare.message, partyOpen: true))
        defer { refusal.close() }
        #expect(try snapshot(pressed) == snapshot(refusal))
        #expect(applied == 0)
    }

    /// 2026-12-20 user report: with five Pokémon and the Lounge egg the tray showed five, yet withdrawing said the party
    /// was full. The egg takes the place after the last Pokémon, as HGSS shows an egg in the PC party tray.
    @Test func partyTrayShowsTheEggInItsPlace() throws {
        let bundle = try resources()
        let withEgg = try Self.gameWithEgg()
        #expect(withEgg.egg != nil && withEgg.pokemon.count == 4)
        func eggPlace(_ game: TrainerGame) throws -> Data {
            let view = HGSSPCStorageView(game: game, sprite: { _ in nil }, menuIcon: Self.menuIcon, apply: { _ in nil }, onClose: {},
                                         focus: .party(0), partyOpen: true)
                .environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            // Bottom screen starts at y 384; the fifth place is the oval at `partyCenter(4)`.
            let center = View.partyCenter(4)
            let place = try #require(image.cropping(to: CGRect(x: center.x - 24, y: 384 + center.y - 24, width: 48, height: 48)))
            return try #require(NSBitmapImageRep(cgImage: place).representation(using: .png, properties: [:]))
        }
        #expect(try eggPlace(withEgg) != eggPlace(Self.game()))
    }

    /// `game()` with the Lounge egg after its four Pokémon.
    static func gameWithEgg() throws -> TrainerGame {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game())) as? [String: Any])
        object["egg"] = ["id": UUID().uuidString, "dexNumber": 172, "remainingTokens": 30_000, "receivedAt": 0]
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// Party of four, box 1 holding three (one fainted).
    static func game() -> TrainerGame {
        var starter = TrainerGame()
        starter.chooseStarter("Bulbasaur")
        let pets = [("Bulbasaur", 18), ("Pidgeotto", 21), ("Pikachu", 16), ("Geodude", 14), ("Onix", 15), ("Abra", 12), ("Oddish", 13)]
            .map { GamePokemon(species: $0.0, level: $0.1) }
        var object = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(starter))) as? [String: Any] ?? [:]
        var encoded = pets.compactMap { (try? JSONSerialization.jsonObject(with: JSONEncoder().encode($0))) as? [String: Any] }
        encoded[5]["hp"] = 0
        object["pokemon"] = encoded
        object["activeID"] = pets[0].id.uuidString
        var game = (try? JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))) ?? starter
        for _ in 0..<3 { game.deposit(partyIndex: 4, toBox: 0) }
        return game
    }

    private static func menuIcon(_ name: String) -> NSImage? {
        guard let number = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        let icons = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../App/Resources/PokemonMenuIcons/menu-\(number).png").standardized
        return NSImage(contentsOf: icons)
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: PCFixtureResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }

    private func write(_ image: CGImage, name: String) throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
