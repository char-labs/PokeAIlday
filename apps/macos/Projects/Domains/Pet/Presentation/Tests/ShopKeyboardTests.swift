import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
struct ShopKeyboardTests {
    @Test func shopMovesBySlotPagesAtEdgesAndSelectsReturn() throws {
        let items = Array(InventoryItem.allCases.prefix(7))
        #expect(items.count == 7)
        var purchases: [InventoryItem] = []
        var returns = 0
        let browser = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.balls),
            entries: items.map { .init(item: $0, detail: "100원", explanation: "설명", actionTitle: "구입", canAct: true) },
            money: 10000, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: { returns += 1 },
            action: { purchases.append($0) })
        let host = NSHostingView(rootView: browser)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }

        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            settle()
        }
        settle()
        try press(124) // Right column, first row.
        try press(125) // Right column, second row.
        try press(123) // Left column, second row.
        try press(126) // Left column, first row.
        try press(125) // Left column, second row.
        try press(36)
        try press(36)
        #expect(purchases == [items[2]])
        try press(53)
        try press(124) // Right column, second row.
        try press(124) // Next page.
        try press(124) // Empty right slot.
        try press(36)
        try press(123) // Confirmation owns Left.
        try press(124) // Confirmation owns Right.
        try press(36)
        #expect(purchases == [items[2], items[6]])
        try press(53)
        try press(123) // Previous page, first slot.
        try press(123) // First page boundary.
        try press(125)
        try press(125)
        try press(125) // Return button.
        try press(126) // Back to the last selected slot.
        try press(36)
        try press(36)
        #expect(purchases == [items[2], items[6], items[4]])
        try press(53)
        try press(125)
        try press(36)
        #expect(returns == 1)
    }
}
