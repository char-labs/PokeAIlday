import AppKit
import Foundation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class TradeNoticeResources: NSObject {}

/// Spec 2026-12-07-wild-pikachu-volt-tackle: the bottom strip says why a Volt Tackle Pokémon is not offered to an older app.
@MainActor
struct HGSSTradeNoticeLayoutTests {
    private let white: (NSColor) -> Bool = { $0.redComponent > 0.95 && $0.greenComponent > 0.95 && $0.blueComponent > 0.95 }

    /// Rows holding white lettering, grouped into lines.
    private func lines(_ rows: [Int]) -> [ClosedRange<Int>] {
        rows.reduce(into: [ClosedRange<Int>]()) { result, row in
            if let last = result.last, row == last.upperBound + 1 { result[result.count - 1] = last.lowerBound...row }
            else { result.append(row...row) }
        }
    }

    private func registerFonts(_ bundle: Bundle) throws {
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    @Test(arguments: [AppLanguage.korean, .english]) func voltTackleNoticeKeepsTwoFullSizeLines(language: AppLanguage) throws {
        let bundle = Bundle(for: TradeNoticeResources.self)
        try registerFonts(bundle)
        try L10n.with(language) {
            let gold = TradeCenterTests.Player("Gold", starter: "Squirtle", seed: 1)
            let lyra = TradeCenterTests.Player("Lyra", starter: "Charmander", seed: 2)
            var pikachu = GamePokemon(species: "Pikachu", level: 25)
            var random = LocalBattleRandom(state: 3)
            pikachu.refreshLocalStats(random: &random)
            pikachu.moves[0] = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == LocalWildEncounterPolicy.voltTackleMoveID })
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(gold.game)) as? [String: Any])
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pikachu] + gold.game.pokemon))
            json["activeID"] = pikachu.id.uuidString
            gold.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            gold.link.other = lyra.link; lyra.link.other = gold.link
            gold.center.open(); lyra.center.open()
            gold.center.request(try #require(lyra.game.tradeTrainer))
            // An app from before this change answers without `acceptsVoltTackle`.
            lyra.link.send(.accept(try #require(lyra.game.tradeTrainer), previewsFocus: true))
            #expect(gold.center.session?.phase == .choosing && gold.center.session?.peerAcceptsVoltTackle == false)

            let screen = HGSSTradeScreen(center: gold.center, game: gold.game,
                icon: { _, size in AnyView(Circle().fill(HGSS.ink.opacity(0.25)).frame(width: size, height: size)) },
                sprite: { _ in nil }, onClose: {})
                .environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light)
            let host = NSHostingView(rootView: screen)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            // Enter on the first card, the Volt Tackle Pikachu.
            let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(enter, in: window))
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            #expect(gold.center.session?.myOffer == nil)

            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let image = try #require(bitmap.cgImage)
            var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
            let directory = AuditOutput.directory(root: root)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("trade-volt-tackle-update-notice-\(language.rawValue).png"))

            // The strip is 496×44 pt at (8, 336); its text starts at the left edge.
            let scale = CGFloat(image.width) / 512
            let px = { (value: CGFloat) in Int(value * scale) }
            // Columns left of the 교환한다 button, which starts near x 355 pt in English.
            let stripLines = lines(PixelMeasure(image).rows(inColumns: px(8)..<px(350), where: white).filter((px(336)..<px(380)).contains))

            // Each line drawn alone at the strip's lettering, never shrunk: same height (descenders differ per line).
            let notice = L10n.t("상대가 앱을 업데이트하면\n이 포켓몬을 받을 수 있어요.").components(separatedBy: "\n")
            let fullHeights = try notice.map { line -> Int in
                let reference = ImageRenderer(content: Text(line).font(HGSS.font(HGSS.ds(9))).foregroundStyle(Color.white)
                    .fixedSize().padding(4).background(Color.black))
                reference.scale = scale
                let alone = try #require(reference.cgImage)
                return try #require(lines(PixelMeasure(alone).rows(inColumns: 0..<alone.width, where: white)).first).count
            }

            #expect(stripLines.count == 2, "strip lines \(stripLines)")
            for (line, full) in zip(stripLines, fullHeights) {
                #expect(abs(line.count - full) <= 1, "line \(line) vs full-size height \(full)")
            }
        }
    }

    /// Johto stage 3 (spec 2026-12-17 Johto §3): before confirming, the strip says the received Pokémon evolves and its held item is used up.
    @Test(arguments: [AppLanguage.korean, .english]) func heldItemTradeEvolutionNoticeKeepsTwoFullSizeLines(language: AppLanguage) throws {
        let bundle = Bundle(for: TradeNoticeResources.self)
        try registerFonts(bundle)
        try L10n.with(language) {
            let gold = TradeCenterTests.Player("Gold", starter: "Squirtle", seed: 1)
            let lyra = TradeCenterTests.Player("Lyra", starter: "Charmander", seed: 2)
            // The longest pair: Porygon → Porygon2 holding the Up-Grade, King's Rock in English.
            var porygon = GamePokemon(species: language == .english ? "Slowpoke" : "Porygon", level: 30)
            var random = LocalBattleRandom(state: 3)
            porygon.refreshLocalStats(random: &random)
            porygon.heldItem = (language == .english ? InventoryItem.kingsRock : .upGrade).heldID
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(lyra.game)) as? [String: Any])
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([porygon] + lyra.game.pokemon))
            json["activeID"] = porygon.id.uuidString
            lyra.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            gold.link.other = lyra.link; lyra.link.other = gold.link
            gold.center.open(); lyra.center.open()
            gold.center.request(try #require(lyra.game.tradeTrainer))
            lyra.center.accept()
            #expect(lyra.center.offer(porygon.id) == nil)
            #expect(gold.center.offer(try #require(gold.game.activeID)) == nil)
            #expect(gold.center.session?.theirOffer?.heldItem == porygon.heldItem)

            let screen = HGSSTradeScreen(center: gold.center, game: gold.game,
                icon: { _, size in AnyView(Circle().fill(HGSS.ink.opacity(0.25)).frame(width: size, height: size)) },
                sprite: { _ in nil }, onClose: {})
                .environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light)
            let host = NSHostingView(rootView: screen)
            host.frame = NSRect(x: 0, y: 0, width: 512, height: 384)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let image = try #require(bitmap.cgImage)
            var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
            let directory = AuditOutput.directory(root: root)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("trade-held-item-evolution-notice-\(language.rawValue).png"))

            let scale = CGFloat(image.width) / 512
            let px = { (value: CGFloat) in Int(value * scale) }
            // The 교환한다 button starts near x 305 pt in Korean; the notice keeps at least 16 pt clear of it.
            let stripLines = lines(PixelMeasure(image).rows(inColumns: px(8)..<px(300), where: white).filter((px(336)..<px(380)).contains))
            #expect(stripLines.count == 2, "strip lines \(stripLines)")
            let rightmost = PixelMeasure(image).columns(inRows: px(338)..<px(378), where: white).filter { $0 < px(300) }.max() ?? 0
            #expect(rightmost < px(289), "notice reaches x \(CGFloat(rightmost) / scale)")
        }
    }
}
