import AppKit
import CoreText
import Foundation
@testable import PetDomain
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
                let view = HGSSGymChallengeView(game: game, signedIn: true, busy: blocked, johto: false, onStart: { _ in })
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

    /// Spec 2026-11-28-gym-challenge-confirmation: the challenge question and both forfeit steps keep the fixed
    /// 440 pt width and fit the 384 pt panel in Korean and English (`make macos-audit-en`).
    @Test func challengeAndForfeitQuestionsFitThePanel() throws {
        let bundle = Bundle(for: Anchor.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let questions: [(String, HGSSConfirmationPanel)] = [
            ("challenge", .init(title: L10n.t("{name}에게 재대결을 신청할까요?", ["name": GymBadge.earth.leaderName]),
                cancelTitle: L10n.t("그만둔다"), confirmTitle: L10n.t("도전한다"), cursor: .constant(0), onCancel: {}, onConfirm: {})),
            ("forfeit", .init(title: L10n.t("관장전을 포기하시겠습니까?"), details: [L10n.t("배지는 지급되지 않습니다.")],
                cancelTitle: L10n.t("계속 싸운다"), confirmTitle: L10n.t("포기한다"), cursor: .constant(0), onCancel: {}, onConfirm: {})),
            ("forfeit-penalty", .init(title: L10n.t("포기하면 패배로 처리돼요."),
                details: [L10n.t("소지금 일부를 잃어요."), L10n.t("포켓몬은 회복되지 않아요.")],
                cancelTitle: L10n.t("계속 싸운다"), confirmTitle: L10n.t("패배를 받아들인다"), cursor: .constant(0), onCancel: {}, onConfirm: {})),
        ]
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, panel) in questions {
            let renderer = ImageRenderer(content: panel.environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle))
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            // The field message box and the choice window fill the 512×384 game panel, as other field questions.
            #expect(image.width == 512 && image.height == 384, "\(name): \(image.width)×\(image.height)")
            try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("gym-confirmation-\(name).png"))
        }
    }

    @Test func arrowKeysVisitBeatenLeadersAndTheNextChallengeOnly() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases.prefix(4) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        #expect(HGSSGymChallengeView.selectableSlots(for: game, johto: false) == [0, 1, 2, 3, 4])
        #expect(HGSSGymChallengeView.slot(nil, game: game, johto: false) == 4)
        #expect(HGSSGymChallengeView.slot(6, game: game, johto: false) == 4) // a locked leader falls back to the next one
        #expect(GameGridNavigation.move(.up, index: 4, count: 9, columns: 4, selectable: [0, 1, 2, 3, 4]) == 0)
        for badge in GymBadge.allCases.dropFirst(4) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        #expect(HGSSGymChallengeView.selectableSlots(for: game, johto: false) == Array(0...9))
    }

    /// Spec 2026-12-09-boss-page: eight badges, then Green and Red met/beaten as named.
    private func bossGame(met: [SpecialTrainer] = [], beaten: [SpecialTrainer] = []) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        fields["metSpecialTrainers"] = met.map(\.rawValue)
        fields["defeatedSpecialTrainers"] = beaten.map(\.rawValue)
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    /// Spec 2026-12-09-boss-page: → from the last badge turns to the boss page, ← turns back, and ↓ from the
    /// second badge row goes to the buttons instead of the boss page.
    @Test func arrowKeysTurnToTheBossPageAndBack() throws {
        let game = try bossGame()
        var focus = BadgeCaseFocus.badges
        var selection: Int?
        var bosses: [SpecialTrainer] = []
        // Monday noon: no Kanto rematch is open, so ↓ from a badge goes to the back button on any day the test runs
        // (Sabrina's Sunday-evening rematch made it fail then, 2026-12-20).
        let closedRematches = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12))!
        func press(_ key: GameKey) {
            let screen = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: selection,
                focus: focus, onSelect: { selection = $0 }, onFocus: { focus = $0 },
                onStartTrainer: { bosses.append($0) }, now: closedRematches, johto: false, onStart: { _ in })
            #expect(screen.handle(key))
        }
        #expect(HGSSGymChallengeView.slot(nil, game: game, johto: false) == 8) // the next boss, Green
        press(.left)
        #expect(selection == 7)
        press(.right)
        #expect(selection == 8)
        press(.right)
        #expect(selection == 9 && focus == .badges)
        press(.down) // Red waits for Green: no challenge, so ↓ goes to the back button.
        #expect(focus == .back && bosses.isEmpty)
        press(.up)
        press(.left)
        press(.down)
        #expect(selection == 8 && focus == .challenge)
        press(.confirm)
        #expect(bosses == [.green])
        selection = 5; focus = .badges
        press(.down)
        #expect(selection == 5 && focus == .back)
        #expect(HGSSGymChallengeView.slot(nil, game: try bossGame(met: [.green, .red], beaten: [.green, .red]), johto: false) == 9)
    }

    /// Spec 2026-12-09-boss-page: a boss is a silhouette until its first battle; the boss page is as tall as the
    /// badge page and both fit the popover. PNGs go to `poke-badge-case-frames`.
    @Test func bossPageRevealsMetBossesAndKeepsThePageHeight() throws {
        let bundle = Bundle(for: Anchor.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("poke-badge-case-frames", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let states: [(String, [SpecialTrainer], [SpecialTrainer], Int)] = [
            ("badges", [], [], 7), ("unknown", [], [], 8), ("unknown-red", [], [], 9),
            ("green-met", [.green], [], 8), ("green-beaten", [.green], [.green], 9),
            ("conquered", [.green, .red], [.green, .red], 9),
        ]
        var heights: Set<Int> = []
        for (name, met, beaten, selection) in states {
            let game = try bossGame(met: met, beaten: beaten)
            #expect(SpecialTrainer.allCases.map { HGSSGymChallengeView.isKnown($0, game: game) }
                == SpecialTrainer.allCases.map { met.contains($0) || beaten.contains($0) })
            let view = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: selection, johto: false, onStart: { _ in })
                .padding(8).frame(width: 492).background(HGSS.aqua)
                .environment(\.hgssAssetBundle, bundle)
            let renderer = ImageRenderer(content: view); renderer.scale = 1
            let image = try #require(renderer.cgImage)
            #expect(image.width == 492 && image.height <= 294, "\(name): \(image.height)")
            heights.insert(image.height)
            try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: output.appendingPathComponent("bosses-\(name).png"))
        }
        #expect(heights.count == 1, "\(heights)")
    }

    @Test func arrowsReachChallengeAndBackWithTwoBadges() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases.prefix(2) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        var focus = BadgeCaseFocus.badges
        var selection: Int?
        var battles: [GymBadge] = []
        var returns = 0
        func press(_ key: GameKey) {
            let screen = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: selection,
                focus: focus, onSelect: { selection = $0 }, onFocus: { focus = $0 }, onBack: { returns += 1 },
                johto: false, onStart: { battles.append($0) })
            #expect(screen.handle(key))
        }
        press(.left)
        #expect(selection == 1)
        press(.down) // Already beaten, no rematch yet.
        #expect(focus == .back)
        press(.up)
        press(.right)
        #expect(selection == 2 && focus == .badges)
        press(.down)
        #expect(focus == .challenge)
        press(.down)
        #expect(focus == .back)
        press(.confirm)
        #expect(returns == 1 && battles.isEmpty)
        press(.up)
        press(.confirm)
        #expect(battles == [GymBadge.allCases[2]] && returns == 1)
    }

    /// ← and → run through the badges in reading order, across the row break (user request 2026-12-06): from the
    /// lower row's first badge ← reaches the upper row's last, and back.
    @Test func leftAndRightCrossTheRowBreak() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases.prefix(6) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        var selection: Int? = 4
        func press(_ key: GameKey) {
            let screen = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: selection,
                onSelect: { selection = $0 }, johto: false, onStart: { _ in })
            #expect(screen.handle(key))
        }
        press(.left)
        #expect(selection == 3)
        press(.right)
        #expect(selection == 4)
        selection = 0
        press(.left) // The first badge has nothing before it.
        #expect(selection == 0)
        selection = 6
        press(.right) // The next leader is the last selectable slot; the locked green badge is skipped.
        #expect(selection == 6)
    }

    @Test func bossAndRematchRespectAvailabilityOnEnter() throws {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        let saturday = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 20)))
        let monday = try #require(Calendar.current.date(byAdding: .day, value: 2, to: saturday))
        var rematches: [GymBadge] = []
        var bosses: [SpecialTrainer] = []
        var nextFocus: BadgeCaseFocus?
        var screen = HGSSGymChallengeView(game: game, signedIn: true, busy: false, focus: .challenge,
            onFocus: { nextFocus = $0 }, onStartTrainer: { bosses.append($0) }, onRematch: { rematches.append($0) },
            now: saturday, johto: false, onStart: { _ in Issue.record("Unexpected first-time gym battle") })
        let boss = try #require(game.nextSpecialTrainer)
        #expect(screen.handle(.confirm))
        #expect(bosses == [boss])
        screen.selection = 0
        screen.focus = .badges
        #expect(screen.handle(.down))
        #expect(nextFocus == .challenge)
        screen.focus = .challenge
        #expect(screen.handle(.confirm))
        #expect(rematches == [.boulder])
        screen.now = monday
        #expect(screen.handle(.confirm))
        screen = HGSSGymChallengeView(game: game, signedIn: true, busy: true, selection: 0, focus: .challenge,
            onFocus: { nextFocus = $0 }, onRematch: { rematches.append($0) }, now: saturday,
            johto: false, onStart: { _ in Issue.record("Busy gym started") })
        #expect(screen.handle(.confirm))
        screen.focus = .badges
        #expect(screen.handle(.confirm))
        #expect(nextFocus == .back && rematches == [.boulder])
    }

    @Test func onlyTheFocusedButtonUsesTheCoralFill() throws {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        for badge in GymBadge.allCases.prefix(2) { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("poke-badge-case-frames", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for focus in [BadgeCaseFocus.badges, .challenge, .back] {
            let panel = VStack(spacing: 6) {
                HGSSGymChallengeView(game: game, signedIn: true, busy: false, focus: focus, johto: false, onStart: { _ in })
                HGSSPromptBar(text: L10n.t("배지를 모아 보세요."), backSelected: focus == .back, onBack: {})
            }
            .padding(8).frame(width: 492).background(HGSS.aqua)
            .environment(\.hgssAssetBundle, Bundle(for: Anchor.self))
            let renderer = ImageRenderer(content: panel)
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            let pixels = PixelMeasure(image)
            let coralRows = pixels.rows(inColumns: 458..<475) {
                $0.redComponent > 0.8 && $0.greenComponent < 0.58 && $0.blueComponent < 0.55
            }
            // The two controls are right-aligned; their fills must appear in only the selected row.
            let footerStart = pixels.height - 8 - Int(HGSS.Metrics.buttonHeight)
            #expect(coralRows.contains(where: { $0 < footerStart }) == (focus == .challenge))
            #expect(coralRows.contains(where: { $0 >= footerStart }) == (focus == .back))
            try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: output.appendingPathComponent("focus-\(focus).png"))
        }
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
        var won = game
        won.rematchWins["boulder"] = saturdayNight
        #expect(!won.canRematch(.boulder, at: saturdayNight))
        for (name, game, now) in [("open", game, saturdayNight), ("closed", game, monday), ("won", won, saturdayNight)] {
            let view = HGSSGymChallengeView(game: game, signedIn: true, busy: false, selection: 0, now: now, johto: false, onStart: { _ in })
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
