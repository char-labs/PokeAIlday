import Foundation
import Testing
@testable import PetPresentation

/// Spec 2026-12-03-field-time-of-day: the meadow sky by the Mac's local hour.
struct WildWaitSkyTests {
    @Test func eachPeriodShowsItsOwnSky() {
        #expect(WildWaitSky.at(hour: 5) == .dawn)
        #expect(WildWaitSky.at(hour: 12) == .day)
        #expect(WildWaitSky.at(hour: 18.5) == .dusk)
        #expect(WildWaitSky.at(hour: 23) == .night)
        #expect(WildWaitSky.at(hour: 2) == .night)
    }

    @Test func boundariesMixOverHalfAnHour() {
        #expect(WildWaitSky.at(hour: 17) == WildWaitSky.day.mixed(with: .dusk, 0.5))
        #expect(WildWaitSky.at(hour: 4) == WildWaitSky.night.mixed(with: .dawn, 0.5))
        #expect(WildWaitSky.at(hour: 16.74) == .day)
        #expect(WildWaitSky.at(hour: 17.26) == .dusk)
        #expect(WildWaitSky.at(hour: 19.8) != .dusk && WildWaitSky.at(hour: 19.8) != .night)
    }

    @Test func hourFollowsTheGivenTimeZone() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        var seoul = newYork
        seoul.timeZone = try #require(TimeZone(identifier: "Asia/Seoul"))
        // 2026-12-03 23:30 UTC: 18:30 in New York, 08:30 the next day in Seoul.
        let date = Date(timeIntervalSince1970: 1_796_340_600)
        #expect(WildWaitSky.hour(of: date, calendar: newYork) == 18.5)
        #expect(WildWaitSky.hour(of: date, calendar: seoul) == 8.5)
    }
}
