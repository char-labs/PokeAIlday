import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
struct ShopKeyboardTests {
    @Test func shopPagesWithArrowsAndConfirmationKeepsInputOwnership() throws {
        let items = Array(InventoryItem.allCases.prefix(7))
        #expect(items.count == 7)
        var purchases: [InventoryItem] = []
        let browser = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.balls),
            entries: items.map { .init(item: $0, detail: "100원", explanation: "설명", actionTitle: "구입", canAct: true) },
            money: 10000, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {},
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
        try press(124) // Right: next page.
        try press(124) // Stay on the last, partial page.
        try press(36) // Open the item confirmation.
        try press(123) // Left belongs to Cancel, not paging.
        try press(124) // Right selects Buy on the same confirmation.
        try press(36)
        #expect(purchases == [items[6]])
        try press(53)
        try press(123)
        try press(123) // Stay on the first page.
        try press(125) // Down visits the adjacent product, including the right column.
        try press(123) // A blocked previous page preserves the selected product.
        try press(36)
        try press(36)
        #expect(purchases == [items[6], items[1]])
    }
}
