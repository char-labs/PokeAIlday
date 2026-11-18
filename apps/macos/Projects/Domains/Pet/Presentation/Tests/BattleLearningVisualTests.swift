import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

private final class LearningVisualResources: NSObject {}

@MainActor
struct BattleLearningVisualTests {
    @Test func learnedMoveReceiptAlignsVisibleKoreanInkOnBothLines() throws {
        let bundle = Bundle(for: LearningVisualResources.self)
        let font = try #require(bundle.url(forResource: "Galmuri11", withExtension: "ttf"))
        CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        let box = HGSSBattleMessageBox(text: "리자드는\n용의분노를 배웠다!")
        let image = try #require(ImageRenderer(content: box).cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        func inkStart(_ rows: Range<Int>) -> Int? {
            (20..<60).first { x in
                rows.contains { y in
                    guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                    return pixel.redComponent < 0.38 && pixel.greenComponent < 0.40 && pixel.blueComponent < 0.42
                }
            }
        }
        let first = try #require(inkStart(14..<42))
        let second = try #require(inkStart(42..<74))
        #expect(first == second)
    }

    @Test func learningAnswerLabelsStayInPlaceWhenSelectionChanges() throws {
        let bundle = Bundle(for: LearningVisualResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold"] {
            let font = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        }
        let pokemon = GamePokemon(species: "Charmander", level: 16)
        let move = try #require(LocalMoveCatalog.data.moves.first(where: { $0.moveId == 82 }))
        let bitmaps = try [true, false].map { selectsYes in
            let panel = MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .confirmForget(0), selectsYes: selectsYes))
                .environment(\.colorScheme, .light)
            let bitmap = NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: panel).cgImage))
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("poke-dialogue-choice-\(selectsYes).png")
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
            return bitmap
        }
        func ink(_ bitmap: NSBitmapImageRep, x: Range<Int>, y: Range<Int>) -> [Bool] {
            y.flatMap { row in x.map { column in
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.deviceRGB) else { return false }
                return color.alphaComponent > 0.9 && color.redComponent < 0.42
            } }
        }
        let yesLabel = ink(bitmaps[0], x: 430..<496, y: 209..<236)
        let noLabel = ink(bitmaps[0], x: 430..<496, y: 242..<272)
        #expect(yesLabel.contains(true) && noLabel.contains(true))
        #expect(yesLabel == ink(bitmaps[1], x: 430..<496, y: 209..<236))
        #expect(noLabel == ink(bitmaps[1], x: 430..<496, y: 242..<272))
        #expect(ink(bitmaps[0], x: 408..<428, y: 209..<236) != ink(bitmaps[1], x: 408..<428, y: 209..<236))
    }

    @Test func detailPaneOutsidePixelsRemainTransparent() throws {
        let bundle = Bundle(for: LearningVisualResources.self)
        let url = try #require(bundle.url(forResource: "summary-move-details", withExtension: "png"))
        let bitmap = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
        #expect(try #require(bitmap.colorAt(x: 0, y: bitmap.pixelsHigh - 1)).alphaComponent == 0)
        #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh - 1)).alphaComponent == 0)
        #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh - 2)).alphaComponent == 1)
        #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)).alphaComponent == 1)
    }

    @Test func originalBattleWindowsAndFiveMoveRowsRenderAtNativeCanvasSize() throws {
        let bundle = Bundle(for: LearningVisualResources.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        for asset in ["summary-learn-moves", "summary-learn-info", "summary-move-details", "move-category-physical", "move-category-special", "move-category-status"] {
            #expect(bundle.url(forResource: asset, withExtension: "png") != nil)
        }
        var pokemon = GamePokemon(species: "Bulbasaur", level: 7)
        var random = LocalBattleRandom(state: 1)
        pokemon.refreshLocalStats(random: &random)
        pokemon.moves = [33, 45, 150, 129].compactMap { id in LocalMoveCatalog.data.moves.first { $0.moveId == id } }
        let move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 73 })
        var foe = GamePokemon(species: "Rattata", level: 10); foe.hp = 0
        let step = LocalBattleStep(player: pokemon, opponent: foe, message: "이상해씨는\n레벨 7이 되었다!",
            experienceRecipient: pokemon, experienceDisplayLevel: 7)
        let frame = LocalBattleDialoguePresentation.frame(step: step, completed: true, pendingFaints: [], reducedMotion: false)
        let scene = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
        var longDescriptionPokemon = pokemon
        longDescriptionPokemon.moves = [79, 77, 36, 75].compactMap { id in LocalMoveCatalog.data.moves.first { $0.moveId == id } }
        let views: [(String, AnyView)] = [
            ("forget-takedown", AnyView(MoveLearningPanel(pokemon: longDescriptionPokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .replacement, selectedSlot: 2)))),
            ("stat-increases", AnyView(scene.overlay(alignment: .topTrailing) {
                HGSSLevelUpStats(summary: LocalBattleLevelUp(pokemon: pokemon, level: 7, showsTotals: false))
                    .padding(.top, 64).padding(.trailing, 8)
            })),
            ("stat-totals", AnyView(scene.overlay(alignment: .topTrailing) {
                HGSSLevelUpStats(summary: LocalBattleLevelUp(pokemon: pokemon, level: 7, showsTotals: true))
                    .padding(.top, 64).padding(.trailing, 8)
            })),
            ("learn-invitation", AnyView(scene.overlay {
                MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {}, inBattle: true)
            })),
            ("forget-move", AnyView(MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .replacement)))),
            ("forget-special", AnyView(MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .replacement, selectedSlot: 3)))),
            ("forget-new-move", AnyView(MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                flow: MoveLearningFlow(phase: .replacement, selectedSlot: 4)))),
            ("forget-battle", AnyView(HGSSGameShell(onClose: {}, dualScreen: true, displayScale: 1) {
                VStack(spacing: 0) {
                    scene.overlay(alignment: .top) {
                        MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, _ in }, onLater: {},
                            inBattle: true, flow: MoveLearningFlow(inBattle: true, phase: .replacement))
                    }.zIndex(1)
                    HGSSBattleCommandScreen(mode: .waiting, canAct: false)
                }
                .frame(width: 512, height: 768)
            }))
        ]
        let folder = URL(fileURLWithPath: "/tmp/pokeailday-battle-learning-visuals")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, view) in views {
            let host = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
            let size = name == "forget-battle" ? CGSize(width: 532, height: 816) : CGSize(width: 512, height: 384)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            host.displayIfNeeded()
            #expect(host.bounds.origin == .zero)
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            #expect(host.bounds.size == size)
            #expect(CGFloat(bitmap.pixelsWide) * size.height == CGFloat(bitmap.pixelsHigh) * size.width)
            if ["forget-move", "forget-special", "forget-new-move"].contains(name) {
                let scale = CGFloat(bitmap.pixelsHigh) / size.height
                func expectCenteredInk(
                    columns: Range<Int>, rows: Range<Int>, backgroundX: Int, minimumPadding: Int
                ) throws {
                    let columns = Int(CGFloat(columns.lowerBound) * scale)..<Int(CGFloat(columns.upperBound) * scale)
                    let cellRows = Int(CGFloat(rows.lowerBound) * scale)..<Int(CGFloat(rows.upperBound) * scale)
                    let inkRows = cellRows.filter { y in
                        guard let background = bitmap.colorAt(x: Int(CGFloat(backgroundX) * scale), y: y)?.usingColorSpace(.deviceRGB)
                        else { return false }
                        return columns.contains { x in
                            guard let ink = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)
                            else { return false }
                            return abs(ink.redComponent - background.redComponent) > 0.035
                                || abs(ink.blueComponent - background.blueComponent) > 0.035
                                || abs(ink.greenComponent - background.greenComponent) > 0.035
                        }
                    }
                    let top = try #require(inkRows.first)
                    let bottom = try #require(inkRows.last)
                    let topPadding = top - cellRows.lowerBound
                    let bottomPadding = cellRows.upperBound - 1 - bottom
                    #expect(min(topPadding, bottomPadding) >= Int(CGFloat(minimumPadding) * scale))
                    // Edge colors can blend into the cell background by one rendered pixel.
                    #expect(abs(topPadding - bottomPadding) <= 1, "\(name), \(rows): \(topPadding) vs \(bottomPadding) pixels")
                }
                try expectCenteredInk(columns: 448..<488, rows: 64..<94, backgroundX: 503, minimumPadding: 3)
                try expectCenteredInk(columns: 24..<78, rows: 16..<46, backgroundX: 90, minimumPadding: 4)
                try expectCenteredInk(columns: 24..<78, rows: 304..<334, backgroundX: 90, minimumPadding: 4)
            }
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
            window.close()
        }
    }
}
