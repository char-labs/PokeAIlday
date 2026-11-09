import AppKit
import CoreText
import Foundation
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
struct GymBadgeCaseVisualTests {
    private final class Anchor {}

    @Test func allEightBadgesAreBundledAndFitTheExistingPopover() throws {
        let bundle = Bundle(for: Anchor.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        for badge in GymBadge.allCases {
            let url = try #require(bundle.url(forResource: "gym-badge-\(badge.rawValue)", withExtension: "png"))
            #expect(NSImage(contentsOf: url) != nil)
        }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("poke-badge-case-frames", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for tier in [0, 1, 4, 7, 8] {
            var game = TrainerGame()
            game.chooseStarter("Bulbasaur")
            for badge in GymBadge.allCases.prefix(tier) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
            for blocked in [false, true] {
                let view = HGSSGymChallengeView(game: game, signedIn: true, busy: blocked, onStart: { _ in })
                    .padding(8).frame(width: 492).background(HGSS.aqua)
                    .environment(\.hgssAssetBundle, bundle)
                let renderer = ImageRenderer(content: view); renderer.scale = 1
                let image = try #require(renderer.cgImage)
                #expect(image.width == 492 && image.height <= 294)
                let bitmap = NSBitmapImageRep(cgImage: image)
                try #require(bitmap.representation(using: .png, properties: [:]))
                    .write(to: output.appendingPathComponent("badges-\(tier)-\(blocked ? "busy" : "ready").png"))
            }
        }
    }
}
