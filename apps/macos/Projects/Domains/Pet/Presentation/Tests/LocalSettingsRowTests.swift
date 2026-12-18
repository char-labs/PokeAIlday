import PetDomain
import Testing
@testable import PetPresentation

struct LocalSettingsRowTests {
    @Test func rowsFollowTheScreenOrder() {
        let rows = LocalSettingsRow.all
        #expect(rows.first == .notifications)
        #expect(rows.last == .update)
        #expect(Array(rows.dropFirst().dropLast()) == LanguagePreference.all.map(LocalSettingsRow.language)
            + EncounterWaitingTheme.allCases.map(LocalSettingsRow.encounterTheme) + [.lounge] + NearbyOption.allCases.map(LocalSettingsRow.nearby))
        #expect(rows.compactMap(\.language) == LanguagePreference.all)
        #expect(rows.compactMap(\.encounterTheme) == EncounterWaitingTheme.allCases)
    }
}
