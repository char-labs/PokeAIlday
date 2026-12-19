import AppKit
import CoreText
import Foundation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Johto stage 6 Task 4 (docs/plans/2026-12-19-johto-stage6-expansion.md): every picture path draws the Unown form,
/// and an Unown's summary gains the forms page (mockup 4).
@MainActor
struct JohtoUnownScreenTests {
    private final class Anchor {}
    private let bundle = Bundle(for: Anchor.self)

    private func unown(_ form: String?) -> GamePokemon {
        var pet = GamePokemon(species: "Unown", level: 12), random = LocalBattleRandom(state: 3)
        pet.refreshLocalStats(random: &random)
        pet.unownForm = form
        return pet
    }

    private func icon(_ name: String) -> NSImage? {
        PokemonAppearance.fileKey(name).flatMap { bundle.url(forResource: "menu-\($0)", withExtension: "png") }.flatMap(NSImage.init(contentsOf:))
    }

    private func png(_ image: NSImage?) -> Data? { image?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) } }

    @Test func appearanceNamesPickTheFormFiles() {
        #expect(unown("k").appearanceName == "Unown#k" && unown("a").appearanceName == "Unown" && unown(nil).appearanceName == "Unown")
        #expect(PokemonAppearance.fileKey("Unown#question") == "201-question" && PokemonAppearance.fileKey("Pikachu") == "25")
        #expect(PokemonAppearance.speciesName("Unown#k") == "Unown")
        #expect(GamePokemon(species: "Pikachu", level: 5).appearanceName == "Pikachu")
    }

    /// Battle, encounter and summary pictures all come through `HGSSPokemonEntry`; the form changes the sheet.
    @Test func battlePicturesFollowTheForm() throws {
        let a = try #require(HGSSPokemonEntry.image(pokemon: unown(nil), back: false, tick: nil, bundle: bundle))
        for form in ["k", "question"] {
            let front = try #require(HGSSPokemonEntry.image(pokemon: unown(form), back: false, tick: nil, bundle: bundle))
            let back = try #require(HGSSPokemonEntry.image(pokemon: unown(form), back: true, tick: nil, bundle: bundle))
            #expect(png(front) != png(a) && png(back) != png(front))
            #expect(HGSSBattleSpriteStore.image(name: "Unown#\(form)", back: false, bundle: bundle) != nil)
        }
        #expect(icon("Unown#k") != nil && png(icon("Unown#k")) != png(icon("Unown")))
    }

    @Test(arguments: [AppLanguage.korean, .english]) func theFormsPageShowsTheCaughtForms(language: AppLanguage) throws {
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        try L10n.with(language) {
            let pet = unown("k")
            for (name, forms) in [("some", ["a", "b", "k", "h", "j", "p", "z"]), ("letters", UnownForm.letters + ["question"])] {
                let view = PartyPokemonSummaryView(pokemon: pet, sprite: HGSSPokemonEntry.image(pokemon: pet, back: false, tick: nil, bundle: bundle),
                    isActive: false, onBack: {}, onHeal: {}, onChooseActive: {}, canChooseActive: true,
                    menuIcon: icon, unownForms: forms, page: .forms)
                let renderer = ImageRenderer(content: view.environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light)
                    .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height))
                renderer.scale = 1
                let image = try #require(renderer.cgImage)
                var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
                let directory = AuditOutput.directory(root: root)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    .write(to: directory.appendingPathComponent("unown-forms-\(name)-\(language.rawValue).png"))
                guard name == "letters" else { continue }
                // Every caught icon sits on its cell centre (drawn pixels, 1.5 pt) and inside the panel.
                let bitmap = NSBitmapImageRep(cgImage: image)
                for (index, form) in UnownForm.all.enumerated() where forms.contains(form) {
                    let cell = CGRect(x: PartyPokemonSummaryView.formGridOrigin.x + CGFloat(index % 7) * PartyPokemonSummaryView.formCell.width,
                                      y: PartyPokemonSummaryView.formGridOrigin.y + CGFloat(index / 7) * PartyPokemonSummaryView.formCell.height,
                                      width: PartyPokemonSummaryView.formCell.width, height: PartyPokemonSummaryView.formCell.height)
                    var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
                    let paper = bitmap.colorAt(x: Int(cell.minX) + 3, y: Int(cell.minY) + 3)?.usingColorSpace(.deviceRGB)
                    for y in Int(cell.minY) + 2..<Int(cell.maxY) - 2 { for x in Int(cell.minX) + 2..<Int(cell.maxX) - 2 {
                        guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), let paper,
                              abs(c.redComponent - paper.redComponent) + abs(c.greenComponent - paper.greenComponent)
                                + abs(c.blueComponent - paper.blueComponent) > 0.1 else { continue }
                        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                    } }
                    #expect(maxX >= 0, "\(form) not drawn")
                    let centre = CGPoint(x: CGFloat(minX + maxX + 1) / 2, y: CGFloat(minY + maxY + 1) / 2)
                    #expect(abs(centre.x - cell.midX) <= 1.5 && abs(centre.y - cell.midY) <= 1.5, "\(form) \(centre) vs \(cell)")
                }
                let panel = PartyPokemonSummaryView.formPanel, grid = 7 * PartyPokemonSummaryView.formCell.width
                #expect(abs((PartyPokemonSummaryView.formGridOrigin.x - panel.minX) - (panel.maxX - PartyPokemonSummaryView.formGridOrigin.x - grid)) < 0.5)
            }
        }
    }
}
