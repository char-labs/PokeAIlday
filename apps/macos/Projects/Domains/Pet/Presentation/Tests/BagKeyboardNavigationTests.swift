import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Field bag arrows: ← → stay inside the item grid and turn the page at its edges; ↑ past the top row reaches the
/// pocket icons, ↓ past the bottom row the page arrows.
@MainActor
struct BagKeyboardNavigationTests {
    private final class Box {
        var category = InventoryCategory.technicalMachines
        var used: [InventoryItem] = [], given: [InventoryItem] = [], tossed: [String] = [], moved: [String] = []
    }
    private let machines: [InventoryItem] = [.tm02, .tm03, .tm06, .tm13, .tm17, .tm19, .tm26, .tm29]

    private func host(_ box: Box, canAct: Bool = true, canGive: Bool = false) -> NSWindow {
        host(box, entries: machines.map { HGSSItemBrowser.Entry(item: $0, detail: "×1", explanation: canGive ? "날카롭고 거대한 손톱으로 상대를 베어 공격한다. 긴 설명도 메뉴 옆에서 줄을 바꾼다." : "", actionTitle: "사용한다", canAct: canAct, canGive: canGive, heldQuantity: 1) },
             canGive: canGive)
    }

    /// Recovery pocket: Potion ×5, Antidote ×1, Burn Heal ×1.
    private func medicineHost(_ box: Box) -> NSWindow {
        box.category = .medicine
        let stock: [(InventoryItem, Int)] = [(.potion, 5), (.antidote, 1), (.burnHeal, 1)]
        return host(box, entries: stock.map { HGSSItemBrowser.Entry(item: $0.0, detail: "×\($0.1)", explanation: "HP를 20 회복한다.",
            actionTitle: "사용한다", canAct: true, canGive: true, heldQuantity: $0.1) }, canGive: true)
    }

    private func host(_ box: Box, entries: [HGSSItemBrowser.Entry], canGive: Bool) -> NSWindow {
        let browser = HGSSItemBrowser(categories: InventoryCategory.bagPockets,
            category: Binding(get: { box.category }, set: { box.category = $0 }),
            entries: entries, money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {},
            action: { box.used.append($0) }, onGive: canGive ? { box.given.append($0) } : nil,
            onToss: { box.tossed.append("\($0.rawValue)×\($1)") }, onMove: { box.moved.append("\($0.rawValue)→\($1)") })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: browser.environment(\.hgssAssetBundle, Bundle(for: Box.self)))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return window
    }

    private func press(_ keyCode: UInt16, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        #expect(GameKeyboardRouter.shared.route(event, in: window))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    private func save(_ window: NSWindow, _ name: String) throws {
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent(name))
    }

    @Test func rightFromTheRightColumnTurnsThePageInsteadOfThePocket() throws {
        let box = Box(), window = host(box)
        defer { window.close() }
        try press(124, in: window) // → TM03.
        try press(124, in: window) // → from the right column: page 2.
        #expect(box.category == .technicalMachines)
        try press(36, in: window); try press(36, in: window) // Open TM26 and use it.
        #expect(box.used == [.tm26])
    }

    /// HGSS bag context menu (`BagApp_PrepareContextMenu`, `sContextMenuDPadDestinations`): USE top left, GIVE below
    /// it, the two right slots empty, and the B cancel button reached by ← from GIVE. The cursor opens on USE.
    @Test func theItemMenuUsesGivesAndCancels() throws {
        let box = Box(), window = host(box, canGive: true)
        defer { window.close() }
        try press(36, in: window)
        try save(window, "held-item-bag-menu.png")
        try press(36, in: window) // USE.
        #expect(box.used == [.tm02] && box.given.isEmpty)
        try press(125, in: window); try press(36, in: window) // ↓ GIVE.
        #expect(box.given == [.tm02])
        try press(124, in: window); try press(36, in: window) // → the empty slot: nothing happens.
        #expect(box.used == [.tm02] && box.given == [.tm02])
        try press(124, in: window); try press(36, in: window) // → from the empty slot: cancel closes the menu.
        try press(36, in: window); try press(36, in: window) // Open again, USE.
        #expect(box.used == [.tm02, .tm02] && box.given == [.tm02])
    }

    /// Without USE the slot stays empty and the cursor still opens there, as in HGSS; ↓ reaches GIVE.
    @Test func anItemThatCannotBeUsedLeavesTheUseSlotEmpty() throws {
        let box = Box(), window = host(box, canAct: false, canGive: true)
        defer { window.close() }
        try press(36, in: window); try press(36, in: window)
        #expect(box.used.isEmpty && box.given.isEmpty)
        try press(125, in: window); try press(36, in: window)
        #expect(box.used.isEmpty && box.given == [.tm02])
    }

    /// The menu is drawn with the original bag sprites on DS rows 128-191: green slots (cell 22), the blue B button
    /// (cell 16) at (224, 176) and the red cursor frame (cell 23) around the selected slot.
    @Test func theItemMenuDrawsTheOriginalBagButtons() throws {
        let box = Box(), window = host(box, canGive: true)
        defer { window.close() }
        try press(36, in: window)
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let scale = CGFloat(image.width) / 512, measure = PixelMeasure(image)
        func at(_ x: CGFloat, _ y: CGFloat) -> NSColor? { measure.color(x: Int(x * 2 * scale), y: Int(y * 2 * scale)) }
        let green: (NSColor) -> Bool = { $0.greenComponent > $0.redComponent + 0.2 && $0.greenComponent > $0.blueComponent }
        let blue: (NSColor) -> Bool = { $0.blueComponent > $0.redComponent + 0.3 }
        #expect(at(20, 140).map(green) == true, "USE")
        #expect(at(20, 172).map(green) == true, "GIVE")
        #expect(at(116, 140).map(green) == false, "empty slot")
        #expect(at(204, 172).map(blue) == true, "cancel")
        let cursor = measure.rows(inColumns: Int(40 * 2 * scale)..<Int(56 * 2 * scale)) {
            $0.redComponent > $0.greenComponent + 0.4 && $0.redComponent > $0.blueComponent + 0.4 }
        #expect(cursor.contains { abs(CGFloat($0) / (2 * scale) - 131) < 2 }, "cursor frame on USE")
    }

    /// The Exp. Share has no USE and cannot be tossed (2026-12-06 user decision): GIVE and MOVE take the first two
    /// slots, so the cursor opens on GIVE and → reaches MOVE.
    @Test func theExpShareMenuOffersGiveThenMove() throws {
        let box = Box()
        box.category = .items
        let window = host(box, entries: [
            HGSSItemBrowser.Entry(item: .expShare, detail: "×1", explanation: "", actionTitle: "", canAct: false, canGive: true, heldQuantity: 1),
            HGSSItemBrowser.Entry(item: .heartScale, detail: "×1", explanation: "", actionTitle: "", canAct: false, canGive: true, heldQuantity: 1),
        ], canGive: true)
        defer { window.close() }
        try press(36, in: window)
        try save(window, "bag-exp-share-menu.png")
        try press(36, in: window) // GIVE.
        #expect(box.given == [.expShare])
        try press(124, in: window); try press(36, in: window) // → MOVE.
        try press(124, in: window); try press(36, in: window) // → the Heart Scale's slot.
        #expect(box.moved == ["\(InventoryItem.expShare.rawValue)→1"])
        #expect(box.tossed.isEmpty)
    }

    /// The "{item} — what to do?" window spans the screen's full width (user report 2026-12-03: margins on both sides).
    @Test func theItemMenuQuestionFillsTheWidth() throws {
        let box = Box(), window = host(box, canGive: true)
        defer { window.close() }
        try press(36, in: window)
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let scale = CGFloat(image.width) / 512, measure = PixelMeasure(image)
        // The window's white inside on its middle row, DS y 16, reaches within its frame of both screen edges.
        let row = Int(16 * 2 * scale)
        let white = (0..<image.width).filter { x in
            measure.color(x: x, y: row).map { min($0.redComponent, $0.greenComponent, $0.blueComponent) > 0.95 } == true
        }
        let left = try #require(white.first), right = try #require(white.last)
        #expect(CGFloat(left) / (2 * scale) < 4 && CGFloat(right) / (2 * scale) > 252, "\(left)…\(right)")
    }

    /// The longest bag description (Heart Scale, three lines) still fits the item menu's description window.
    @Test func theItemMenuFitsALongDescription() throws {
        let box = Box()
        box.category = .items
        let window = host(box, entries: [.init(item: .heartScale, detail: "×15", explanation: InventoryItem.heartScale.effectDescription,
            actionTitle: "사용한다", canAct: true, canGive: true, heldQuantity: 15)], canGive: true)
        defer { window.close() }
        try press(36, in: window)
        try save(window, "bag-item-menu-long-description.png")
    }

    /// Johto stage 3: King's Rock (longest Korean) and Metal Coat (longest English) held-item descriptions.
    @Test(arguments: [(InventoryItem.kingsRock, AppLanguage.korean), (.metalCoat, .english)])
    func theItemMenuFitsTheJohtoHeldItemDescriptions(item: InventoryItem, language: AppLanguage) throws {
        try L10n.with(language) {
            let box = Box()
            box.category = .items
            let window = host(box, entries: [.init(item: item, detail: "×1", explanation: item.effectDescription,
                actionTitle: L10n.t("사용한다"), canAct: false, canGive: true, heldQuantity: 1)], canGive: true)
            defer { window.close() }
            try press(36, in: window)
            try save(window, "bag-item-menu-\(item.rawValue)-\(language.rawValue).png")
        }
    }

    /// HGSS TRASH (`BagApp_ItemContextMenu_Trash`): → from USE reaches TRASH; the quantity box steps like the shop's
    /// (↑ +1), A asks "OK to throw away?", YES shows the result and the items leave when it is closed.
    @Test func trashChoosesACountAsksAndThrowsAway() throws {
        let box = Box(), window = medicineHost(box)
        defer { window.close() }
        try press(36, in: window)
        try save(window, "bag-item-menu.png")
        try press(124, in: window); try press(36, in: window) // Potion → TRASH.
        try press(126, in: window); try press(126, in: window) // 3.
        try save(window, "bag-trash-quantity.png")
        try press(36, in: window)
        try save(window, "bag-trash-confirm.png")
        try press(36, in: window) // YES.
        #expect(box.tossed.isEmpty)
        try save(window, "bag-trash-done.png")
        try press(36, in: window)
        #expect(box.tossed == ["potion×3"])
        try press(36, in: window) // Back on the list: Enter opens the item menu again.
        try press(36, in: window)
        #expect(box.used == [.potion])
    }

    /// One left: the question comes at once (`Pocket_GetQuantity == 1`); NO and Esc on the quantity box toss nothing.
    @Test func trashWithOneLeftAsksAtOnceAndNoKeepsIt() throws {
        let box = Box(), window = medicineHost(box)
        defer { window.close() }
        try press(124, in: window); try press(36, in: window); try press(124, in: window); try press(36, in: window) // Antidote → TRASH.
        try press(125, in: window); try press(36, in: window) // NO.
        #expect(box.tossed.isEmpty)
        try press(123, in: window); try press(36, in: window); try press(124, in: window); try press(36, in: window) // Potion → TRASH.
        try press(53, in: window) // Esc on the quantity box.
        try press(36, in: window); try press(36, in: window)
        #expect(box.tossed.isEmpty && box.used == [.potion])
    }

    /// HGSS MOVE (`BagApp_ItemContextMenu_Move`): slot 3 lifts the item, the arrows pick a slot and A inserts it there;
    /// B leaves the order as it was.
    @Test func moveInsertsTheItemAtTheChosenSlot() throws {
        let box = Box(), window = medicineHost(box)
        defer { window.close() }
        try press(36, in: window); try press(124, in: window); try press(125, in: window); try press(36, in: window) // MOVE.
        try press(124, in: window) // → Antidote's slot.
        try save(window, "bag-move.png")
        // HGSS move mode (`BagApp_SetCursorSpritePos_ItemsOnly`): on another item's slot the cursor is the round pointer
        // (cell 20) at the slot's top left, not a frame around the slot (user report 2026-12-06: the plate looked
        // shifted inside a red frame).
        do {
            let view = try #require(window.contentView)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let image = try #require(bitmap.cgImage)
            let scale = CGFloat(image.width) / 512, measure = PixelMeasure(image)
            let red: (NSColor) -> Bool = { $0.redComponent > $0.greenComponent + 0.4 && $0.redComponent > $0.blueComponent + 0.4 }
            let frame = measure.rows(inColumns: Int(400 * scale)..<Int(500 * scale), where: red)
                .filter { CGFloat($0) / scale > 56 && CGFloat($0) / scale < 160 }
            #expect(frame.isEmpty, "red frame across the target slot, rows \(frame.count)")
            let pointer = measure.rows(inColumns: Int(262 * scale)..<Int(316 * scale), where: red)
                .filter { CGFloat($0) / scale > 56 && CGFloat($0) / scale < 160 }
            #expect(!pointer.isEmpty, "no round pointer at the target slot's top left")
        }
        // `sMoveModeFillBgParam` clears the slots past the last item: no dotted outline on the bottom-right slot.
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let scale = CGFloat(image.width) / 512, measure = PixelMeasure(image)
        let outline = measure.rows(inColumns: Int(270 * scale)..<Int(500 * scale)) { $0.blueComponent > 0.6 }
            .filter { CGFloat($0) / scale > 228 && CGFloat($0) / scale < 312 }
        #expect(outline.isEmpty, "empty slot outline rows \(outline.count)")
        try press(36, in: window)
        #expect(box.moved == ["potion→1"])
        try press(36, in: window); try press(124, in: window); try press(125, in: window); try press(36, in: window)
        try press(53, in: window) // B cancels.
        #expect(box.moved == ["potion→1"])
    }

    @Test func downFromTheBottomRowChangesPages() throws {
        let box = Box(), window = host(box)
        defer { window.close() }
        try press(125, in: window); try press(125, in: window); try press(125, in: window) // ↓ past TM17: page arrows.
        try press(124, in: window) // → next page.
        try save(window, "bag-focus-pages.png")
        try press(126, in: window) // ↑ back to the grid on page 2.
        try press(36, in: window); try press(36, in: window)
        #expect(box.used == [.tm26] && box.category == .technicalMachines)
    }

    @Test func upFromTheTopRowReachesThePocketIcons() throws {
        let box = Box(), window = host(box)
        defer { window.close() }
        try press(124, in: window) // → TM03 stays on the TM pocket.
        #expect(box.category == .technicalMachines)
        try press(126, in: window) // ↑ past the top row: pocket icons.
        try save(window, "bag-focus-pockets.png")
        try press(124, in: window) // → next pocket.
        #expect(box.category != .technicalMachines)
    }
}

/// docs/specs/2026-12-02-capture-nickname-question.md: the HGSS battle screen asks for a nickname after a catch.
@MainActor
struct CaptureNicknameQuestionTests {
    private final class Box { var cursor = 0; var answers: [String] = [] }

    private func host(_ box: Box) async throws -> NSWindow {
        let question = HGSSNicknameQuestion(name: "에레브", cursor: Binding(get: { box.cursor }, set: { box.cursor = $0 }), animates: false,
                                            onYes: { box.answers.append("yes") }, onNo: { box.answers.append("no") }) {
            Color.red.frame(width: 160, height: 160)
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 768), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: question.environment(\.hgssAssetBundle, Bundle(for: Box.self)))
        window.contentView?.layoutSubtreeIfNeeded()
        // The fade-in clears in `.task`, which macOS 14 does not run while a test spins the run loop.
        try await Task.sleep(for: .milliseconds(300))
        return window
    }

    private func press(_ keyCode: UInt16, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        #expect(GameKeyboardRouter.shared.route(event, in: window))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    /// Task_GetPokemon: the caught Pokémon alone at DS (128, 72) over the battle background, the question in the battle
    /// message window, and BATTLE_MENU_YES_NO's two buttons at DS y 40–96 and 112–168 on the lower screen.
    @Test func questionUsesTheBattleScreens() async throws {
        let window = try await host(Box())
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let measure = PixelMeasure(image)
        let scale = CGFloat(image.width) / 512
        func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? { measure.color(x: Int(x * scale), y: Int(y * scale)) }
        let sprite = try #require(color(256, 144))
        #expect(sprite.redComponent > sprite.greenComponent + 0.3, "\(sprite)")
        // The battle background, not the blank paper the old question used.
        let sky = try #require(color(40, 40))
        #expect(abs(sky.redComponent - sky.blueComponent) > 0.02 || sky.greenComponent < 0.9, "\(sky)")
        // ov12_02237D00 reloads BG3 without BattleSystem_SetBackground's platforms: the field's light green, not the
        // enemy platform's dark green (99, 214, 132), at DS (240, 88) (user report 2026-12-03).
        let field = try #require(color(480, 176))
        #expect(field.redComponent > 0.6, "\(field)")
        // Left of each label, inside the button (DS x 8–248).
        for y: CGFloat in [384 + 136, 384 + 280] {
            let button = try #require(color(100, y))
            #expect(button.blueComponent > button.redComponent + 0.2, "button at \(y): \(button)")
        }
        let gap = try #require(color(100, 384 + 208))
        #expect(abs(gap.blueComponent - gap.redComponent) < 0.05, "gap: \(gap)")
    }

    @Test func arrowsEnterAndEscapeAnswer() async throws {
        var box = Box()
        var window = try await host(box)
        try press(36, in: window)
        #expect(box.answers == ["yes"])
        box = Box(); window = try await host(box)
        try press(125, in: window)
        #expect(box.cursor == 1)
        try press(36, in: window)
        #expect(box.answers == ["no"])
        box = Box(); window = try await host(box)
        try press(53, in: window)
        #expect(box.answers == ["no"])
    }
}
