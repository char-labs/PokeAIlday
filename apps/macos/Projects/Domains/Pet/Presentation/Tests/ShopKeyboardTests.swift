import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class ShopKeyboardResources: NSObject {}

@MainActor
struct ShopKeyboardTests {
    @Test func shopMovesBySlotPagesAtEdgesAndSelectsReturn() throws {
        let items = Array(InventoryItem.allCases.prefix(7))
        #expect(items.count == 7)
        var purchases: [InventoryItem] = []
        var returns = 0
        let browser = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.balls),
            entries: items.map { .init(item: $0, detail: HGSSCurrency.yen.amount(100), explanation: "설명", actionTitle: "구입", canAct: true) },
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

    @Test func quantityStepsLikeTheHGSSShop() {
        let step = { (quantity: Int, key: GameKey) in HGSSItemBrowser.step(quantity, key: key, maximum: 15) }
        #expect(step(1, .up) == 2)
        #expect(step(15, .up) == 1)
        #expect(step(1, .down) == 15)
        #expect(step(3, .right) == 13)
        #expect(step(13, .right) == 15)
        #expect(step(13, .left) == 3)
        #expect(step(3, .left) == 1)
    }

    @Test func quantityArrowsWrapAtBothEndsLikeTheHGSSTouchScreen() {
        let tap = { (quantity: Int, delta: Int) in HGSSItemBrowser.tap(quantity, by: delta, maximum: 15) }
        #expect(tap(3, 10) == 13)
        #expect(tap(13, 10) == 15)
        #expect(tap(15, 10) == 1)
        #expect(tap(13, -10) == 3)
        #expect(tap(3, -10) == 1)
        #expect(tap(1, -10) == 15)
        #expect(tap(15, 1) == 1 && tap(1, -1) == 15)
    }

    /// Same keys on the hand-drawn fallback and on the original-artwork screen.
    @Test(arguments: [false, true]) func shopEntryWithACeilingAsksQuantityThenConfirms(artwork: Bool) throws {
        var bought: [(InventoryItem, Int)] = []
        let bundle = artwork ? Bundle(for: ShopKeyboardResources.self) : Bundle.main
        #expect(HGSSShopScreen.isAvailable(in: bundle) == artwork)
        let browser = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.balls),
            entries: [.init(item: .pokeBall, detail: HGSSCurrency.yen.amount(200), explanation: "설명", actionTitle: "구입", canAct: true,
                            maximumQuantity: 15, unitPrice: 200)],
            money: 3000, notice: L10n.t("이제 프렌들리숍에서 진화의 돌을 살 수 있어요."), emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
            onPurchase: { bought.append(($0, $1)) })
            .environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: browser)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        try press(36)  // Dismiss the shop opening notice.
        #expect(bought.isEmpty)
        try press(36)  // Open the quantity box.
        try press(124) // ×11
        try press(126) // ×12
        try press(36)  // Confirmation, YES selected.
        try press(53)  // Back to the quantity box.
        try press(125) // ×11
        try press(36)
        try press(36)
        #expect(bought.map(\.0) == [.pokeBall] && bought.map(\.1) == [11])
    }
}
