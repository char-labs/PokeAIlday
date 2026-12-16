import Foundation
import Testing
@testable import PetDomain

struct LocalizationTests {
    @Test func systemPreferenceUsesFirstSupportedLanguageAndFallsBackToEnglish() {
        #expect(AppLanguage.preferred(from: ["ko-KR", "en-US"]) == .korean)
        #expect(AppLanguage.preferred(from: ["en-GB", "ko-KR"]) == .english)
        #expect(AppLanguage.preferred(from: ["ja-JP", "ko-KR"]) == .korean)
        #expect(AppLanguage.preferred(from: ["ja-JP", "fr-FR"]) == .english)
        #expect(AppLanguage.preferred(from: []) == .english)
    }

    @Test func preferenceRoundTripsThroughStorageAndDefaultsToSystem() {
        for preference in LanguagePreference.all {
            #expect(LanguagePreference(storedValue: preference.storedValue) == preference)
        }
        #expect(LanguagePreference(storedValue: nil) == .system)
        #expect(LanguagePreference(storedValue: "xx") == .system)
        #expect(LanguagePreference.system.resolved(systemLanguages: ["ko"]) == .korean)
        #expect(LanguagePreference.fixed(.english).resolved(systemLanguages: ["ko"]) == .english)
        #expect(LanguagePreference.fixed(.korean).label == "한국어")
        #expect(LanguagePreference.fixed(.english).label == "English")
    }

    @Test func koreanTemplatesAttachParticlesAndOtherLanguagesDropThem() {
        #expect(L10n.render("야생 {pokemon|이/가} 나타났다!", language: .korean, values: ["pokemon": "피카츄"]) == "야생 피카츄가 나타났다!")
        #expect(L10n.render("{pokemon|을/를} 잡았다!", language: .korean, values: ["pokemon": "리자몽"]) == "리자몽을 잡았다!")
        #expect(L10n.render("{ball|으로/로} 던졌다", language: .korean, values: ["ball": "몬스터볼"]) == "몬스터볼로 던졌다")
        #expect(L10n.render("{a|과/와} 함께", language: .korean, values: ["a": "구구"]) == "구구와 함께")
        #expect(L10n.render("Wild {pokemon|이/가} appeared!", language: .english, values: ["pokemon": "PIKACHU"]) == "Wild PIKACHU appeared!")
        #expect(L10n.render("{missing} 그대로", language: .korean, values: [:]) == "{missing} 그대로")
        #expect(L10n.placeholders(in: "{a|은/는} {b}와 {c|을/를}") == ["a", "b", "c"])
    }

    @Test func untranslatedTextFallsBackToTheKoreanSource() {
        #expect(L10n.t("번역되지 않은 테스트 문장", in: .english) == "번역되지 않은 테스트 문장")
    }

    @Test func scopedLanguageDoesNotChangeTheAppLanguage() {
        let before = L10n.language
        L10n.with(.english) { #expect(L10n.language == .english) }
        #expect(L10n.language == before)
    }

    @Test func englishGameTextMatchesTheHGSSSpellings() {
        L10n.with(.english) {
            #expect(PokemonDisplayName.name(for: "Pikachu") == "PIKACHU")
            #expect(PokemonDisplayName.name(for: "Mr. Mime") == "MR. MIME")
            #expect(MoveDisplayName.name(for: "Double Slap", moveId: 3) == "DoubleSlap")
            #expect(MoveDisplayName.name(for: "Thunder Shock") == "ThunderShock")
            #expect(MoveDisplayName.name(for: "High Jump Kick") == "Hi Jump Kick")
            #expect(MoveDisplayName.name(for: "Feint Attack") == "Faint Attack")
            #expect(MoveDisplayName.name(for: "몸통박치기") == "Tackle")
            #expect(NatureDisplayName.name(for: "careful") == "Careful")
            #expect(NatureDisplayName.name(for: "신중") == "Careful")
            #expect(InventoryItem.paralyzeHeal.displayName == "Parlyz Heal")
            #expect(InventoryItem.pokeBall.displayName == "Poké Ball")
            #expect(PokemonTypeName.name(for: "psychic") == "PSYCHIC")
            #expect(MoveInformation.catalog.first { $0.id == 33 }?.localizedDescription
                    == "A physical attack in which the user charges and slams into the foe with its whole body.")
        }
        // Korean output is unchanged.
        L10n.with(.korean) {
            #expect(PokemonDisplayName.name(for: "Pikachu") == "피카츄")
            #expect(MoveDisplayName.name(for: "Thunder Shock") == "전기쇼크")
            #expect(InventoryItem.paralyzeHeal.displayName == "마비치료제")
        }
    }

    @Test func everyLanguageCoversTheWholeGameCatalogue() {
        for language in AppLanguage.allCases where language != .source {
            #expect(GameText.hasTable(for: language), "game-text-\(language.rawValue).json is missing")
            for species in KantoSpecies.catalog {
                #expect(GameText.species(dexNumber: species.dexNumber, language: language) != nil, "\(species.name)")
            }
            for move in MoveInformation.catalog {
                #expect(GameText.move(id: move.id, language: language) != nil, "move \(move.id)")
            }
            for ability in LocalBattleCatalog.abilities.abilities {
                #expect(GameText.ability(id: ability.id, language: language) != nil, "ability \(ability.identifier)")
            }
            for item in InventoryItem.allCases {
                #expect(GameText.item(item.rawValue, language: language) != nil, "item \(item.rawValue)")
            }
            for type in ["normal", "fire", "water", "grass", "electric", "ice", "fighting", "poison", "ground",
                         "flying", "psychic", "bug", "rock", "ghost", "dragon", "dark", "steel"] {
                #expect(GameText.type(type, language: language) != nil, "type \(type)")
            }
        }
    }

    /// Every `L10n.t("…")` key in the app's sources must exist in each catalogue without unknown placeholders.
    @Test func everySourceKeyIsTranslatedWithMatchingPlaceholders() throws {
        let keys = try SourceKeys.collect()
        #expect(keys.count > 0)
        for key in keys {
            #expect(!key.contains("\\("), "Interpolation inside an L10n key: \(key)")
        }
        for language in AppLanguage.allCases where language != .source {
            let catalog = L10n.catalog(for: language)
            let missing = keys.filter { catalog[$0] == nil }.sorted()
            #expect(missing.isEmpty, "\(language.rawValue) is missing \(missing.count) keys:\n\(missing.prefix(40).joined(separator: "\n"))")
            for key in keys {
                guard let translation = catalog[key] else { continue }
                // A translation may omit a value but never invent one.
                #expect(Set(L10n.placeholders(in: translation)).isSubset(of: Set(L10n.placeholders(in: key))),
                        "Unknown placeholder: \(key) -> \(translation)")
                #expect(!translation.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) },
                        "Hangul left in \(language.rawValue) translation: \(translation)")
            }
            let unused = Set(catalog.keys).subtracting(keys).sorted()
            #expect(unused.isEmpty, "Unused \(language.rawValue) keys:\n\(unused.prefix(40).joined(separator: "\n"))")
        }
    }

    @Test func missingKeysFallBackToEnglishBeforeKoreanSource() {
        let catalogs: [AppLanguage: [String: String]] = [.english: ["열기": "Open"]]
        let english = L10n.lookup("열기", in: [.korean, .english], catalog: { catalogs[$0] ?? [:] })
        #expect(english?.template == "Open" && english?.language == .english)
        #expect(L10n.lookup("닫기", in: [.english], catalog: { catalogs[$0] ?? [:] }) == nil)
        // The Korean source keeps its particles when nothing is translated.
        #expect(L10n.t("{pokemon|이/가} 없는 테스트 문장", in: .english, ["pokemon": "피카츄"]) == "피카츄가 없는 테스트 문장")
        #expect(L10n.t("마비", in: .english, context: "status-badge") == "PAR")
        #expect(L10n.t("마비", in: .korean, context: "status-badge") == "마비")
    }

    /// JSON keeps only the last of two equal keys, so a duplicate silently replaces the other screen's text.
    @Test func noCatalogRepeatsAKey() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources")
        let files = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("localization-") && $0.pathExtension == "json" }
        #expect(!files.isEmpty)
        let key = try Regex(#"^\s*"((?:[^"\\]|\\.)*)"\s*:"#)
        for file in files {
            let keys = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
                .compactMap { try? key.firstMatch(in: String($0))?.output[1].substring.map(String.init) }
            let repeated = Dictionary(grouping: keys, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
            #expect(repeated.isEmpty, "\(file.lastPathComponent) repeats \(repeated)")
        }
    }

    /// Money reads 원 in Korean and $ in English on every screen; ¥ and 엔 had crept into the shop.
    @Test func moneyUsesOneUnitPerLanguage() {
        for (key, english) in L10n.catalog(for: .english) {
            #expect(!key.contains("¥") && !key.contains("}엔") && !english.contains("¥"), "\(key)")
        }
        #expect(L10n.t("{money}원", in: .korean, ["money": "500"]) == "500원")
        #expect(L10n.t("{money}원", in: .english, ["money": "500"]) == "$500")
    }

    @Test func contextSeparatesIdenticalKoreanSourceText() {
        #expect(L10n.t("상태", in: .korean) == "상태")
        L10n.with(.korean) { #expect(L10n.t("상태", context: "summary-tab") == "상태") }
        L10n.with(.english) {
            #expect(L10n.t("상태") == "Status")
            #expect(L10n.t("상태", context: "summary-tab") == "INFO")
        }
    }
}

private enum SourceKeys {
    static func collect() throws -> Set<String> {
        // Tests/ -> Domain -> Pet -> Domains -> Projects
        let projects = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let pattern = try NSRegularExpression(pattern: #"L10n\.t\(\s*"((?:[^"\\]|\\.)*)"(?:\s*,\s*in:\s*[^,()]+)?(?:\s*,\s*context:\s*"([^"]*)")?"#)
        var keys = Set<String>()
        let files = FileManager.default.enumerator(at: projects, includingPropertiesForKeys: nil)!
        for case let url as URL in files where url.pathExtension == "swift" {
            let path = url.path
            if path.contains("/Tests/") || path.contains("/Derived/") || path.contains(".xcodeproj") { continue }
            let source = try String(contentsOf: url, encoding: .utf8)
            for match in pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                guard let range = Range(match.range(at: 1), in: source) else { continue }
                let key = unescape(String(source[range]))
                let context = Range(match.range(at: 2), in: source).map { "#" + source[$0] } ?? ""
                keys.insert(key + context)
            }
        }
        return keys
    }

    private static func unescape(_ literal: String) -> String {
        var result = ""
        var iterator = literal.makeIterator()
        while let character = iterator.next() {
            guard character == "\\", let next = iterator.next() else { result.append(character); continue }
            switch next {
            case "n": result.append("\n")
            case "t": result.append("\t")
            case "\"": result.append("\"")
            case "\\": result.append("\\")
            default: result.append("\\"); result.append(next)
            }
        }
        return result
    }
}
