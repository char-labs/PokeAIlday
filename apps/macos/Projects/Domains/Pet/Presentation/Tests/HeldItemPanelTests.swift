import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class HeldItemResources: NSObject {}

@MainActor
struct HeldItemPanelTests {
    private final class Box { var given: [UUID] = []; var backs = 0; var rejection: HeldItemRejection? }

    private func pet(_ species: String, holding: String? = nil) -> GamePokemon {
        var pet = GamePokemon(species: species, level: 20)
        pet.heldItem = holding
        return pet
    }

    private func bundleWithFonts() throws -> Bundle {
        let bundle = Bundle(for: HeldItemResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }

    private func host(_ party: [GamePokemon], recipient: UUID? = nil, box: Box) throws -> (NSWindow, NSHostingView<AnyView>) {
        let bundle = try bundleWithFonts()
        let view = HeldItemPanel(item: .potion, party: party, recipientID: recipient, icon: { _ in AnyView(Color.clear) },
                                 onBack: { box.backs += 1 }, onGive: { box.given.append($0); return box.rejection })
            .environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: AnyView(view))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return (window, host)
    }

    private func press(_ keyCode: UInt16, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        #expect(GameKeyboardRouter.shared.route(event, in: window))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    private func save(_ host: NSHostingView<AnyView>, _ name: String) throws {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("\(name).png"))
    }

    private let confirm: UInt16 = 36, down: UInt16 = 125, escape: UInt16 = 53

    @Test func anEmptyHandedPokemonGetsTheItemAtOnce() throws {
        let party = [pet("Bulbasaur"), pet("Pikachu", holding: "ether")], box = Box()
        let (window, host) = try host(party, box: box)
        defer { window.close() }
        try save(host, "held-item-party")
        try press(confirm, in: window)
        #expect(box.given == [party[0].id] && box.backs == 0)
        try save(host, "held-item-given")
        try press(confirm, in: window)
        #expect(box.backs == 1)
    }

    @Test func aHolderIsAskedAndYesSwaps() throws {
        let party = [pet("Bulbasaur", holding: "ether")], box = Box()
        let (window, host) = try host(party, recipient: party[0].id, box: box)
        defer { window.close() }
        try press(confirm, in: window) // "already holding" page.
        #expect(box.given.isEmpty)
        try save(host, "held-item-ask")
        try press(confirm, in: window) // YES.
        #expect(box.given == [party[0].id])
        try press(confirm, in: window)
        #expect(box.backs == 1)
    }

    @Test func noAndEscapeKeepTheItem() throws {
        for keys in [[down, confirm], [escape]] {
            let party = [pet("Bulbasaur", holding: "ether")], box = Box()
            let (window, _) = try host(party, recipient: party[0].id, box: box)
            defer { window.close() }
            try press(confirm, in: window)
            for key in keys { try press(key, in: window) }
            #expect(box.given.isEmpty && box.backs == 1)
        }
    }

    @Test func aRejectionIsShownBeforeGoingBack() throws {
        let party = [pet("Bulbasaur")], box = Box()
        box.rejection = .notSaved
        let (window, host) = try host(party, recipient: party[0].id, box: box)
        defer { window.close() }
        #expect(box.given.count == 1 && box.backs == 0)
        try save(host, "held-item-rejected")
        try press(escape, in: window)
        #expect(box.given.count == 1 && box.backs == 1)
    }

    /// The held-item picture is drawn at its original place on the card and nothing else on the card moves.
    @Test func aHoldersCardShowsTheMarkerAndChangesNothingElse() throws {
        let bundle = Bundle(for: HeldItemResources.self)
        let url = try #require(bundle.url(forResource: "party-held-item", withExtension: "png"))
        #expect(NSBitmapImageRep(data: try Data(contentsOf: url))?.pixelsWide == 8)
        func image(_ pet: GamePokemon) throws -> NSBitmapImageRep {
            let card = HGSSPartyCard(pokemon: pet, isSelected: false, isActive: false) { Color.clear }
            let renderer = ImageRenderer(content: card.environment(\.hgssAssetBundle, bundle))
            renderer.scale = 1
            return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        }
        var holder = pet("Bulbasaur")
        let empty = try image(holder)
        holder.heldItem = "potion"
        let held = try image(holder)
        // Two renders of the same card can differ by 1/255 on the letters' smoothed edges, so only a visible change counts.
        func differs(_ a: NSColor?, _ b: NSColor?) -> Bool {
            guard let a, let b else { return a != b }
            return zip([a.redComponent, a.greenComponent, a.blueComponent, a.alphaComponent],
                       [b.redComponent, b.greenComponent, b.blueComponent, b.alphaComponent]).contains { abs($0 - $1) > 2.5 / 255 }
        }
        var changed: [CGPoint] = []
        for y in 0..<empty.pixelsHigh {
            for x in 0..<empty.pixelsWide where differs(empty.colorAt(x: x, y: y), held.colorAt(x: x, y: y)) { changed.append(CGPoint(x: x, y: y)) }
        }
        #expect(!changed.isEmpty)
        #expect(changed.allSatisfy { CGRect(x: 60, y: 48, width: 16, height: 16).contains($0) })
    }

    /// The whole keyboard route through the real pet panel: party GIVE and TAKE, leaving the bag, and GIVE from the bag.
    @Test func partyAndBagRoutesGiveAndTakeThroughThePetPanel() async throws {
        let bundle = try bundleWithFonts()
        let store = try FakeRecoveryStore(party: [], item: .potion)
        store.game = TrainerGame()
        store.game.chooseLocalStarter("Squirtle", seed: 8)
        store.game.setTrainer(name: "Gold", appearance: .male)
        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ codes: UInt16..., command: String? = nil) async throws {
            for code in codes {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                    charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
                #expect(GameKeyboardRouter.shared.route(event, in: panel))
                try await settle()
            }
        }
        let potions = store.game.inventory.quantity(of: .potion)

        try await press(18, command: "1")
        try await press(confirm)
        try await press(down, confirm) // ITEM.
        try await press(confirm) // GIVE opens the bag.
        try await press(escape) // Back to the party, nothing given.
        #expect(store.game.active?.heldItem == nil)
        try await press(confirm, down, confirm, confirm) // GIVE again.
        try await press(confirm) // The bag from GIVE gives the first item at once, as in HGSS.
        #expect(store.game.active?.heldItem == "potion")
        #expect(store.game.inventory.quantity(of: .potion) == potions - 1)
        try await press(confirm) // The message closes back to the party.
        try await press(confirm, down, confirm, down, confirm) // TAKE.
        #expect(store.game.active?.heldItem == nil)
        #expect(store.game.inventory.quantity(of: .potion) == potions)
        try await press(confirm) // The notice closes.

        try await press(20, command: "3")
        try await press(confirm, down, confirm) // Bag: open the first item, GIVE.
        try await press(confirm) // The only party Pokémon.
        #expect(store.game.active?.heldItem == "potion")
        #expect(store.game.inventory.quantity(of: .potion) == potions - 1)
    }

    /// The red cursor frame drawn over the chosen slot must let a click through to that slot's button.
    @Test func aClickOnTheCursorSlotChoosesIt() throws {
        var chosen: [Int] = []
        let menu = HGSSBagItemMenu(titles: ["사용한다", "버린다", "건네준다", "이동"], selectedIndex: 0, background: .clear,
                                   accessibilityLabel: "상처약") { chosen.append($0) }
            .environment(\.hgssAssetBundle, Bundle(for: HeldItemResources.self))
        let host = NSHostingView(rootView: menu)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: HGSSBagItemMenu.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        // Slot centres in window points (origin bottom left): USE under the cursor at (96, 96), TOSS at (288, 96).
        for x: CGFloat in [96, 288] {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 96), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        #expect(chosen == [0, 1])
    }
}
