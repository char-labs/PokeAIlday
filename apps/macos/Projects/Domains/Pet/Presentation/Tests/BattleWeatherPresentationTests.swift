import Foundation
import PetDomain
import Testing
@testable import PetPresentation

struct BattleWeatherPresentationTests {
    private let player = GamePokemon(species: "Bulbasaur", level: 25)
    private let opponent = GamePokemon(species: "Seel", level: 32)

    @Test func fieldEventsNeverChangeHPAndResidualDamageUsesServerValues() throws {
        let events: [BattleVisualEvent] = [
            .init(kind: "weather-start", side: "player", hpBefore: player.hp, hpAfter: player.hp, maxHP: player.maxHP,
                message: "싸라기눈이 내리기 시작했다!", weather: "hail", weatherTurns: 5),
            .init(kind: "weather-tick", side: "field", hpBefore: 0, hpAfter: 0, maxHP: 0, weather: "hail", weatherTurns: 1),
            .init(kind: "weather-damage", side: "player", hpBefore: player.hp, hpAfter: player.hp - 3, maxHP: player.maxHP,
                message: "싸라기눈에 맞았다!", weather: "hail", weatherTurns: 1),
            .init(kind: "weather-end", side: "field", hpBefore: 0, hpAfter: 0, maxHP: 0,
                message: "싸라기눈이 그쳤다!", weather: "hail", weatherTurns: 0),
        ]
        let presentation = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: events)
        #expect(presentation.isPlayable)
        let restored = try JSONDecoder().decode(BattlePresentation.self, from: JSONEncoder().encode(presentation))
        #expect(restored.isPlayable)
        let timeline = BattleTimeline(restored, catalog: nil, reducedMotion: false)
        #expect(timeline.frame(at: 0).weather?.kind == "hail")
        #expect(timeline.frame(at: 71).player.hp == player.hp)
        #expect(timeline.frame(at: 71).opponent.hp == opponent.hp)
        #expect(timeline.frame(at: 90).player.hp < player.hp)
        #expect(timeline.frame(at: 108).player.hp == player.hp - 3)
        #expect(timeline.frame(at: 108).weather?.kind == "hail")
        #expect(timeline.frame(at: timeline.totalFrames).weather == nil)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.hp == opponent.hp)
    }

    @Test func initialWeatherIsRetainedUntilReplacementAndReducedMotionHasNoParticles() {
        let events: [BattleVisualEvent] = [
            .init(kind: "move", side: "opponent", hpBefore: player.hp, hpAfter: player.hp, maxHP: player.maxHP, move: "Rain Dance"),
            .init(kind: "weather-start", side: "opponent", hpBefore: opponent.hp, hpAfter: opponent.hp, maxHP: opponent.maxHP,
                weather: "rain", weatherTurns: 5),
        ]
        let presentation = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: events,
            initialWeather: BattleWeatherState(kind: "sun", remainingTurns: 2))
        let timeline = BattleTimeline(presentation, catalog: nil, reducedMotion: true)
        #expect(timeline.frame(at: 0).weather?.kind == "sun")
        #expect(timeline.frame(at: 8).weather?.kind == "rain")
        for tick in 0...timeline.totalFrames {
            let frame = timeline.frame(at: tick)
            #expect(!frame.weatherMotion && frame.effect.isEmpty)
            #expect(frame.player.hp == player.hp && frame.opponent.hp == opponent.hp)
            #expect(frame.playerOpacity == 1 && frame.opponentOpacity == 1)
        }
        let normal = BattleTimeline(presentation, catalog: nil, reducedMotion: false)
        for tick in 0..<normal.duration(events[0]) { #expect(normal.frame(at: tick).effect.isEmpty) }
    }

    @Test func invalidMetadataIsRejectedAndWeatherParticlesStayOnDSGrid() {
        let invalid = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "weather-tick", side: "field", hpBefore: 0, hpAfter: 0, maxHP: 0, weather: "snow", weatherTurns: 5),
        ])
        #expect(!invalid.isPlayable)
        for kind in ["sun", "rain", "sandstorm", "hail"] {
            #expect(HGSSBattleWeatherOverlay.particles(kind: kind, tick: 60, reducedMotion: true).isEmpty)
            let first = HGSSBattleWeatherOverlay.particles(kind: kind, tick: 0, reducedMotion: false)
            let later = HGSSBattleWeatherOverlay.particles(kind: kind, tick: 30, reducedMotion: false)
            #expect(!first.isEmpty && first != later)
            for rect in later {
                for value in [rect.minX, rect.minY, rect.width, rect.height] {
                    #expect(value.truncatingRemainder(dividingBy: 2) == 0)
                }
            }
        }
    }
}
