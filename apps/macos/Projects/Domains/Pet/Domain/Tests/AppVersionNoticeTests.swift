import Testing
@testable import PetDomain

struct AppVersionNoticeTests {
    private let notes: (String) -> [String]? = { $0 == "0.1.1" ? ["새 기능"] : nil }

    @Test func freshInstallRecordsWithoutShowing() {
        #expect(AppVersionNotice.decide(current: "0.1.1", lastSeen: nil, hasAdventure: false, notes: notes) == .record)
    }

    @Test func untrackedSaveIsTreatedAsUpgradeFromFirstRelease() {
        #expect(AppVersionNotice.decide(current: "0.1.1", lastSeen: nil, hasAdventure: true, notes: notes) == .show(["새 기능"]))
        #expect(AppVersionNotice.decide(current: "0.1.0", lastSeen: nil, hasAdventure: true, notes: notes) == .none)
    }

    @Test func showsOnlyOnceAfterAcknowledgement() {
        #expect(AppVersionNotice.decide(current: "0.1.1", lastSeen: "0.1.0", hasAdventure: true, notes: notes) == .show(["새 기능"]))
        #expect(AppVersionNotice.decide(current: "0.1.1", lastSeen: "0.1.1", hasAdventure: true, notes: notes) == .none)
    }

    @Test func newerVersionWithoutNotesRecordsSilently() {
        #expect(AppVersionNotice.decide(current: "0.1.2", lastSeen: "0.1.1", hasAdventure: true, notes: notes) == .record)
    }

    @Test func downgradeDoesNothing() {
        #expect(AppVersionNotice.decide(current: "0.1.0", lastSeen: "0.1.1", hasAdventure: true, notes: notes) == .none)
    }

    @Test func comparesVersionComponentsNumerically() {
        #expect(AppVersionNotice.isVersion("0.1.10", newerThan: "0.1.9"))
        #expect(AppVersionNotice.isVersion("0.2", newerThan: "0.1.9"))
        #expect(!AppVersionNotice.isVersion("0.1", newerThan: "0.1.0"))
        #expect(!AppVersionNotice.isVersion("0.1.0", newerThan: "0.1.0"))
    }

    @Test func bundledNotesExistForTheNextRelease() {
        #expect(AppVersionNotice.notes(for: "0.1.1")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.7")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.8")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.9")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.10")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.11")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.12")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.13")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.14")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.15")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.16")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.17")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.18")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.1.19")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.0")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.1")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.2")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.3")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.4")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.5")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.6")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.7")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.8")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.9")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.10")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.11")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.12")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.13")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "0.2.14")?.isEmpty == false)
        #expect(AppVersionNotice.notes(for: "9.9.9") == nil)
    }

    /// The Lounge TV (docs/specs/2026-12-01-lounge-interactions-and-news.md): the newest news no later than the
    /// running version, told without numbers.
    @Test func theTVShowsTheNewestNewsUpToTheRunningVersion() throws {
        let news = try #require(AppVersionNotice.news(upTo: "0.3.0"))
        #expect(news.count >= 3)
        #expect(AppVersionNotice.news(upTo: "0.3.1") == news)
        #expect(AppVersionNotice.news(upTo: "0.2.14") == nil)
        #expect(AppVersionNotice.newsByVersion.values.allSatisfy { pages in
            pages.allSatisfy { $0.rangeOfCharacter(from: .decimalDigits) == nil && $0.split(separator: "\n").count <= 2 }
        })
    }
}
