import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Field bag arrows: ← → stay inside the item grid and turn the page at its edges; ↑ past the top row reaches the
/// pocket icons, ↓ past the bottom row the page arrows.
@MainActor
struct BagKeyboardNavigationTests {
    private final class Box { var category = InventoryCategory.technicalMachines; var used: [InventoryItem] = [] }
    private let machines: [InventoryItem] = [.tm02, .tm03, .tm06, .tm13, .tm17, .tm19, .tm26, .tm29]

    private func host(_ box: Box) -> NSWindow {
        let entries = machines.map { HGSSItemBrowser.Entry(item: $0, detail: "×1", explanation: "", actionTitle: "사용한다", canAct: true) }
        let browser = HGSSItemBrowser(categories: InventoryCategory.bagPockets,
            category: Binding(get: { box.category }, set: { box.category = $0 }),
            entries: entries, money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {},
            action: { box.used.append($0) })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: browser)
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
