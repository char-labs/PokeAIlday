import PetDomain
import Testing
@testable import PetPresentation

struct LocalSettingsRowTests {
    @Test func rowsFollowTheScreenOrder() {
        let rows = LocalSettingsRow.all
        #expect(rows.first == .notifications)
        #expect(rows.last == .update)
        #expect(Array(rows.dropFirst().dropLast()) == LanguagePreference.all.map(LocalSettingsRow.language)
            + EncounterWaitingTheme.allCases.map(LocalSettingsRow.encounterTheme) + [.lounge(true), .lounge(false)])
        #expect(rows.compactMap(\.language) == LanguagePreference.all)
        #expect(rows.compactMap(\.encounterTheme) == EncounterWaitingTheme.allCases)
        #expect(rows.compactMap(\.lounge) == [true, false])
    }
}
