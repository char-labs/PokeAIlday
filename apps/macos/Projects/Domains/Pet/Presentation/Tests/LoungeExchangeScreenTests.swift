import AppKit
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

/// 2026-11-30 report: talking to a BP clerk opened the yen Friendly Shop. The full-panel item canvas drew the shop for
/// every destination but the bag, so the BP exchange never showed.
@MainActor
struct LoungeExchangeScreenTests {
    /// The balance box at the top: "소지금 5000원" in the shop, "BP 500 BP" in the exchange.
    private func balance<V: View>(_ view: V) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: view.frame(width: 512, height: 384).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: 512, height: 64)))
        return NSBitmapImageRep(cgImage: image)
    }

    /// Share of pixels that differ; two renders of the same screen differ by a few anti-aliased pixels at most.
    private func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        var changed = 0
        for x in 0..<a.pixelsWide { for y in 0..<a.pixelsHigh where a.colorAt(x: x, y: y) != b.colorAt(x: x, y: y) { changed += 1 } }
        return Double(changed) / Double(a.pixelsWide * a.pixelsHigh)
    }

    @Test func theExchangeCanvasDrawsTheBPExchangeNotTheShop() throws {
        var game = LinkBattleCenterTests.Player("Gold", party: [("Bulbasaur", 5)]).game
        game.battlePoints = 500
        let view = PetView(tokenUsageStore: FakeLinkStore(game: game, center: nil))
        let exchange = try balance(view.exchangeContent), shop = try balance(view.storeContent)
        #expect(difference(exchange, shop) > 0.02)
        #expect(difference(try balance(view.itemCanvasContent(for: .exchange)), exchange) < 0.005)
        #expect(difference(try balance(view.itemCanvasContent(for: .store)), shop) < 0.005)
    }
}
