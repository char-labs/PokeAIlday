import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class MachineTeachingResources: NSObject {}

/// TM/HM use from the bag follows the HGSS party menu (party_menu_items.c `PartyMenu_HandleUseTMHMonMon`):
/// a compatible Pokémon with a free slot learns at once, a full one goes through the shared forget flow.
@MainActor
struct MachineTeachingPanelTests {
    private func host(_ party: [GamePokemon], onBack: @escaping () -> Void = {},
                      onTeach: @escaping (UUID, Int) -> Bool) throws -> (NSWindow, NSHostingView<AnyView>) {
        let bundle = Bundle(for: MachineTeachingResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let view = MachineTeachingPanel(item: .tm03, party: party, canUse: true, icon: { _ in AnyView(Color.clear) },
                                        onBack: onBack, onTeach: onTeach)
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

    /// Pixels of the prompt bar's gold border in the bottom strip; zero when a message window covers it.
    private func promptBarBorderPixels(_ host: NSHostingView<AnyView>) throws -> Int {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
        var count = 0
        for y in stride(from: 300, to: 384, by: 2) {
            for x in stride(from: 0, to: 512, by: 2) {
                guard let color = bitmap.colorAt(x: Int(CGFloat(x) * scale), y: Int(CGFloat(y) * scale))?.usingColorSpace(.deviceRGB) else { continue }
                if color.redComponent > 0.8, (0.66...0.75).contains(color.greenComponent), color.blueComponent < 0.4 { count += 1 }
            }
        }
        return count
    }

    @Test func aCompatiblePokemonWithAFreeSlotLearnsAtOnce() throws {
        let squirtle = GamePokemon(species: "Squirtle", level: 5)
        var taught: [(UUID, Int)] = []
        var backs = 0
        let (window, host) = try host([squirtle, GamePokemon(species: "Pikachu", level: 5)], onBack: { backs += 1 }) {
            taught.append(($0, $1)); return true
        }
        defer { window.close() }
        try save(host, "tm-teaching-party")
        #expect(try promptBarBorderPixels(host) > 0) // The plain prompt bar is there before any message.
        try press(36, in: window) // Squirtle: ABLE!, learns without another question.
        #expect(taught.count == 1)
        #expect(taught.first.map { $0.0 == squirtle.id && $0.1 == squirtle.moves.count } == true)
        // HGSS party window 34: the line covers the prompt bar and its RETURN button with a full-width text window.
        try save(host, "tm-teaching-learned")
        #expect(try promptBarBorderPixels(host) == 0)
        try press(36, in: window) // "Squirtle learned Water Pulse!" → back to the bag.
        #expect(backs == 1)
    }

    @Test func aFullPokemonForgetsThroughTheSharedFlow() throws {
        let squirtle = try HGSSBattleFixture.pokemon("Squirtle", level: 20, moves: ["Tackle", "Tail Whip", "Bubble", "Withdraw"])
        var taught: [(UUID, Int)] = []
        let (window, host) = try host([squirtle]) { taught.append(($0, $1)); return true }
        defer { window.close() }
        try press(36, in: window) // Party: Squirtle.
        try press(36, in: window) // "wants to learn" → four moves.
        try press(36, in: window) // → "forget another move?"
        try press(126, in: window); try press(36, in: window) // YES → replacement list.
        try save(host, "tm-teaching-forget")
        try press(36, in: window) // Slot 0.
        try press(126, in: window); try press(36, in: window) // YES, forget it.
        #expect(taught.count == 1)
        #expect(taught.first.map { $0.0 == squirtle.id && $0.1 == 0 } == true)
    }

    @Test func anIncompatiblePokemonLearnsNothing() throws {
        var taught = 0
        var backs = 0
        let (window, _) = try host([GamePokemon(species: "Pikachu", level: 5)], onBack: { backs += 1 }) { _, _ in taught += 1; return true }
        defer { window.close() }
        try press(36, in: window) // Pikachu: UNABLE! → "not compatible".
        try press(36, in: window) // → "can't be learned."
        try press(36, in: window) // Closes the message; the party stays.
        #expect(taught == 0 && backs == 0)
    }

    /// Bag USE on a TM (msg_0010 59/61): "Booted up a TM." → "It contained…" → "Teach … to a Pokémon?" YES/NO.
    @Test func usingAMachineBootsItUpAndAsksBeforeTheParty() throws {
        var used = 0
        let entry = HGSSItemBrowser.Entry(item: .tm03, detail: "×1", explanation: "", actionTitle: "USE", canAct: true,
                                          confirmation: MachineTeachingPanel.bootMessages(.tm03))
        let browser = HGSSItemBrowser(categories: [.technicalMachines], category: .constant(.technicalMachines), entries: [entry],
                                      money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in used += 1 })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: AnyView(browser.environment(\.colorScheme, .light)
            .environment(\.hgssAssetBundle, Bundle(for: MachineTeachingResources.self))))
        window.contentView = host
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try press(36, in: window) // Opens the TM.
        try press(36, in: window) // USE → "Booted up a TM."
        try press(36, in: window) // → "It contained Water Pulse."
        try press(36, in: window) // → "Teach Water Pulse to a Pokémon?" YES/NO.
        #expect(used == 0)
        try save(host, "tm-bag-teach-question")
        try press(125, in: window); try press(36, in: window) // ↓ NO (below YES): back to the bag.
        #expect(used == 0)
        try press(36, in: window); try press(36, in: window); try press(36, in: window); try press(36, in: window)
        try press(36, in: window) // YES (the default) opens the party.
        #expect(used == 1)
    }

    /// Esc closes the dialogue box, not the screen behind it, and never advances the text.
    @Test func escapeClosesTheBagDialogueWithoutAdvancing() throws {
        var used = 0
        let entry = HGSSItemBrowser.Entry(item: .tm03, detail: "×1", explanation: "", actionTitle: "USE", canAct: true,
                                          confirmation: MachineTeachingPanel.bootMessages(.tm03))
        var cancels = 0
        let browser = HGSSItemBrowser(categories: [.technicalMachines], category: .constant(.technicalMachines), entries: [entry],
                                      money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: { cancels += 1 }, action: { _ in used += 1 })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: browser.environment(\.colorScheme, .light))
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try press(36, in: window); try press(36, in: window) // Opens the TM, USE → "Booted up a TM."
        try press(53, in: window) // Esc: the dialogue closes, the bag stays.
        #expect(cancels == 0)
        for _ in 0..<4 { try press(36, in: window) } // Open, USE, and two pages: still asking.
        #expect(used == 0)
        try press(36, in: window) // YES.
        #expect(used == 1)
    }

    @Test func escapeClosesTheResultMessageAndKeepsTheParty() throws {
        var backs = 0
        let (window, _) = try host([GamePokemon(species: "Squirtle", level: 5)], onBack: { backs += 1 }) { _, _ in true }
        defer { window.close() }
        try press(36, in: window) // Learns at once: "Squirtle learned Water Pulse!"
        try press(53, in: window) // Esc closes the message only.
        #expect(backs == 0)
        try press(53, in: window) // Esc again leaves the party screen.
        #expect(backs == 1)
    }

    /// The dialogue box keeps two lines; longer text continues on the next page.
    @Test func dialoguePagesHoldTwoLinesEach() {
        #expect(HGSSItemBrowser.dialoguePages(["one", "a\nb\nc"]) == ["one", "a\nb", "c"])
    }

    @Test func compatibilityUsesTheOriginalPartyLabels() {
        #expect(MachineTeachingPanel.compatibility(.compatible) == L10n.t("배울 수 있다!"))
        #expect(MachineTeachingPanel.compatibility(.incompatible) == L10n.t("배울 수 없다!"))
        #expect(MachineTeachingPanel.compatibility(.alreadyKnown) == L10n.t("이미 배웠다"))
    }
}
