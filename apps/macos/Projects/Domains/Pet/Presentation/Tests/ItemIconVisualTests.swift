import AppKit
@testable import PetDomain
@testable import PetPresentation
import SwiftUI
import Testing

private final class ItemIconResources: NSObject {}

@MainActor
struct ItemIconVisualTests {
    /// HGSS draws the whole 32×32 item_icon OBJ centred on its sprite position (cell OAM at -16, -16).
    /// The shop's first slot sits at DS (22, 59); every icon pixel must be one 2×2 block of the original.
    @Test func shopSlotDrawsTheOriginalIconPixelForPixel() throws {
        let bundle = Bundle(for: ItemIconResources.self)
        let url = try #require(bundle.url(forResource: InventoryItem.fireStone.hgssSpriteName, withExtension: "png"))
        let source = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
        #expect(source.pixelsWide == 32 && source.pixelsHigh == 32)
        let browser = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.items),
            entries: [.init(item: .fireStone, detail: HGSSCurrency.yen.amount(4200), explanation: "설명", actionTitle: "구입", canAct: true)],
            money: 5000, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in }, showsAction: false)
            .environment(\.hgssAssetBundle, bundle)
        let renderer = ImageRenderer(content: browser)
        renderer.scale = 1
        let measure = PixelMeasure(try #require(renderer.cgImage))
        let origin = CGPoint(x: 22 * 2 - 32, y: 59 * 2 - 32)
        var mismatches = 0
        for y in 0..<32 {
            for x in 0..<32 {
                guard let expected = source.colorAt(x: x, y: y), expected.alphaComponent == 1 else { continue }
                for (dx, dy) in [(0, 0), (1, 1)] {
                    let actual = measure.color(x: Int(origin.x) + x * 2 + dx, y: Int(origin.y) + y * 2 + dy)
                    let rgb = expected.usingColorSpace(.sRGB)!
                    if let actual, abs(actual.redComponent - rgb.redComponent) < 0.04,
                       abs(actual.greenComponent - rgb.greenComponent) < 0.04,
                       abs(actual.blueComponent - rgb.blueComponent) < 0.04 { continue }
                    mismatches += 1
                }
            }
        }
        #expect(mismatches == 0)
    }
}
