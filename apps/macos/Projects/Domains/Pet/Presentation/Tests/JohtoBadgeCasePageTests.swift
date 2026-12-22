import AppKit
import CoreText
import Foundation
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Johto stage 5 Task 6 (spec 2026-12-17-johto-generation §7): Kanto ◀▶ Johto ◀▶ Elite Four ◀▶ bosses.
@MainActor
struct JohtoBadgeCasePageTests {
    private final class Anchor {}
    /// 2026-11-29 is a Sunday; the next Monday is 2026-11-30.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12))!

    private func game(kanto: Int = 8, johto: Int = 0, met: [String] = [], beaten: [String] = []) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7, johto: true)
        game.earnedGymBadges = GymBadge.allCases.prefix(kanto).map { .init(badge: $0, earnedAt: .distantPast) }
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(johto).map { .init(badge: $0, earnedAt: .distantPast) }
        game.metSpecialTrainers = met
        game.defeatedSpecialTrainers = beaten
        return game
    }

    private func pages(_ game: TrainerGame) -> [HGSSGymChallengeView.Page] {
        HGSSGymChallengeView.pages(for: game, johto: true).map(\.page)
    }

    @Test func pagesAppearWithTheirBadges() {
        #expect(pages(game(kanto: 0)) == [.kanto])
        // Silver from the first Kanto badge, on the boss page with Green and Red.
        #expect(pages(game(kanto: 1)) == [.kanto, .bosses])
        #expect(HGSSGymChallengeView.bosses(for: game(kanto: 1), johto: true) == [.silver, .kanto(.green), .kanto(.red)])
        #expect(HGSSGymChallengeView.selectableSlots(for: game(kanto: 1), johto: true) == [0, 1, 8, 9, 10])
        #expect(pages(game(kanto: 8)) == [.kanto, .johto, .bosses])
        #expect(pages(game(kanto: 8, johto: 8)) == [.kanto, .johto, .league, .bosses])
        // The Release build keeps the Kanto pages.
        #expect(HGSSGymChallengeView.pages(for: game(kanto: 8), johto: false).map(\.page) == [.kanto, .bosses])
    }

    @Test func theCursorFollowsTheCurrentChallenge() {
        #expect(HGSSGymChallengeView.slot(nil, game: game(kanto: 3), johto: true) == 3)
        #expect(HGSSGymChallengeView.slot(nil, game: game(kanto: 8, johto: 2), johto: true) == 8 + 2)
        // Eight Johto badges: Koga after Will, on the page after the Johto badges.
        #expect(HGSSGymChallengeView.slot(nil, game: game(johto: 8, beaten: ["will"]), johto: true) == 16 + 1)
        // A cleared league leaves the cursor alone until the next run starts.
        var cleared = game(johto: 8, beaten: JohtoBoss.league.map(\.rawValue))
        #expect(HGSSGymChallengeView.slot(nil, game: cleared, johto: true) == 22)
        cleared.leagueWins = 2
        #expect(HGSSGymChallengeView.slot(nil, game: cleared, johto: true) == 16 + 2)
        #expect(HGSSGymChallengeView.locate(17, game: game(johto: 8), johto: true) == (.league, 1))
        // A stale selection from a longer layout falls back to a slot that exists.
        #expect(HGSSGymChallengeView.slot(40, game: game(kanto: 1), johto: true) == 1)
    }

    @Test func arrowsTurnThroughThePagesAndStartJohtoBattles() {
        let game = game(johto: 8, met: ["will"], beaten: ["will"])
        var focus = BadgeCaseFocus.badges
        var selection: Int?
        var commands: [GameCommand] = []
        func press(_ key: GameKey) {
            let screen = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: selection, focus: focus,
                onSelect: { selection = $0 }, onFocus: { focus = $0 }, onJohto: { command, _ in commands.append(command) },
                now: now, johto: true, onStart: { _ in })
            #expect(screen.handle(key))
        }
        #expect(HGSSGymChallengeView.slot(nil, game: game, johto: true) == 17) // Koga
        press(.up)
        #expect(selection == 20) // Lance stands above the four
        press(.down)
        #expect(selection == 17)
        press(.left); press(.left)
        #expect(selection == 15) // ← from Will turns back to the last Johto badge
        press(.right); press(.right)
        #expect(selection == 17)
        press(.confirm)
        #expect(focus == .challenge)
        press(.confirm)
        #expect(commands == [.startJohtoBoss(.koga)])
        // Bruno is locked behind Koga: ↓ goes to the back button.
        selection = 18; focus = .badges
        press(.down)
        #expect(focus == .back)
    }

    /// The card front counts every badge like the original (16 at most), not only the Kanto ones.
    @Test func theTrainerCardCountsJohtoBadgesToo() {
        #expect(HGSSTrainerCardScreen.badgeCount(game(kanto: 3)) == 3)
        #expect(HGSSTrainerCardScreen.badgeCount(game(johto: 8)) == 16)
    }

    @Test func silverCanBeBattledOnceAWeek() throws {
        var game = game(kanto: 1, met: ["silver"])
        let base = try #require(HGSSGymChallengeView.base(of: .bosses, game: game, johto: true))
        var commands: [GameCommand] = []
        var focus = BadgeCaseFocus.badges
        func press(_ key: GameKey) {
            let screen = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: base, focus: focus,
                onFocus: { focus = $0 }, onJohto: { command, _ in commands.append(command) }, now: now, johto: true, onStart: { _ in })
            #expect(screen.handle(key))
        }
        press(.down); press(.confirm)
        #expect(commands == [.startJohtoBoss(.silver)])
        game.lastSilverBattleAt = now
        focus = .badges
        press(.down)
        #expect(focus == .back && commands.count == 1)
        #expect(HGSSGymChallengeView.nextSilverText(game.nextSilverBattleAt(after: now))
            == L10n.t("다음 도전 {month}월 {day}일 {weekday} 0시", ["month": "11", "day": "30", "weekday": L10n.t("월요일")]))
    }

    /// Every page is as tall as the Kanto page and fits the popover, in Korean and English. PNGs go to
    /// `poke-johto-badge-case`.
    @Test(arguments: [AppLanguage.korean, .english]) func everyPageKeepsTheBadgeCaseHeight(language: AppLanguage) throws {
        let bundle = Bundle(for: Anchor.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("poke-johto-badge-case", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let used = { () -> TrainerGame in var game = self.game(johto: 8, met: ["silver"]); game.lastSilverBattleAt = self.now; return game }()
        let all = JohtoBoss.league.map(\.rawValue)
        let lost = { () -> TrainerGame in var game = self.game(johto: 8, met: ["will", "koga"], beaten: ["will"]); game.leagueWins = 0; return game }()
        let returned = { () -> TrainerGame in var game = self.game(johto: 8, beaten: all + ["green", "red"]); game.redReturned = true; return game }()
        let states: [(String, TrainerGame, Int?)] = [
            ("league-lost", lost, 17),
            ("league-cleared", game(johto: 8, beaten: all), 16),
            ("bosses-green-beaten", game(johto: 8, beaten: ["green", "red"]), 22),
            ("bosses-red-beaten", game(johto: 8, beaten: ["green", "red"]), 23),
            ("bosses-red-returned", returned, 23),
            ("kanto", game(johto: 3), 2),
            ("johto", game(johto: 3), nil),
            ("johto-rematch", game(johto: 8), 8),
            ("league", game(johto: 8, met: ["will", "koga"], beaten: ["will"]), 17),
            ("league-lance", game(johto: 8, met: ["will", "koga"], beaten: ["will"]), 20),
            ("bosses-silver", game(johto: 8, met: ["silver", "green"], beaten: ["green"]), 21),
            ("bosses-silver-used", used, 21),
            ("bosses-green-locked", game(kanto: 1, met: ["silver"]), 9),
        ]
        var heights: Set<Int> = []
        try L10n.with(language) {
            for (name, game, selection) in states {
                let view = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: selection, now: now,
                                                johto: true, onStart: { _ in })
                    .padding(8).frame(width: 492).background(HGSS.aqua)
                    .environment(\.hgssAssetBundle, bundle)
                let renderer = ImageRenderer(content: view); renderer.scale = 1
                let image = try #require(renderer.cgImage)
                #expect(image.width == 492 && image.height <= 294, "\(name): \(image.height)")
                heights.insert(image.height)
                let bitmap = NSBitmapImageRep(cgImage: image)
                // The portrait stays in its 78 pt column: the 10 pt gap before the text is paper on every row
                // (Koga's wide pose ran past it in the mock-up). Card: 8 pt outer padding, 6 pt inner, 104 pt tall.
                let cardTop = image.height - 8 - 116
                let paper = try #require(bitmap.colorAt(x: 97, y: cardTop + 3))
                for x in 94...100 {
                    for y in cardTop + 6..<cardTop + 110 {
                        #expect(bitmap.colorAt(x: x, y: y) == paper, "\(name): (\(x), \(y))")
                    }
                }
                try #require(bitmap.representation(using: .png, properties: [:]))
                    .write(to: output.appendingPathComponent("\(name)-\(language.rawValue).png"))
            }
        }
        #expect(heights.count == 1, "\(heights)")
    }
}
