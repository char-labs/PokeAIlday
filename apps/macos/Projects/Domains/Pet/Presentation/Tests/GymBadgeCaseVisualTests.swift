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
        for tier in 0...8 {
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

    @Test func arrowKeysVisitBeatenLeadersAndTheNextChallengeOnly() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases.prefix(4) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        #expect(HGSSGymChallengeView.selectableSlots(for: game) == [0, 1, 2, 3, 4])
        #expect(HGSSGymChallengeView.slot(nil, game: game) == 4)
        #expect(HGSSGymChallengeView.slot(6, game: game) == 4) // a locked leader falls back to the next one
        #expect(GameGridNavigation.move(.up, index: 4, count: 9, columns: 4, selectable: [0, 1, 2, 3, 4]) == 0)
        for badge in GymBadge.allCases.dropFirst(4) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        let all = HGSSGymChallengeView.selectableSlots(for: game)
        #expect(all == Array(0...8))
        #expect(GameGridNavigation.move(.down, index: 5, count: 9, columns: 4, selectable: all) == 8)
    }

    @Test func beatenLeaderCardShowsTheRematchScheduleAndOpensOnTime() throws {
        let bundle = Bundle(for: Anchor.self)
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        let calendar = Calendar.current
        let saturdayNight = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 20))!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 20))!
        #expect(game.canRematch(.boulder, at: saturdayNight) && !game.canRematch(.boulder, at: monday))
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("poke-badge-case-frames", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (name, now) in [("open", saturdayNight), ("closed", monday)] {
            let view = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: 0, now: now, onStart: { _ in })
                .padding(8).frame(width: 492).background(HGSS.aqua)
                .environment(\.hgssAssetBundle, bundle)
            let renderer = ImageRenderer(content: view); renderer.scale = 1
            let image = try #require(renderer.cgImage)
            #expect(image.width == 492 && image.height <= 294)
            try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: output.appendingPathComponent("rematch-\(name).png"))
        }
    }
}
