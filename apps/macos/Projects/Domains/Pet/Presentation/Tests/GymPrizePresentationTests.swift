import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class GymPrizeResources: NSObject {}

@MainActor
struct GymPrizePresentationTests {
    @Test func allEightPrizePagesRenderAtTheExistingBattleSize() throws {
        let bundle = Bundle(for: GymPrizeResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = bundle.url(forResource: name, withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/gym-prize")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for badge in GymBadge.allCases {
            var frame = BattleAnimationFrame(player: GamePokemon(species: "Squirtle", level: 100), opponent: GamePokemon(species: "Onix", level: 14))
            frame.opponent.hp = 0; frame.opponentOpacity = 0
            frame.message = "상금으로 \(LocalGymPrizePolicy.amount(for: badge))원을 손에 넣었다!"
            let view = HGSSBattleScene(frame: frame, sprite: { _ in nil }, mode: .trainer, bundle: bundle)
                .environment(\.hgssAssetBundle, bundle)
            let renderer = ImageRenderer(content: view)
            let image = try #require(renderer.cgImage)
            #expect(image.width == 512 && image.height == 384)
            try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: folder.appendingPathComponent("\(badge.rawValue).png"))
        }
    }
}
