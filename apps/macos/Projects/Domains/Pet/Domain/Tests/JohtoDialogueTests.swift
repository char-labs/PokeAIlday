import Foundation
import Testing
@testable import PetDomain

/// Johto stage 5 Task 5: docs/specs/2026-12-17-johto-dialogue.md.
struct JohtoDialogueTests {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 19))!

    private func game(kanto: Int = 8, johto: Int = 0) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 7, johto: true)
        game.earnedGymBadges = GymBadge.allCases.prefix(kanto).map { .init(badge: $0, earnedAt: .distantPast) }
        game.earnedJohtoBadges = JohtoGymBadge.allCases.prefix(johto).map { .init(badge: $0, earnedAt: .distantPast) }
        return game
    }

    private func giveLead(_ game: inout TrainerGame, move: Int = 245) throws {
        var lead = GamePokemon(species: "Mewtwo", level: 100), random = LocalBattleRandom(state: 1)
        lead.refreshLocalStats(random: &random)
        lead.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        _ = lead.moves[0].applyPPUp()
        game.pokemon = [lead]; game.activeID = lead.id
    }

    /// Every script the app can show, for one player name.
    static func allScripts(player: String) -> [TrainerScript] {
        JohtoGymBadge.allCases.map { $0.script(player: player) }
            + JohtoBoss.allCases.filter { $0 != .silver }.map { $0.script(player: player, silverStage: 0, champion: false) }
            + (0...5).flatMap { stage in [false, true].map { JohtoBoss.silver.script(player: player, silverStage: stage, champion: $0) } }
    }

    @Test func aFirstGymWinFollowsBattleWinThenTheFieldReaction() throws {
        var game = game()
        try giveLead(&game)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.startJohtoGym(.zephyr), now: now, seed: 1) { steps.append($0) }
        let script = JohtoGymBadge.zephyr.script(player: "")
        #expect(Array(steps.prefix(script.opening.count)).map(\.message) == script.opening)
        #expect(steps.prefix(script.opening.count).allSatisfy { $0.trainerAppearance == .fieldDialogue })

        var battle = try #require(game.battle)
        battle.wild.hp = 1
        for index in battle.gym!.remainingOpponents.indices { battle.gym?.remainingOpponents[index].hp = 1 }
        game.battle = battle
        steps = []
        for _ in 0..<8 where game.battle != nil { game.performLocalCommand(.strike(slot: 0), now: now) { steps.append($0) } }
        #expect(game.battle == nil)
        // TRMSG_LAST_POKE once; the last Pokémon falls before it reaches half HP on its own.
        #expect(steps.filter { $0.message == script.last[0] && $0.trainerAppearance == .entering }.count == 1)
        let win = try #require(steps.firstIndex { $0.message == L10n.t("{leaderName}에게 승리했다!", ["leaderName": JohtoGymBadge.zephyr.leaderName]) })
        let tail = Array(steps[win...])
        #expect(tail.map(\.message) == [tail[0].message] + script.lose + [L10n.t("상금으로 {prize}원을 손에 넣었다!", ["prize": "\(JohtoGym.prize(for: .zephyr))"])]
            + script.reaction + [L10n.t("{badge|을/를} 받았다!", ["badge": JohtoGymBadge.zephyr.displayName]),
                                 L10n.t("{item|을/를} 받았다!", ["item": InventoryItem.tm40.displayName])])
        #expect(tail.map(\.trainerAppearance) == [nil, .entering, .standing, .fieldDialogue, .fieldDialogue, .fieldDialogue, .fieldDialogue,
                                                   .fieldDialogue])
    }

    @Test func aRematchLeavesOutTheBadgePages() {
        let game = game(johto: 8)
        let first = JohtoGymBadge.plain.script(player: "")
        let rematch = game.trainerScript(gymID: "plain", rulesVersion: JohtoGym.rematchRulesVersion)
        #expect(rematch?.reaction == [first.reaction[0], first.reaction[1], first.reaction[2], first.reaction[5]])
        #expect(game.trainerScript(gymID: "plain", rulesVersion: JohtoGym.rulesVersion)?.reaction == first.reaction)
        for badge in JohtoGymBadge.allCases {
            let script = badge.script(player: "")
            #expect(!script.badgePages.isEmpty && script.badgePages.allSatisfy { script.reaction.indices.contains($0) })
        }
    }

    /// TRMSG_LAST_POKE_HALF: once at half HP, and it is kept in the saved battle.
    @Test func theHalfHPLineComesOnceAndSurvivesASave() throws {
        var game = game(johto: 8)
        try giveLead(&game, move: 150) // Splash: the foe keeps its HP.
        game.performLocalCommand(.startJohtoBoss(.will), now: now, seed: 1)
        var battle = try #require(game.battle)
        battle.gym?.remainingOpponents = []
        battle.gym?.lastOpponentDialogue = .appeared
        battle.wild.hp = battle.wild.maxHP / 2
        game.battle = battle
        game.bossTrainerItems = nil
        let half = JohtoBoss.will.script(player: "", silverStage: 0, champion: false).half
        var messages: [String] = []
        game.performLocalCommand(.strike(slot: 0), now: now, seed: 1) { if $0.trainerAppearance != .leaving { messages.append($0.message) } }
        #expect(messages.filter { half.contains($0) } == half)
        var decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        messages = []
        decoded.performLocalCommand(.strike(slot: 0), now: now, seed: 2) { messages.append($0.message) }
        #expect(!messages.contains { half.contains($0) })
    }

    /// subscript_0041: TrainerSlideIn, every page of the message, TrainerSlideOut. The trainer comes in once and leaves once,
    /// however many pages the line has (2026-12-22 user report: the Elite Four flickered while the pages were clicked through).
    @Test(arguments: [(JohtoBoss.will, false), (.koga, false), (.lance, true), (.bruno, false)])
    func aMidBattleLineBringsTheTrainerInOnce(boss: JohtoBoss, half: Bool) throws {
        var game = game(johto: 8)
        try giveLead(&game, move: 150)
        game.leagueWins = JohtoBoss.league.firstIndex(of: boss)
        game.performLocalCommand(.startJohtoBoss(boss), now: now, seed: 1)
        var battle = try #require(game.battle)
        battle.gym?.remainingOpponents = []
        if half {
            battle.gym?.lastOpponentDialogue = .appeared
            battle.wild.hp = battle.wild.maxHP / 2
        }
        game.battle = battle
        game.bossTrainerItems = nil
        let script = boss.script(player: game.trainer?.name ?? "", silverStage: 0, champion: false)
        let pages = half ? script.half : script.last
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0), now: now, seed: 1) { if $0.trainerAppearance != nil { steps.append($0) } }
        #expect(steps.map(\.message) == pages + [try #require(pages.last)])
        #expect(steps.map(\.trainerAppearance) == [.entering] + pages.dropFirst().map { _ in .standing } + [.leaving])
    }

    @Test func silverFollowsTheBadgeStageAndSpeaksWhenHeWins() throws {
        let name = "골드"
        #expect(game(kanto: 1).trainerScript(gymID: "silver", rulesVersion: "")?.opening.first == L10n.t("실버: 나는 약한 녀석이 싫어"))
        #expect(game(kanto: 8).trainerScript(gymID: "silver", rulesVersion: "")?.win == [L10n.t("음 내 포켓몬도\n꽤 하는군")])
        let league = JohtoBoss.silver.script(player: name, silverStage: 5, champion: false)
        let champion = JohtoBoss.silver.script(player: name, silverStage: 5, champion: true)
        #expect(champion.opening.count == league.opening.count && champion.opening[0] == league.opening[0])
        #expect(champion.opening[1] == L10n.t("챔피언이 됐다고\n우쭐해하지 마") && champion.opening[3] == league.opening[3])
        #expect(champion.reaction.dropLast() == league.reaction.dropLast() && champion.reaction.last != league.reaction.last)
        #expect(JohtoBoss.lance.script(player: name, silverStage: 0, champion: false).opening[0] == L10n.t("목호: 기다리고 있었다\n{name}!", ["name": name]))

        var game = game(kanto: 1)
        try giveLead(&game)
        game.performLocalCommand(.startJohtoBoss(.silver), now: now, seed: 1)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.forfeitGym, now: now) { steps.append($0) }
        let win = JohtoBoss.silver.script(player: "", silverStage: 0, champion: false).win
        let index = try #require(steps.firstIndex { $0.message == win[0] })
        #expect(steps[index].trainerAppearance == .wonBattle)
    }

    @Test(arguments: [AppLanguage.korean, .english]) func everyPageHoldsAtMostTwoLines(language: AppLanguage) {
        L10n.with(language) {
            for script in Self.allScripts(player: String(repeating: "W", count: TrainerProfile.maximumNameLength)) {
                for page in script.opening + script.last + script.half + script.lose + script.reaction + script.win {
                    #expect(!page.isEmpty && page.split(separator: "\n", omittingEmptySubsequences: false).count <= 2, "\(page)")
                    #expect(!page.contains("{"), "\(page)")
                }
            }
        }
    }
}
