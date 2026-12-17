import AppKit
import CoreText
import Foundation
import SwiftUI
import Testing
@testable import PetDomain
@testable import PetPresentation

@MainActor
struct MainMenuAttentionTests {
    @Test func settingsIsTheLastMenuItem() {
        let saved = UserDefaults.standard.object(forKey: LoungeSetting.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: LoungeSetting.storageKey) }
        // On by default (spec 2026-12-03-lounge-setting): the shop, PC and communication open from the Lounge's counters.
        UserDefaults.standard.removeObject(forKey: LoungeSetting.storageKey)
        #expect(PopoverDestination.showsLounge)
        #expect(PopoverDestination.menuOrder == [.party, .battle, .bag, .lounge, .badges, .trainerCard, .pet, .account])
        #expect(PopoverDestination.allCases.filter(\.isLoungeService) == [.storage, .trade, .store, .exchange])
        // Turned off: they are menu entries again and close back to the menu.
        UserDefaults.standard.set(false, forKey: LoungeSetting.storageKey)
        #expect(PopoverDestination.menuOrder == [.party, .battle, .bag, .store, .badges, .storage, .trainerCard, .trade, .pet, .account])
        #expect(PopoverDestination.allCases.filter(\.isLoungeService).isEmpty)
        // The BP exchange (spec 2026-11-30-lounge-frontier-bp) opens from the Battle Frontier lobby clerk only.
        #expect(!PopoverDestination.menuOrder.contains(.exchange))
    }

    /// The main menu has nowhere to go back to, so its prompt bar draws no Back button and the text box takes the row.
    @Test func aPromptWithoutBackLetsTheTextBoxFillTheRow() throws {
        // Mean brightness of the row's right end (where the Back button sits), across its middle.
        func rightEndBrightness(_ bar: HGSSPromptBar) throws -> CGFloat {
            let renderer = ImageRenderer(content: bar.frame(width: 320).environment(\.colorScheme, .light)); renderer.scale = 1
            let rep = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            let colors = (rep.pixelsWide - 70..<rep.pixelsWide - 10).compactMap { rep.colorAt(x: $0, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB) }
            return colors.map { ($0.redComponent + $0.greenComponent + $0.blueComponent) / 3 }.reduce(0, +) / CGFloat(colors.count)
        }
        #expect(try rightEndBrightness(HGSSPromptBar(text: "무엇을 할까요?", onBack: nil)) > 0.98)
        #expect(try rightEndBrightness(HGSSPromptBar(text: "무엇을 할까요?", onBack: {})) < 0.9)
    }

    /// Settings has nothing to say in the prompt bar (2026-12-07 user request), so only 돌아가기 stays on the right.
    @Test func anEmptyPromptDrawsNoTextBox() throws {
        func leftAlpha(_ bar: HGSSPromptBar) throws -> CGFloat {
            let renderer = ImageRenderer(content: bar.frame(width: 320).environment(\.colorScheme, .light)); renderer.scale = 1
            let rep = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            return try #require(rep.colorAt(x: 40, y: rep.pixelsHigh / 2)).alphaComponent
        }
        #expect(try leftAlpha(HGSSPromptBar(text: "무엇을 할까요?", onBack: {})) > 0.99)
        #expect(try leftAlpha(HGSSPromptBar(text: "", onBack: {})) < 0.01)
    }

    private final class Resources: NSObject {}
    private func game(encounter: Bool = false, learning: Bool = false, evolution: Bool = false, battle: Bool = false) throws -> TrainerGame {
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var pet = try #require(base.active)
        if learning {
            pet.learning = MoveLearningState(catalogVersion: "hgss-local-v1", level: 7, species: 1, processed: [],
                pending: [GameMove(name: "Leech Seed", power: 0, pp: 10, maxPP: 10, moveId: 73)])
        }
        if evolution { pet.progression.applyLocalExperience(1100) }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pet]))
        let foe = GamePokemon(species: "Rattata", level: 5)
        if encounter { json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WildEncounter(pokemon: foe, createdAt: Date(timeIntervalSince1970: 1_000)))) }
        if battle { json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(BattleState(wild: foe, log: ""))) }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// User request 2026-12-04: a waiting gauge trainer is named instead of a wild Pokémon; a wild one keeps its line.
    @Test func aWaitingTrainerIsNamedOnTheMenuLine() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try game(encounter: true))) as? [String: Any] ?? [:]
        var encounter = json["pendingEncounter"] as? [String: Any] ?? [:]
        encounter["trainer"] = ["classID": "youngster", "remainingOpponents": [Any]()]
        json["pendingEncounter"] = encounter
        let trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let attention = MainMenuAttention(game: trainer)
        #expect(attention.battleBadge == "새 출현" && attention.prompt == "반바지 꼬마가 승부를 걸어왔다!")
        #expect(MainMenuAttention(game: try game(encounter: true)).prompt == "야생 포켓몬이 출현했다!")
        #expect(L10n.with(.english) { MainMenuAttention(game: trainer).prompt } == "You are challenged by Youngster!")
    }

    @Test func idleAndResolvedStatesHaveNoStaleBadges() throws {
        let idle = MainMenuAttention(game: try game())
        #expect(idle.battleBadge == nil && idle.pokemonBadges.isEmpty)
        #expect(idle.prompt == "무엇을 할까요?")
        var active = try game(encounter: true, learning: true)
        let before = MainMenuAttention(game: active)
        #expect(before.battleBadge == "새 출현" && before.learningCount == 1)
        #expect(before.prompt == "야생 포켓몬이 출현했다! · 배울 기술 1개")
        let pet = try #require(active.active)
        active.chooseLocalMove(pokemonID: pet.id, moveID: 73, slot: 0)
        #expect(MainMenuAttention(game: active).learningCount == 0)
        #expect(MainMenuAttention(game: active).battleBadge == "새 출현")
        active.runAway()
        #expect(MainMenuAttention(game: active).battleBadge == nil)
    }

    @Test func battleLearningPointsToBattleAndDoesNotDoubleCountThePokemonBadge() throws {
        let active = try game(learning: true)
        let pet = try #require(active.active)
        let move = try #require(pet.learning?.pending.first)
        let step = LocalBattleStep(player: pet, opponent: GamePokemon(species: "Rattata"), message: "",
            experienceRecipient: pet, learningMove: move)
        let attention = MainMenuAttention(game: active, steps: [step])
        #expect(attention.battleBadge == "기술 습득")
        #expect(attention.learningCount == 0 && attention.learningTarget == nil)
        #expect(attention.prompt == "배틀 기술 습득")
        #expect(MainMenuAttention(game: try game(battle: true)).battleBadge == "진행 중")
    }

    @Test func blockedLearningExplainsWhenItWillBeAvailable() throws {
        let active = try game(learning: true, battle: true)
        let blocked = MainMenuAttention(game: active, canPresentMoveLearning: false)
        #expect(blocked.prompt == "배틀 후 기술을 배울 수 있어요.")
        #expect(blocked.pokemonBadges == ["기술 1"])
        #expect(MainMenuAttention(game: active, canPresentMoveLearning: true).learningAfterBattle == nil)

        let pet = try #require(active.active)
        let queued = LocalBattleStep(player: pet, opponent: GamePokemon(species: "Rattata"), message: "",
            experienceRecipient: pet, learningMove: pet.learning?.pending.first)
        #expect(MainMenuAttention(game: active, steps: [queued], canPresentMoveLearning: false).learningAfterBattle == nil)

        let bundle = Bundle(for: Resources.self)
        for name in ["Galmuri11", "Galmuri11-Bold"] {
            let font = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        }
        for language in [AppLanguage.korean, .english] {
            for (height, pixels) in [(HGSS.Metrics.buttonHeight, 55), (HGSS.Metrics.menuButtonHeight, 60)] {
                let bar = HGSSPromptBar(text: L10n.t("배틀 후 기술을 배울 수 있어요.", in: language),
                    buttonHeight: height, onBack: {}).frame(width: 504)
                let renderer = ImageRenderer(content: bar)
                renderer.scale = 1.25
                let image = try #require(renderer.cgImage)
                #expect(image.height == pixels)
            }
        }
    }

    @Test func learningBadgeFitsTheMenuRowAndAWaitingEvolutionAddsNoBadge() throws {
        let attention = MainMenuAttention(game: try game(encounter: true, learning: true, evolution: true))
        #expect(attention.pokemonBadges == ["기술 1"])
        #expect(!attention.prompt.contains("진화"))
        let bundle = Bundle(for: Resources.self)
        for font in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: font, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let view = VStack(spacing: 8) {
            HGSSMenuButtonLabel(title: "포켓몬", icon: "hgss-menu-pokemon", notices: attention.pokemonBadges)
            HGSSMenuButtonLabel(title: "배틀", icon: "hgss-menu-battle", notices: [attention.battleBadge!])
            // The English names, the longest of the menu (spec 2026-12-01-menu-badge-icon-and-wild-title).
            HGSSMenuButtonLabel(title: "WILD", icon: "hgss-menu-battle", notices: ["New move"])
        }.foregroundStyle(.white).padding(6).frame(width: 240)
            .background(HGSS.menuGreen).environment(\.hgssAssetBundle, bundle)
        let renderer = ImageRenderer(content: view); renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == 480 && image.height == 284, "\(image.height)")
        let file = URL(fileURLWithPath: "/tmp/pokeailday-menu-attention.png")
        try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
}
