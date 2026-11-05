import AppKit
import CoreText
import ImageIO
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class HGSSAuditResources: NSObject {}

/// Offscreen only: no NSWindow, NSApplication.run, or production application launch.
@MainActor
@Suite(.serialized)
struct HGSSVisualAuditTests {
    @Test func learningChoicesAndElementalEffectsFitOffscreen() throws {
        let bundle = try resources()
        let pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pokemon)) as? [String: Any])
        func move(_ id: Int, _ name: String, _ display: String, _ power: Int, _ pp: Int) -> [String: Any] {
            ["moveId": id, "name": name, "displayName": display, "type": "grass", "damageClass": power == 0 ? "status" : "physical",
             "power": power, "pp": pp, "maxPP": pp, "basePP": pp, "ppUps": 0, "supported": true]
        }
        object["moves"] = [move(33, "Tackle", "몸통박치기", 35, 35), move(45, "Growl", "울음소리", 0, 40),
            move(73, "Leech Seed", "씨뿌리기", 0, 10), move(22, "Vine Whip", "덩굴채찍", 35, 15)]
        object["learning"] = ["catalogVersion": "hgss-battle-v1", "level": 25, "species": 1, "processed": [33,45,73,22],
            "pending": [move(75, "Razor Leaf", "잎날가르기", 55, 25)]]
        let learned = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: object))
        let pending = try #require(learned.learning?.pending.first)
        try render(MoveLearningPanel(pokemon: learned, move: pending, onLearn: { _, _ in }, onLater: {}), name: "move-learning")
        let catalog = try #require(BattleAnimationCatalog.load(bundle: bundle))
        let image = try pokemonSprite(bundle)
        for (name, effect) in [("Ember", "flame"), ("Water Gun", "water"), ("Thunderbolt", "electric"), ("Vine Whip", "leaf"), ("Ice Beam", "ice"), ("Psychic", "psychic")] {
            let value = BattlePresentation(id: UUID(), player: pokemon, opponent: pokemon, events: [
                .init(kind: "move", side: "player", hpBefore: 70, hpAfter: 50, maxHP: 70, move: name),
            ])
            let frame = BattleTimeline(value, catalog: catalog, reducedMotion: false).frame(at: 20)
            #expect(frame.effect == effect)
            try render(HGSSBattleScene(frame: frame, sprite: { _ in image }), name: "battle-\(effect)")
        }
    }
    @Test func battleImpactAndRecoveryRenderOffscreen() throws {
        let bundle = try resources()
        let image = try pokemonSprite(bundle)
        let player = GamePokemon(species: "Bulbasaur", level: 25)
        let opponent = GamePokemon(species: "Bulbasaur", level: 20)
        let catalog = try #require(BattleAnimationCatalog.load(bundle: bundle))
        #expect(catalog.profile(for: "Tackle").lunge == 12)
        #expect(catalog.profile(for: "Unknown").lunge == 0)
        #expect(catalog.profile(for: "Wing Attack").effect == "wing")
        let presentation = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: 60, hpAfter: 40, maxHP: 60, move: "Tackle"),
            .init(kind: "recovery", side: "player", hpBefore: 40, hpAfter: 60, maxHP: 70, move: "상처약"),
        ])
        let timeline = BattleTimeline(presentation, catalog: catalog, reducedMotion: false)
        for (name, index) in [("battle-impact", 18), ("battle-recovery", 60)] {
            let frame = timeline.frame(at: index)
            let view = VStack(spacing: 0) {
                HGSSBattleScene(frame: frame, sprite: { _ in image })
                Text(frame.message).font(HGSS.text(.secondary)).frame(maxWidth: .infinity, minHeight: 44).background(.white)
                Spacer()
            }.background(HGSS.paper).environment(\.hgssAssetBundle, bundle)
            try render(view, name: name)
        }
        let wing = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: 60, hpAfter: 40, maxHP: 60, move: "Wing Attack"),
        ])
        try render(HGSSBattleScene(frame: BattleTimeline(wing, catalog: catalog, reducedMotion: false).frame(at: 24),
            sprite: { _ in image }), name: "battle-wing")
        let demo = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: 60, hpAfter: 40, maxHP: 60, move: "Tackle"),
            .init(kind: "move", side: "opponent", hpBefore: 70, hpAfter: 55, maxHP: 70, move: "Tackle"),
        ])
        let demoTimeline = BattleTimeline(demo, catalog: catalog, reducedMotion: false)
        let indices = Array(stride(from: 0, through: demoTimeline.totalFrames, by: 4))
        let gifURL = try artifactDirectory().appendingPathComponent("battle-demo.gif")
        let destination = try #require(CGImageDestinationCreateWithURL(gifURL as CFURL, "com.compuserve.gif" as CFString, indices.count, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for index in indices {
            let frame = demoTimeline.frame(at: index)
            let view = VStack(spacing: 0) {
                HGSSBattleScene(frame: frame, sprite: { _ in image })
                Text(frame.message).font(HGSS.text(.secondary)).frame(maxWidth: .infinity, minHeight: 44).background(.white)
                Spacer()
                Text("배틀 연출 예시").font(HGSS.text(.secondary)).padding(12)
            }.frame(width: 512, height: 384).background(HGSS.paper).environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let cg = try #require(renderer.cgImage)
            CGImageDestinationAddImage(destination, cg,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 4.0 / 60]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
    }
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
                    Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit().frame(width: 64, height: 64)
                }
            }
            Spacer(minLength: 0)
            HGSSPromptBar(text: "포켓몬을 선택해 주세요.", onBack: {})
        }
        .padding(8).background(HGSS.aqua)
        try render(view, name: "party")
    }

    @Test func keyboardHelpFitsTheGameCanvasOffscreen() throws {
        _ = try resources()
        try render(HGSSKeyboardHelp(onClose: {}), name: "keyboard-help")
    }

    @Test func gameShellKeepsTheFullCanvasOffscreen() throws {
        let bundle = try resources()
        let sprite = try pokemonSprite(bundle)
        let pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        let party = VStack {
            HGSSPartyGrid(maximum: 6) { index in
                HGSSPartyCard(pokemon: pokemon, isSelected: index == 0, isActive: index == 0) {
                    Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit().frame(width: 64, height: 64)
                }
            }
            Spacer(minLength: 0)
            HGSSPromptBar(text: "포켓몬을 선택해 주세요.", onBack: {})
        }.padding(8).background(HGSS.aqua)
        let shell = HGSSGameShell(onClose: {}) { party }
        let image = try render(shell, name: "game-panel-party", size: HGSSGameShell<EmptyView>.size)
        let bitmap = NSBitmapImageRep(cgImage: image)
        let title = try #require(bitmap.colorAt(x: 169, y: 12)?.usingColorSpace(.deviceRGB))
        #expect(title.greenComponent < 0.4)
        let canvas = try #require(bitmap.colorAt(x: 165, y: 219)?.usingColorSpace(.deviceRGB))
        #expect(canvas.greenComponent > 0.7)
        let items: [InventoryItem] = [.potion, .superPotion, .hyperPotion, .maxPotion, .antidote, .iceHeal]
        let shop = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
            entries: items.map { .init(item: $0, detail: "¥1200", explanation: "포켓몬이나 기술을 골라 사용하세요.",
                                      actionTitle: "구입", canAct: true) },
            money: 3000, notice: nil, emptyMessage: "도구가 없습니다.", emptyAction: nil, onCancel: {}, action: { _ in })
            .environment(\.hgssAssetBundle, bundle)
        let shopImage = try render(HGSSGameShell(onClose: {}) { shop }, name: "game-panel-shop", size: HGSSGameShell<EmptyView>.size)
        let shopBitmap = NSBitmapImageRep(cgImage: shopImage)
        let shopTitle = try #require(shopBitmap.colorAt(x: 270, y: 20)?.usingColorSpace(.deviceRGB))
        #expect(shopTitle.greenComponent < 0.4)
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
    private func render<V: View>(_ view: V, name: String, size: CGSize = HGSS.Metrics.canvas) throws -> CGImage {
        let content = view.environment(\.colorScheme, .light).buttonStyle(HGSSButtonStyle())
            .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(ceil(size.width)) && image.height == Int(ceil(size.height)))
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        let directory = try artifactDirectory()
        try data.write(to: directory.appendingPathComponent("\(name).png"))
        return image
    }

    private func artifactDirectory() throws -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = root.appendingPathComponent("docs/generated/hgss-audit", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
