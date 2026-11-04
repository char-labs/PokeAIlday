import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class HGSSAuditResources: NSObject {}

/// Offscreen only: no NSWindow, NSApplication.run, or production application launch.
@MainActor
@Suite(.serialized)
struct HGSSVisualAuditTests {
    @Test func itemScreensFitTheDSCanvas() throws {
        let bundle = try resources()
        let items: [InventoryItem] = [.potion, .superPotion, .hyperPotion, .maxPotion, .antidote, .iceHeal]
        for isShop in [false, true] {
            let view = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
                entries: items.map { .init(item: $0, detail: isShop ? "¥1200" : "×12",
                    explanation: "포켓몬이나 기술을 골라 사용하세요.", actionTitle: "사용", canAct: true) },
                money: isShop ? 3000 : nil, notice: nil, emptyMessage: "도구가 없습니다.",
                emptyAction: nil, onCancel: {}, action: { _ in })
                .environment(\.hgssAssetBundle, bundle)
            let image = try render(view, name: isShop ? "shop" : "bag")
            let bitmap = NSBitmapImageRep(cgImage: image)
            // All three reference rows must be present at the expected vertical bands.
            for y in [90, 170, 250] {
                let color = try #require(bitmap.colorAt(x: 240, y: y)?.usingColorSpace(.deviceRGB))
                #expect(color.redComponent > 0.95 && color.greenComponent > 0.95 && color.blueComponent > 0.95)
            }
        }
    }

    @Test func summaryFitsTheDSCanvas() throws {
        let bundle = try resources()
        let pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        let view = PartyPokemonSummaryView(pokemon: pokemon, sprite: try pokemonSprite(bundle), isActive: false,
            onBack: {}, onHeal: {}, onChooseActive: {}, canChooseActive: true, page: .stats)
        try render(view, name: "summary-stats")
    }

    @Test func fullPartyFitsWithoutCompressingSlots() throws {
        let bundle = try resources()
        let sprite = try pokemonSprite(bundle)
        var pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        pokemon.hp = 12
        let view = VStack {
            HGSSPartyGrid(maximum: 6) { index in
                HGSSPartyCard(pokemon: pokemon, isSelected: index == 0, isActive: index == 0) {
                    Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit().frame(width: 48, height: 40)
                }
            }
            Spacer(minLength: 0)
            HGSSPromptBar(text: "포켓몬을 선택해 주세요.", onBack: {})
        }
        .padding(8).background(HGSS.aqua)
        try render(view, name: "party")
    }

    private func pokemonSprite(_ bundle: Bundle) throws -> NSImage {
        let png = try #require(bundle.url(forResource: "1", withExtension: "png"))
        let json = try #require(bundle.url(forResource: "1", withExtension: "json"))
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any])
        let textures = try #require(object["textures"] as? [[String: Any]])
        let frames = try #require(textures.first?["frames"] as? [[String: Any]])
        let rect = try #require(frames.first?["frame"] as? [String: Int])
        let source = try #require(NSImage(contentsOf: png)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let x = try #require(rect["x"])
        let y = try #require(rect["y"])
        let width = try #require(rect["w"])
        let height = try #require(rect["h"])
        let crop = try #require(source.cropping(to: CGRect(x: x, y: y, width: width, height: height)))
        return NSImage(cgImage: crop, size: NSSize(width: crop.width, height: crop.height))
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: HGSSAuditResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        for name in ["Galmuri11-Regular", "Galmuri9-Regular"] {
            let font = CTFontCreateWithName(name as CFString, 22, nil)
            #expect(CTFontCopyPostScriptName(font) as String == name)
        }
        for item in InventoryItem.allCases {
            // Mapping is checked through the same sprite name production views use.
            let url = try #require(bundle.url(forResource: item.hgssSpriteName, withExtension: "png"))
            let image = try #require(NSImage(contentsOf: url))
            #expect(image.size.width == 30 && image.size.height == 30)
        }
        return bundle
    }

    @discardableResult
    private func render<V: View>(_ view: V, name: String) throws -> CGImage {
        let content = view.environment(\.colorScheme, .light).buttonStyle(HGSSButtonStyle())
            .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == 512 && image.height == 384)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = root.appendingPathComponent("docs/generated/hgss-audit", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("\(name).png"))
        return image
    }
}
